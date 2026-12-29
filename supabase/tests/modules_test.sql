reset role;
insert into organization_members values
 ('a0000000-0000-0000-0000-000000000000','00000000-0000-0000-0000-000000000008','pharmacist','active'),
 ('a0000000-0000-0000-0000-000000000000','00000000-0000-0000-0000-000000000009','lab_staff','active'),
 ('b0000000-0000-0000-0000-000000000000','00000000-0000-0000-0000-000000000010','pharmacist','active');
\set A '''a0000000-0000-0000-0000-000000000000'''
\set PA '''a1000000-0000-0000-0000-000000000000'''
set role authenticated;

-- pharmacy
set test.uid = '00000000-0000-0000-0000-000000000008';
insert into dcp_medicines (org_id, name) values (:A, 'Amoxicillin');
insert into dcp_batches (org_id, medicine_id, batch_no, expiry, received) select :A, id, 'B1', current_date + 90, 20 from dcp_medicines;
insert into dcp_batches (org_id, medicine_id, batch_no, expiry, received) select :A, id, 'OLD', current_date - 1, 20 from dcp_medicines;
select ok((select quantity from dcp_batches where batch_no='B1') = 20, 'received batch is in stock');
select denied($q$update dcp_batches set quantity = 999$q$, 'stock cannot be edited directly');
select denied($q$insert into dcp_prescriptions (org_id, patient_id, medicine_id, dosage, frequency, quantity) select org_id, 'a1000000-0000-0000-0000-000000000000', id, '1', '2x', 10 from dcp_medicines$q$, 'pharmacist cannot prescribe');
set test.uid = '00000000-0000-0000-0000-000000000001';
insert into dcp_prescriptions (org_id, patient_id, medicine_id, dosage, frequency, quantity) select :A, :PA, id, '1 capsule', '3 times a day', 15 from dcp_medicines;
select denied($q$select dcp_dispense(p.id, b.id, 1) from dcp_prescriptions p, dcp_batches b where b.batch_no='B1'$q$, 'doctor cannot dispense');
set test.uid = '00000000-0000-0000-0000-000000000010';
select ok((select count(*) from dcp_medicines) + (select count(*) from dcp_prescriptions) = 0, 'other clinic pharmacist sees nothing');
set test.uid = '00000000-0000-0000-0000-000000000008';
select denied($q$select dcp_dispense(p.id, b.id, 5) from dcp_prescriptions p, dcp_batches b where b.batch_no='OLD'$q$, 'expired batch refused');
select denied($q$select dcp_dispense(p.id, b.id, 16) from dcp_prescriptions p, dcp_batches b where b.batch_no='B1'$q$, 'cannot exceed prescription');
select dcp_dispense(p.id, b.id, 5) from dcp_prescriptions p, dcp_batches b where b.batch_no='B1';
select ok((select status='partial' and dispensed=5 from dcp_prescriptions), 'partial dispensing');
select dcp_dispense(p.id, b.id, 10) from dcp_prescriptions p, dcp_batches b where b.batch_no='B1';
select ok((select status from dcp_prescriptions)='dispensed' and (select quantity from dcp_batches where batch_no='B1')=5, 'full dispensing updates stock');
select denied($q$select dcp_adjust_batch(id, -50, 'damaged') from dcp_batches where batch_no='B1'$q$, 'stock cannot go below zero');

-- laboratory
set test.uid = '00000000-0000-0000-0000-000000000009';
insert into dcp_lab_tests (org_id, name, ref_low, ref_high) values (:A, 'Glucose', 3.9, 5.6);
set test.uid = '00000000-0000-0000-0000-000000000001';
insert into dcp_lab_orders (org_id, patient_id, test_id) select :A, :PA, id from dcp_lab_tests;
set test.uid = '00000000-0000-0000-0000-000000000009';
select denied($q$select dcp_lab_advance(id, 'released') from dcp_lab_orders$q$, 'steps cannot be skipped');
select dcp_lab_advance(id, 'accepted') from dcp_lab_orders;
select dcp_lab_advance(id, 'sample_collected') from dcp_lab_orders;
select dcp_lab_advance(id, 'processing') from dcp_lab_orders;
select denied($q$select dcp_lab_advance(id, 'results_entered', '') from dcp_lab_orders$q$, 'empty result refused');
select dcp_lab_advance(id, 'results_entered', '9.1') from dcp_lab_orders;
select ok((select abnormal from dcp_lab_orders), 'abnormal result flagged');
select denied($q$select dcp_lab_advance(id, 'verified') from dcp_lab_orders$q$, 'enterer cannot verify own result');
set test.uid = '00000000-0000-0000-0000-000000000001';
select dcp_lab_advance(id, 'verified') from dcp_lab_orders;
select dcp_lab_advance(id, 'released') from dcp_lab_orders;
select ok((select status='released' and released_at is not null from dcp_lab_orders), 'doctor verifies and releases');
select denied($q$select dcp_lab_advance(id, 'cancelled') from dcp_lab_orders$q$, 'released result cannot be cancelled');

-- inventory
set test.uid = '00000000-0000-0000-0000-000000000007';
insert into dcp_items (org_id, name, category) values (:A, 'Gloves', 'consumable');
select dcp_move_item(id, 100, 'purchase') from dcp_items;
set test.uid = '00000000-0000-0000-0000-000000000002';
select dcp_move_item(id, -10, 'usage') from dcp_items;
select ok((select quantity from dcp_items) = 90, 'nurse records usage');
select denied($q$select dcp_move_item(id, 50, 'purchase') from dcp_items$q$, 'nurse cannot record a purchase');
select denied($q$select dcp_move_item(id, 500, 'usage') from dcp_items$q$, 'usage cannot add stock');
set test.uid = '00000000-0000-0000-0000-000000000003';
select ok((select count(*) from dcp_items) + (select count(*) from dcp_lab_orders) + (select count(*) from dcp_prescriptions) = 0, 'receptionist sees none of these');
select ok(not dcp_can('a0000000-0000-0000-0000-000000000000', 'nonsense'), 'unknown action denied');
set test.uid = '00000000-0000-0000-0000-000000000007';
select ok(not dcp_can('a0000000-0000-0000-0000-000000000000', 'nonsense'), 'unknown action denied for owner too');
reset role; set role anon; set test.uid = '';
select denied($q$select * from dcp_prescriptions$q$, 'signed-out visitor cannot read prescriptions');
