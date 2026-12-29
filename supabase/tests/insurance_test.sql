reset role;
insert into organization_members values ('a0000000-0000-0000-0000-000000000000','00000000-0000-0000-0000-000000000011','accountant','active');
\set A '''a0000000-0000-0000-0000-000000000000'''
\set PA '''a1000000-0000-0000-0000-000000000000'''
set role authenticated;
set test.uid = '00000000-0000-0000-0000-000000000011';
insert into dcp_insurers (org_id, name) values (:A, 'NHIA');
insert into dcp_policies (org_id, patient_id, insurer_id, policy_no, coverage_percent, valid_from, valid_to) select :A, :PA, id, 'P-1', 80, current_date - 30, current_date + 30 from dcp_insurers;
insert into dcp_claims (org_id, patient_id, policy_id, service_date, description, total) select :A, :PA, id, current_date, 'Filling', 10000 from dcp_policies;
select ok((select insurer_amount = 8000 and patient_amount = 2000 from dcp_claims), 'co-payment worked out by the server');
select denied($q$insert into dcp_claims (org_id, patient_id, policy_id, service_date, description, total) select org_id, patient_id, id, current_date - 90, 'x', 1 from dcp_policies$q$, 'claim outside policy dates refused');
select denied($q$update dcp_claims set status = 'paid'$q$, 'claim status cannot be set directly');
select denied($q$select dcp_claim_advance(id, 'paid', 100) from dcp_claims$q$, 'claim steps cannot be skipped');
select dcp_claim_advance(id, 'submitted') from dcp_claims;
select denied($q$select dcp_claim_advance(id, 'approved', 9000) from dcp_claims$q$, 'approval cannot exceed insurer share');
select dcp_claim_advance(id, 'approved', 7500) from dcp_claims;
select denied($q$select dcp_claim_advance(id, 'paid', 7600) from dcp_claims$q$, 'payment cannot exceed approval');
select dcp_claim_advance(id, 'paid', 7500) from dcp_claims;
select ok((select status = 'paid' and paid_amount = 7500 from dcp_claims), 'claim paid');
set test.uid = '00000000-0000-0000-0000-000000000003';
select ok((select count(*) from dcp_claims) = 1, 'receptionist can view claims');
select denied($q$insert into dcp_insurers (org_id, name) values ('a0000000-0000-0000-0000-000000000000','x')$q$, 'receptionist cannot add insurers');
set test.uid = '00000000-0000-0000-0000-000000000004';
select ok((select count(*) from dcp_claims) + (select count(*) from dcp_policies) = 0, 'other clinic sees no insurance records');
set test.uid = '00000000-0000-0000-0000-000000000001';
select ok((select count(*) from dcp_claims) = 0, 'doctor does not see claims');
