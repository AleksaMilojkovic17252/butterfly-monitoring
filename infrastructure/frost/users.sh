#!/usr/bin/env bash
# FROST-Server's two users (T115, D-123). The compose service `frost-users` runs this on every `up`, after
# FROST is healthy and before nginx starts. FROST_ADMIN_USER gets every role (Django and /sta/ write with
# it), FROST_SIM_USER may only create (the sensor simulator). Every other FROST user is deleted, among
# them admin, read and write, which FROST makes with their names as passwords. Safe to run again.
#
#   bash infrastructure/frost/users.sh check   only checks the four variables (scripts/restore.sh)
#
# Reaches the `frost` database through PGHOST, PGDATABASE, PGUSER and PGPASSWORD (FROST's own role).
set -euo pipefail

fail() {
  echo "$1" >&2
  exit 1
}

for name in FROST_ADMIN_USER FROST_ADMIN_PASSWORD FROST_SIM_USER FROST_SIM_PASSWORD; do
  value=${!name:-}
  [ -n "$value" ] || fail "Set $name in .env first (see .env.example)."
  [ "$value" != change-me ] || fail "$name is still the placeholder; use openssl rand -hex 24."
done
for value in "$FROST_ADMIN_USER" "$FROST_SIM_USER"; do
  [ "${#value}" -le 25 ] || fail "A FROST user name has at most 25 characters."
  [[ $value != *:* ]] || fail "A FROST user name cannot hold a colon."
done
[ "${#FROST_ADMIN_PASSWORD}" -le 128 ] && [ "${#FROST_SIM_PASSWORD}" -le 128 ] ||
  fail "A FROST password has at most 128 characters."
[ "$FROST_ADMIN_USER" != "$FROST_SIM_USER" ] || fail "FROST_ADMIN_USER and FROST_SIM_USER must differ."

if [ "${1:-}" = check ]; then
  exit 0
fi

# FROST creates its user tables, with the default users, at the first request that carries a login. The
# image has no curl, so the request goes through bash's /dev/tcp.
exec 3<>/dev/tcp/frost/8080
printf '%s\r\n' 'GET /FROST-Server/v1.1/Things?$top=1 HTTP/1.1' 'Host: frost:8080' \
  "Authorization: Basic $(printf 'setup:setup' | base64)" 'Connection: close' '' >&3
read -r -t 60 status <&3 || fail "FROST did not answer."
exec 3<&-
[[ $status == *" 200"* ]] || fail "FROST answered the first request with: $status"

# The :'name' values are psql variables, quoted by psql.
psql -q -v ON_ERROR_STOP=1 \
  -v admin_user="$FROST_ADMIN_USER" -v admin_password="$FROST_ADMIN_PASSWORD" \
  -v sim_user="$FROST_SIM_USER" -v sim_password="$FROST_SIM_PASSWORD" <<'SQL'
SET client_min_messages = warning;
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgcrypto;
-- Their roles go with them (ON DELETE CASCADE).
DELETE FROM "USERS" WHERE "USER_NAME" NOT IN (:'admin_user', :'sim_user');
INSERT INTO "USERS" ("USER_NAME", "USER_PASS") VALUES
    (:'admin_user', crypt(:'admin_password', gen_salt('bf', 12))),
    (:'sim_user', crypt(:'sim_password', gen_salt('bf', 12)))
ON CONFLICT ("USER_NAME") DO UPDATE SET "USER_PASS" = excluded."USER_PASS";
DELETE FROM "USER_ROLES";
INSERT INTO "USER_ROLES" ("USER_NAME", "ROLE_NAME")
    SELECT :'admin_user', unnest(ARRAY['read', 'create', 'update', 'delete', 'admin']);
INSERT INTO "USER_ROLES" ("USER_NAME", "ROLE_NAME") VALUES (:'sim_user', 'create');
COMMIT;
SELECT "USER_NAME" AS user, string_agg("ROLE_NAME", ', ' ORDER BY "ROLE_NAME") AS roles
FROM "USER_ROLES" GROUP BY 1 ORDER BY 1;
SQL

echo "FROST users are ready."
