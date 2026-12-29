-- In-app staff notifications. Additive only; needs migrations 0001-0003 first.
-- Rows are written by triggers only and never contain patient details.
begin;

create or replace function public.dcp_access(p_org uuid) returns jsonb
language sql stable set search_path = '' as $$
  select jsonb_object_agg(a, public.dcp_can(p_org, a)) || jsonb_build_object('notify',
      public.dcp_can(p_org, 'rx_read') or public.dcp_can(p_org, 'lab_read') or public.dcp_can(p_org, 'stock_read'))
  from unnest(array['read','history','vitals','consult','rx_read','prescribe','pharmacy','lab_read','lab_order','lab_work',
    'lab_verify','stock_read','stock_use','stock','insurance_read','policy','claims']) a
$$;

create table public.dcp_notifications (
  id uuid primary key default gen_random_uuid(), org_id uuid not null references public.organizations(id),
  kind text not null check (kind in ('lab_requested','lab_released','prescription','low_item','low_medicine')),
  audience text not null, recipient uuid, detail text,
  created_at timestamptz not null default now(), unique (org_id, id));
create table public.dcp_notification_reads (
  id uuid primary key default gen_random_uuid(), org_id uuid not null,
  notification_id uuid not null, user_id uuid not null default auth.uid(), created_at timestamptz not null default now(),
  unique (notification_id, user_id),
  foreign key (org_id, notification_id) references public.dcp_notifications (org_id, id) on delete cascade);

create function public.dcp_notify() returns trigger
language plpgsql security definer set search_path = '' as $$
declare m public.dcp_medicines; total bigint;
begin
  if tg_table_name = 'dcp_lab_orders' then
    if tg_op = 'INSERT' then
      insert into public.dcp_notifications (org_id, kind, audience) values (new.org_id, 'lab_requested', 'lab_work');
    elsif new.status = 'released' and old.status <> 'released' then
      insert into public.dcp_notifications (org_id, kind, audience, recipient) values (new.org_id, 'lab_released', 'lab_order', new.created_by);
    end if;
  elsif tg_table_name = 'dcp_prescriptions' then
    insert into public.dcp_notifications (org_id, kind, audience) values (new.org_id, 'prescription', 'pharmacy');
  elsif tg_table_name = 'dcp_items' then
    if old.quantity > new.reorder_level and new.quantity <= new.reorder_level then
      insert into public.dcp_notifications (org_id, kind, audience, detail) values (new.org_id, 'low_item', 'stock', new.name);
    end if;
  elsif new.quantity < old.quantity and new.expiry > current_date then
    select * into m from public.dcp_medicines where id = new.medicine_id;
    select coalesce(sum(quantity), 0) into total from public.dcp_batches where medicine_id = m.id and expiry > current_date;
    if total <= m.reorder_level and total + old.quantity - new.quantity > m.reorder_level then
      insert into public.dcp_notifications (org_id, kind, audience, detail) values (new.org_id, 'low_medicine', 'pharmacy', m.name);
    end if;
  end if;
  return new;
end $$;
create trigger notify after insert or update of status on public.dcp_lab_orders for each row execute function public.dcp_notify();
create trigger notify after insert on public.dcp_prescriptions for each row execute function public.dcp_notify();
create trigger notify after update of quantity on public.dcp_items for each row execute function public.dcp_notify();
create trigger notify after update of quantity on public.dcp_batches for each row execute function public.dcp_notify();

alter table public.dcp_notifications enable row level security;
alter table public.dcp_notification_reads enable row level security;
revoke all on public.dcp_notifications, public.dcp_notification_reads from anon, authenticated;
grant select on public.dcp_notifications, public.dcp_notification_reads to authenticated;
grant insert (org_id, notification_id) on public.dcp_notification_reads to authenticated;
create policy read on public.dcp_notifications for select to authenticated
  using (public.dcp_can(org_id, audience) and (recipient is null or recipient = auth.uid()));
create policy read on public.dcp_notification_reads for select to authenticated using (user_id = auth.uid());
-- the sub-query is itself filtered by the policy above, so only a visible notification can be marked
create policy add on public.dcp_notification_reads for insert to authenticated with check (user_id = auth.uid()
  and exists (select 1 from public.dcp_notifications n where n.id = notification_id and n.org_id = dcp_notification_reads.org_id));
revoke execute on function public.dcp_notify() from public, anon, authenticated;
commit;
