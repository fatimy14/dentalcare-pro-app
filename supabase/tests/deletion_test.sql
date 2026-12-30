reset role;
set test.aal = 'aal2';
insert into auth.identities values ('00000000-0000-0000-0000-000000000008');
set role authenticated;
set test.uid = '00000000-0000-0000-0000-000000000001';
select denied('select delete_my_account()', 'only owner of a clinic cannot delete and orphan it');
set test.uid = '00000000-0000-0000-0000-000000000008';
select ok(jsonb_array_length(portal_home()) = 1, 'patient has access before deleting');
select delete_my_account();
select ok(portal_home() = '[]'::jsonb, 'deleted account sees nothing');
reset role;
select ok((select email like 'deleted-%' and encrypted_password = '' and banned_until is not null from auth.users where id = '00000000-0000-0000-0000-000000000008')
  and (select count(*) from auth.identities) = 0, 'sign-in and email are removed');
select ok((select count(*) from portal_messages) > 0, 'clinic records are kept');
