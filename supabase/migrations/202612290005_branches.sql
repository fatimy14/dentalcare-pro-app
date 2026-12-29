-- Multiple branches. Additive only; needs migrations 0001-0004 first.
-- A branch organises staff and patients. It does NOT restrict who can read records:
-- everyone keeps the same access, decided by role, across the whole organisation.
begin;

create function public.dcp_member(p_org uuid, p_roles text[] default null) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.organization_members m where m.org_id = p_org and m.user_id = auth.uid()
    and m.status::text = 'active' and (p_roles is null or m.role::text = any (array['org_owner','owner'] || p_roles)))
$$;

create or replace function public.dcp_access(p_org uuid) returns jsonb
language sql stable set search_path = '' as $$
  select jsonb_object_agg(a, public.dcp_can(p_org, a)) || jsonb_build_object(
      'notify', public.dcp_can(p_org, 'rx_read') or public.dcp_can(p_org, 'lab_read') or public.dcp_can(p_org, 'stock_read'),
      'branch_read', public.dcp_member(p_org),
      'branches', public.dcp_member(p_org, array['org_admin','clinic_manager']),
      'branch_patients', public.dcp_member(p_org, array['org_admin','clinic_manager','receptionist']))
  from unnest(array['read','history','vitals','consult','rx_read','prescribe','pharmacy','lab_read','lab_order','lab_work',
    'lab_verify','stock_read','stock_use','stock','insurance_read','policy','claims']) a
$$;

create table public.dcp_branches (
  id uuid primary key default gen_random_uuid(), org_id uuid not null references public.organizations(id),
  name text not null check (length(btrim(name)) > 0), address text, phone text, active boolean not null default true,
  created_by uuid not null default auth.uid(), created_at timestamptz not null default now(),
  unique (org_id, id), unique (org_id, name));
create table public.dcp_branch_staff (
  id uuid primary key default gen_random_uuid(), org_id uuid not null references public.organizations(id),
  branch_id uuid not null, user_id uuid not null, active boolean not null default true,
  created_by uuid not null default auth.uid(), created_at timestamptz not null default now(),
  unique (branch_id, user_id), foreign key (org_id, branch_id) references public.dcp_branches (org_id, id));
-- One row per move; the newest row is the patient's current branch.
create table public.dcp_patient_branches (
  id uuid primary key default gen_random_uuid(), org_id uuid not null references public.organizations(id),
  patient_id uuid not null references public.patients(id), branch_id uuid not null, note text,
  seq bigint generated always as identity,
  created_by uuid not null default auth.uid(), created_at timestamptz not null default now(),
  foreign key (org_id, branch_id) references public.dcp_branches (org_id, id));

create function public.dcp_check_branch() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if not exists (select 1 from public.dcp_branches b where b.id = new.branch_id and b.org_id = new.org_id and b.active) then
    raise exception 'This branch is closed.'; end if;
  if tg_table_name = 'dcp_branch_staff' then
    if not exists (select 1 from public.organization_members m where m.org_id = new.org_id and m.user_id = new.user_id
        and m.status::text = 'active') then raise exception 'This person is not on your team.'; end if;
  end if;
  return new;
end $$;
create trigger branch before insert on public.dcp_branch_staff for each row execute function public.dcp_check_branch();
create trigger branch before insert on public.dcp_patient_branches for each row execute function public.dcp_check_branch();
create trigger parent before insert on public.dcp_patient_branches for each row execute function public.dcp_check_parent();

do $$
declare t text;
begin
  foreach t in array array['dcp_branches','dcp_branch_staff','dcp_patient_branches'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
    execute format('grant select on public.%I to authenticated', t);
    execute format('create policy read on public.%I for select to authenticated using (public.dcp_member(org_id))', t);
    execute format('create trigger audit after insert or update on public.%I for each row execute function public.dcp_log()', t);
  end loop;
end $$;
grant insert (org_id, name, address, phone) on public.dcp_branches to authenticated;
grant update (name, address, phone, active) on public.dcp_branches to authenticated;
grant insert (org_id, branch_id, user_id) on public.dcp_branch_staff to authenticated;
grant update (active) on public.dcp_branch_staff to authenticated;
grant insert (org_id, patient_id, branch_id, note) on public.dcp_patient_branches to authenticated;
create policy add on public.dcp_branches for insert to authenticated
  with check (public.dcp_member(org_id, array['org_admin','clinic_manager']) and public.dcp_org_active(org_id));
create policy edit on public.dcp_branches for update to authenticated
  using (public.dcp_member(org_id, array['org_admin','clinic_manager']) and public.dcp_org_active(org_id));
create policy add on public.dcp_branch_staff for insert to authenticated
  with check (public.dcp_member(org_id, array['org_admin','clinic_manager']) and public.dcp_org_active(org_id));
create policy edit on public.dcp_branch_staff for update to authenticated
  using (public.dcp_member(org_id, array['org_admin','clinic_manager']) and public.dcp_org_active(org_id));
create policy add on public.dcp_patient_branches for insert to authenticated
  with check (public.dcp_member(org_id, array['org_admin','clinic_manager','receptionist']) and public.dcp_org_active(org_id));
revoke execute on function public.dcp_check_branch() from public, anon, authenticated;
commit;
