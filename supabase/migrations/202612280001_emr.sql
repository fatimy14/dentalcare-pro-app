-- Phase 1/2: electronic medical records. Additive only: nothing existing is altered or dropped.
-- Relies only on: organizations(id, subscription_status, trial_ends_at, current_period_end),
-- patients(id, org_id), organization_members(org_id, user_id, role, status).
-- Apply to a test/branch database first, after taking a backup.
begin;

-- Who may do what. This is the single place to change the role lists.
create function public.dcp_can(p_org uuid, p_action text) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.organization_members m
    where m.org_id = p_org and m.user_id = auth.uid() and m.status::text = 'active'
      and m.role::text = any (case p_action
        when 'read'    then array['org_owner','owner','doctor','nurse','clinical_assistant']
        when 'history' then array['org_owner','owner','doctor','nurse']
        when 'vitals'  then array['org_owner','owner','doctor','nurse','clinical_assistant']
        when 'consult' then array['org_owner','owner','doctor']
        when 'audit'   then array['org_owner','owner','org_admin']
        else array[]::text[] end))
$$;

-- Same rule the app shows: after a trial or plan ends, records are read-only.
create function public.dcp_org_active(p_org uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.organizations o where o.id = p_org and (
      (o.subscription_status::text = 'trialing' and o.trial_ends_at > now()) or
      (o.subscription_status::text = 'active' and (o.current_period_end is null or o.current_period_end > now()))))
$$;

create function public.dcp_access(p_org uuid) returns jsonb
language sql stable set search_path = '' as $$
  select jsonb_build_object(
    'read', public.dcp_can(p_org, 'read'), 'history', public.dcp_can(p_org, 'history'),
    'vitals', public.dcp_can(p_org, 'vitals'), 'consult', public.dcp_can(p_org, 'consult'))
$$;

create table public.dcp_medical_history (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references public.organizations(id),
  patient_id uuid not null references public.patients(id),
  category text not null check (category in ('illness','condition','surgery','allergy','family','medication','lifestyle','admission')),
  details text not null check (length(btrim(details)) > 0),
  active boolean not null default true,
  created_by uuid not null default auth.uid(),
  created_at timestamptz not null default now()
);

create table public.dcp_vitals (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references public.organizations(id),
  patient_id uuid not null references public.patients(id),
  systolic int check (systolic between 30 and 300),
  diastolic int check (diastolic between 10 and 200),
  heart_rate int check (heart_rate between 10 and 350),
  temperature_c numeric(4,1) check (temperature_c between 25 and 46),
  resp_rate int check (resp_rate between 1 and 150),
  spo2 int check (spo2 between 0 and 100),
  weight_kg numeric(6,2) check (weight_kg > 0 and weight_kg < 700),
  height_cm numeric(5,1) check (height_cm > 20 and height_cm < 280),
  bmi numeric generated always as (round(weight_kg / ((height_cm / 100) * (height_cm / 100)), 1)) stored,
  note text,
  created_by uuid not null default auth.uid(),
  created_at timestamptz not null default now(),
  check (num_nonnulls(systolic, diastolic, heart_rate, temperature_c, resp_rate, spo2, weight_kg, height_cm) > 0)
);

