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
