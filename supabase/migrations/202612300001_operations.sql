-- Appointment doctor, billing of medicines and lab tests, purchase orders. Additive; needs everything before it.
begin;

alter table public.appointments add column doctor_id uuid references auth.users(id);
grant insert (doctor_id), update (doctor_id) on public.appointments to authenticated;

create function public.appointment_doctor() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.doctor_id is not null and not exists (select 1 from public.organization_members m where m.org_id = new.org_id
      and m.user_id = new.doctor_id and m.status = 'active' and m.role in ('org_owner','doctor','dentist')) then
    raise exception 'Choose a doctor of this clinic.'; end if;
  return new;
end $$;
create trigger doctor before insert or update of doctor_id on public.appointments for each row execute function public.appointment_doctor();

-- Names only, so that reception can book without seeing staff accounts.
create function public.clinic_doctors(o uuid) returns table (id uuid, name text)
language sql stable security definer set search_path = '' as $$
  select m.user_id, coalesce(nullif(btrim(p.full_name), ''), p.email)
  from public.organization_members m join public.profiles p on p.id = m.user_id
  where m.org_id = o and public.is_member(o) and m.status = 'active' and m.role in ('org_owner','doctor','dentist')
  order by 2
$$;

-- One invoice per prescription or lab test, never two.
create table public.billed (
  ref_id uuid primary key, org_id uuid not null, invoice_id uuid not null, kind text not null check (kind in ('prescription','lab')),
  created_at timestamptz not null default now(),
  foreign key (org_id, invoice_id) references public.invoices (org_id, id));

create function public.unbilled(o uuid) returns table (kind text, id uuid, patient_id uuid, label text, amount numeric)
language sql stable security definer set search_path = '' as $$
  select x.* from (
    select 'prescription'::text, r.id, r.patient_id, m.name || ' × ' || r.dispensed, round(coalesce(m.price, 0) * r.dispensed, 2)
      from public.dcp_prescriptions r join public.dcp_medicines m on m.id = r.medicine_id where r.org_id = o and r.status = 'dispensed'
    union all
    select 'lab', l.id, l.patient_id, t.name, coalesce(t.price, 0)
      from public.dcp_lab_orders l join public.dcp_lab_tests t on t.id = l.test_id where l.org_id = o and l.status = 'released'
  ) x(kind, id, patient_id, label, amount)
  where public.has_perm(o, 'billing.manage') and not exists (select 1 from public.billed b where b.ref_id = x.id)
$$;

create function public.bill_item(o uuid, p_ref uuid, p_amount numeric) returns void
language plpgsql security definer set search_path = '' as $$
declare u record; inv uuid;
begin
  if not public.has_perm(o, 'billing.manage') then raise exception 'You do not have permission to change this.'; end if;
  if not public.org_writable(o) or not public.plan_full(o) then raise exception 'Your plan does not allow this.'; end if;
  if p_amount is null or p_amount <= 0 then raise exception 'Amount must be more than 0.'; end if;
  perform pg_advisory_xact_lock(hashtext(p_ref::text));
  select * into u from public.unbilled(o) x where x.id = p_ref;
  if u.id is null then raise exception 'This is already billed or not ready.'; end if;
  insert into public.invoices (org_id, patient_id, number, currency, subtotal, total, notes)
    select o, u.patient_id, 'INV-' || upper(left(replace(gen_random_uuid()::text, '-', ''), 8)), g.currency, p_amount, p_amount, u.label
    from public.organizations g where g.id = o returning id into inv;
  insert into public.invoice_items (org_id, invoice_id, description, quantity, unit_price, amount) values (o, inv, u.label, 1, p_amount, p_amount);
  insert into public.billed (ref_id, org_id, invoice_id, kind) values (p_ref, o, inv, u.kind);
end $$;

create table public.purchase_orders (
  id uuid primary key default gen_random_uuid(), org_id uuid not null, item_id uuid not null,
  supplier text not null check (length(btrim(supplier)) > 0), quantity numeric(12,2) not null check (quantity > 0),
  unit_cost numeric(12,2) check (unit_cost >= 0),
  status text not null default 'ordered' check (status in ('ordered','received','cancelled')),
  created_by uuid not null default auth.uid(), created_at timestamptz not null default now(), closed_at timestamptz,
  foreign key (org_id, item_id) references public.dcp_items (org_id, id));

create function public.po_close(p_id uuid, p_receive boolean) returns void
language plpgsql security definer set search_path = '' as $$
declare po public.purchase_orders;
begin
  select * into po from public.purchase_orders where id = p_id for update;
  perform public.dcp_require(po.org_id, 'stock');
  if po.status <> 'ordered' then raise exception 'This order is closed.'; end if;
  update public.purchase_orders set status = case when p_receive then 'received' else 'cancelled' end, closed_at = now() where id = po.id;
  if p_receive then perform public.dcp_move_item(po.item_id, po.quantity, 'purchase', po.unit_cost, po.supplier); end if;
end $$;

alter table public.billed enable row level security;
alter table public.purchase_orders enable row level security;
revoke all on public.billed, public.purchase_orders from anon, authenticated;
grant select on public.billed, public.purchase_orders to authenticated;
grant insert (org_id, item_id, supplier, quantity, unit_cost) on public.purchase_orders to authenticated;
create policy read on public.billed for select to authenticated using (public.has_perm(org_id, 'billing.view'));
create policy read on public.purchase_orders for select to authenticated using (public.dcp_can(org_id, 'stock_read'));
create policy add on public.purchase_orders for insert to authenticated with check (public.dcp_can(org_id, 'stock') and public.dcp_org_active(org_id));

revoke execute on function public.appointment_doctor() from public, anon, authenticated;
revoke execute on function public.clinic_doctors(uuid), public.unbilled(uuid), public.bill_item(uuid, uuid, numeric), public.po_close(uuid, boolean) from public, anon;
grant execute on function public.clinic_doctors(uuid), public.unbilled(uuid), public.bill_item(uuid, uuid, numeric), public.po_close(uuid, boolean) to authenticated;
commit;
