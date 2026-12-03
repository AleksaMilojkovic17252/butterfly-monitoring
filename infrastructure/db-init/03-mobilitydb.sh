#!/bin/sh
# MobilityDB for the trajectory tables (T088, D-134). docker-entrypoint-initdb.d runs this once, when
# the pgdata volume is first created. The extension is not "trusted", so only a superuser can create
# it, not django_app; the Django migration's CREATE EXTENSION IF NOT EXISTS then does nothing.
# For a volume created before T088 run scripts/enable-mobilitydb.fish.
set -e

psql -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname "$POSTGRES_DB" <<'SQL'
CREATE EXTENSION IF NOT EXISTS mobilitydb CASCADE;
SQL
