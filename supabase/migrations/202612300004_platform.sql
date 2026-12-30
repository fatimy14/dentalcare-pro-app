-- Super Admin: the operator of the service manages subscriptions. Additive; needs everything before it.
-- A platform admin sees clinic names, plans and counts. Never patients or medical records.
begin;

-- Rows are added only in the SQL Editor; the app has no way to make an admin.
create table public.platform_admins (user_id uuid primary key references auth.users(id), created_at timestamptz not null default now());
create table public.platform_log (
  id uuid primary key default gen_random_uuid(), org_id uuid not null references public.organizations(id), action text not null,
  note text not null check (length(btrim(note)) between 1 and 500), actor uuid not null default auth.uid(),
  created_at timestamptz not null default now());
alter table public.platform_admins enable row level security;
alter table public.platform_log enable row level security;
revoke all on public.platform_admins, public.platform_log from anon, authenticated;

create function public.is_platform_admin() returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.platform_admins a where a.user_id = auth.uid()) and public.mfa_ok()
$$;

create function public.platform_clinics() returns table (id uuid, name text, type text, status text, plan text,
  ends_at timestamptz, created_at timestamptz, staff bigint, patients bigint, last_note text)
language sql stable security definer set search_path = '' as $$
  select o.id, o.name, o.type, o.subscription_status, p.name,
    case when o.subscription_status = 'trialing' then o.trial_ends_at else o.current_period_end end, o.created_at,
    (select count(*) from public.organization_members m where m.org_id = o.id and m.status = 'active'),
    (select count(*) from public.patients x where x.org_id = o.id),
    (select l.action || ': ' || l.note from public.platform_log l where l.org_id = o.id order by l.created_at desc limit 1)
  from public.organizations o left join public.plans p on p.id = o.plan_id
  where public.is_platform_admin() order by o.created_at desc
$$;

-- Time is added after what the clinic has already paid for.
create function public.platform_activate(p_org uuid, p_plan text, p_months int, p_note text) returns void
language plpgsql security definer set search_path = '' as $$
declare pid uuid;
begin
  if not public.is_platform_admin() then raise exception 'You do not have permission to change this.'; end if;
  select p.id into pid from public.plans p where p.code = p_plan;
  if pid is null or p_months is null or p_months not between 1 and 24 then raise exception 'Choose a plan and 1 to 24 months.'; end if;
  update public.organizations o set subscription_status = 'active', plan_id = pid,
    current_period_end = greatest(now(), case when o.subscription_status = 'active' then coalesce(o.current_period_end, now()) else now() end)
      + make_interval(months => p_months)
  where o.id = p_org;
  if not found then raise exception 'Clinic not found.'; end if;
  insert into public.platform_log (org_id, action, note) values (p_org, p_plan || ' +' || p_months, p_note);
end $$;

-- Ending a plan makes the clinic read-only. Nothing is deleted.
create function public.platform_end(p_org uuid, p_note text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not public.is_platform_admin() then raise exception 'You do not have permission to change this.'; end if;
  update public.organizations set subscription_status = 'cancelled' where id = p_org;
  if not found then raise exception 'Clinic not found.'; end if;
  insert into public.platform_log (org_id, action, note) values (p_org, 'ended', p_note);
end $$;

revoke execute on function public.is_platform_admin(), public.platform_clinics(), public.platform_activate(uuid, text, int, text),
  public.platform_end(uuid, text) from public, anon;
grant execute on function public.is_platform_admin(), public.platform_clinics(), public.platform_activate(uuid, text, int, text),
  public.platform_end(uuid, text) to authenticated;
commit;
