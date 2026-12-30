-- Two-step sign-in. Once an account has a verified authenticator, a password alone opens no clinic records.
-- Additive: accounts without an authenticator are not affected. Needs everything before it.
begin;

create function public.mfa_ok() returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce(auth.jwt()->>'aal', '') = 'aal2'
    or not exists (select 1 from auth.mfa_factors f where f.user_id = auth.uid() and f.status = 'verified')
$$;

-- Every clinic permission goes through one of these five.
create or replace function public.my_perms(o uuid) returns text[]
language sql stable security definer set search_path = '' as $$
  select coalesce((select public.role_perms(m.role) from public.organization_members m
    where m.org_id = o and m.user_id = auth.uid() and m.status = 'active' and public.mfa_ok()), array[]::text[])
$$;

create or replace function public.is_member(o uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.organization_members m where m.org_id = o and m.user_id = auth.uid() and m.status = 'active' and public.mfa_ok())
$$;

create or replace function public.dcp_member(p_org uuid, p_roles text[] default null) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.organization_members m where m.org_id = p_org and m.user_id = auth.uid()
    and m.status::text = 'active' and (p_roles is null or m.role::text = any (array['org_owner','owner'] || p_roles)) and public.mfa_ok())
$$;

create or replace function public.file_can(p_org uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.organization_members m where m.org_id = p_org and m.user_id = auth.uid() and m.status = 'active'
    and m.role in ('org_owner','doctor','dentist','nurse','radiology_staff','lab_staff') and public.mfa_ok())
$$;

create or replace function public.dcp_can(p_org uuid, p_action text) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.organization_members m
    where m.org_id = p_org and m.user_id = auth.uid() and m.status::text = 'active'
      and public.mfa_ok()
      and (case m.role::text when 'dentist' then 'doctor' else m.role::text end) = any (array['org_owner','owner'] || case p_action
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
        when 'stock_read'  then array['org_admin','clinic_manager','nurse','clinical_assistant','inventory_manager']
        when 'stock_use'   then array['org_admin','clinic_manager','nurse','clinical_assistant','inventory_manager']
        when 'stock'       then array['org_admin','clinic_manager','inventory_manager']
        when 'insurance_read' then array['org_admin','accountant','receptionist','insurance_officer']
        when 'policy'      then array['org_admin','accountant','receptionist','insurance_officer']
        when 'claims'      then array['org_admin','accountant','insurance_officer']
        else null end)
      and p_action in ('read','history','vitals','consult','audit','rx_read','prescribe','pharmacy','lab_read','lab_order',
                       'lab_work','lab_verify','stock_read','stock_use','stock','insurance_read','policy','claims'))
$$;

revoke execute on function public.mfa_ok() from public, anon;
grant execute on function public.mfa_ok() to authenticated;
commit;
