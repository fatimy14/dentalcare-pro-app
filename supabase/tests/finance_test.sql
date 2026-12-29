reset role;
update organizations set subscription_status = 'trialing', trial_ends_at = now() + interval '5 day', plan_id = null where name = 'Clinic A';
insert into auth.users values ('00000000-0000-0000-0000-000000000005','dent@a.test',now()),
  ('00000000-0000-0000-0000-000000000006','stock@a.test',now()), ('00000000-0000-0000-0000-000000000007','ins@a.test',now());
insert into organization_members (org_id, user_id, role) select id, u.i::uuid, u.r from organizations, (values
  ('00000000-0000-0000-0000-000000000005','dentist'), ('00000000-0000-0000-0000-000000000006','inventory_manager'),
  ('00000000-0000-0000-0000-000000000007','insurance_officer')) u(i, r) where name = 'Clinic A';
set role authenticated;
set test.uid = '00000000-0000-0000-0000-000000000005';
select ok((select dcp_can(org_id, 'consult') and dcp_can(org_id, 'prescribe') and 'dental.manage' = any (my_perms(org_id)) from organization_members where user_id = auth.uid()), 'dentist has doctor and dental rights');
set test.uid = '00000000-0000-0000-0000-000000000006';
select ok((select count(*) from patients) = 0 and (select dcp_can(org_id, 'stock') and not dcp_can(org_id, 'read') from organization_members where user_id = auth.uid()), 'inventory manager manages stock, sees no patients');
set test.uid = '00000000-0000-0000-0000-000000000007';
select ok((select dcp_can(org_id, 'claims') and not dcp_can(org_id, 'consult') from organization_members where user_id = auth.uid()), 'insurance officer handles claims only');
select denied($q$insert into expenses (org_id, spent_on, category, amount) select id, current_date, 'rent', 5 from organizations$q$, 'insurance officer cannot add expenses');
set test.uid = '00000000-0000-0000-0000-000000000001';
insert into invoices (org_id, patient_id, number, currency, subtotal, discount, tax, total) select org_id, id, 'INV-9', 'NGN', 1000, 100, 45, 1 from patients;
select ok((select total = 945 and balance = 945 from invoices where number = 'INV-9'), 'total worked out from discount and tax');
select denied($q$insert into invoices (org_id, patient_id, number, currency, subtotal, discount, total) select org_id, id, 'INV-10', 'NGN', 10, 20, 1 from patients$q$, 'discount cannot exceed the amount');
select denied($q$insert into refunds (org_id, invoice_id, amount, reason) select org_id, id, 1, 'x' from invoices where number = 'INV-9'$q$, 'nothing paid, nothing to refund');
insert into payments (org_id, invoice_id, amount, method) select org_id, id, 500, 'cash' from invoices where number = 'INV-9';
insert into refunds (org_id, invoice_id, amount, reason) select org_id, id, 200, 'cancelled' from invoices where number = 'INV-9';
select ok((select refunded = 200 and balance = 445 from invoices where number = 'INV-9'), 'refund recorded, debt unchanged');
select denied($q$insert into refunds (org_id, invoice_id, amount, reason) select org_id, id, 301, 'x' from invoices where number = 'INV-9'$q$, 'cannot refund more than paid');
select denied($q$update invoices set refunded = 0$q$, 'refunded total cannot be edited');
insert into expenses (org_id, spent_on, category, amount) select id, current_date, 'rent', 50 from organizations;
select ok((select count(*) from expenses) = 1, 'owner records an expense');
set test.uid = '00000000-0000-0000-0000-000000000002';
select ok((select count(*) from expenses) + (select count(*) from refunds) = 0, 'receptionist sees no expenses or refunds');
