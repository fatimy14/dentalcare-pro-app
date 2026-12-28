-- Pharmacy, laboratory and inventory. Additive only; needs 202612280001_emr.sql first.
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
        else null end)
      and p_action in ('read','history','vitals','consult','audit','rx_read','prescribe','pharmacy',
                       'lab_read','lab_order','lab_work','lab_verify','stock_read','stock_use','stock'))
$$;

create or replace function public.dcp_access(p_org uuid) returns jsonb
language sql stable set search_path = '' as $$
  select jsonb_object_agg(a, public.dcp_can(p_org, a)) from unnest(array['read','history','vitals','consult',
    'rx_read','prescribe','pharmacy','lab_read','lab_order','lab_work','lab_verify','stock_read','stock_use','stock']) a
$$;

-- Guard used by every function below.
create function public.dcp_require(p_org uuid, p_action text) returns void
language plpgsql stable security definer set search_path = '' as $$
begin
  if p_org is null or not public.dcp_can(p_org, p_action) then raise exception 'You do not have permission to change this.'; end if;
  if not public.dcp_org_active(p_org) then raise exception 'Your plan has ended. Records are read-only.'; end if;
end $$;

-- Pharmacy -----------------------------------------------------------------
create table public.dcp_medicines (
  id uuid primary key default gen_random_uuid(), org_id uuid not null references public.organizations(id),
  name text not null check (length(btrim(name)) > 0), strength text, category text,
  reorder_level int not null default 0 check (reorder_level >= 0), price numeric(12,2) check (price >= 0),
  created_by uuid not null default auth.uid(), created_at timestamptz not null default now(), unique (org_id, id));
create table public.dcp_batches (
  id uuid primary key default gen_random_uuid(), org_id uuid not null references public.organizations(id),
  medicine_id uuid not null, batch_no text not null, expiry date not null, received int not null check (received > 0),
  quantity int not null default 0 check (quantity >= 0), cost numeric(12,2) check (cost >= 0), supplier text,
  created_by uuid not null default auth.uid(), created_at timestamptz not null default now(), unique (org_id, id),
  foreign key (org_id, medicine_id) references public.dcp_medicines (org_id, id));
create table public.dcp_prescriptions (
  id uuid primary key default gen_random_uuid(), org_id uuid not null references public.organizations(id),
  patient_id uuid not null references public.patients(id), medicine_id uuid not null,
  dosage text not null, route text, frequency text not null, duration text, instructions text,
  quantity int not null check (quantity > 0), dispensed int not null default 0 check (dispensed between 0 and quantity),
  status text not null default 'pending' check (status in ('pending','partial','dispensed','cancelled')),
  created_by uuid not null default auth.uid(), created_at timestamptz not null default now(), unique (org_id, id),
  foreign key (org_id, medicine_id) references public.dcp_medicines (org_id, id));
create table public.dcp_stock_moves (
  id uuid primary key default gen_random_uuid(), org_id uuid not null references public.organizations(id),
  batch_id uuid not null, prescription_id uuid, change int not null check (change <> 0),
  reason text not null check (length(btrim(reason)) > 0),
  created_by uuid not null default auth.uid(), created_at timestamptz not null default now(),
  foreign key (org_id, batch_id) references public.dcp_batches (org_id, id),
  foreign key (org_id, prescription_id) references public.dcp_prescriptions (org_id, id));

create trigger parent before insert on public.dcp_prescriptions for each row execute function public.dcp_check_parent();

create function public.dcp_batch_received() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  update public.dcp_batches set quantity = new.received where id = new.id;
  insert into public.dcp_stock_moves (org_id, batch_id, change, reason) values (new.org_id, new.id, new.received, 'received');
  return new;
end $$;
create trigger received after insert on public.dcp_batches for each row execute function public.dcp_batch_received();

