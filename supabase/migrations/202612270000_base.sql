-- Base schema for a NEW, EMPTY Supabase project, written from what the app reads and writes.
-- Do NOT run this on a database that already has these tables.
begin;

create table public.plans (
  id uuid primary key default gen_random_uuid(), code text not null unique, name text not null,
  price_monthly numeric(12,2), price_annual numeric(12,2), price_monthly_usd numeric(12,2), price_annual_usd numeric(12,2),
  features text[] not null default '{}');
-- Yearly prices are ten times the monthly price (two months free).
insert into public.plans (code, name, price_monthly, price_annual, price_monthly_usd, price_annual_usd, features) values
  ('starter', 'Starter', 10000, 100000, 19, 190, array['Patients','Appointments','Dental Chart']),
  ('clinic', 'Clinic', 25000, 250000, 39, 390, array['Patients','Appointments','Dental Chart','Treatment Plans','Billing','Staff & Invitations','Reports']),
  ('hospital', 'Hospital', 60000, 600000, 89, 890, array['Patients','Appointments','Dental Chart','Treatment Plans','Billing','Staff & Invitations','Reports']);

create table public.organizations (
  id uuid primary key default gen_random_uuid(), name text not null check (length(btrim(name)) > 0),
  type text not null default 'dental' check (type in ('dental','hospital')),
  phone text, email text, address text, city text, currency text not null default 'NGN', mrn_prefix text default 'PT',
  plan_id uuid references public.plans(id),
  subscription_status text not null default 'trialing' check (subscription_status in ('trialing','active','past_due','cancelled')),
  trial_ends_at timestamptz default now() + interval '14 days', current_period_end timestamptz,
  created_at timestamptz not null default now());

create table public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  full_name text, phone text, email text);

create table public.organization_members (
  id uuid primary key default gen_random_uuid(), org_id uuid not null references public.organizations(id),
  user_id uuid not null references auth.users(id),
  role text not null check (role in ('org_owner','org_admin','clinic_manager','doctor','nurse','clinical_assistant',
    'receptionist','accountant','pharmacist','lab_staff','radiology_staff')),
  status text not null default 'active' check (status in ('active','suspended')),
  joined_at timestamptz not null default now(), unique (org_id, user_id));

create table public.invitations (
  id uuid primary key default gen_random_uuid(), org_id uuid not null references public.organizations(id),
  email text not null, role text not null, token_hash text not null unique, invited_by uuid not null,
  expires_at timestamptz not null default now() + interval '7 days', accepted_at timestamptz,
  created_at timestamptz not null default now());

create table public.patients (
  id uuid primary key default gen_random_uuid(), org_id uuid not null references public.organizations(id),
  mrn text not null, first_name text not null check (length(btrim(first_name)) > 0), last_name text not null check (length(btrim(last_name)) > 0),
  dob date, sex text check (sex in ('Female','Male')), phone text, email text, address text,
  created_at timestamptz not null default now(), unique (org_id, mrn), unique (org_id, id));

create table public.appointments (
  id uuid primary key default gen_random_uuid(), org_id uuid not null, patient_id uuid not null,
  start_at timestamptz not null, end_at timestamptz not null check (end_at > start_at),
  status text not null default 'scheduled' check (status in ('scheduled','confirmed','checked_in','completed','cancelled','no_show')),
  reason text, created_at timestamptz not null default now(),
  foreign key (org_id, patient_id) references public.patients (org_id, id));

create table public.dental_chart (
  id uuid primary key default gen_random_uuid(), org_id uuid not null, patient_id uuid not null,
  tooth int not null check (tooth between 11 and 85), dentition text not null check (dentition in ('permanent','primary')),
  condition text not null, status text not null check (status in ('existing','active','planned','completed')), notes text,
  created_at timestamptz not null default now(),
  foreign key (org_id, patient_id) references public.patients (org_id, id));

