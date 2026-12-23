#!/usr/bin/env bash
# Usage: DATABASE_URL=... backup/dump.sh OUT_DIR
# Every file is read from one snapshot, so they agree with each other.
# Prints no names, counts or connection details: the run log is public.
set -euo pipefail
OUT=$1
HERE=$(cd "$(dirname "$0")" && pwd)
PSQL=${PSQL:-psql}
PG_DUMP=${PG_DUMP:-pg_dump}
export PGOPTIONS=''
mkdir -p "$OUT"
q=("$PSQL" "$DATABASE_URL" -XqAt -v ON_ERROR_STOP=1)

# Holds the snapshot open until this script ends.
coproc HOLD { "${q[@]}"; }
HOLD_IN=${HOLD[1]}
echo "SET idle_in_transaction_session_timeout = 0; BEGIN ISOLATION LEVEL REPEATABLE READ; SELECT pg_export_snapshot();" >&"$HOLD_IN"
read -r -t 60 SNAPSHOT <&"${HOLD[0]}"
[[ $SNAPSHOT =~ ^[0-9A-F]+-[0-9A-F]+-[0-9]+$ ]] || { echo "::error::no snapshot"; exit 1; }

at_snapshot() { # FILE: runs a query file inside the snapshot
  { echo "SET statement_timeout = 0; BEGIN ISOLATION LEVEL REPEATABLE READ; SET TRANSACTION SNAPSHOT '$SNAPSHOT'; SET LOCAL search_path = '';"
    cat "$1"; } | "${q[@]}"
}

# A new schema of ours would be missing from the dump without a word.
UNKNOWN=$("${q[@]}" -c "SELECT count(*) FROM pg_namespace WHERE nspowner = 'postgres'::regrole AND nspname NOT IN ('extensions', 'supabase_migrations') AND nspname !~ '^pg_'")
[ "$UNKNOWN" = 0 ] || { echo "::error::a schema is not covered by this backup"; exit 1; }

at_snapshot "$HERE/prelude.sql" > "$OUT/1-prelude.sql"
"$PG_DUMP" --dbname="$DATABASE_URL" --snapshot="$SNAPSHOT" --no-owner \
  --schema=public --schema=supabase_migrations > "$OUT/raw.sql"
tail -n 20 "$OUT/raw.sql" | grep -q 'PostgreSQL database dump complete' || { echo "::error::the dump was cut short"; exit 1; }
python3 "$HERE/split.py" "$OUT/2-main.sql" "$OUT/5-webhooks.sql" < "$OUT/raw.sql"
rm "$OUT/raw.sql"
at_snapshot "$HERE/platform.sql" > "$OUT/3-platform.sql"
at_snapshot "$HERE/cron.sql" > "$OUT/4-cron.sql"
at_snapshot "$HERE/manifest.sql" > "$OUT/manifest.txt"

[ "$(grep -c '^webhook|' "$OUT/manifest.txt")" = "$(wc -l < "$OUT/5-webhooks.sql" | tr -d ' ')" ] || { echo "::error::webhook triggers were lost in the split"; exit 1; }
[ "$(wc -c < "$OUT/2-main.sql")" -gt 1000000 ] || { echo "::error::the dump is too small"; exit 1; }
echo "ROLLBACK;" >&"$HOLD_IN"
echo "Dump complete"
