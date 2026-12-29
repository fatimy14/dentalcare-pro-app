-- More staff roles, plus discounts, tax, refunds and expenses. Additive; needs the base schema and 0001-0006.
begin;

alter table public.organization_members drop constraint organization_members_role_check;
alter table public.organization_members add constraint organization_members_role_check check (role in
  ('org_owner','org_admin','clinic_manager','doctor','dentist','nurse','clinical_assistant','receptionist','accountant',
   'pharmacist','lab_staff','radiology_staff','inventory_manager','insurance_officer'));

create or replace function public.role_perms(p_role text) returns text[]
language sql immutable set search_path = '' as $$
  select case p_role
    when 'org_owner' then array['patients.view','patients.create','patients.edit','appointments.manage','dental.view','dental.manage',
      'treatment.view','treatment.manage','billing.view','billing.manage','staff.manage','reports.view','settings.manage']
    when 'org_admin' then array['patients.view','patients.create','patients.edit','appointments.manage','billing.view','billing.manage',
      'staff.manage','reports.view','settings.manage']
    when 'clinic_manager' then array['patients.view','patients.create','patients.edit','appointments.manage','billing.view',
      'reports.view','settings.manage']
    when 'doctor' then array['patients.view','patients.create','patients.edit','appointments.manage','dental.view','dental.manage',
      'treatment.view','treatment.manage']
    when 'dentist' then array['patients.view','patients.create','patients.edit','appointments.manage','dental.view','dental.manage',
      'treatment.view','treatment.manage']
    when 'nurse' then array['patients.view','patients.edit','appointments.manage','dental.view','treatment.view']
    when 'clinical_assistant' then array['patients.view','appointments.manage','dental.view','treatment.view']
    when 'receptionist' then array['patients.view','patients.create','patients.edit','appointments.manage']
    when 'accountant' then array['patients.view','billing.view','billing.manage','reports.view']
    when 'pharmacist' then array['patients.view']
    when 'lab_staff' then array['patients.view']
    when 'radiology_staff' then array['patients.view']
    when 'inventory_manager' then array['inventory.view']
    when 'insurance_officer' then array['patients.view','billing.view']
    else array[]::text[] end
$$;

-- A dentist can do what a doctor can.
create or replace function public.dcp_can(p_org uuid, p_action text) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.organization_members m
    where m.org_id = p_org and m.user_id = auth.uid() and m.status::text = 'active'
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

-- Discounts and tax: the database works out the total.
alter table public.invoices add column discount numeric(12,2) not null default 0 check (discount >= 0);
alter table public.invoices add column tax numeric(12,2) not null default 0 check (tax >= 0);
alter table public.invoices add column refunded numeric(12,2) not null default 0 check (refunded >= 0);
grant insert (discount, tax) on public.invoices to authenticated;
create or replace function public.invoice_start() returns trigger
language plpgsql set search_path = '' as $$
begin
  if new.discount > new.subtotal then raise exception 'The discount is more than the amount.'; end if;
  new.total := new.subtotal - new.discount + new.tax;
  new.balance := new.total; new.status := 'unpaid'; new.refunded := 0;
  return new;
end $$;

-- Refunds give back money already paid. They never change what was owed.
create table public.refunds (
  id uuid primary key default gen_random_uuid(), org_id uuid not null, invoice_id uuid not null,
  amount numeric(12,2) not null check (amount > 0), reason text not null check (length(btrim(reason)) > 0),
  created_by uuid not null default auth.uid(), created_at timestamptz not null default now(),
  foreign key (org_id, invoice_id) references public.invoices (org_id, id));
create table public.expenses (
  id uuid primary key default gen_random_uuid(), org_id uuid not null references public.organizations(id),
  spent_on date not null, category text not null check (category in ('salaries','supplies','rent','utilities','equipment','other')),
  amount numeric(12,2) not null check (amount > 0), description text,
  created_by uuid not null default auth.uid(), created_at timestamptz not null default now());

create function public.refund_apply() returns trigger
language plpgsql security definer set search_path = '' as $$
declare inv public.invoices;
begin
  select * into inv from public.invoices where id = new.invoice_id and org_id = new.org_id for update;
  if inv.id is null or new.amount > inv.total - inv.balance - inv.refunded then
    raise exception 'The refund is more than what was paid.'; end if;
  update public.invoices set refunded = refunded + new.amount where id = inv.id;
  return new;
end $$;
create trigger apply before insert on public.refunds for each row execute function public.refund_apply();
revoke execute on function public.refund_apply() from public, anon, authenticated;

do $$
declare t text;
begin
  foreach t in array array['refunds','expenses'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
    execute format('grant select on public.%I to authenticated', t);
    execute format('create policy read on public.%I for select to authenticated using (public.has_perm(org_id, %L))', t, 'billing.view');
    execute format('create policy add on public.%I for insert to authenticated with check (public.has_perm(org_id, %L) and public.org_writable(org_id) and public.plan_full(org_id))', t, 'billing.manage');
  end loop;
end $$;
grant insert (org_id, invoice_id, amount, reason) on public.refunds to authenticated;
grant insert (org_id, spent_on, category, amount, description) on public.expenses to authenticated;
commit;
