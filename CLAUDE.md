# CLAUDE.md

Butterfly monitoring: an offline-first Android app plus a Django/PostGIS server for standardised
butterfly transect surveys (Pollard walks). Researchers record visits, GPS routes, butterflies,
plants and habitat in the field without a connection, then sync to the server. Admins validate,
resolve conflicts, lock visits and export. Data is published through OGC API – Features (pygeoapi).
Master's thesis, solo developer. **Phase 1** (thesis Part 1) is due February 2027; **Phase 2**
(SensorThings, EDR, Moving Features + MobilityDB) comes after.

More: [docs/PROJECT_OUTLINE.md](docs/PROJECT_OUTLINE.md) · [docs/CONVENTIONS.md](docs/CONVENTIONS.md) ·
[docs/TICKETS.md](docs/TICKETS.md) (status) · [docs/TICKET_DETAILS.md](docs/TICKET_DETAILS.md) (full ticket text) · [docs/DECISIONS.md](docs/DECISIONS.md) ·
full original spec: [docs/reference/development-plan.md](docs/reference/development-plan.md) (body mostly Serbian).

## Stack and architecture

- **Mobile** (`mobile/`): Flutter, Android only. Riverpod, go_router, dio, Drift (SQLite), flutter_map, geolocator (foreground service).
- **Backend** (`backend/`): Python 3.12, Django 5.2 LTS + GeoDjango, DRF, simplejwt, drf-spectacular, django-simple-history, django-storages (S3).
- **Data**: PostgreSQL 17 + PostGIS 3.5, image `mobilitydb/mobilitydb:17-3.5-1.3` (MobilityDB enabled since T088, D-134). Photos in MinIO, reached only through Django.
- **OGC**: pygeoapi 0.24.x, read-only, reads views in schema `geo` as role `pygeoapi_ro`.
- **Runtime**: everything runs in Docker Compose on the developer's laptop behind nginx `:8080`; the phone reaches it over Tailscale (HTTPS) or USB (`adb reverse tcp:8080 tcp:8080`). Diagram: CONVENTIONS.md A.3.
- **Writes** from the app go through `POST /api/v1/sync/push`; REST viewsets share the same service functions.

Key directories (T002 created the layout; app code arrives with T003 and T006):