create table public.treatment_plans (
  id uuid primary key default gen_random_uuid(), org_id uuid not null, patient_id uuid not null,
  title text not null, notes text, currency text,
  status text not null default 'proposed' check (status in ('proposed','approved','in_progress','completed')),
  created_at timestamptz not null default now(), unique (org_id, id),
  foreign key (org_id, patient_id) references public.patients (org_id, id));

create table public.treatment_items (
  id uuid primary key default gen_random_uuid(), org_id uuid not null, plan_id uuid not null,
  procedure text not null, cost numeric(12,2) not null check (cost >= 0), created_at timestamptz not null default now(),
  foreign key (org_id, plan_id) references public.treatment_plans (org_id, id));

create table public.invoices (
  id uuid primary key default gen_random_uuid(), org_id uuid not null, patient_id uuid not null, number text not null,
  currency text not null, subtotal numeric(12,2) not null, total numeric(12,2) not null check (total > 0),
  balance numeric(12,2) not null default 0 check (balance >= 0),
  status text not null default 'unpaid' check (status in ('unpaid','partial','paid')),
  notes text, created_at timestamptz not null default now(), unique (org_id, number), unique (org_id, id),
  foreign key (org_id, patient_id) references public.patients (org_id, id));

create table public.invoice_items (
  id uuid primary key default gen_random_uuid(), org_id uuid not null, invoice_id uuid not null,
  description text, quantity numeric(12,2) not null check (quantity > 0), unit_price numeric(12,2) not null, amount numeric(12,2) not null,
  created_at timestamptz not null default now(),
  foreign key (org_id, invoice_id) references public.invoices (org_id, id));

create table public.payments (
  id uuid primary key default gen_random_uuid(), org_id uuid not null, invoice_id uuid not null,
  amount numeric(12,2) not null check (amount > 0), method text not null check (method in ('cash','transfer','card')),
  received_by uuid not null default auth.uid(), created_at timestamptz not null default now(),
  foreign key (org_id, invoice_id) references public.invoices (org_id, id));

-- Permissions -----------------------------------------------------------------
create function public.role_perms(p_role text) returns text[]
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
    when 'nurse' then array['patients.view','patients.edit','appointments.manage','dental.view','treatment.view']
    when 'clinical_assistant' then array['patients.view','appointments.manage','dental.view','treatment.view']
    when 'receptionist' then array['patients.view','patients.create','patients.edit','appointments.manage']
    when 'accountant' then array['patients.view','billing.view','billing.manage','reports.view']
    when 'pharmacist' then array['patients.view']
    when 'lab_staff' then array['patients.view']
    when 'radiology_staff' then array['patients.view']
    else array[]::text[] end
$$;

create function public.my_perms(o uuid) returns text[]
language sql stable security definer set search_path = '' as $$
  select coalesce((select public.role_perms(m.role) from public.organization_members m
    where m.org_id = o and m.user_id = auth.uid() and m.status = 'active'), array[]::text[])
$$;

create function public.has_perm(o uuid, p text) returns boolean
language sql stable security definer set search_path = '' as $$ select p = any (public.my_perms(o)) $$;

create function public.is_member(o uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.organization_members m where m.org_id = o and m.user_id = auth.uid() and m.status = 'active')
$$;

-- False once the trial or plan has ended: records become read-only.
create function public.org_writable(o uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.organizations x where x.id = o and (
    (x.subscription_status = 'trialing' and x.trial_ends_at > now()) or
    (x.subscription_status = 'active' and (x.current_period_end is null or x.current_period_end > now()))))
$$;

