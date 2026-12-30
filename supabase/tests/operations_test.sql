reset role;
select id as org_a from organizations where name = 'Clinic A' \gset
set role authenticated;
set test.uid = '00000000-0000-0000-0000-000000000001';
select ok((select count(*) from clinic_doctors(:'org_a')) >= 1, 'doctor list has the owner');
update appointments set doctor_id = '00000000-0000-0000-0000-000000000001';
select ok((select count(*) from appointments where doctor_id is not null) > 0, 'appointment gets a doctor');
select denied($q$update appointments set doctor_id = '00000000-0000-0000-0000-000000000003'$q$, 'doctor from another clinic refused');
insert into dcp_items (org_id, name, category) values (:'org_a', 'Gauze', 'consumable');
insert into purchase_orders (org_id, item_id, supplier, quantity, unit_cost) select org_id, id, 'MedCo', 10, 50 from dcp_items where name = 'Gauze';
select po_close(id, true) from purchase_orders;
select ok((select quantity = 10 from dcp_items where name = 'Gauze'), 'receiving an order adds stock');
select denied($q$select po_close((select id from purchase_orders), true)$q$, 'order cannot be received twice');
insert into dcp_lab_tests (org_id, name, price) values (:'org_a', 'Billing test', 700);
insert into dcp_lab_orders (org_id, patient_id, test_id) select t.org_id, p.id, t.id from dcp_lab_tests t, patients p where t.name = 'Billing test' and p.mrn = 'PT-1';
select id as lo from dcp_lab_orders order by created_at desc limit 1 \gset
select dcp_lab_advance(:'lo', 'accepted'), dcp_lab_advance(:'lo', 'sample_collected'), dcp_lab_advance(:'lo', 'processing');
select dcp_lab_advance(:'lo', 'results_entered', 'ok');
select dcp_lab_advance(:'lo', 'verified'), dcp_lab_advance(:'lo', 'released');
select ok((select count(*) from unbilled(:'org_a') where id = :'lo') = 1, 'released test waits for billing');
set test.uid = '00000000-0000-0000-0000-000000000002';
select ok((select count(*) from unbilled(:'org_a')) = 0, 'receptionist sees nothing to bill');
select denied(format('select bill_item(%L, %L, 700)', :'org_a', :'lo'), 'receptionist cannot bill');
set test.uid = '00000000-0000-0000-0000-000000000003';
select denied(format('select bill_item(%L, %L, 700)', :'org_a', :'lo'), 'other clinic cannot bill');
set test.uid = '00000000-0000-0000-0000-000000000001';
select bill_item(:'org_a', :'lo', 700);
select ok((select i.total = 700 and i.balance = 700 from invoices i join billed b on b.invoice_id = i.id where b.ref_id = :'lo'), 'billing makes one invoice');
select denied(format('select bill_item(%L, %L, 700)', :'org_a', :'lo'), 'cannot bill twice');
