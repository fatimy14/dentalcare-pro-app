#!/usr/bin/env bash
# Runs the EMR migration and its security tests on a throwaway local PostgreSQL (no Supabase needed).
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
bin=${PGBIN:-/usr/lib/postgresql/16/bin}
dir=$(mktemp -d); chmod 755 "$dir"
as() { if [ "$(id -u)" = 0 ]; then su postgres -c "$*"; else bash -c "$*"; fi; }
[ "$(id -u)" = 0 ] && chown postgres "$dir"
as "$bin/initdb -D $dir/data -U postgres >/dev/null"
as "$bin/pg_ctl -D $dir/data -o '-k $dir -p 54329 -h \"\"' -l $dir/log start >/dev/null"
trap 'as "$bin/pg_ctl -D $dir/data stop >/dev/null"; rm -rf "$dir"' EXIT
cat "$here/stub.sql" "$here"/../migrations/*.sql "$here/emr_test.sql" "$here/modules_test.sql" "$here/insurance_test.sql" "$here/notifications_test.sql" "$here/branches_test.sql" |
  psql -X -q -v ON_ERROR_STOP=1 -h "$dir" -p 54329 -U postgres -d postgres
