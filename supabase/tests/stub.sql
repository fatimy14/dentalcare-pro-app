-- Minimal stand-in for Supabase and for the existing columns the migration relies on. Tests only.
create role anon; create role authenticated;
create schema auth;
create function auth.uid() returns uuid language sql stable as $$ select nullif(current_setting('test.uid', true), '')::uuid $$;
grant usage on schema auth, public to anon, authenticated;
grant execute on function auth.uid() to anon, authenticated;
alter default privileges in schema public grant all on tables to anon, authenticated;
create table organizations (id uuid primary key, subscription_status text, trial_ends_at timestamptz, current_period_end timestamptz);
create table patients (id uuid primary key, org_id uuid references organizations);
create table organization_members (org_id uuid, user_id uuid, role text, status text);