create function public.dcp_dispense(p_prescription uuid, p_batch uuid, p_qty int) returns void
language plpgsql security definer set search_path = '' as $$
declare rx public.dcp_prescriptions; b public.dcp_batches;
begin
  select * into rx from public.dcp_prescriptions where id = p_prescription for update;
  perform public.dcp_require(rx.org_id, 'pharmacy');
  select * into b from public.dcp_batches where id = p_batch and org_id = rx.org_id for update;
  if b.id is null or b.medicine_id <> rx.medicine_id then raise exception 'This batch is not for the prescribed medicine.'; end if;
  if rx.status in ('cancelled','dispensed') then raise exception 'This prescription is closed.'; end if;
  if b.expiry <= current_date then raise exception 'This batch has expired.'; end if;
  if p_qty is null or p_qty <= 0 or p_qty > b.quantity or p_qty > rx.quantity - rx.dispensed then
    raise exception 'The quantity is more than what is available or prescribed.'; end if;
  update public.dcp_batches set quantity = quantity - p_qty where id = b.id;
  update public.dcp_prescriptions set dispensed = dispensed + p_qty,
    status = case when dispensed + p_qty = quantity then 'dispensed' else 'partial' end where id = rx.id;
  insert into public.dcp_stock_moves (org_id, batch_id, prescription_id, change, reason) values (rx.org_id, b.id, rx.id, -p_qty, 'dispensed');
end $$;

create function public.dcp_adjust_batch(p_batch uuid, p_change int, p_reason text) returns void
language plpgsql security definer set search_path = '' as $$
declare b public.dcp_batches;
begin
  select * into b from public.dcp_batches where id = p_batch for update;
  perform public.dcp_require(b.org_id, 'pharmacy');
  update public.dcp_batches set quantity = quantity + p_change where id = b.id;
  insert into public.dcp_stock_moves (org_id, batch_id, change, reason) values (b.org_id, b.id, p_change, p_reason);
end $$;

