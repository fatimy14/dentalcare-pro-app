reset role;
\set A '''a0000000-0000-0000-0000-000000000000'''
\set PA '''a1000000-0000-0000-0000-000000000000'''
set role authenticated;
set test.uid = '00000000-0000-0000-0000-000000000007';
insert into dcp_branches (org_id, name) values (:A, 'Kano'), (:A, 'Abuja');
insert into dcp_branch_staff (org_id, branch_id, user_id) select :A, id, '00000000-0000-0000-0000-000000000001' from dcp_branches where name = 'Kano';
select ok((select count(*) from dcp_branch_staff) = 1, 'owner assigns staff to a branch');
select denied($q$insert into dcp_branch_staff (org_id, branch_id, user_id) select org_id, id, '00000000-0000-0000-0000-000000000004' from dcp_branches where name = 'Kano'$q$, 'outsider cannot be assigned');
set test.uid = '00000000-0000-0000-0000-000000000003';
insert into dcp_patient_branches (org_id, patient_id, branch_id) select :A, :PA, id from dcp_branches where name = 'Kano';
insert into dcp_patient_branches (org_id, patient_id, branch_id, note) select :A, :PA, id, 'moved' from dcp_branches where name = 'Abuja';
select ok((select b.name from dcp_patient_branches p join dcp_branches b on b.id = p.branch_id order by p.seq desc limit 1) = 'Abuja', 'transfer keeps history, newest wins');
select denied($q$insert into dcp_branches (org_id, name) values ('a0000000-0000-0000-0000-000000000000','x')$q$, 'receptionist cannot create branches');
select denied($q$delete from dcp_patient_branches$q$, 'history cannot be deleted');
set test.uid = '00000000-0000-0000-0000-000000000007';
update dcp_branches set active = false where name = 'Kano';
select denied($q$insert into dcp_patient_branches (org_id, patient_id, branch_id) select org_id, 'a1000000-0000-0000-0000-000000000000', id from dcp_branches where name = 'Kano'$q$, 'closed branch takes no patients');
select denied($q$insert into dcp_patient_branches (org_id, patient_id, branch_id) select org_id, 'b1000000-0000-0000-0000-000000000000', id from dcp_branches where name = 'Abuja'$q$, 'other clinic patient refused');
set test.uid = '00000000-0000-0000-0000-000000000004';
select ok((select count(*) from dcp_branches) + (select count(*) from dcp_patient_branches) = 0, 'other clinic sees no branches');
