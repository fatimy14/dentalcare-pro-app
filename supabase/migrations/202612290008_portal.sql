-- Patient portal and two-way messages. Additive; needs the base schema and 0001-0007.
-- Patients are NOT clinic members. They have no access to any table; they only call the portal_* functions,
-- each of which finds the patient from the signed-in account, never from a value the browser sends.
begin;

create table public.portal_invites (
  id uuid primary key default gen_random_uuid(), org_id uuid not null, patient_id uuid not null,
  email text not null, token_hash text not null unique, created_by uuid not null,
  expires_at timestamptz not null default now() + interval '7 days', used_at timestamptz,
  foreign key (org_id, patient_id) references public.patients (org_id, id));
create table public.portal_links (
  id uuid primary key default gen_random_uuid(), org_id uuid not null, patient_id uuid not null,
  user_id uuid not null references auth.users(id), active boolean not null default true,
  created_at timestamptz not null default now(), unique (patient_id, user_id),
  foreign key (org_id, patient_id) references public.patients (org_id, id));
create table public.portal_messages (
  id uuid primary key default gen_random_uuid(), org_id uuid not null, patient_id uuid not null,
  from_patient boolean not null, body text not null check (length(btrim(body)) between 1 and 2000),
  seq bigint generated always as identity, created_by uuid not null default auth.uid(),
  created_at timestamptz not null default now(),
  foreign key (org_id, patient_id) references public.patients (org_id, id));
create table public.portal_requests (
  id uuid primary key default gen_random_uuid(), org_id uuid not null, patient_id uuid not null,
  preferred_at timestamptz not null, reason text check (length(reason) <= 500),
  status text not null default 'pending' check (status in ('pending','accepted','declined')),
  created_at timestamptz not null default now(),
  foreign key (org_id, patient_id) references public.patients (org_id, id));

-- Staff side ---------------------------------------------------------------------
create function public.portal_invite(p_patient uuid, p_email text) returns text
language plpgsql security definer set search_path = '' as $$
declare pt public.patients; token text := replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', '');
begin
  select * into pt from public.patients where id = p_patient;
  if pt.id is null or not public.has_perm(pt.org_id, 'patients.edit') then raise exception 'You do not have permission to change this.'; end if;
  if not public.org_writable(pt.org_id) then raise exception 'Your plan has ended. Records are read-only.'; end if;
  insert into public.portal_invites (org_id, patient_id, email, token_hash, created_by)
    values (pt.org_id, pt.id, lower(btrim(p_email)), encode(sha256(convert_to(token, 'utf8')), 'hex'), auth.uid());
  return token;
end $$;

create function public.portal_revoke(p_patient uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare o uuid;
begin
  select org_id into o from public.patients where id = p_patient;
  if o is null or not public.has_perm(o, 'patients.edit') then raise exception 'You do not have permission to change this.'; end if;
  update public.portal_links set active = false where patient_id = p_patient;
  update public.portal_invites set used_at = now() where patient_id = p_patient and used_at is null;
end $$;

create function public.portal_answer(p_request uuid, p_accept boolean) returns void
language plpgsql security definer set search_path = '' as $$
declare r public.portal_requests;
begin
  select * into r from public.portal_requests where id = p_request for update;
  if r.id is null or not public.has_perm(r.org_id, 'appointments.manage') then raise exception 'You do not have permission to change this.'; end if;
  if not public.org_writable(r.org_id) then raise exception 'Your plan has ended. Records are read-only.'; end if;
  if r.status <> 'pending' then raise exception 'This request is closed.'; end if;
  update public.portal_requests set status = case when p_accept then 'accepted' else 'declined' end where id = r.id;
  if p_accept then
    insert into public.appointments (org_id, patient_id, start_at, end_at, reason)
      values (r.org_id, r.patient_id, r.preferred_at, r.preferred_at + interval '30 minutes', r.reason);
  end if;
end $$;

-- Patient side -------------------------------------------------------------------
create function public.portal_accept(p_token text) returns void
language plpgsql security definer set search_path = '' as $$
declare i public.portal_invites;
begin
  select * into i from public.portal_invites where token_hash = encode(sha256(convert_to(p_token, 'utf8')), 'hex') for update;
  if i.id is null or i.used_at is not null or i.expires_at < now()
    or not exists (select 1 from auth.users u where u.id = auth.uid() and lower(u.email) = i.email and u.email_confirmed_at is not null) then
    raise exception 'This invitation is not valid for your account.'; end if;
  insert into public.portal_links (org_id, patient_id, user_id) values (i.org_id, i.patient_id, auth.uid())
    on conflict (patient_id, user_id) do update set active = true;
  update public.portal_invites set used_at = now() where id = i.id;
end $$;

-- One entry per clinic record linked to this account. Only the columns listed here ever reach a patient.
create function public.portal_home() returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object(
    'link', l.id, 'clinic', o.name, 'phone', o.phone, 'name', p.first_name || ' ' || p.last_name,
    'appointments', coalesce((select jsonb_agg(jsonb_build_object('id', a.id, 'start_at', a.start_at, 'status', a.status) order by a.start_at desc)
        from public.appointments a where a.org_id = l.org_id and a.patient_id = l.patient_id), '[]'),
    'invoices', coalesce((select jsonb_agg(jsonb_build_object('id', v.id, 'number', v.number, 'currency', v.currency, 'total', v.total,
        'balance', v.balance, 'status', v.status) order by v.created_at desc)
        from public.invoices v where v.org_id = l.org_id and v.patient_id = l.patient_id), '[]'),
    'results', coalesce((select jsonb_agg(jsonb_build_object('id', x.id, 'test', t.name, 'result', x.result, 'unit', t.unit,
        'released_at', x.released_at) order by x.released_at desc)
        from public.dcp_lab_orders x join public.dcp_lab_tests t on t.id = x.test_id
        where x.org_id = l.org_id and x.patient_id = l.patient_id and x.status = 'released'), '[]'),
    'prescriptions', coalesce((select jsonb_agg(jsonb_build_object('id', r.id, 'medicine', m.name, 'dosage', r.dosage,
        'frequency', r.frequency, 'duration', r.duration, 'instructions', r.instructions) order by r.created_at desc)
        from public.dcp_prescriptions r join public.dcp_medicines m on m.id = r.medicine_id
        where r.org_id = l.org_id and r.patient_id = l.patient_id and r.status <> 'cancelled'), '[]'),
    'requests', coalesce((select jsonb_agg(jsonb_build_object('id', q.id, 'preferred_at', q.preferred_at, 'status', q.status) order by q.created_at desc)
        from public.portal_requests q where q.org_id = l.org_id and q.patient_id = l.patient_id), '[]'),
    'messages', coalesce((select jsonb_agg(jsonb_build_object('id', g.id, 'from_patient', g.from_patient, 'body', g.body, 'created_at', g.created_at) order by g.seq)
        from public.portal_messages g where g.org_id = l.org_id and g.patient_id = l.patient_id), '[]')
  )), '[]')
  from public.portal_links l join public.patients p on p.id = l.patient_id join public.organizations o on o.id = l.org_id
  where l.user_id = auth.uid() and l.active
