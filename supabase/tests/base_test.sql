\set QUIET on
\pset tuples_only on
create function ok(cond boolean, name text) returns void language plpgsql as $$
begin if cond is not true then raise exception 'FAIL: %', name; end if; raise notice 'PASS: %', name; end $$;
create function denied(q text, name text) returns void language plpgsql as $$
declare n bigint;
begin
  begin execute q; get diagnostics n = row_count;
  exception when others then raise notice 'PASS: % (%)', name, sqlerrm; return; end;
  if n > 0 then raise exception 'FAIL: % was allowed', name; end if;
  raise notice 'PASS: % (no rows)', name;
end $$;
grant execute on function ok(boolean, text), denied(text, text) to authenticated, anon;
insert into auth.users values ('00000000-0000-0000-0000-000000000001','owner@a.test',now()),
  ('00000000-0000-0000-0000-000000000002','desk@a.test',now()), ('00000000-0000-0000-0000-000000000003','owner@b.test',now()),
  ('00000000-0000-0000-0000-000000000004','thief@x.test',now());
set role authenticated;
set test.uid = '00000000-0000-0000-0000-000000000001';
select create_organization('Clinic A', 'dental') as org_a \gset
select ok((select count(*) from organizations) = 1 and 'settings.manage' = any (my_perms(:'org_a')), 'sign-up creates a clinic with an owner');
select denied($q$select create_organization('Second', 'dental')$q$, 'one clinic per account');
select denied($q$update organizations set subscription_status = 'active', trial_ends_at = now() + interval '10 year'$q$, 'clinic cannot extend its own subscription');
select denied($q$insert into organization_members (org_id, user_id, role) select id, '00000000-0000-0000-0000-000000000004', 'org_owner' from organizations$q$, 'members cannot be inserted directly');
insert into patients (org_id, mrn, first_name, last_name, sex) values (:'org_a', 'PT-1', 'Amina', 'Test', 'Female');
insert into appointments (org_id, patient_id, start_at, end_at) select org_id, id, now(), now() + interval '30 min' from patients;
insert into dental_chart (org_id, patient_id, tooth, dentition, condition, status) select org_id, id, 11, 'permanent', 'caries', 'active' from patients;
insert into invoices (org_id, patient_id, number, currency, subtotal, total) select org_id, id, 'INV-1', 'NGN', 5000, 5000 from patients;
select denied($q$update invoices set balance = 0$q$, 'balance cannot be edited');
select denied($q$insert into payments (org_id, invoice_id, amount, method) select org_id, id, 6000, 'cash' from invoices$q$, 'overpayment refused');
insert into payments (org_id, invoice_id, amount, method) select org_id, id, 2000, 'cash' from invoices;
select ok((select balance = 3000 and status = 'partial' from invoices), 'payment reduces the balance');
select invite_staff(:'org_a', 'desk@a.test', 'receptionist') as token \gset
select denied($q$select invite_staff((select id from organizations), 'x@a.test', 'org_owner')$q$, 'owner role cannot be invited');
set test.uid = '00000000-0000-0000-0000-000000000004';
select denied(format('select accept_invitation(%L)', :'token'), 'invitation only works for the invited email');
select ok((select count(*) from organizations) + (select count(*) from patients) + (select count(*) from invoices) = 0, 'stranger sees nothing');
set test.uid = '00000000-0000-0000-0000-000000000002';
select accept_invitation(:'token');
select ok((select count(*) from patients) = 1 and (select count(*) from invoices) = 0 and (select count(*) from dental_chart) = 0, 'receptionist sees patients, not money or teeth');
select ok((select count(*) from profiles) = 2, 'colleagues see each other only');
set test.uid = '00000000-0000-0000-0000-000000000003';
select create_organization('Clinic B', 'hospital') as org_b \gset
select ok((select count(*) from patients) = 0, 'other clinic sees no patients');
select denied(format($q$insert into patients (org_id, mrn, first_name, last_name) values (%L, 'X', 'x', 'y')$q$, :'org_a'), 'cannot add to another clinic');
-- the added modules work on top of the real tables
set test.uid = '00000000-0000-0000-0000-000000000001';
insert into dcp_consultations (org_id, patient_id, complaint) select org_id, id, 'Toothache' from patients;
insert into dcp_branches (org_id, name) values (:'org_a', 'Kano');
select ok((select count(*) from dcp_consultations) = 1 and (dcp_access(:'org_a')->>'consult')::boolean, 'added modules work with the base tables');
reset role;
update organizations set trial_ends_at = now() - interval '1 day' where name = 'Clinic A';
set role authenticated;
select ok((select count(*) from patients) = 1, 'ended trial can still read');
select denied($q$insert into patients (org_id, mrn, first_name, last_name) select id, 'PT-9', 'a', 'b' from organizations$q$, 'ended trial cannot add');
reset role;
update organizations set subscription_status = 'active', plan_id = (select id from plans where code = 'starter') where name = 'Clinic A';
set role authenticated;
select denied($q$insert into invoices (org_id, patient_id, number, currency, subtotal, total) select org_id, id, 'INV-2', 'NGN', 1, 1 from patients$q$, 'Starter has no billing');
set role anon;
select denied($q$select * from patients$q$, 'signed-out visitor reads nothing');
