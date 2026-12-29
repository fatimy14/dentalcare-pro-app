-- READ ONLY. Changes nothing and returns no patient, staff or payment records: only the database structure,
-- plus the list of role and subscription status names. Run it in the Supabase SQL Editor and send back the one result cell.
with t(name) as (values ('organizations'), ('patients'), ('organization_members'), ('profiles'), ('invoices'), ('appointments'), ('plans'))
select jsonb_pretty(jsonb_build_object(
  'columns', (select jsonb_object_agg(table_name, cols) from (
      select c.table_name, jsonb_agg(c.column_name || ' ' || c.udt_name order by c.ordinal_position) cols
      from information_schema.columns c join t on t.name = c.table_name where c.table_schema = 'public' group by c.table_name) x),
  'keys', (select jsonb_agg(r.relname || ': ' || pg_get_constraintdef(k.oid) order by r.relname)
      from pg_constraint k join pg_class r on r.oid = k.conrelid join pg_namespace n on n.oid = r.relnamespace
      join t on t.name = r.relname where n.nspname = 'public'),
  'rls', (select jsonb_object_agg(r.relname, r.relrowsecurity) from pg_class r join pg_namespace n on n.oid = r.relnamespace
      join t on t.name = r.relname where n.nspname = 'public'),
  'policies', (select jsonb_agg(tablename || ' ' || cmd || ': ' || policyname order by tablename) from pg_policies where schemaname = 'public'),
  'role_names', (select jsonb_agg(distinct to_jsonb(m)->>'role') from public.organization_members m),
  'member_status_names', (select jsonb_agg(distinct to_jsonb(m)->>'status') from public.organization_members m),
  'subscription_status_names', (select jsonb_agg(distinct to_jsonb(o)->>'subscription_status') from public.organizations o),
  'enums', (select jsonb_object_agg(typname, labels) from (
      select y.typname, jsonb_agg(e.enumlabel order by e.enumsortorder) labels from pg_enum e
      join pg_type y on y.oid = e.enumtypid join pg_namespace n on n.oid = y.typnamespace where n.nspname = 'public' group by y.typname) x),
  'existing_dcp_objects', (select jsonb_agg(name) from (
      select relname::text as name from pg_class r join pg_namespace n on n.oid = r.relnamespace where n.nspname = 'public' and relname like 'dcp\_%'
      union all select proname::text from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and proname like 'dcp\_%') x),
  'postgres_version', current_setting('server_version')
)) as report;
