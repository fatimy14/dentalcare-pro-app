-- Patient portal: treatment plans, payment receipts, and asking to move or cancel an appointment.
-- Additive; needs everything before it.
begin;

alter table public.portal_requests
  add column kind text not null default 'new' check (kind in ('new','reschedule','cancel')),
  add column appointment_id uuid references public.appointments(id);
create unique index portal_requests_one_change on public.portal_requests (appointment_id) where status = 'pending';

-- p_at null asks to cancel; a time asks to move there. The clinic still decides.
create function public.portal_change(p_link uuid, p_appointment uuid, p_at timestamptz default null, p_reason text default null) returns void
language plpgsql security definer set search_path = '' as $$
declare l public.portal_links; a public.appointments;
begin
  select * into l from public.portal_links where id = p_link and user_id = auth.uid() and active for update;
  if l.id is null then raise exception 'You do not have permission to change this.'; end if;
  select * into a from public.appointments where id = p_appointment and org_id = l.org_id and patient_id = l.patient_id;
  if a.id is null then raise exception 'You do not have permission to change this.'; end if;
  if a.status not in ('scheduled','confirmed') or a.start_at <= now() then raise exception 'This appointment can no longer be changed.'; end if;
  if p_at <= now() then raise exception 'Choose a time in the future.'; end if;
  if exists (select 1 from public.portal_requests where appointment_id = a.id and status = 'pending')
    or (select count(*) from public.portal_requests where patient_id = l.patient_id and status = 'pending') >= 3 then
    raise exception 'You already have requests waiting for an answer.'; end if;
  insert into public.portal_requests (org_id, patient_id, preferred_at, reason, kind, appointment_id)
    values (l.org_id, l.patient_id, coalesce(p_at, a.start_at), p_reason, case when p_at is null then 'cancel' else 'reschedule' end, a.id);
end $$;

create or replace function public.portal_answer(p_request uuid, p_accept boolean) returns void
language plpgsql security definer set search_path = '' as $$
declare r public.portal_requests; a public.appointments;
begin
  select * into r from public.portal_requests where id = p_request for update;
  if r.id is null or not public.has_perm(r.org_id, 'appointments.manage') then raise exception 'You do not have permission to change this.'; end if;
  if not public.org_writable(r.org_id) then raise exception 'Your plan has ended. Records are read-only.'; end if;
  if r.status <> 'pending' then raise exception 'This request is closed.'; end if;
  update public.portal_requests set status = case when p_accept then 'accepted' else 'declined' end where id = r.id;
  if not p_accept then return; end if;
  if r.kind = 'new' then
    insert into public.appointments (org_id, patient_id, start_at, end_at, reason)
      values (r.org_id, r.patient_id, r.preferred_at, r.preferred_at + interval '30 minutes', r.reason);
    return;
  end if;
  select * into a from public.appointments where id = r.appointment_id and org_id = r.org_id for update;
  if a.status not in ('scheduled','confirmed') then raise exception 'This appointment can no longer be changed.'; end if;
  if r.kind = 'cancel' then
    update public.appointments set status = 'cancelled' where id = a.id;
  else
    update public.appointments set start_at = r.preferred_at, end_at = r.preferred_at + (a.end_at - a.start_at), status = 'scheduled' where id = a.id;
  end if;
end $$;

-- Kept apart from portal_home() so that function is left as it is. Only these columns reach a patient.
create function public.portal_more(p_link uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'plans', coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'title', p.title, 'status', p.status, 'currency', coalesce(p.currency, o.currency),
        'items', coalesce((select jsonb_agg(jsonb_build_object('id', i.id, 'procedure', i.procedure, 'cost', i.cost) order by i.created_at)
            from public.treatment_items i where i.org_id = p.org_id and i.plan_id = p.id), '[]')) order by p.created_at desc)
        from public.treatment_plans p where p.org_id = l.org_id and p.patient_id = l.patient_id), '[]'),
    'payments', coalesce((select jsonb_agg(jsonb_build_object('id', y.id, 'invoice', v.number, 'currency', v.currency, 'amount', y.amount,
        'method', y.method, 'created_at', y.created_at) order by y.created_at desc)
        from public.payments y join public.invoices v on v.org_id = y.org_id and v.id = y.invoice_id
        where v.org_id = l.org_id and v.patient_id = l.patient_id), '[]'),
    'changes', coalesce((select jsonb_agg(jsonb_build_object('id', q.id, 'kind', q.kind, 'appointment_id', q.appointment_id, 'status', q.status))
        from public.portal_requests q where q.org_id = l.org_id and q.patient_id = l.patient_id and q.kind <> 'new'), '[]'))
  from public.portal_links l join public.organizations o on o.id = l.org_id
  where l.id = p_link and l.user_id = auth.uid() and l.active
$$;

revoke execute on function public.portal_change(uuid, uuid, timestamptz, text), public.portal_more(uuid) from public, anon;
grant execute on function public.portal_change(uuid, uuid, timestamptz, text), public.portal_more(uuid) to authenticated;
commit;
