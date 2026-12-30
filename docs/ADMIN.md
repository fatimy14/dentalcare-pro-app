# Administration and deployment

## Deploy
Pushing to `main` builds and publishes to GitHub Pages (`.github/workflows/deploy.yml`). Pushing to `claude/**` only checks the build.

## Database
Supabase. Apply `supabase/migrations/` in file-name order, once each, on a new project. Never re-run `202612270000_base.sql` on a database with data. Security tests: `bash supabase/tests/run.sh` (local PostgreSQL 16).

Only the publishable key belongs in the front end. Never commit a service-role key or a password.

## Supabase settings
- Authentication → URL configuration: set the Site URL and redirect URL to the published address.
- Keep email confirmation on. Set up custom SMTP before real users and patients sign up.

## Super Admin
There is no way to create one from the app. In the SQL Editor:
`insert into platform_admins (user_id) select id from auth.users where email = 'YOUR-EMAIL';`
Turn on two-step sign-in for that account. The page shows clinic names, plans and counts only. Every activation and ending is recorded in `platform_log`.

## Backups
The free Supabase plan has no downloadable automatic backups. Before real patient data: move to a paid plan or take regular `pg_dump` exports, and include the `clinical-files` bucket, which a database dump does not contain. Test a restore.

## If someone loses their authenticator
Supabase → Authentication → Users → the user → remove the MFA factor. Confirm the person's identity first.

## Legal
No HIPAA, GDPR or NDPA compliance is claimed. Get local advice before storing real patient data.