| Path | What |
|---|---|
| `backend/` | Django project: `config/` (settings, urls, wsgi) and `apps/<name>/` for `core accounts projects catalogues transects surveys observations resources mobility mfapi sync validation exports environment reports`. Import as `apps.<name>`; the app label stays `<name>` (so `accounts.User`, table names and migrations are unaffected) |
| `mobile/` | Flutter app: `lib/core/` (config, http, db, location), `lib/features/<feature>/{data,domain,ui}`, `drift_schemas/` |
| `pygeoapi/` | `config/` (pygeoapi configuration), `data/` (the placeholder weather grid, T083) |
| `data/edr/` | the files pygeoapi's grid collections read: the weather grid (`sensorsim export-grid`, T083) and the ECMWF forecast (`fetch_weather_forecast`, T117); gitignored |
| `infrastructure/` | `compose.yaml`, `compose.dev.yaml`, `nginx/`, `db-init/`, `frost/` (FROST's users, T115) |
| `scripts/` | backup/restore (T010) |
| `simulator/` | `simweather` (T071), shared with `sensorsim/`, the sensor data simulator (T079, its own image), and `plot_week.py` |
| `docs/` | requirements, architecture, setup, evaluation notes |

**Per-folder guides:** [backend/CLAUDE.md](backend/CLAUDE.md) (Django commands, models, migrations,
`geo` views) and [mobile/CLAUDE.md](mobile/CLAUDE.md) (Flutter commands, Riverpod, Drift, the review
handoff). Read the one for the side a ticket touches before planning it.

## Commands

No automated tests and no CI for now (DECISIONS.md D-021). Checks are lint, format and a manual run.
Backend and mobile commands are in the per-folder guides; update them in the same commit when a
command changes.

The developer's shell is **fish**. Claude can run docker commands itself; any command Claude hands to the
developer to run must be in fish syntax. The lines below are bash-style for readability; in fish write
`set DC docker compose --project-directory . -f infrastructure/compose.yaml -f infrastructure/compose.dev.yaml`
and use `(id -u)` instead of `$(id -u)`.

```bash
# Stack (T002). Backend commands run inside the django container (D-022).
DC="docker compose --project-directory . -f infrastructure/compose.yaml -f infrastructure/compose.dev.yaml"
$DC up -d --build                                  # dev: source mounted, runserver, DEBUG
$DC ps
$DC logs -f django

# Backup and restore (T010; restore deletes current data). See docs/setup/backup.md.
scripts/backup.sh <target-dir>
scripts/restore.sh <backup-dir>

# MinIO user for Django (T049; docs/setup/minio.md). Rerun after a fresh volume; restore.sh does it.
scripts/minio-setup.sh

# FROST's database and role on a volume older than T077 (fresh volumes get them from db-init). Rerun after
# changing FROST_DB_PASSWORD, then `$DC up -d`.
scripts/create-frost-db.fish

# MobilityDB on a volume older than T088 (fresh volumes get it from db-init): needs a superuser, so run it before
# `migrate`. Then `manage.py rebuild_trajectories` once (backend/CLAUDE.md). D-134.
scripts/enable-mobilitydb.fish

# FROST's two users (T115, D-123; docs/setup/mqtt.md): needs FROST_ADMIN_* and FROST_SIM_* in .env. Every `up` writes
# them (service `frost-users`; nginx waits for it), also after a change. The script is for a `frost` database made
# anew under a running stack.
scripts/frost-users.fish

# Simulated season (T071, D-109; docs/setup/simulation.md). Dev only; same project and seed again changes nothing.
$DC exec -u $(id -u) -e HOME=/tmp django python manage.py simulate_season --project <uuid> --seed 42 [--direct] [--planted-effects]

# Sensor values in FROST (T079, D-120; docs/setup/sensor-simulator.md). Needs SIMULATOR_API_TOKEN and SIMULATOR_PROJECT
# in .env and registered stations. Rerun skips the times already there. OGC_AUTH as for ogc-smoke.sh below.
$DC run --rm --build sensor-sim simulate --from 2026-05-01 --to 2026-08-31   # backfill
$DC --profile live up -d --build sensor-sim        # live: a value per Datastream every 10 min; `stop sensor-sim` ends it
OGC_AUTH='Token <key>' evaluation/.venv/bin/python simulator/plot_week.py --project <uuid>   # evaluation/simulator/*.png

# Grid of the `weather-grid` EDR collection (T083, D-127; docs/setup/edr.md). Same .env as above, no FROST user.
# pygeoapi reads it on the next request; a range other than May–August needs its config's temporal extent changed.
$DC run --rm --build -u $(id -u) sensor-sim export-grid --resolution 250m --from 2026-05-01 --to 2026-08-31 --out /data/weather_grid.nc

# Station snapshots for finished visits (T081, D-121): fetched on completion; this fills the gaps or fetches again.
$DC exec -u $(id -u) -e HOME=/tmp django python manage.py fetch_sta_snapshots --missing [--project <uuid>]   # or --visit <uuid>; --at-observation

# EDR snapshots for finished visits (T084, D-128; docs/setup/edr.md): `edr` rows from `weather-grid`, fetched on completion;
# this fills the gaps or fetches again. Needs the exported grid. Comparison: evaluation/edr/ (SQL to CSV, then the notebook).
$DC exec -u $(id -u) -e HOME=/tmp django python manage.py fetch_edr_snapshots --missing [--project <uuid>]   # or --visit <uuid>
evaluation/.venv/bin/jupyter nbconvert --to notebook --execute --inplace evaluation/edr/manual-sta-edr.ipynb

# Real ECMWF forecast for one project's area (T117, D-130; docs/setup/weather-forecast.md, with a systemd timer). About
# 50 MB per run; a failed run leaves the previous file.
$DC exec -u $(id -u) -e HOME=/tmp django python manage.py fetch_weather_forecast --project <uuid>

# OGC collections, filters and paging (T068). OGC_AUTH is an admin credential (T069; docs/setup/ogc-access.md)
OGC_AUTH='Token <key>' scripts/ogc-smoke.sh [base-url]

# EDR queries of `weather-stations`, `weather-grid` (T083) and `weather-forecast` (T117); needs the May–August backfill, the
# export above and a forecast fetched in the last day
OGC_AUTH='Token <key>' scripts/edr-smoke.sh [base-url]

# Moving Features viewer (T094; evaluation/mf-viewer/README.md): React + Leaflet (TypeScript) on Vite's dev server, which adds
# OGC_AUTH to /api/v1/mf/. Needs Node; `npm install` once, in evaluation/mf-viewer;
# `npm run typecheck` there checks the types.
OGC_AUTH='Token <key>' npm --prefix evaluation/mf-viewer run dev

# OGC CITE conformance run (T070, D-113; evaluation/interop/README.md). Profile `test`: second pygeoapi + TEAM Engine, not started by a plain `up`.
$DC --profile test up -d pygeoapi-cite ets-features   # then the REST call in evaluation/interop/README.md; stop both afterwards
# EDR and SensorThings suites (T095, D-140): ets-edr, and ets-sta on frost-cite at level 1 only (higher levels write and delete)
$DC --profile test up -d pygeoapi-cite ets-edr frost-cite ets-sta   # REST calls in evaluation/interop/README.md, Part 2

# Part 2 clients (T095): notebook, then p50/p95; both read ~/.ogc-header. QGIS steps: evaluation/interop/QGIS-PART2.md
evaluation/.venv/bin/python evaluation/interop/timing.py
```

## Code style and conventions

Full rules: [docs/CONVENTIONS.md](docs/CONVENTIONS.md); the most-missed ones per side are in the
per-folder guides. Across both:

- UUID primary keys, client-generated; the server never re-keys. Soft delete only for synced rows.
- Column names match between server and phone (snake_case SQL, camelCase in Dart).
- Times: UTC `timestamptz` on the server, UTC on the phone, local time only in the UI.
- Python: `ruff format` + `ruff check`, line length 100 (`backend/pyproject.toml`). Dart: `dart format` defaults, `flutter_lints`, `flutter analyze` clean.
- Android package id: `rs.amilojkovic.butterfly`.

## How to work a ticket

Use `/next-ticket` (or `/next-ticket T0xx`), then `/finish-ticket`. By hand:

1. **Read** the ticket's section in [docs/TICKET_DETAILS.md](docs/TICKET_DETAILS.md) (search `### T0xx ·`), its row in [docs/TICKETS.md](docs/TICKETS.md), and the conventions it cites. Every ticket in "Depends on" must be `done` or `dropped`; if not, stop and say so.
2. **Branch** `t0xx-short-slug` from `main`, and set the ticket's status to `in progress` in TICKETS.md.
3. **Plan** in 5–10 lines: files to touch, migrations, and how each acceptance criterion will be shown working. Show it before writing code.
4. **Implement** the smallest change that meets the acceptance criteria. **Skip criteria that only ask for automated tests or CI** (D-021); say which ones you skipped.
5. **Check**: format and lint what you touched, `makemigrations --check`, and bring the stack or app up to confirm the feature works by hand. Give the user the steps to see it.
6. **Commit** on the branch as `T0xx: <imperative summary>`. The final commit message includes `Closes #<issue>` (issue = nnn + 17), so GitHub closes the issue when it reaches `main`.
7. **Record**: set the status to `done` in TICKETS.md, add a `docs/DECISIONS.md` entry for any design choice a later session would need, and write down `VERIFY` results where the ticket says.
8. **Merge** into `main` with the user's OK (`git merge --ff-only` or a merge commit); pushing is the user's call.

## Flutter work: Claude writes, the developer reviews

The developer is learning Flutter. Claude may implement mobile tickets, but after implementing it
**stops and hands over for review**, and commits only after the developer's edits. How to write
the code and the handoff: [mobile/CLAUDE.md](mobile/CLAUDE.md).

- Mobile tickets are picked and built like any other: `/next-ticket` never skips one for being
  Flutter. Statuses follow the normal flow, but `done` and the commit wait for the developer's review.

## Definition of done

- Every acceptance criterion is met, skipped as a test/CI item, or deferred with the user's agreement (noted in TICKETS.md under the ticket).
- Code is formatted and lint-clean; `makemigrations --check` is clean; `flutter analyze` is clean.
- The feature has been run once by hand (stack up, app on the phone or emulator) and the user has the steps to demo it.
- Drift schema changes have a committed snapshot and migration; Django migrations are committed.
- Docs the ticket asks for exist; the Commands sections (here, `backend/`, `mobile/`) are updated if a command changed.
- TICKETS.md status is `done`. No TODO left in code without a ticket ID.

## Do not

- Do not add tests, test frameworks or CI unless the user asks (D-021).
- Do not add, upgrade or remove a dependency (pip, pub, Docker image tag) without asking. Pins come from CONVENTIONS.md A.4.
- Do not work on a ticket whose dependencies are not `done`/`dropped`, or on Phase 2 before Phase 1 is done (`deferred` tickets do not count; study tickets T076/T082/T086 excepted).
- Do not widen a ticket: anything outside its acceptance criteria is a question to the user.
- Do not use removed features (CONVENTIONS.md A.1), OGC write/transactions, presigned MinIO URLs, Celery/workers, iOS code, or a custom permission framework.
- Do not set `security_invoker` on `geo` views or grant `pygeoapi_ro` anything on `public`.
- Do not edit applied migrations; add a new one. Do not edit `docs/reference/` or `docs/TICKET_DETAILS.md`.
- Do not read, print or commit `.env` or secrets. Do not run `docker compose down -v` (deletes data), force-push or push without asking.
