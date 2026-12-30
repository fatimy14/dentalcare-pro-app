-- Patient files (X-rays, photos, PDF reports) in a private bucket. Additive; needs 0001-0007.
-- Files are never edited or deleted from the app: they are part of the medical record.
begin;

create function public.file_can(p_org uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.organization_members m where m.org_id = p_org and m.user_id = auth.uid() and m.status = 'active'
    and m.role in ('org_owner','doctor','dentist','nurse','radiology_staff','lab_staff'))
$$;

-- Storage paths are <clinic>/<patient>/<file>. Anything else is refused.
create function public.file_path_ok(p_name text, p_write boolean) returns boolean
language plpgsql stable security definer set search_path = '' as $$
declare o uuid; p uuid;
begin
  if p_name !~ '^[0-9a-f-]{36}/[0-9a-f-]{36}/[0-9a-f-]{36}\.(jpg|png|webp|pdf)$' then return false; end if;
  o := split_part(p_name, '/', 1)::uuid; p := split_part(p_name, '/', 2)::uuid;
  return public.file_can(o) and exists (select 1 from public.patients x where x.id = p and x.org_id = o)
    and (not p_write or public.org_writable(o));
end $$;

create table public.patient_files (
  id uuid primary key default gen_random_uuid(), org_id uuid not null, patient_id uuid not null,
  path text not null unique, name text not null check (length(btrim(name)) between 1 and 200),
  kind text not null check (kind in ('xray','photo','report','other')), size int not null check (size > 0),
  created_by uuid not null default auth.uid(), created_at timestamptz not null default now(),
  foreign key (org_id, patient_id) references public.patients (org_id, id),
  check (path like org_id::text || '/' || patient_id::text || '/%'));
create trigger audit after insert on public.patient_files for each row execute function public.dcp_log();
alter table public.patient_files enable row level security;
revoke all on public.patient_files from anon, authenticated;
grant select on public.patient_files to authenticated;
grant insert (org_id, patient_id, path, name, kind, size) on public.patient_files to authenticated;
create policy read on public.patient_files for select to authenticated using (public.file_can(org_id));
create policy add on public.patient_files for insert to authenticated with check (public.file_can(org_id) and public.org_writable(org_id));

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
  values ('clinical-files', 'clinical-files', false, 10485760, array['image/jpeg','image/png','image/webp','application/pdf'])
  on conflict (id) do nothing;
create policy clinical_files_read on storage.objects for select to authenticated
  using (bucket_id = 'clinical-files' and public.file_path_ok(name, false));
create policy clinical_files_add on storage.objects for insert to authenticated
  with check (bucket_id = 'clinical-files' and public.file_path_ok(name, true));

revoke execute on function public.file_can(uuid), public.file_path_ok(text, boolean) from public, anon;
grant execute on function public.file_can(uuid), public.file_path_ok(text, boolean) to authenticated;
commit;