-- A paid Starter plan does not include treatment plans, billing or staff invitations.
create function public.plan_full(o uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select not exists (select 1 from public.organizations x join public.plans p on p.id = x.plan_id
    where x.id = o and x.subscription_status = 'active' and p.code = 'starter')
$$;

-- Accounts ----------------------------------------------------------------------
create function public.new_user_profile() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  insert into public.profiles (id, email) values (new.id, new.email) on conflict (id) do nothing;
  return new;
end $$;
create trigger new_user_profile after insert on auth.users for each row execute function public.new_user_profile();
insert into public.profiles (id, email) select id, email from auth.users on conflict (id) do nothing;

create function public.create_organization(p_name text, p_type text) returns uuid
language plpgsql security definer set search_path = '' as $$
declare o uuid;
begin
  if auth.uid() is null then raise exception 'Sign in first.'; end if;
  -- one clinic per account, so the free trial cannot be restarted by creating another
  perform pg_advisory_xact_lock(hashtext(auth.uid()::text));
  if exists (select 1 from public.organization_members where user_id = auth.uid()) then
    raise exception 'This account already belongs to a clinic.'; end if;
  insert into public.organizations (name, type) values (btrim(p_name), p_type) returning id into o;
  insert into public.organization_members (org_id, user_id, role) values (o, auth.uid(), 'org_owner');
  return o;
end $$;

create function public.invite_staff(p_org uuid, p_email text, p_role text) returns text
language plpgsql security definer set search_path = '' as $$
declare token text := replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', '');
begin
  if not public.has_perm(p_org, 'staff.manage') then raise exception 'You do not have permission to change this.'; end if;
  if not public.org_writable(p_org) or not public.plan_full(p_org) then raise exception 'Your plan does not allow this.'; end if;
  if p_role = 'org_owner' or cardinality(public.role_perms(p_role)) = 0 then raise exception 'This role cannot be invited.'; end if;
  insert into public.invitations (org_id, email, role, token_hash, invited_by)
    values (p_org, lower(btrim(p_email)), p_role, encode(sha256(convert_to(token, 'utf8')), 'hex'), auth.uid());
  return token;
end $$;

create function public.accept_invitation(p_token text) returns uuid
language plpgsql security definer set search_path = '' as $$
declare i public.invitations;
begin
  select * into i from public.invitations where token_hash = encode(sha256(convert_to(p_token, 'utf8')), 'hex') for update;
  if i.id is null or i.accepted_at is not null or i.expires_at < now()
    or not exists (select 1 from auth.users u where u.id = auth.uid() and lower(u.email) = i.email and u.email_confirmed_at is not null) then
    raise exception 'This invitation is not valid for your account.'; end if;
  insert into public.organization_members (org_id, user_id, role) values (i.org_id, auth.uid(), i.role)
    on conflict (org_id, user_id) do nothing;
  update public.invitations set accepted_at = now() where id = i.id;
  return i.org_id;
end $$;

-- Money is worked out by the database ------------------------------------------
create function public.invoice_start() returns trigger
language plpgsql set search_path = '' as $$
begin new.balance := new.total; new.status := 'unpaid'; return new; end $$;
create trigger start before insert on public.invoices for each row execute function public.invoice_start();

create function public.payment_apply() returns trigger
language plpgsql security definer set search_path = '' as $$
declare inv public.invoices;
begin
  select * into inv from public.invoices where id = new.invoice_id and org_id = new.org_id for update;
  if inv.id is null or new.amount > inv.balance then raise exception 'The payment is more than the balance.'; end if;
  update public.invoices set balance = balance - new.amount,
    status = case when balance - new.amount = 0 then 'paid' else 'partial' end where id = inv.id;
  return new;
end $$;
create trigger apply before insert on public.payments for each row execute function public.payment_apply();

-- Row level security ------------------------------------------------------------
-- Supabase grants everything on new tables by default; take it back first.
do $$
declare t text;
begin
  foreach t in array array['plans','organizations','profiles','organization_members','invitations','patients','appointments',
      'dental_chart','treatment_plans','treatment_items','invoices','invoice_items','payments'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
  end loop;
end $$;

grant select on public.plans, public.organizations, public.profiles, public.organization_members, public.patients, public.appointments,
  public.dental_chart, public.treatment_plans, public.treatment_items, public.invoices, public.invoice_items, public.payments to authenticated;

create policy read on public.plans for select to authenticated using (true);
create policy read on public.organizations for select to authenticated using (public.is_member(id));
grant update (name, phone, email, address, city, currency, mrn_prefix) on public.organizations to authenticated;
create policy edit on public.organizations for update to authenticated
  using (public.has_perm(id, 'settings.manage') and public.org_writable(id));

create policy read on public.profiles for select to authenticated using (id = auth.uid() or exists (
  select 1 from public.organization_members m where m.user_id = profiles.id and public.is_member(m.org_id)));
grant update (full_name, phone) on public.profiles to authenticated;
create policy edit on public.profiles for update to authenticated using (id = auth.uid());

create policy read on public.organization_members for select to authenticated using (user_id = auth.uid() or public.is_member(org_id));
grant update (status) on public.organization_members to authenticated;
create policy edit on public.organization_members for update to authenticated
  using (public.has_perm(org_id, 'staff.manage') and user_id <> auth.uid() and role <> 'org_owner');

grant insert (org_id, mrn, first_name, last_name, dob, sex, phone, email, address) on public.patients to authenticated;
grant update (first_name, last_name, dob, sex, phone, email, address) on public.patients to authenticated;
grant insert (org_id, patient_id, start_at, end_at, reason), update (status) on public.appointments to authenticated;
grant insert (org_id, patient_id, tooth, dentition, condition, status, notes) on public.dental_chart to authenticated;
grant insert (org_id, patient_id, title, notes, currency), update (status) on public.treatment_plans to authenticated;
grant insert (org_id, plan_id, procedure, cost) on public.treatment_items to authenticated;
grant insert (org_id, patient_id, number, currency, subtotal, total, notes) on public.invoices to authenticated;
grant insert (org_id, invoice_id, description, quantity, unit_price, amount) on public.invoice_items to authenticated;
grant insert (org_id, invoice_id, amount, method) on public.payments to authenticated;

do $$
declare r record;
begin
  for r in select * from (values
      ('patients','patients.view','patients.create',false), ('appointments','patients.view','appointments.manage',false),
      ('dental_chart','dental.view','dental.manage',false), ('treatment_plans','treatment.view','treatment.manage',true),
      ('treatment_items','treatment.view','treatment.manage',true), ('invoices','billing.view','billing.manage',true),
      ('invoice_items','billing.view','billing.manage',true), ('payments','billing.view','billing.manage',true)) v(t, see, add, paid) loop
    execute format('create policy read on public.%I for select to authenticated using (public.has_perm(org_id, %L))', r.t, r.see);
    execute format('create policy add on public.%I for insert to authenticated with check (public.has_perm(org_id, %L) and public.org_writable(org_id)%s)',
      r.t, r.add, case when r.paid then ' and public.plan_full(org_id)' else '' end);
  end loop;
end $$;
create policy edit on public.patients for update to authenticated using (public.has_perm(org_id, 'patients.edit') and public.org_writable(org_id));
create policy edit on public.appointments for update to authenticated using (public.has_perm(org_id, 'appointments.manage') and public.org_writable(org_id));
create policy edit on public.treatment_plans for update to authenticated
  using (public.has_perm(org_id, 'treatment.manage') and public.org_writable(org_id) and public.plan_full(org_id));

revoke execute on function public.new_user_profile(), public.payment_apply(), public.invoice_start() from public, anon, authenticated;
revoke execute on function public.my_perms(uuid), public.has_perm(uuid, text), public.is_member(uuid), public.org_writable(uuid),
  public.plan_full(uuid), public.create_organization(text, text), public.invite_staff(uuid, text, text), public.accept_invitation(text) from public, anon;
grant execute on function public.my_perms(uuid), public.has_perm(uuid, text), public.is_member(uuid), public.org_writable(uuid),
  public.plan_full(uuid), public.create_organization(text, text), public.invite_staff(uuid, text, text), public.accept_invitation(text) to authenticated;
commit;
