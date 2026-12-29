-- Health insurance administration. Additive only; needs migrations 0001 and 0002 first.
begin;

create or replace function public.dcp_can(p_org uuid, p_action text) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.organization_members m
    where m.org_id = p_org and m.user_id = auth.uid() and m.status::text = 'active'
      and m.role::text = any (array['org_owner','owner'] || case p_action
        when 'read'        then array['doctor','nurse','clinical_assistant']
        when 'history'     then array['doctor','nurse']
        when 'vitals'      then array['doctor','nurse','clinical_assistant']
        when 'consult'     then array['doctor']
        when 'audit'       then array['org_admin']
        when 'rx_read'     then array['doctor','nurse','pharmacist']
        when 'prescribe'   then array['doctor']
        when 'pharmacy'    then array['pharmacist']
        when 'lab_read'    then array['doctor','nurse','lab_staff','radiology_staff']
        when 'lab_order'   then array['doctor']
        when 'lab_work'    then array['lab_staff','radiology_staff']
        when 'lab_verify'  then array['doctor','lab_staff','radiology_staff']
        when 'stock_read'  then array['org_admin','clinic_manager','nurse','clinical_assistant']
        when 'stock_use'   then array['org_admin','clinic_manager','nurse','clinical_assistant']
        when 'stock'       then array['org_admin','clinic_manager']
        when 'insurance_read' then array['org_admin','accountant','receptionist']
        when 'policy'      then array['org_admin','accountant','receptionist']
        when 'claims'      then array['org_admin','accountant']
        else null end)
      and p_action in ('read','history','vitals','consult','audit','rx_read','prescribe','pharmacy','lab_read','lab_order',
                       'lab_work','lab_verify','stock_read','stock_use','stock','insurance_read','policy','claims'))
$$;

create or replace function public.dcp_access(p_org uuid) returns jsonb
language sql stable set search_path = '' as $$
  select jsonb_object_agg(a, public.dcp_can(p_org, a)) from unnest(array['read','history','vitals','consult',
    'rx_read','prescribe','pharmacy','lab_read','lab_order','lab_work','lab_verify','stock_read','stock_use','stock',
    'insurance_read','policy','claims']) a
$$;

create table public.dcp_insurers (
  id uuid primary key default gen_random_uuid(), org_id uuid not null references public.organizations(id),
  name text not null check (length(btrim(name)) > 0), phone text, email text,
  created_by uuid not null default auth.uid(), created_at timestamptz not null default now(), unique (org_id, id));
create table public.dcp_policies (
  id uuid primary key default gen_random_uuid(), org_id uuid not null references public.organizations(id),
  patient_id uuid not null references public.patients(id), insurer_id uuid not null,
  policy_no text not null check (length(btrim(policy_no)) > 0),
  coverage_percent numeric(5,2) not null check (coverage_percent between 0 and 100),
  valid_from date not null, valid_to date not null check (valid_to >= valid_from),
  created_by uuid not null default auth.uid(), created_at timestamptz not null default now(),
  unique (org_id, patient_id, id), foreign key (org_id, insurer_id) references public.dcp_insurers (org_id, id));
create table public.dcp_claims (
  id uuid primary key default gen_random_uuid(), org_id uuid not null references public.organizations(id),
  patient_id uuid not null references public.patients(id), policy_id uuid not null,
  service_date date not null, description text not null, total numeric(12,2) not null check (total > 0),
  insurer_amount numeric(12,2) not null default 0, patient_amount numeric(12,2) not null default 0,
  approved_amount numeric(12,2), paid_amount numeric(12,2),
  status text not null default 'draft' check (status in ('draft','submitted','approved','rejected','paid')),
  decision_note text,
  created_by uuid not null default auth.uid(), created_at timestamptz not null default now(),
  foreign key (org_id, patient_id, policy_id) references public.dcp_policies (org_id, patient_id, id));

create trigger parent before insert on public.dcp_policies for each row execute function public.dcp_check_parent();

-- The server, not the screen, works out who pays what.
create function public.dcp_claim_split() returns trigger
language plpgsql security definer set search_path = '' as $$
declare p public.dcp_policies;
begin
  select * into p from public.dcp_policies where id = new.policy_id and org_id = new.org_id and patient_id = new.patient_id;
  if p.id is null then raise exception 'This policy does not belong to the patient.'; end if;
  if new.service_date not between p.valid_from and p.valid_to then raise exception 'The policy was not valid on that date.'; end if;
  new.insurer_amount := round(new.total * p.coverage_percent / 100, 2);
  new.patient_amount := new.total - new.insurer_amount;
  return new;
end $$;
create trigger split before insert on public.dcp_claims for each row execute function public.dcp_claim_split();

create function public.dcp_claim_advance(p_claim uuid, p_status text, p_amount numeric default null, p_note text default null) returns void
language plpgsql security definer set search_path = '' as $$
declare c public.dcp_claims;
begin
  select * into c from public.dcp_claims where id = p_claim for update;
  perform public.dcp_require(c.org_id, 'claims');
  if (c.status, p_status) not in (('draft','submitted'), ('submitted','approved'), ('submitted','rejected'), ('approved','paid')) then
    raise exception 'This step is not allowed now.'; end if;
  if p_status = 'approved' and (p_amount is null or p_amount <= 0 or p_amount > c.insurer_amount) then
    raise exception 'The amount is not valid.'; end if;
  if p_status = 'paid' and (p_amount is null or p_amount <= 0 or p_amount > c.approved_amount) then
    raise exception 'The amount is not valid.'; end if;
  update public.dcp_claims set status = p_status,
    approved_amount = case when p_status = 'approved' then p_amount else approved_amount end,
    paid_amount = case when p_status = 'paid' then p_amount else paid_amount end,
    decision_note = coalesce(p_note, decision_note) where id = c.id;
end $$;

do $$
declare r record;
begin
  for r in select * from (values
      ('dcp_insurers','org_id,name,phone,email','claims'),
      ('dcp_policies','org_id,patient_id,insurer_id,policy_no,coverage_percent,valid_from,valid_to','policy'),
      ('dcp_claims','org_id,patient_id,policy_id,service_date,description,total','claims')) v(t, cols, a) loop
    execute format('alter table public.%I enable row level security', r.t);
    execute format('revoke all on public.%I from anon, authenticated', r.t);
    execute format('grant select on public.%I to authenticated', r.t);
    execute format('grant insert (%s) on public.%I to authenticated', r.cols, r.t);
    execute format('create policy read on public.%I for select to authenticated using (public.dcp_can(org_id, %L))', r.t, 'insurance_read');
    execute format('create policy add on public.%I for insert to authenticated with check (public.dcp_can(org_id, %L) and public.dcp_org_active(org_id))', r.t, r.a);
    execute format('create trigger audit after insert or update on public.%I for each row execute function public.dcp_log()', r.t);
  end loop;
end $$;

revoke execute on function public.dcp_claim_split() from public, anon, authenticated;
revoke execute on function public.dcp_claim_advance(uuid, text, numeric, text) from public, anon;
grant execute on function public.dcp_claim_advance(uuid, text, numeric, text) to authenticated;
commit;
