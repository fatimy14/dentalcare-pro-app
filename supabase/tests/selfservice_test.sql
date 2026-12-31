-- runs after portal_test.sql, which leaves the patient (…008) with access removed
reset role;
update portal_links set active = true;
insert into appointments (org_id, patient_id, start_at, end_at) select org_id, patient_id, now() + interval '5 day', now() + interval '5 day 1 hour' from portal_links;
select id as aid from appointments order by created_at desc, start_at desc limit 1 \gset
select id as lid from portal_links limit 1 \gset
set role authenticated;
set test.uid = '00000000-0000-0000-0000-000000000009';
select ok(portal_more(:'lid') is null, 'stranger sees no plans or payments');
select denied(format('select portal_change(%L, %L)', :'lid', :'aid'), 'stranger cannot cancel an appointment');
set test.uid = '00000000-0000-0000-0000-000000000008';
select ok(portal_more(:'lid') ?& array['plans','payments','changes'], 'patient gets plans and payments');
select denied(format('select portal_change(%L, gen_random_uuid())', :'lid'), 'patient cannot touch an unknown appointment');
select portal_change(:'lid', :'aid', now() + interval '8 day');
select denied(format('select portal_change(%L, %L)', :'lid', :'aid'), 'one waiting change per appointment');
set test.uid = '00000000-0000-0000-0000-000000000001';
select portal_answer(id, true) from portal_requests where kind = 'reschedule';
select ok((select start_at > now() + interval '7 day' and end_at - start_at = interval '1 hour' from appointments where id = :'aid'), 'accepted move keeps the length');
set test.uid = '00000000-0000-0000-0000-000000000008';
select portal_change(:'lid', :'aid');
set test.uid = '00000000-0000-0000-0000-000000000001';
select ok((select status from appointments where id = :'aid') = 'scheduled', 'asking does not cancel by itself');
select portal_answer(id, true) from portal_requests where kind = 'cancel';
select ok((select status from appointments where id = :'aid') = 'cancelled', 'accepted cancel cancels');
set test.uid = '00000000-0000-0000-0000-000000000008';
select denied(format('select portal_change(%L, %L)', :'lid', :'aid'), 'cancelled appointment cannot change');
reset role;
