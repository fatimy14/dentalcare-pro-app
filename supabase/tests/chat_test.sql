reset role;
set test.aal = 'aal2';
select id as org_a from organizations where name = 'Clinic A' \gset
select id as pid from patients where mrn = 'PT-1' \gset
update organizations set subscription_status = 'active', current_period_end = now() + interval '1 month' where id = :'org_a';
update portal_links set active = true where patient_id = :'pid';
select :'org_a' || '/' || :'pid' || '/' || gen_random_uuid() || '.webm' as vpath \gset
set role authenticated;
set test.uid = '00000000-0000-0000-0000-000000000008';
select id as link from (select (portal_home()->0->>'link')::uuid as id) x \gset
insert into storage.objects values ('chat-media', :'vpath');
select portal_post(:'link', '🎤', :'vpath');
select ok((portal_chat(:'link', 0)->'messages'->-1->>'attachment') = :'vpath', 'patient sends a voice message');
select ok(jsonb_array_length(portal_chat(:'link', (portal_chat(:'link', 0)->'messages'->-1->>'seq')::bigint)->'messages') = 0, 'only new messages come back');
select denied(format('select portal_post(%L, %L, %L)', :'link', 'x', 'other/path.jpg'), 'attachment must be in own folder');
set test.uid = '00000000-0000-0000-0000-000000000009';
select ok(portal_chat(:'link', 0) is null and (select count(*) from storage.objects where bucket_id = 'chat-media') = 0, 'another account cannot read the chat or its files');
select denied(format('insert into storage.objects values (%L, %L)', 'chat-media', :'vpath'), 'another account cannot upload into it');
set test.uid = '00000000-0000-0000-0000-000000000003';
select ok((select count(*) from storage.objects where bucket_id = 'chat-media') = 0, 'other clinic cannot hear the voice message');
set test.uid = '00000000-0000-0000-0000-000000000001';
insert into portal_messages (org_id, patient_id, from_patient, body, attachment) values (:'org_a', :'pid', false, '🎤', :'vpath');
select ok((select count(*) from storage.objects where bucket_id = 'chat-media') = 1, 'clinic can read and reply');
