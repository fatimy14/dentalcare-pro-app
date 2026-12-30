reset role;
select id as org_a from organizations where name = 'Clinic A' \gset
select id as pid from patients where mrn = 'PT-1' \gset
select :'org_a' || '/' || :'pid' || '/' || gen_random_uuid() || '.jpg' as fpath \gset
set role authenticated;
set test.uid = '00000000-0000-0000-0000-000000000001';
insert into storage.objects values ('clinical-files', :'fpath');
insert into patient_files (org_id, patient_id, path, name, kind, size) values (:'org_a', :'pid', :'fpath', 'tooth.jpg', 'xray', 100);
select ok((select count(*) from storage.objects) = 1 and (select count(*) from patient_files) = 1, 'doctor or owner can add and see a file');
select denied($q$insert into storage.objects values ('clinical-files', 'junk/x.jpg')$q$, 'bad file path refused');
select denied($q$delete from patient_files$q$, 'files cannot be deleted');
delete from storage.objects;
select ok((select count(*) from storage.objects) = 1, 'stored file cannot be deleted');
set test.uid = '00000000-0000-0000-0000-000000000002';
select ok((select count(*) from storage.objects) + (select count(*) from patient_files) = 0, 'receptionist cannot see patient files');
select denied(format('insert into storage.objects values (%L, %L)', 'clinical-files', :'fpath'), 'receptionist cannot upload');
set test.uid = '00000000-0000-0000-0000-000000000003';
select ok((select count(*) from storage.objects) + (select count(*) from patient_files) = 0, 'other clinic cannot see files');
select denied(format('insert into storage.objects values (%L, %L)', 'clinical-files', :'fpath'), 'other clinic cannot upload into this clinic');
reset role;
insert into auth.mfa_factors values ('00000000-0000-0000-0000-000000000001', 'verified');
set role authenticated;
set test.uid = '00000000-0000-0000-0000-000000000001';
select ok((select count(*) from patients) + (select count(*) from invoices) + (select count(*) from patient_files)
  + (select count(*) from dcp_items) + (select count(*) from storage.objects) = 0, 'password alone shows nothing once MFA is on');
select denied(format('select portal_revoke(%L)', :'pid'), 'password alone cannot act once MFA is on');
set test.aal = 'aal2';
select ok((select count(*) from patients) > 0 and (select count(*) from patient_files) = 1, 'authenticator code restores access');
set test.aal = '';
set test.uid = '00000000-0000-0000-0000-000000000002';
select ok((select count(*) from patients) > 0, 'accounts without MFA are unaffected');