create function public.dcp_cancel_prescription(p_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare rx public.dcp_prescriptions;
begin
  select * into rx from public.dcp_prescriptions where id = p_id for update;
  perform public.dcp_require(rx.org_id, 'prescribe');
  if rx.status <> 'pending' then raise exception 'This prescription is closed.'; end if;
  update public.dcp_prescriptions set status = 'cancelled' where id = p_id;
end $$;

-- Laboratory ---------------------------------------------------------------
create table public.dcp_lab_tests (
  id uuid primary key default gen_random_uuid(), org_id uuid not null references public.organizations(id),
  name text not null check (length(btrim(name)) > 0), category text, unit text, ref_low numeric, ref_high numeric,
  price numeric(12,2) check (price >= 0), preparation text,
  created_by uuid not null default auth.uid(), created_at timestamptz not null default now(), unique (org_id, id),
  check (ref_low is null or ref_high is null or ref_low <= ref_high));
create table public.dcp_lab_orders (
  id uuid primary key default gen_random_uuid(), org_id uuid not null references public.organizations(id),
  patient_id uuid not null references public.patients(id), test_id uuid not null, clinical_note text,
  status text not null default 'requested' check (status in ('requested','accepted','sample_collected','processing','results_entered','verified','released','cancelled')),
  result text, result_note text, abnormal boolean, entered_by uuid, verified_by uuid, released_at timestamptz,
  created_by uuid not null default auth.uid(), created_at timestamptz not null default now(),
  foreign key (org_id, test_id) references public.dcp_lab_tests (org_id, id));
create trigger parent before insert on public.dcp_lab_orders for each row execute function public.dcp_check_parent();

-- One step at a time; the person who entered a result cannot verify it (the owner may).
create function public.dcp_lab_advance(p_order uuid, p_status text, p_result text default null, p_note text default null) returns void
language plpgsql security definer set search_path = '' as $$
declare o public.dcp_lab_orders; t public.dcp_lab_tests; v numeric;
begin
  select * into o from public.dcp_lab_orders where id = p_order for update;
  if p_status = 'cancelled' then
    perform public.dcp_require(o.org_id, case when o.created_by = auth.uid() then 'lab_order' else 'lab_work' end);
    if o.status in ('verified','released','cancelled') then raise exception 'This step is not allowed now.'; end if;
  else
    perform public.dcp_require(o.org_id, case when p_status in ('verified','released') then 'lab_verify' else 'lab_work' end);
    if (o.status, p_status) not in (('requested','accepted'), ('accepted','sample_collected'), ('sample_collected','processing'),
        ('processing','results_entered'), ('results_entered','verified'), ('verified','released')) then
      raise exception 'This step is not allowed now.'; end if;
  end if;
  if p_status = 'results_entered' then
    if coalesce(btrim(p_result), '') = '' then raise exception 'Enter the result.'; end if;
    select * into t from public.dcp_lab_tests where id = o.test_id;
    if btrim(p_result) ~ '^-?[0-9]+(\.[0-9]+)?$' and (t.ref_low is not null or t.ref_high is not null) then v := btrim(p_result)::numeric; end if;
    update public.dcp_lab_orders set status = p_status, result = btrim(p_result), result_note = p_note, entered_by = auth.uid(),
      abnormal = case when v is not null then coalesce(v < t.ref_low, false) or coalesce(v > t.ref_high, false) end where id = o.id;
  elsif p_status = 'verified' then
    if o.entered_by = auth.uid() and not exists (select 1 from public.organization_members m where m.org_id = o.org_id
        and m.user_id = auth.uid() and m.role::text in ('org_owner','owner')) then
      raise exception 'Another person must verify this result.'; end if;
    update public.dcp_lab_orders set status = p_status, verified_by = auth.uid() where id = o.id;
  else
    update public.dcp_lab_orders set status = p_status, released_at = case when p_status = 'released' then now() end where id = o.id;
  end if;
end $$;

-- Inventory and equipment ---------------------------------------------------
create table public.dcp_items (
  id uuid primary key default gen_random_uuid(), org_id uuid not null references public.organizations(id),
  name text not null check (length(btrim(name)) > 0), category text not null check (category in ('medical','dental','consumable','other')),
  unit text, reorder_level numeric(12,2) not null default 0 check (reorder_level >= 0),
  quantity numeric(12,2) not null default 0 check (quantity >= 0), expiry date, supplier text,
  created_by uuid not null default auth.uid(), created_at timestamptz not null default now(), unique (org_id, id));
create table public.dcp_item_moves (
  id uuid primary key default gen_random_uuid(), org_id uuid not null references public.organizations(id),
  item_id uuid not null, change numeric(12,2) not null check (change <> 0),
  reason text not null check (reason in ('purchase','usage','adjustment')), unit_cost numeric(12,2) check (unit_cost >= 0), note text,
  created_by uuid not null default auth.uid(), created_at timestamptz not null default now(),
  foreign key (org_id, item_id) references public.dcp_items (org_id, id));
create table public.dcp_equipment (
  id uuid primary key default gen_random_uuid(), org_id uuid not null references public.organizations(id),
  name text not null check (length(btrim(name)) > 0), serial_no text, location text,
  status text not null default 'working' check (status in ('working','needs_service','out_of_service')),
  purchased_on date, next_service_on date,
  created_by uuid not null default auth.uid(), created_at timestamptz not null default now(), unique (org_id, id));
create table public.dcp_maintenance (
  id uuid primary key default gen_random_uuid(), org_id uuid not null references public.organizations(id),
  equipment_id uuid not null, done_on date not null, details text not null, cost numeric(12,2) check (cost >= 0),
  created_by uuid not null default auth.uid(), created_at timestamptz not null default now(),
  foreign key (org_id, equipment_id) references public.dcp_equipment (org_id, id));

create function public.dcp_move_item(p_item uuid, p_change numeric, p_reason text, p_cost numeric default null, p_note text default null) returns void
language plpgsql security definer set search_path = '' as $$
declare i public.dcp_items;
begin
  select * into i from public.dcp_items where id = p_item for update;
  -- anyone who uses supplies may record usage; only managers buy or correct stock
  perform public.dcp_require(i.org_id, case when p_reason = 'usage' then 'stock_use' else 'stock' end);
  if (p_reason = 'usage' and p_change > 0) or (p_reason = 'purchase' and p_change < 0) or i.quantity + p_change < 0 then
    raise exception 'The quantity is more than what is available or prescribed.'; end if;
  update public.dcp_items set quantity = quantity + p_change where id = i.id;
  insert into public.dcp_item_moves (org_id, item_id, change, reason, unit_cost, note) values (i.org_id, i.id, p_change, p_reason, p_cost, p_note);
end $$;

-- Common security: RLS on, default grants removed, read by role, every change audited.
do $$
declare r record;
begin
  for r in select * from (values ('dcp_medicines','rx_read'), ('dcp_batches','rx_read'), ('dcp_prescriptions','rx_read'),
      ('dcp_stock_moves','rx_read'), ('dcp_lab_tests','lab_read'), ('dcp_lab_orders','lab_read'), ('dcp_items','stock_read'),
      ('dcp_item_moves','stock_read'), ('dcp_equipment','stock_read'), ('dcp_maintenance','stock_read')) v(t, a) loop
    execute format('alter table public.%I enable row level security', r.t);
    execute format('revoke all on public.%I from anon, authenticated', r.t);
    execute format('grant select on public.%I to authenticated', r.t);
    execute format('create policy read on public.%I for select to authenticated using (public.dcp_can(org_id, %L))', r.t, r.a);
    execute format('create trigger audit after insert or update on public.%I for each row execute function public.dcp_log()', r.t);
  end loop;
  for r in select * from (values
      ('dcp_medicines','org_id,name,strength,category,reorder_level,price','pharmacy'),
      ('dcp_batches','org_id,medicine_id,batch_no,expiry,received,cost,supplier','pharmacy'),
      ('dcp_prescriptions','org_id,patient_id,medicine_id,dosage,route,frequency,duration,instructions,quantity','prescribe'),
      ('dcp_lab_tests','org_id,name,category,unit,ref_low,ref_high,price,preparation','lab_work'),
      ('dcp_lab_orders','org_id,patient_id,test_id,clinical_note','lab_order'),
      ('dcp_items','org_id,name,category,unit,reorder_level,expiry,supplier','stock'),
      ('dcp_equipment','org_id,name,serial_no,location,status,purchased_on,next_service_on','stock'),
      ('dcp_maintenance','org_id,equipment_id,done_on,details,cost','stock')) v(t, cols, a) loop
    execute format('grant insert (%s) on public.%I to authenticated', r.cols, r.t);
    execute format('create policy add on public.%I for insert to authenticated with check (public.dcp_can(org_id, %L) and public.dcp_org_active(org_id))', r.t, r.a);
  end loop;
end $$;
grant update (status, next_service_on, location) on public.dcp_equipment to authenticated;
create policy edit on public.dcp_equipment for update to authenticated
  using (public.dcp_can(org_id, 'stock') and public.dcp_org_active(org_id));

revoke execute on function public.dcp_require(uuid, text), public.dcp_batch_received() from public, anon, authenticated;
revoke execute on function public.dcp_dispense(uuid, uuid, int), public.dcp_adjust_batch(uuid, int, text),
  public.dcp_cancel_prescription(uuid), public.dcp_lab_advance(uuid, text, text, text),
  public.dcp_move_item(uuid, numeric, text, numeric, text) from public, anon;
grant execute on function public.dcp_dispense(uuid, uuid, int), public.dcp_adjust_batch(uuid, int, text),
  public.dcp_cancel_prescription(uuid), public.dcp_lab_advance(uuid, text, text, text),
  public.dcp_move_item(uuid, numeric, text, numeric, text) to authenticated;
commit;
