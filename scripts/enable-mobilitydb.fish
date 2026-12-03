#!/usr/bin/env fish
# Enable the MobilityDB extension in the app's database on an existing volume. Safe to run again.
#
#   scripts/enable-mobilitydb.fish
#
# For volumes created before T088 (a fresh volume gets it from infrastructure/db-init/03-mobilitydb.sh).
# Run it before `manage.py migrate`: the extension needs a superuser, which django_app is not.

set -l root (path resolve (status dirname)/..)
cd $root; or exit 1

test -f .env; or begin
    echo "No .env found in $root" >&2
    exit 1
end

function dc
    docker compose --project-directory . \
        -f infrastructure/compose.yaml -f infrastructure/compose.dev.yaml $argv
end

dc up -d --wait db; or exit 1

# The superuser and database come from the container's environment, so this script never reads .env.
dc exec -T db sh -c 'psql -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d "$POSTGRES_DB" \
    -c "CREATE EXTENSION IF NOT EXISTS mobilitydb CASCADE" \
    -c "SELECT mobilitydb_full_version()"'; or exit 1
echo "MobilityDB is enabled."
