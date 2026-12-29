#!/usr/bin/env bash
# Says whether a name was reported in a group Khatma since the last check that read the database.
# Writes new=true|false to $GITHUB_OUTPUT. This repository and its logs are PUBLIC: no name, reason,
# count or database message is ever printed; the reports are read in the Neon console
# (docs/moderation.md of the private repository).
#   DATABASE_URL   the group server's database
#   SINCE          ISO time of the last successful check (empty: every report kept, 180 days)
set -uo pipefail
[ -n "${DATABASE_URL:-}" ] || { echo "::error::WIRDI_DATABASE_URL_DIRECT is missing"; exit 1; }
SINCE=${SINCE:-1970-01-01T00:00:00Z}
[[ $SINCE =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9:]{8}Z$ ]] || { echo "::error::Unreadable date of the last check"; exit 1; }
export PGCONNECT_TIMEOUT=20
for try in 1 2 3; do
  answer=$(psql "$DATABASE_URL" -X -qtA -v ON_ERROR_STOP=1 \
    -c "select exists (select 1 from reports where at >= '$SINCE'::timestamptz)" 2>/dev/null) || answer=
  case $answer in
    t) echo "new=true" >> "$GITHUB_OUTPUT"; echo "Database read since $SINCE"; exit 0 ;;
    f) echo "new=false" >> "$GITHUB_OUTPUT"; echo "Database read since $SINCE"; exit 0 ;;
  esac
  [ "$try" = 3 ] || sleep "${RETRY_SECONDS:-20}"
done
echo "::error::The reports could not be read (database unreachable or changed). This does not mean there is a new report."
exit 1
