\set QUIET on
\pset tuples_only on
-- org A (active), org B (active), org C (expired). Ids: 1=doctor A, 2=nurse A, 3=receptionist A, 4=doctor B, 5=doctor C, 6=suspended doctor A, 7=owner A
insert into organizations values
 ('a0000000-0000-0000-0000-000000000000','trialing',now()+interval '5 day',null),
 ('b0000000-0000-0000-0000-000000000000','active',null,null),
 ('c0000000-0000-0000-0000-000000000000','trialing',now()-interval '1 day',null);
insert into patients values
 ('a1000000-0000-0000-0000-000000000000','a0000000-0000-0000-0000-000000000000'),
 ('b1000000-0000-0000-0000-000000000000','b0000000-0000-0000-0000-000000000000'),
 ('c1000000-0000-0000-0000-000000000000','c0000000-0000-0000-0000-000000000000');
insert into organization_members values
 ('a0000000-0000-0000-0000-000000000000','00000000-0000-0000-0000-000000000001','doctor','active'),
 ('a0000000-0000-0000-0000-000000000000','00000000-0000-0000-0000-000000000002','nurse','active'),
 ('a0000000-0000-0000-0000-000000000000','00000000-0000-0000-0000-000000000003','receptionist','active'),
 ('b0000000-0000-0000-0000-000000000000','00000000-0000-0000-0000-000000000004','doctor','active'),
 ('c0000000-0000-0000-0000-000000000000','00000000-0000-0000-0000-000000000005','doctor','active'),
 ('a0000000-0000-0000-0000-000000000000','00000000-0000-0000-0000-000000000006','doctor','suspended'),
 ('a0000000-0000-0000-0000-000000000000','00000000-0000-0000-0000-000000000007','org_owner','active');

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

set role authenticated;
set test.uid = '00000000-0000-0000-0000-000000000001';
insert into dcp_medical_history (org_id, patient_id, category, details) values ('a0000000-0000-0000-0000-000000000000','a1000000-0000-0000-0000-000000000000','allergy','Penicillin');
insert into dcp_consultations (org_id, patient_id, complaint) values ('a0000000-0000-0000-0000-000000000000','a1000000-0000-0000-0000-000000000000','Toothache');
select ok((select count(*) from dcp_consultations) = 1, 'doctor records and reads a consultation');
update dcp_consultations set diagnosis = 'Pulpitis';
select ok((select diagnosis from dcp_consultations) = 'Pulpitis', 'author edits own draft');
select denied($q$update dcp_consultations set status = 'signed'$q$, 'status cannot be set directly');
select denied($q$insert into dcp_consultations (org_id, patient_id, complaint) values ('a0000000-0000-0000-0000-000000000000','b1000000-0000-0000-0000-000000000000','x')$q$, 'another clinic''s patient is refused');
select denied($q$insert into dcp_addenda (org_id, consultation_id, body) select org_id, id, 'early' from dcp_consultations$q$, 'no addendum on a draft');
select dcp_sign_consultation(id) from dcp_consultations;
select ok((select status = 'signed' and signed_by = auth.uid() from dcp_consultations), 'author signs');
select denied($q$update dcp_consultations set diagnosis = 'changed'$q$, 'signed record cannot be edited');
select denied($q$delete from dcp_consultations$q$, 'records cannot be deleted');
insert into dcp_addenda (org_id, consultation_id, body) select org_id, id, 'Correction' from dcp_consultations;
select ok((select count(*) from dcp_addenda) = 1, 'addendum added to signed record');
select denied($q$insert into dcp_audit (org_id, table_name, row_id, action) values ('a0000000-0000-0000-0000-000000000000','x',gen_random_uuid(),'x')$q$, 'audit log cannot be written by users');
select ok((select count(*) from dcp_audit) = 0, 'doctor cannot read the audit log');

set test.uid = '00000000-0000-0000-0000-000000000002';
insert into dcp_vitals (org_id, patient_id, weight_kg, height_cm) values ('a0000000-0000-0000-0000-000000000000','a1000000-0000-0000-0000-000000000000',70,175);
select ok((select bmi from dcp_vitals) = 22.9, 'nurse records vitals, BMI computed');
select denied($q$insert into dcp_consultations (org_id, patient_id, complaint) values ('a0000000-0000-0000-0000-000000000000','a1000000-0000-0000-0000-000000000000','x')$q$, 'nurse cannot record a consultation');
select denied($q$insert into dcp_vitals (org_id, patient_id) values ('a0000000-0000-0000-0000-000000000000','a1000000-0000-0000-0000-000000000000')$q$, 'empty vitals refused');

set test.uid = '00000000-0000-0000-0000-000000000003';
select ok((select count(*) from dcp_consultations) + (select count(*) from dcp_medical_history) + (select count(*) from dcp_vitals) = 0, 'receptionist sees no clinical records');
set test.uid = '00000000-0000-0000-0000-000000000004';
select ok((select count(*) from dcp_consultations) + (select count(*) from dcp_medical_history) = 0, 'other clinic sees nothing');
set test.uid = '00000000-0000-0000-0000-000000000006';
select ok((select count(*) from dcp_consultations) = 0, 'suspended staff sees nothing');
set test.uid = '00000000-0000-0000-0000-000000000005';
select denied($q$insert into dcp_consultations (org_id, patient_id, complaint) values ('c0000000-0000-0000-0000-000000000000','c1000000-0000-0000-0000-000000000000','x')$q$, 'expired plan is read-only');
set test.uid = '00000000-0000-0000-0000-000000000007';
select ok((select count(*) from dcp_audit) >= 5, 'owner reads the audit log');
reset role; set role anon; set test.uid = '';
select denied($q$select * from dcp_consultations$q$, 'signed-out visitor cannot read');
select denied($q$select dcp_access('a0000000-0000-0000-0000-000000000000')$q$, 'signed-out visitor cannot call functions');
