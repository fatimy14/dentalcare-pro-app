reset role;
insert into auth.users values ('00000000-0000-0000-0000-000000000008','amina@p.test',now()), ('00000000-0000-0000-0000-000000000009','other@p.test',now());
select id as pid from patients where mrn = 'PT-1' \gset
insert into patients (org_id, mrn, first_name, last_name) select org_id, 'PT-2', 'Second', 'Person' from patients where mrn = 'PT-1';
set role authenticated;
set test.uid = '00000000-0000-0000-0000-000000000001';
select portal_invite(:'pid', 'amina@p.test') as ptoken \gset
set test.uid = '00000000-0000-0000-0000-000000000009';
select denied(format('select portal_accept(%L)', :'ptoken'), 'portal link only works for the invited email');
select ok(portal_home() = '[]'::jsonb, 'unlinked account sees no portal records');
select denied(format('select portal_invite(%L, %L)', :'pid', 'other@p.test'), 'stranger cannot invite to a patient');
set test.uid = '00000000-0000-0000-0000-000000000008';
select portal_accept(:'ptoken');
select ok(jsonb_array_length(portal_home()) = 1 and portal_home()->0->>'name' = 'Amina Test', 'patient sees only their own record');
select denied(format('select portal_accept(%L)', :'ptoken'), 'portal link works once');
select ok((select count(*) from patients) + (select count(*) from invoices) + (select count(*) from organizations)
  + (select count(*) from portal_messages) + (select count(*) from dcp_consultations) = 0, 'patient cannot read any table directly');
select denied($q$insert into portal_messages (org_id, patient_id, from_patient, body) values (gen_random_uuid(), gen_random_uuid(), false, 'x')$q$, 'patient cannot pose as the clinic');
select portal_send((portal_home()->0->>'link')::uuid, 'Hello');
select portal_request((portal_home()->0->>'link')::uuid, now() + interval '2 day', 'pain');
select denied($q$select portal_request((portal_home()->0->>'link')::uuid, now() - interval '1 day')$q$, 'past time refused');
select denied($q$select portal_send(gen_random_uuid(), 'x')$q$, 'cannot send through another link');
set test.uid = '00000000-0000-0000-0000-000000000001';
insert into portal_messages (org_id, patient_id, from_patient, body) select org_id, patient_id, false, 'Welcome' from portal_messages;
select portal_answer(id, true) from portal_requests;
select ok((select status from portal_requests) = 'accepted' and (select count(*) from appointments where reason = 'pain') = 1, 'accepted request becomes an appointment');
set test.uid = '00000000-0000-0000-0000-000000000003';
select ok((select count(*) from portal_messages) + (select count(*) from portal_requests) = 0, 'other clinic sees no portal traffic');
set test.uid = '00000000-0000-0000-0000-000000000008';
select ok(jsonb_array_length(portal_home()->0->'messages') = 2, 'patient sees the reply');
set test.uid = '00000000-0000-0000-0000-000000000001';
select portal_revoke(:'pid');
set test.uid = '00000000-0000-0000-0000-000000000008';
select ok(portal_home() = '[]'::jsonb, 'removed access sees nothing');
