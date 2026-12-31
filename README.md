# DentalCare Pro frontend starter

Responsive React + Vite starter for the DentalCare Pro clinic application.

## Setup

1. Install Node.js (LTS) on a computer.
2. Copy `.env.example` to `.env`.
3. Add the Supabase Project URL and **publishable/anon key** to `.env`.
4. Run:

```bash
npm install
npm run dev
```

## Current scope

- Supabase email/password sign-in and sign-up UI
- Auth session handling and sign-out
- Responsive clinic dashboard shell
- Navigation placeholders for Patients, Appointments, Dental Chart, Treatment Plans, Staff, and Settings

Modules connect to Supabase (run schema.sql first). Never put a service-role or secret key in this frontend.

## Medical records (EMR)

Database: `supabase/migrations/202612280001_emr.sql`. It only adds new `dcp_*` tables and functions.

1. Take a backup, then apply it to a test or branch database first.
2. Test locally (PostgreSQL 16, no Supabase needed): `bash supabase/tests/run.sh`
3. The app shows **Medical Records** only after the migration is applied.

Role access (edit `dcp_can`): owner and doctor record and sign consultations; nurse records history and vital signs;
clinical assistant records vital signs; owner and org admin can read the audit log.

Not yet included: document and X-ray uploads, certificates and referral letters, PDF export, access (read) logging.

The migrations for the earlier tables are not in this repository; they still need to be exported from the live database.

## Pharmacy, laboratory and inventory

Apply `supabase/migrations/202612280002_pharmacy_lab_inventory.sql` after the records migration.
Each page stays hidden until then. `bash supabase/tests/run.sh` runs all database tests.

- Pharmacy: owner and pharmacist manage stock and dispense; owner and doctor prescribe. Expired batches cannot be dispensed.
- Laboratory: owner and doctor request; lab staff process; a second person (or the owner) verifies before release.
- Inventory: owner, org admin and clinic manager manage; nurses and clinical assistants record usage.

Not yet included: links between prescriptions/tests and consultations or invoices, pharmacy and laboratory reports,
file attachments, purchase orders, expiry alerts for medicines ahead of the expiry date, notifications.

## Insurance and reports

Apply `supabase/migrations/202612290003_insurance.sql` after the other two. Owner, org admin and accountant manage claims;
receptionists add patient policies. The database splits each claim between insurer and patient.
Claims are recorded manually; there is no electronic link to insurers, and claims are not yet linked to invoices.

Reports now include a monthly summary and CSV downloads (latest 1,000 rows, same access rules as each page).

## Notifications

Apply `supabase/migrations/202612290004_notifications.sql` after the other three. Database triggers write staff notifications
(lab request, lab result, prescription, low stock). They contain no patient details. Email, SMS and WhatsApp are not included.

## Branches

Apply `supabase/migrations/202612290005_branches.sql` after the other four. Owner, org admin and clinic manager manage branches
and staff; receptionists can also move patients. Branches do not restrict record access: that is still by role across the organisation.
No plan limit on the number of branches is enforced.

## New database (29 December 2026)

This branch points at the Supabase project `fjzuywfqowundjesggts`, built from `supabase/migrations/` (base schema first).
`main` still points at the previous project. Data is not copied between them.
Before real users: set the Site URL and redirect URL under Authentication, set up your own SMTP for sign-up emails,
and check the role permissions in the base migration.
To turn on a paid plan for a clinic (SQL Editor):
`update organizations set subscription_status='active', current_period_end=now()+interval '1 month', plan_id=(select id from plans where code='clinic') where id='CLINIC-ID';`

## Patient portal (`202612290008_portal.sql`)
Staff with access to patient records create a one-time invitation link (7 days) for a patient's email. The patient signs up with that email, confirms it, and sees their own appointments, invoices, released lab results and prescriptions, can request an appointment and exchange messages. Patients have no table access; they only call the `portal_*` functions. Email confirmation must stay enabled in Supabase.

## Operations (`202612300001_operations.sql`)
A doctor on each appointment (with a monthly report by doctor), one-click invoices for dispensed medicines and released lab tests (each billed once), and purchase orders for supplies that add stock when received.

## Patient files and two-step sign-in (`202612300002_files.sql`, `202612300003_mfa.sql`)
JPG, PNG, WEBP and PDF files up to 10 MB go to the private `clinical-files` bucket; viewing links expire after 60 seconds; the app cannot delete them. DICOM is not supported. Any user can turn on an authenticator app under My Profile; the database then refuses clinic access to a password-only session. If someone loses their phone, delete their factor in Supabase (Authentication → Users).

## Chat (`202612300005_chat.sql`)
Clinic and patient exchange text, photos and voice messages. Screens check for new messages every few seconds and sound an alert while the app is open (no push alerts when it is closed). Files are in the private `chat-media` bucket (5 MB).

## Account deletion and Play Store (`202612300006_account_deletion.sql`)
`delete_my_account()` removes the caller's sign-in and personal details and ends their clinic access; clinic records stay with the clinic. The only owner of a clinic cannot delete until the clinic is closed or handed over. Public pages for store listings: `privacy.html` and `delete-account.html`. Keep `privacy.html` in step with `src/legal.jsx`. Inside the Android app (TWA) plan prices and subscribe buttons are hidden.

## Portal self-service (`202612310001_portal_selfservice.sql`)
Patients see treatment plans and payment receipts, and can ask to move or cancel an appointment; the clinic accepts or declines.