create table public.dcp_consultations (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references public.organizations(id),
  patient_id uuid not null references public.patients(id),
  complaint text not null check (length(btrim(complaint)) > 0),
  symptoms text, examination text, assessment text, diagnosis text, recommendations text,
  follow_up_on date,
  status text not null default 'draft' check (status in ('draft','signed')),
  signed_by uuid, signed_at timestamptz,
  created_by uuid not null default auth.uid(),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.dcp_addenda (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references public.organizations(id),
  consultation_id uuid not null references public.dcp_consultations(id),
  body text not null check (length(btrim(body)) > 0),
  created_by uuid not null default auth.uid(),
  created_at timestamptz not null default now()
);

create table public.dcp_audit (
  id bigint generated always as identity primary key,
  org_id uuid not null,
  table_name text not null,
  row_id uuid not null,
  action text not null,
  actor uuid,
  old_row jsonb,
  at timestamptz not null default now()
);

create index on public.dcp_medical_history (org_id, patient_id);
create index on public.dcp_vitals (org_id, patient_id, created_at);
create index on public.dcp_consultations (org_id, patient_id, created_at);
create index on public.dcp_addenda (consultation_id);
create index on public.dcp_audit (org_id, at);

-- A record must never point at another organisation's patient or consultation.
create function public.dcp_check_parent() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if tg_table_name = 'dcp_addenda' then
    if not exists (select 1 from public.dcp_consultations c
                   where c.id = new.consultation_id and c.org_id = new.org_id and c.status = 'signed') then
      raise exception 'Addenda can only be added to a signed consultation of this clinic';
    end if;
  elsif not exists (select 1 from public.patients p where p.id = new.patient_id and p.org_id = new.org_id) then
    raise exception 'Patient does not belong to this clinic';
  end if;
  return new;
end $$;

create trigger parent before insert on public.dcp_medical_history for each row execute function public.dcp_check_parent();
create trigger parent before insert on public.dcp_vitals for each row execute function public.dcp_check_parent();
create trigger parent before insert on public.dcp_consultations for each row execute function public.dcp_check_parent();
create trigger parent before insert on public.dcp_addenda for each row execute function public.dcp_check_parent();

create function public.dcp_log() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  insert into public.dcp_audit (org_id, table_name, row_id, action, actor, old_row)
  values (new.org_id, tg_table_name, new.id, lower(tg_op), auth.uid(),
          case when tg_op = 'UPDATE' then to_jsonb(old) end);
  return new;
end $$;

create trigger audit after insert or update on public.dcp_medical_history for each row execute function public.dcp_log();
create trigger audit after insert or update on public.dcp_vitals for each row execute function public.dcp_log();
create trigger audit after insert or update on public.dcp_consultations for each row execute function public.dcp_log();
create trigger audit after insert or update on public.dcp_addenda for each row execute function public.dcp_log();

create function public.dcp_touch() returns trigger language plpgsql set search_path = '' as $$
begin new.updated_at := now(); return new; end $$;
create trigger touch before update on public.dcp_consultations for each row execute function public.dcp_touch();

create function public.dcp_sign_consultation(p_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  update public.dcp_consultations set status = 'signed', signed_by = auth.uid(), signed_at = now()
  where id = p_id and status = 'draft' and created_by = auth.uid()
    and public.dcp_can(org_id, 'consult') and public.dcp_org_active(org_id);
  if not found then raise exception 'You cannot sign this consultation'; end if;
end $$;

alter table public.dcp_medical_history enable row level security;
alter table public.dcp_vitals enable row level security;
alter table public.dcp_consultations enable row level security;
alter table public.dcp_addenda enable row level security;
alter table public.dcp_audit enable row level security;

-- Supabase grants everything on new tables by default; take it back and grant only what is needed.
revoke all on public.dcp_medical_history, public.dcp_vitals, public.dcp_consultations, public.dcp_addenda, public.dcp_audit from anon, authenticated;
grant select on public.dcp_medical_history, public.dcp_vitals, public.dcp_consultations, public.dcp_addenda, public.dcp_audit to authenticated;
grant insert (org_id, patient_id, category, details) on public.dcp_medical_history to authenticated;
grant update (active) on public.dcp_medical_history to authenticated;
grant insert (org_id, patient_id, systolic, diastolic, heart_rate, temperature_c, resp_rate, spo2, weight_kg, height_cm, note) on public.dcp_vitals to authenticated;
grant insert (org_id, patient_id, complaint, symptoms, examination, assessment, diagnosis, recommendations, follow_up_on) on public.dcp_consultations to authenticated;
grant update (complaint, symptoms, examination, assessment, diagnosis, recommendations, follow_up_on) on public.dcp_consultations to authenticated;
grant insert (org_id, consultation_id, body) on public.dcp_addenda to authenticated;

create policy read on public.dcp_medical_history for select to authenticated using (public.dcp_can(org_id, 'read'));
create policy read on public.dcp_vitals for select to authenticated using (public.dcp_can(org_id, 'read'));
create policy read on public.dcp_consultations for select to authenticated using (public.dcp_can(org_id, 'read'));
create policy read on public.dcp_addenda for select to authenticated using (public.dcp_can(org_id, 'read'));
create policy read on public.dcp_audit for select to authenticated using (public.dcp_can(org_id, 'audit'));

create policy add on public.dcp_medical_history for insert to authenticated
  with check (public.dcp_can(org_id, 'history') and public.dcp_org_active(org_id));
create policy edit on public.dcp_medical_history for update to authenticated
  using (public.dcp_can(org_id, 'history') and public.dcp_org_active(org_id));
create policy add on public.dcp_vitals for insert to authenticated
  with check (public.dcp_can(org_id, 'vitals') and public.dcp_org_active(org_id));
create policy add on public.dcp_consultations for insert to authenticated
  with check (public.dcp_can(org_id, 'consult') and public.dcp_org_active(org_id));
create policy edit on public.dcp_consultations for update to authenticated
  using (status = 'draft' and created_by = auth.uid() and public.dcp_can(org_id, 'consult') and public.dcp_org_active(org_id));
create policy add on public.dcp_addenda for insert to authenticated
  with check (public.dcp_can(org_id, 'consult') and public.dcp_org_active(org_id));

revoke execute on function public.dcp_can(uuid, text), public.dcp_org_active(uuid), public.dcp_access(uuid),
  public.dcp_sign_consultation(uuid), public.dcp_check_parent(), public.dcp_log(), public.dcp_touch() from public, anon;
grant execute on function public.dcp_can(uuid, text), public.dcp_org_active(uuid), public.dcp_access(uuid),
  public.dcp_sign_consultation(uuid) to authenticated;
revoke execute on function public.dcp_check_parent(), public.dcp_log() from authenticated;

commit;