$$;

create function public.portal_send(p_link uuid, p_body text) returns void
language plpgsql security definer set search_path = '' as $$
declare l public.portal_links;
begin
  select * into l from public.portal_links where id = p_link and user_id = auth.uid() and active;
  if l.id is null then raise exception 'You do not have permission to change this.'; end if;
  if (select count(*) from public.portal_messages where created_by = auth.uid() and created_at > now() - interval '1 hour') >= 20 then
    raise exception 'Too many messages. Try again later.'; end if;
  insert into public.portal_messages (org_id, patient_id, from_patient, body) values (l.org_id, l.patient_id, true, btrim(p_body));
end $$;

create function public.portal_request(p_link uuid, p_at timestamptz, p_reason text default null) returns void
language plpgsql security definer set search_path = '' as $$
declare l public.portal_links;
begin
  select * into l from public.portal_links where id = p_link and user_id = auth.uid() and active for update;
  if l.id is null then raise exception 'You do not have permission to change this.'; end if;
  if p_at is null or p_at <= now() then raise exception 'Choose a time in the future.'; end if;
  if (select count(*) from public.portal_requests where patient_id = l.patient_id and status = 'pending') >= 3 then
    raise exception 'You already have requests waiting for an answer.'; end if;
  insert into public.portal_requests (org_id, patient_id, preferred_at, reason) values (l.org_id, l.patient_id, p_at, p_reason);
end $$;

do $$
declare t text;
begin
  foreach t in array array['portal_invites','portal_links','portal_messages','portal_requests'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
  end loop;
end $$;
grant select on public.portal_links, public.portal_messages, public.portal_requests to authenticated;
grant insert (org_id, patient_id, from_patient, body) on public.portal_messages to authenticated;
create policy read on public.portal_links for select to authenticated using (public.has_perm(org_id, 'patients.edit'));
create policy read on public.portal_messages for select to authenticated using (public.has_perm(org_id, 'patients.edit'));
create policy read on public.portal_requests for select to authenticated using (public.has_perm(org_id, 'appointments.manage'));
create policy add on public.portal_messages for insert to authenticated with check (not from_patient
  and public.has_perm(org_id, 'patients.edit') and public.org_writable(org_id));

revoke execute on function public.portal_invite(uuid, text), public.portal_revoke(uuid), public.portal_answer(uuid, boolean),
  public.portal_accept(text), public.portal_home(), public.portal_send(uuid, text), public.portal_request(uuid, timestamptz, text) from public, anon;
grant execute on function public.portal_invite(uuid, text), public.portal_revoke(uuid), public.portal_answer(uuid, boolean),
  public.portal_accept(text), public.portal_home(), public.portal_send(uuid, text), public.portal_request(uuid, timestamptz, text) to authenticated;
commit;
