-- Chat with photos and voice messages. Additive; needs everything before it.
begin;

alter table public.portal_messages add column attachment text,
  add constraint portal_attachment_path check (attachment is null or attachment like org_id::text || '/' || patient_id::text || '/%');
grant insert (attachment) on public.portal_messages to authenticated;

-- Files live at <clinic>/<patient>/<file>. Clinic staff who handle patients, and that patient, may read and add.
create function public.chat_path_ok(p_name text) returns boolean
language plpgsql stable security definer set search_path = '' as $$
declare o uuid; p uuid;
begin
  if p_name !~ '^[0-9a-f-]{36}/[0-9a-f-]{36}/[0-9a-f-]{36}\.(jpg|png|webp|webm|ogg|m4a)$' then return false; end if;
  o := split_part(p_name, '/', 1)::uuid; p := split_part(p_name, '/', 2)::uuid;
  return exists (select 1 from public.portal_links l where l.org_id = o and l.patient_id = p and l.user_id = auth.uid() and l.active)
    or (public.has_perm(o, 'patients.edit') and exists (select 1 from public.patients x where x.id = p and x.org_id = o));
end $$;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
  values ('chat-media', 'chat-media', false, 5242880, array['image/jpeg','image/png','image/webp','audio/webm','audio/ogg','audio/mp4'])
  on conflict (id) do nothing;
create policy chat_media_read on storage.objects for select to authenticated using (bucket_id = 'chat-media' and public.chat_path_ok(name));
create policy chat_media_add on storage.objects for insert to authenticated with check (bucket_id = 'chat-media' and public.chat_path_ok(name));

-- A patient's new messages since the last one they have, and where to put their files.
create function public.portal_chat(p_link uuid, p_after bigint default 0) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('folder', l.org_id::text || '/' || l.patient_id::text,
    'messages', coalesce((select jsonb_agg(to_jsonb(x) order by x.seq) from (
      select g.id, g.seq, g.from_patient, g.body, g.attachment, g.created_at from public.portal_messages g
      where g.org_id = l.org_id and g.patient_id = l.patient_id and g.seq > p_after order by g.seq desc limit 200) x), '[]'))
  from public.portal_links l where l.id = p_link and l.user_id = auth.uid() and l.active
$$;

create function public.portal_post(p_link uuid, p_body text, p_attachment text default null) returns void
language plpgsql security definer set search_path = '' as $$
declare l public.portal_links;
begin
  select * into l from public.portal_links where id = p_link and user_id = auth.uid() and active;
  if l.id is null then raise exception 'You do not have permission to change this.'; end if;
  if (select count(*) from public.portal_messages where created_by = auth.uid() and created_at > now() - interval '1 hour') >= 120 then
    raise exception 'Too many messages. Try again later.'; end if;
  insert into public.portal_messages (org_id, patient_id, from_patient, body, attachment) values (l.org_id, l.patient_id, true, btrim(p_body), p_attachment);
end $$;

revoke execute on function public.chat_path_ok(text), public.portal_chat(uuid, bigint), public.portal_post(uuid, text, text) from public, anon;
grant execute on function public.chat_path_ok(text), public.portal_chat(uuid, bigint), public.portal_post(uuid, text, text) to authenticated;
commit;
