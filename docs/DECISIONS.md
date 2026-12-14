# Decisions

Running log of architectural and scope decisions. Newest at the bottom. Future sessions: read this
before changing anything structural, and add an entry when you make a choice a later session would
otherwise have to rediscover or might undo.

Format:

```
## D-NNN · Title
Date · Status (accepted / superseded by D-NNN) · Tickets
Decision. Why. Consequences.
```

Entries D-001 to D-020 record decisions made while planning (feature reviews and ticket writing,
October 2026) before any code existed.

---

## D-001 · Django instead of Flask
2026-10 · accepted · T003
The outline's first version assumed Flask. The backend is Django 5.2 LTS with GeoDjango and DRF:
the admin replaces a separate admin UI, and 5.2 is supported until April 2028.

## D-002 · Two roles via Django groups
2026-10 · accepted · T013, T014
`researcher` (app only, `is_staff = False`) and `admin` (app + Django admin, all projects). No role
field on the user and no custom permission framework. The outline's coordinator and validator roles
are folded into `admin`. Admins create projects and add members.

## D-003 · Admin-only operations live in Django admin
2026-10 · accepted · T028, T043, T057, T064
Validation, conflict resolution, visit lock/unlock and export are done in Django admin. The outline's
validation, conflict-resolution and lock API endpoints are dropped; the app only shows its own
conflicts. The API still rejects edits to a locked visit (T042).

## D-004 · Schemas: `public` for Django, `geo` for views only
2026-10 · accepted · T004, T067
One database `butterfly`. Django uses `public`; history tables sit next to their models. Schema `geo`
holds views created by migrations, readable by `pygeoapi_ro` only. The outline's `app`, `audit`,
`sensorthings` schemas are not used; `mobility` only if T087 needs it. FROST gets its own database
`frost`. Views must not set `security_invoker`.

## D-005 · Sync cursor from a trigger-assigned `server_version`
2026-10 · accepted · T005, T025
A global sequence assigned by a `BEFORE INSERT OR UPDATE` trigger, with a transaction advisory lock
so versions commit in order. Catches every write path including `QuerySet.update()`. Serialises
writers, which is fine at thesis scale and is a documented limitation.

## D-006 · Client-generated UUIDs, soft deletes
2026-10 · accepted · T005, T026
The phone generates UUID v4 keys and the server never re-keys. Synced rows are soft-deleted
(`deleted_at`) so deletions propagate on pull.

## D-007 · No blind last-write-wins
2026-10 · accepted · T027, T028
Conflicting edits are detected per field; unresolved ones become `SyncConflict` rows resolved by an
admin (outline §12.4).

## D-008 · Enums as `TextChoices` + CHECK constraint
2026-10 · accepted · all model tickets
Not native PostgreSQL `ENUM`: `makemigrations` regenerates CHECK constraints, while enum changes need
hand-written migrations.

## D-009 · Audit with django-simple-history
2026-10 · accepted · T018
Over django-auditlog: full row snapshots, built-in change reason (needed for lock/unlock and
validation), admin history views. Revert is disabled because it would bypass sync versioning. Bulk
`update()` on audited models is not allowed. `survey_track_point` is not audited.

## D-010 · pygeoapi read-only and admin-only
2026-10 · accepted · T068, T069
No OGC transactions (F42 removed): writes would bypass validation, audit, locking and sync. Access
through nginx `auth_request` to Django, accepting a Bearer JWT or HTTP Basic (for QGIS, R, Python).

## D-011 · nginx, not Traefik
2026-10 · accepted · T002
Static routing (four paths) and a built-in `auth_request` module; Traefik's discovery adds nothing.

## D-012 · Laptop hosting, reached over Tailscale
2026-10 · accepted · T002, T009
No VPS or CD. The phone reaches the laptop through `tailscale serve` (real TLS certificate) or USB
with `adb reverse`. The dev flavour allows cleartext to `localhost` only.

## D-013 · Photos go through Django
2026-10 · accepted · T049, T050
No presigned MinIO URLs: they are signed for one hostname, which breaks when the phone sees the laptop
under a different address. The last official MinIO image is pinned; any S3-compatible store can
replace it via django-storages settings.

## D-014 · No Celery or worker service
2026-10 · accepted · T003
Exports and thumbnails run synchronously at thesis data volumes.

## D-015 · Android only
2026-10 · accepted · T006, T037
Background GPS is an Android foreground service. No iOS work.

## D-016 · Database image includes MobilityDB from day one
2026-10 · accepted · T002, T088
`mobilitydb/mobilitydb:17-3.5-1.3` behaves as plain PostGIS until Phase 2 runs
`CREATE EXTENSION mobilitydb`, so no image swap or data migration later.

## D-017 · MobilityDB is the Phase 2 target
2026-10 · accepted · T087, T088
It lines up with the AIST `pygeoapi-mf-api` fork. T087 is a research and design spike; plain PostGIS
and MF-shaped DRF endpoints are the fallback.

## D-018 · Simulated data instead of real sensors and a live pilot
2026-10 · accepted · T071, T079
No real microclimate stations; a simulator feeds FROST in Phase 2. The field season is over, so
Phase 1 evaluation runs on simulated field days plus one session with a biologist.

## D-019 · February covers Phase 1 only
2026-10-14 · accepted · roadmap #2
Part 2 has a later deadline. Measure pace after Stage 2a; above r = 0.56 apply cut line A.

## D-020 · Ticket status lives in docs/TICKETS.md
2026-10-14 · accepted · repo setup
The GitHub CLI is not used, so Claude Code cannot read or edit issues. The full ticket text is in
`docs/TICKET_DETAILS.md` (same as the issues) and the status is tracked in `docs/TICKETS.md`, which
`/next-ticket` and `/finish-ticket` update. A ticket's final commit carries `Closes #<issue>`, so
GitHub closes the issue when the commit is pushed to `main`.

## D-021 · No automated tests and no CI for now
2026-10-14 · accepted · all tickets, T008
The goal is a development build demonstrated to the supervisor. Acceptance criteria that only ask
for automated tests or CI are skipped, T008 (CI) is dropped, and each ticket is checked by running it
by hand. Tests and CI can be added later on request.

## D-022 · Backend commands run in the django container; pip + requirements.txt
2026-10-14 · accepted · T002, T003
The dev compose file mounts the source, so `manage.py` and ruff run through
`docker compose exec django`, and the laptop needs no Python setup beyond Docker. Dependencies are
pinned in `backend/requirements.txt` and installed in the image (no uv/poetry).

## D-023 · Formatting
2026-10-14 · accepted · T003, T006
Python: `ruff format` + `ruff check`, line length 100, in `backend/pyproject.toml`. Dart: `dart format`
defaults with `flutter_lints`. Android package id `rs.amilojkovic.butterfly`.

## D-025 · MinIO image: Chainguard build, pinned by digest
2026-10-14 · accepted · T002
The official MinIO images (Docker Hub `minio/minio`, `quay.io/minio/minio`) can no longer be pulled, so
the last-official-image pin in the T002 ticket is impossible. The stack uses
`cgr.dev/chainguard/minio` (MinIO RELEASE.2026-09-22T19-25-18Z), pinned by digest because the free
tier only offers `latest`. Django talks plain S3 through django-storages, so a later swap
(Garage, SeaweedFS) is a settings change. The image has no `mc` or `curl`; its health check uses bash.

## D-026 · accounts.User created in T003
2026-10-14 · accepted · T003, T011
`AUTH_USER_MODEL = "accounts.User"` must point at an existing model before the first migration, so T003
creates the minimal User (code from T011) with `accounts/0001_initial`. T011 only adds the JWT endpoints,
groups, throttling and `token_blacklist`. In development Django reaches MinIO with the MinIO root user
until a service account exists (T049).

## D-027 · Django apps live in backend/apps/
2026-10-14 · accepted · T003
The 13 apps are packages under `backend/apps/` (`INSTALLED_APPS` uses `apps.<name>`) instead of sitting in
the root of `backend/`. App labels stay `<name>`, so `accounts.User`, table names and migration
dependencies are unchanged. Models stay in each app (`models.py`, or `models/` once an app grows).

## D-028 · App server URL in shared_preferences; Riverpod 3 and provider wiring
2026-10-15 · accepted · T006
The server URL is one string, so it lives in `shared_preferences` (key `server_url`), not in a Drift
table. `main()` awaits `SharedPreferences.getInstance()` and overrides `sharedPreferencesProvider`, so
reads are synchronous. `ServerUrlNotifier` (Riverpod 3 `Notifier`) trims, strips trailing slashes,
accepts only http(s) URLs with a host and rejects the `<laptop>` placeholder. `dioProvider` watches
`serverUrlProvider`, so saving a new URL rebuilds the client. "Test connection" calls
`<typed url>/api/v1/health/` with a full URL, so it works before saving. `AppDatabase` is public
(Dart privacy is per file); writes to synced tables go through repositories, not widgets.
Codegen: `dart run build_runner build` (the `--delete-conflicting-outputs` flag was removed).

## D-029 · Sync trigger, advisory lock and hard-delete guard
2026-10-15 · accepted · T005
`core/0002_sync_version` creates `sync_version_seq` and `bump_server_version()`; each synced table
adds `AttachSyncTrigger(table)` (`apps.core.migration_ops`) after its `CreateModel`. The trigger takes
`pg_advisory_xact_lock(727274)`, so all writes to synced tables are serialised until commit and
versions commit in order (verified with two connections: the second writer blocks until the first
commits). This does not scale to many concurrent writers; fine for a thesis-sized deployment.
`server_version` on a Python instance is stale after `save()`: use
`refresh_from_db(fields=["server_version"])`. `bulk_create()` fires the trigger but returned objects
carry no version. Hard delete is blocked: `SyncableModel.delete()` and `SyncableQuerySet.delete()`
raise `NotImplementedError`, and admin classes extend `core.admin.SyncableAdmin` (no delete
permission, no bulk delete action). Use `soft_delete()`.

## D-030 · Forwarded host and scheme through nginx
2026-10-15 · accepted · T009
Tailscale serve terminates HTTPS and sends the `ts.net` name; nginx passes `X-Forwarded-Proto` and
`X-Forwarded-Host` (each falling back to `$scheme` / `$http_host` when absent, so plain
`localhost:8080` and USB still work), and Django sets `USE_X_FORWARDED_HOST = True` next to
`SECURE_PROXY_SSL_HEADER`. `ALLOWED_HOSTS` and `CSRF_TRUSTED_ORIGINS` come from `.env`. The cleartext
exception for `localhost` lives only in the Android debug source set (`src/debug`), since the project
has no product flavours. Setup steps: `docs/setup/tailscale.md`.

## D-031 · Backup and restore scripts
2026-10-15 · accepted · T010
`scripts/backup.sh <dir>` writes `butterfly-<UTC>/` with `butterfly.dump` (`pg_dump -Fc`, plus
`frost.dump` once that database exists), `photos/` and `manifest.json`, and keeps the newest 7
`butterfly-*` folders. `scripts/restore.sh <dir>` runs `down -v`, starts `db` and `minio`, runs
`pg_restore --create --clean` as the superuser (this recreates the database with its owner and grants;
the roles already exist from `db-init`), mirrors the photos back and starts the stack. `mc` comes from
`cgr.dev/chainguard/minio-client`, pinned by digest, because `minio/mc` can no longer be pulled (same
reason as D-025). That image has no shell, so each `mc` command is its own `docker run`. Encryption uses
`gpg` (not `age`): `BACKUP_ENCRYPTION_KEY` in `.env` is a gpg recipient; the dump becomes
`*.dump.gpg` and the photos one `photos.tar.gpg`; restore decrypts with the private key in the keyring.

## D-032 · Login throttling uses a per-process cache
Five failed logins per lowercased email within 15 minutes return 429 (`apps/accounts/services.py`). The
counter lives in Django's cache, set explicitly to `LocMemCache`, so it is per process: exact with the
single dev `runserver` worker, up to 5 × workers if the server ever runs several. A shared cache
(database or Redis) is not worth a new table or service for a solo laptop deployment. A successful login
clears the counter, and a locked email gets 429 even with the right password. `/auth/me` returns
`project_ids: []` until Project exists (T015), and `groups` is empty until T013 creates the groups.

## D-033 · Users are created by admins; no self-registration
There is no sign-up endpoint. Admins create accounts (Django admin once T014/T015 exist; `createsuperuser`
or the shell before that), choose the group and add the user to projects. Passwords are reset by an admin
(no mail server). If registration is wanted later, add request-and-approve: a public endpoint creates a
user with `is_active=False` and an unusable password, an admin activates it and sets the password. That
needs no model or migration change (`is_active`, `name` and `organization` exist). Open sign-up is not
planned: a new account would have no group or project anyway.

## D-034 · Role groups: created by migration, permissions granted in post_migrate
2026-10 · accepted · T013
Migration `accounts.0003_groups` creates `researcher` and `admin`. Django creates permission rows only
after all migrations, so `sync_admin_group_permissions()` (accounts/services.py) runs from `post_migrate`
and gives `admin` every permission of the `apps.*` models; new models are picked up on the next `migrate`.
**Superseded in part by D-085 (T109):** the grant now runs on the last app's `post_migrate`, so a new model is picked up on the same `migrate`.
`is_staff` follows `admin` membership through `m2m_changed` (superusers keep `is_staff`). Admins may edit
any record (`IsOwnerOrAdmin`). `IsProjectMember` admits only admins until `ProjectMembership` exists
(T015, marked TODO there). `GET /api/v1/auth/admin-check` was a small admin-only endpoint that showed the
403 for researchers until the export and pygeoapi endpoints existed; T069 removed it (`/api/v1/auth/verify` and the exports are the real admin-only endpoints).

## D-035 · Branded AdminSite through an AdminConfig, ordered by app label
2026-10 · accepted · T014
`apps.core.admin_config.CoreAdminConfig` (a `django.contrib.admin` `AdminConfig` with `default_site`) replaces
`django.contrib.admin` in `INSTALLED_APPS`, so `@admin.register` keeps working and the site is
`ButterflyAdminSite`. It must live in its own module: importing `AdminConfig` into `core/apps.py` makes Django
see two default configs. `apps.core` is listed first so its `admin/base_site.html` wins over the stock one.
The VERIFY is settled: section order is a sort on `app["app_label"]` in `get_app_list` (`APP_ORDER` in
`admin_site.py`; unlisted apps go last). Only the labels in that list are placed, so a new app needs adding there.
`SyncableAdmin` and `MapAdmin` are plain bases: use `class XAdmin(SimpleHistoryAdmin, SyncableAdmin)` (T018).
"Soft delete selected" saves row by row (no `QuerySet.update()`), so the trigger and history both fire.

## D-036 · Project scope lives in `projects_for(user)`; membership removal keeps local data
2026-10 · accepted · T015
`apps/projects/services.py` has `projects_for(user)` (admins: all live projects; others: projects they are a
member of) and `is_member()`. The projects API, `/auth/me` `project_ids` and `IsProjectMember` use them, and
the pull (T025) must too. A non-member gets 404 on `/projects/{id}`. `ProjectMembership` is not synced (bigint
PK, no trigger): removing one simply stops the project from appearing in the user's next pull. Nothing tells
the phone to delete it, so rows already downloaded stay on the device (documented behaviour, not a bug).
`transect_count` is annotated as a constant 0 until `Transect` exists (T021). `accounts.User` got a minimal
admin (T015) because the membership inline uses user autocomplete; admins create accounts there (D-033).

## D-037 · Admin restore action, field-level date error, theme CSS selectors
2026-10 · accepted · T015
`SyncableAdmin` has "Restore selected" (clears `deleted_at` row by row, so the trigger bumps `server_version`
and phones pull the row again) next to "Soft delete selected". `Project.clean()` raises the date error on
`end_date`; a bare `CheckConstraint` only gives a form-level message. Admin colours (`core/admin.css`) use the
same selectors as Django (`html[data-theme="light"], :root`, `html[data-theme="dark"]`, and a
`prefers-color-scheme: dark` block for Auto), otherwise Django's blue wins. Admin forms for synced models list
fields explicitly (see `ProjectAdmin`), because inherited sync fields otherwise come first.

## D-038 · Protocol row created by signal, study area imported through GDAL
2026-10 · accepted · T016
Every `Project` gets a `ProjectProtocol` from a `post_save` receiver (`projects/signals.py`, calling
`services.create_default_protocol`); the season has no model default, so it is 1 Apr – 30 Sep of the project's
start year. Migration `projects/0002` creates protocols for projects that already existed. Because of the signal
the protocol inline is hidden on the add form (the row does not exist yet) and shown when editing, without add or
delete. `Project.area` is edited in the admin map widget (`ProjectAdmin` also extends `MapAdmin`, centred on the
area) or replaced by the "Import study area" action, which reads GeoJSON or KML with GeoDjango's GDAL
`DataSource` (no new dependency), reprojects to 4326, drops Z and merges all polygons. The projects API returns
`area` (GeoJSON geometry) and a nested read-only `protocol`; the pull (T025) reuses that serializer. Deferred:
the app's protocol summary (T033) and the "threshold change changes the flags" check (T056).
Also in T016: field explanations are `help_texts` dicts in the admin (`HelpTextMixin`), not model `help_text`, so
wording changes need no migration. `MapAdmin` opens on Serbia (lon 20.8, lat 44.0, zoom 7) and zooms to 13 when
the object has an area. `SECURE_REFERRER_POLICY = "strict-origin-when-cross-origin"` is needed because Django's
default (`same-origin`) sends no Referer and tile.openstreetmap.org then answers 403 "Access blocked" to the admin
map. The projects routes have no trailing slash (`/api/v1/projects`).

## D-039 · Server time zone is UTC
2026-10 · accepted
`TIME_ZONE = "UTC"` (it was Europe/Belgrade), so API timestamps end in `Z` and the admin shows UTC, as CONVENTIONS 8 says. Stored data is unchanged (`timestamptz` holds the instant). Follow-ups are notes under T026 (reject offset-less datetimes in push input) and T029 (the app sends UTC).

## D-040 · Audit log details: no revert, fresh `server_version`, reasons through a helper
2026-10 · accepted · T018
Admin classes for audited models extend `core.admin.HistoryAdmin` (a `SimpleHistoryAdmin`) first:
`class XAdmin(HistoryAdmin, SyncableAdmin)`. `SIMPLE_HISTORY_REVERT_DISABLED = True` only hides the Revert button and
makes the version page read-only, so `HistoryAdmin.history_form_view` also refuses POST with 403. A
`pre_create_historical_record` receiver (`core/history.py`) reads `server_version` from the database before the
history row is saved: simple-history writes history in `post_save`, after the BEFORE trigger (T005) has set the new
version, so the history row matches the live row while the instance still holds the old value (T027 looks up past
states by `(id, server_version)`). History rows from before T018 keep their stale versions. Changes that need a
reason go through `core.history.save_with_reason(obj, user, reason)`, which sets `_change_reason`, `_history_user`
(so it works outside a request) and `updated_by`. `SIMPLE_HISTORY_HISTORY_CHANGE_REASON_USE_TEXT_FIELD = True` makes
`history_change_reason` a text column (migration `projects/0003`; later model tickets get it automatically).
VERIFY result (3.13.0): with JWT auth, `HistoryRequestMiddleware` keeps the Django request, and DRF writes the
authenticated user back onto it (`Request.user` setter), so `history_user` is set for API writes. This was checked with a
throwaway DRF view, since no project API writes yet. `diff_against` leaves out non-editable fields (`server_version`,
`updated_at`). Not audited: `User`, whose `is_staff` sync uses `QuerySet.update()`.
Admin change reason (added in T018 at the user's request): on edit, Save in a `HistoryAdmin` change form opens a
dialog (`admin/core/history_change_form.html`, `core/change_reason.js`) asking for an **optional** reason, posted as
`_change_reason`. `HistoryAdmin.save_model` puts it on the object, and `save_related` puts it on every inline instance
(it uses `save_related`, not `save_formset`, because `ProjectAdmin.save_formset` does not call `super()`). Add forms and
admin actions (soft delete, restore, area import) do not ask. Mandatory reasons stay with T043 and T057.

## D-041 · Editable map widget: one feature per part, Shift + click removes a vertex
2026-10 · accepted · T098
`apps.core.widgets.EditableMapWidget` (subclass of Django's `OSMWidget`; template `core/widgets/editable_map.html`, a
copy of Django's map template; `core/editable_map.js` extends Django's `MapWidget`) splits a Multi* value into one
feature per part and joins them back on save; an empty map saves NULL. It is set on `ProjectAdmin` only
(`gis_widget`); T022 can use it for transects and sections (template blocks `delete_selected_label` and `help` reword it,
`attrs["help_note"]` adds a line to the help). No mode switch: a click on empty map starts a part, a click on an existing
part selects it (so a part cannot start inside another), and Modify works on all parts without selecting first. The
Delete key removes the selected part unless focus is in a form field. The widget's `Media` lists `gis/js/OLMapWidget.js`
before its own script, or Django's media merge loads ours first.
VERIFY result (OpenLayers 7.2.2): Django's Shift + click vertex delete added a vertex, because Modify inserts a vertex on
pointer-down on an edge (`insertVertexCondition` defaults to `always`) and then ignores the next click. Setting
`insertVertexCondition` to "not Shift" makes Shift + click remove a vertex; checked by hand in the browser. Shift + drag
is still freehand drawing.

## D-042 · App projects live in a Drift table, refreshed from the projects API until the pull exists
2026-10-19 · accepted · T017
The app keeps projects in a Drift `project` table (schema v3), so the project list and project home work offline. It is a
read-only reference table: the columns match the server (`area` is GeoJSON text), with `serverVersion` and `deletedAt`
but no `syncStatus`. Until the pull (T025/T030) exists, `ProjectRepository.refreshFromServer()` upserts the rows from
`GET /api/v1/projects`; it runs quietly when the list opens and on pull-to-refresh. T030/T031 replace it with the pull and
can drop the method. Projects the server stops returning stay on the phone (D-036). The protocol is not stored yet (T033).
The last opened project id is in `shared_preferences` (`last_project_id`). After login or app start the router goes to
`/projects/<id>` (nested under `/`, so back leads to the list); "Remove data" clears it. The per-project numbers are
placeholder `FutureProvider.family`s in `project_stats.dart` for T030/T031 to fill in. `dart run drift_dev
make-migrations` also generates `test/drift/.../migration_test.dart`; it is deleted (D-021).

## D-043 · Taxon renames add a row; new projects default to the current list release
2026-10-19 · accepted · T019
A taxon's `scientific_name` is read-only in the admin after creation. A rename or synonymisation goes through
`catalogues.services.retire_and_replace_taxon` (admin action "Rename / synonymise…" on the taxon list): it adds a new
`Taxon` row introduced in the chosen `TaxonListVersion`, copies the other fields, and sets `retired_in` and
`accepted_name` on the old row (saved with a history reason). Observations keep pointing at the old row.
`make_current` / `clear_other_current` move `is_current` between releases (the admin does the same when a release is saved
as current), because the partial unique index allows only one current row at a time. `Project.taxon_list_version` is
nullable and filled by a `pre_save` signal on create (like the protocol signal, D-038) with the current release, or left
empty when there is none; existing projects are not backfilled. `taxa_for(user)` is the scope the pull (T025) must use: for
now every live taxon with `retired_in IS NULL`; T044 adds the retired taxa the user's own observations reference.

## D-044 · Plant taxa and codelists are pulled with their inactive rows
2026-10-19 · accepted · T020
`PlantTaxon`, `HabitatType` and `ManagementType` are synced, audited models. `active = false` is the only way to
retire a value: the row stays, keeps its history and is still pulled, so records that use it keep showing it; pickers
filter on `active`. `catalogues.services.plant_taxa_for`, `habitat_types_for` and `management_types_for` are the scopes
the pull (T025) must use. They return every live row, inactive ones included, which is wider than the ticket's
"inactive rows referenced by the user's records": the lists are small and the narrowing would need the T021, T051 and
T053 foreign keys. Revisit it only if the package size matters. `Codelist` is abstract, so each codelist is its own table.

## D-045 · Transect sections must lie inside a 5 m buffer; geodesic length via `::geography`
2026-10-19 · accepted · T021
`TransectSection.clean()` calls `transects.services.section_lies_along`, which requires
`ST_Covers(ST_Buffer(transect::geography, 5)::geometry, section)`. The ticket named `ST_DWithin`, but that only tests the
closest point, so a section that touches the line once and then runs off would pass. The check uses the transect instance
in memory, so T022's inline editor also checks against an edited, unsaved line. `clean()` also raises the
`section_seq_positive` rule on `sequence_number` (as D-037 did for project dates). Lengths are
`ST_Length(geometry::geography)` (`services.GeodesicLength`), in metres. Django 5.2's own `Length()` on a 4326 geometry gives
the same value, but it returns a `Distance` object. `transects_for(user)` (live transects of `projects_for(user)`, inactive
ones included) and `sections_for(user)` are the scopes the pull (T025) must use; `Project.transect_count` counts live
transects. `visit_count` and `last_visit_at` are fixed placeholders and `/transects/{id}/visits` does not exist until T034.
Geometry is returned as GeoJSON geometry objects, like `Project.area`.
The admin draws both lines with `core.widgets.LineMapWidget`, the D-041 widget with line wording (template
`core/widgets/line_map.html` overrides the `help` and `delete_selected_label` blocks). An admin found that a line keeps
growing with every click; its "?" popup says a line ends with a double-click and that a field holds one line.
`EditableMapWidget.setReference(geojson)` draws a read-only geometry (4326 GeoJSON) under the editable features, fits
the view to it, and adds an `ol.interaction.Snap` on it; the widget instance is on its wrapper element as `editableMap`.
The section form uses it (`transects/section_map.js`): picking a transect fetches its line from the admin URL
`transect-line/<id>/` (transect field's `data-line-url`) and shows it dashed. T022's section inline can reuse the same call.

## D-046 · Transect editor: sections cut in UTM, partial unique constraints, shared GIS file reader
2026-10-19 · accepted · T022
`TransectAdmin` has a collapsed `TransectSectionInline` (small `LineMapWidget` per row and a "Remove" tick box per
row), an **Import line** page (`<id>/import-line/`, button beside History) and the list action
**Generate N equal sections…**. `transects.services.split_line` cuts the line into N pieces with `ST_LineSubstring` in the
line's UTM zone (`utm_srid`: `32600/32700 + zone` from the centroid) and transforms each piece back to 4326, so the pieces
are equal in metres. The ticket's planar version is off at 44 °N (a degree of longitude is about 72 % of a degree of
latitude): an L-shaped line cut in two gave about 57 % / 43 %. Checked by hand: an L of 1 999 m gave 2 × 999.4 m and
4 × 499.7 m, neighbours share their end point, and every piece passes the 5 m rule of D-045. Section codes are
`<prefix><number>`, at most 200 sections. "Replace" soft-deletes the live sections first.
`section_seq_unique` and `section_code_unique` are now **partial unique indexes** (`WHERE deleted_at IS NULL`, migration
`transects/0002`), a change from T021's plain `UNIQUE`: a soft-deleted section no longer blocks its code or number, which
"replace" and "soft delete, then add the same code" both need. `Transect (project, code)` is unchanged. Consequences: the
phone may hold a soft-deleted and a live section with the same code, so T033 must ignore rows with `deleted_at` set (the
Drift tables have no unique constraint on them), and `SyncableAdmin.restore_selected` now skips a row whose index slot a
live row has taken and names it in an error message instead of failing.
The line import takes GPX, KML or GeoJSON and uses the first LineString, or the first line of the first MultiLineString
(a GPX track); points are ignored. GDAL names lines with elevation `LineString25D`, so the type check strips that suffix.
`apps/core/geo_files.open_datasource(uploaded, suffixes, error)` holds the shared part (suffix check, temp file, GDAL
errors) and `projects.services.multipolygon_from_file` uses it too. The "sections add up to the transect" warning
(over 2 %, geodesic lengths) is a message on the GET of the change form. Imported lines and generated sections get a
history reason (`save_with_reason`). The inline has "Add another". Django's map widget does not support it: the widget template's `<script>` is cloned with the
new row and never runs. So `editable_map.html` repeats the options as `data-` attributes and skips the script for the empty
form (its id holds `__prefix__`, so `clone()` copies a plain `<div>`); `EditableMapWidget.initIn(root)` builds the widget for
a row from them; `transect_inline_maps.js` calls it on Django's `formset:added` event and sets the dashed transect line on the
new map. Checked in headless Chromium (chromedriver and the WebDriver API): on a saved transect and on the add page, a section
added this way, with its line drawn on its map, was saved. Inline validation uses the edited, unsaved transect line also for new rows.
`SectionFormSet.clean` rejects a section code or number used twice among the kept rows (rows ticked "Remove" are skipped): the
partial unique indexes are not checked by Django's form validation, so a clash would have been an `IntegrityError` (500). The
Delete key is one document-level listener for all maps, not one per widget, and `initIn` points the help button's
`aria-describedby` at the renumbered id of the help text (Django's `inlines.js` renumbers only `id`, `name` and `for`).
Each section map in the inline shows the whole transect as the dashed reference line (`transects/transect_inline_maps.js`).
The line is read from the transect's own map, so it follows edits made on the page before saving (add, remove and
`modifyend` on that map redraw it without changing the views). The section lines are drawn solid, 4 px wide like the
reference, in crimson `#c2255c` on top of it: `EditableMapWidget` styles its features with `attrs["feature_color"]`, which the
transects admin sets on the section widgets (inline and section page) only.
The "?" popup was cut off under the small inline maps because Django's `.form-row { overflow: hidden }` clips it at the row.
`editable_map.css` sets `.form-row:has(.editable_map)` to `overflow: visible; display: flow-root` (flow-root still contains
the floated map), and `section_inline.css` widens the popup to 32em there. Not checked in a browser. The Sections group is one closed `<details>`, so its maps are
laid out at zero size: `EditableMapWidget.fitReference()` does nothing until the map has a size, and the script calls it
when the group opens. `setReference(geojson, fit = true)` gained the `fit` flag for the live redraw.

Removing a section from the inline: the "Remove" box is Django's formset delete box with a new label. `TransectAdmin.save_formset`
calls `soft_delete` on `formset.deleted_objects` (saved with `commit=False`, so nothing is erased) before it saves the other rows,
so a code or number freed by a removed row can be reused in the same save. The history row carries the change reason from the
dialog. The other sections keep their numbers (no renumbering). "Restore selected" on the Transect sections list undoes it.
Django's inline delete check (`DeleteProtectedModelForm`) refuses a removal when a protected foreign key points at the row: when
a later ticket adds `on_delete=PROTECT` references to `TransectSection`, a section with records will not be removable here,
although a soft delete would be safe; revisit then.

## D-047 · Seed data: GBIF families instead of the superfamily, files in `database/seeds` mounted as `/seeds`
2026-10-19 · accepted · T024
`/v1/species/match?name=Papilionoidea&rank=superfamily` answers "no match": the GBIF backbone has no superfamily node. VERIFY
result: `import_gbif_butterflies` resolves the six families (Hesperiidae, Lycaenidae, Nymphalidae, Papilionidae, Pieridae,
Riodinidae; `/species/match` with `kingdom=Animalia`, `rank=family`), which together are Papilionoidea in the modern sense,
and merges their `facet=speciesKey` counts. Run on 2026-10-19: 206 species keys with records in Serbia, 198 imported, 8 listed
for manual review (fewer than 3 records). 4 of the imported ones have backbone status `DOUBTFUL` (for example *Lasiommata
megera*): real species that the backbone's source checklists do not cover, so they are imported with a note in
`identification_notes`; names with another status (synonyms) are listed, not imported. The expected 150–200 was right.
Re-running creates nothing. Existing rows are never updated (admins may have edited them: `photo_required`, notes, names).
`seed_plants` names are matched with `rank=species` or `rank=genus` (`spp.`) and `kingdom=Plantae`; only an `EXACT` match at that
rank is accepted, and a miss is saved as `manual`. The backbone uses *Chamaenerion angustifolium*, so `plants.csv` does too.
The commands live next to what they fill (`catalogues`, `projects`), `core/gbif.py` is the shared client (`requests`, approved for
this ticket and pinned in `requirements.txt`; 3 requests per second; every response cached as JSON). The django container only
mounts `./backend`, so `compose.dev.yaml` mounts `./database/seeds` as `/seeds` and `SEEDS_DIR` points there. `seed_demo` links
the project to the `2026.1 (GBIF RS)` release when it exists, not to whichever release is current, because a development database
can hold test releases. The demo transects are drawn illustrations near Fruška Gora (not surveyed); sections are cut with
`transects.services.generate_sections` and then given habitat and management types. The demo emails (`admin@demo`) have no
top-level domain: login, the admin and `/auth/me` all accept them (checked by hand).
Review fixes (same ticket): `import_gbif_butterflies` writes the release and its taxa in one transaction, `seed_plants` asks GBIF
first and writes in a short transaction afterwards, and cache files are written to a `.tmp` file and renamed. `seed_demo` only runs
with `DEBUG` on, adds groups only to users it creates, re-links an existing demo project to the GBIF list, and skips a soft-deleted
transect (its `(project, code)` constraint covers deleted rows). No retry or backoff on GBIF errors: the cache keeps what was
fetched, so running the command again continues where it stopped.

## D-048 · Catalogue CSV import/export and release publishing
2026-10 · accepted · T023
`django-import-export` 4.4.1 (approved for this ticket; pulls `tablib` and `diff-match-patch`, which are not pinned). VERIFY
result: it works with Django 5.2.18, and the admin passes `user=request.user` to `import_data`, so `before_save_instance` gets
it in `kwargs["user"]` and sets `created_by`, `updated_by`, the history user and the reason "CSV import". CSV is the only
format. Import needs both the `add` and the `change` permission (`CatalogueAdminMixin.has_import_permission`, since import
creates and updates rows and the library's setting takes one code only); export needs `view`
(`IMPORT_EXPORT_EXPORT_PERMISSION_CODE`).
Rows match on natural keys, so the CSV has no UUIDs and no sync columns: taxa on `(scientific_name, rank, introduced_in)`
(the `taxon_unique_name` constraint), plants on `scientific_name`, codelists on `code`; `introduced_in` is a release label. Rows
are saved one by one (`use_bulk = False`) so the sync trigger and history fire, and `clean_model_instances` turns a bad `rank`,
`taxon_source` or slug into a row error. Boolean columns use `StrictBooleanWidget` (1/0/true/false/empty): the library default
reads any other value, such as `yes`, as `False` without an error. `retired_in` and `accepted_name` are exported but read-only on import: retiring and
renaming go only through the admin actions, so a CSV can never rename or retire a taxon (T019 rule: a changed key is a new row).
Known limit: the natural keys are unique across soft-deleted rows too, so importing a row whose key matches a soft-deleted row
updates it but leaves it deleted. An unknown `introduced_in` label shows as a "matching query does not exist" row error.
Publishing a release is a button on the taxon list version changelist (`publish/` view), not a list action, because it creates
the release. `services.publish_list_version` creates it, makes it current and switches only the ticked projects (each saved with
the reason "Switched to taxon list …"); unticked projects stay where they are. The label is checked on the form because it is
unique including deleted rows.
"Synonymise into existing…" is a second action beside T019's "Rename / synonymise…", which is unchanged and still creates the
accepted name. The new one (`services.synonymise_taxon`) only links one or more selected taxa to an existing accepted taxon,
retiring them in the chosen release (default: the current one); all selected taxa are saved in one transaction, so one error
saves nothing. A taxon that is still the accepted name of other live taxa cannot be synonymised, so chains A → B → C never
form; change those taxa's accepted name first.
`list_editable` is on for the four admins, but soft-deleted rows are shown read-only in the changelist form.

## D-049 · Pull: one snapshot per page, scopes with tombstones, sync registry
2026-10 · accepted · T025
`POST /api/v1/sync/pull {project_id, cursor, limit}` (limit default 1000, max 5000) returns
`{changes: {<entity_type>: [...]}, next_cursor, has_more, server_time}`. Every entity type has a key, with an empty list when
nothing changed. `sync.services.pull` runs in one transaction that starts with
`SET TRANSACTION ISOLATION LEVEL REPEATABLE READ, READ ONLY`: the page is built from one query per entity, and under READ
COMMITTED each would see its own snapshot, so a row committed in between could appear while an earlier type missed a lower
version that committed at the same time, and `next_cursor` would jump past it. With one snapshot and versions committing in
order (T005 advisory lock, D-029) every page is a prefix of the commit order. The boundary comes from a first pass over the
versions alone (`limit + 1` per entity, pooled and sorted; versions are unique because they come from one sequence), then the
rows up to `next_cursor` are fetched per entity. Checked by hand with a smoke script (paging, tombstones, interleaved
writes) and an uncommitted write on a second database connection while pulling: the row stayed out of the page and
`next_cursor` stayed below its version until it committed (D-021, no automated test). `pull` uses
`transaction.atomic(durable=True)`, so calling it inside an outer transaction fails loudly.
`apps/sync/registry.ENTITIES` is the one list of synced entity types: `(entity_type, serializer, pull_scope)`. T026 adds the
push handlers to it, and T027, T034, T036, T044 and T049 add the user-data types (scoped to `created_by = user`).
The `*SyncSerializer` classes (`projects`, `catalogues`, `transects`) describe the row as stored, with the column names of
the phone, minus `created_by`, `updated_by` and the project `owner`. Pull and push share them, and the OpenAPI schema shows
each type as `oneOf` record or tombstone. They are not the REST serializers, which nest and annotate for the screens.
Geometry goes out as GeoJSON through `core.serializers.GeoJSONField` (read-only, moved from `transects`); there is no
djangorestframework-gis.
The `pull_*` scopes (`projects`, `catalogues`, `transects` services) take `(user, project)` and return every row in scope,
**soft-deleted ones included**; the `*_for(user)` scopes stay live-only for the REST API. Deleted rows go out as
`{id, deleted_at, server_version}` tombstones, also at cursor 0 (the phone may hold the row from an earlier package).
**All taxa are pulled, retired ones included. This amends D-043**: retiring a taxon bumps its version, and under the
`retired_in IS NULL` rule it would leave the scope at that moment, so a phone would never learn it was retired. The app filters
retired and inactive rows in its pickers; T044 has nothing to add for taxa. All taxon list versions are pulled too, because
taxa point at them through `introduced_in` and `retired_in`. Plants and codelists keep D-044, plus tombstones.
A project the caller cannot see (non-member, unknown id, or soft-deleted) is a 404 (D-036). A deleted project therefore has no
tombstone in the pull; the phone drops projects that are no longer in the projects list. Sections of a soft-deleted
transect are still sent as live records, since deleting a transect does not delete its sections; the sync runner (T030) must
not treat them as orphans.
`cursor` is capped at 2^63 - 1 (the bigint range), so a larger value is a 400. `TransectSyncSerializer.length_m` uses the pull
annotation when it is there and otherwise asks the database (`transects.services.geodesic_length_m`), so push (T026) can
serialize a plain `Transect`. A 404 now has the body code `not_found` (it was `error`, because Django's `Http404` has no
`default_code`); this also applies to `/projects/{id}`.

## D-050 · Push: savepoints, idempotency, handler slot, stale-version stand-in
2026-10 · accepted · T026
`POST /api/v1/sync/push {device_id, mutations: [{mutation_id, entity_type, entity_id, operation, base_version, payload,
client_created_at}]}` returns `{results: [{mutation_id, status, server_version, errors}]}` in input order. `errors` is `[]`
unless the mutation is `rejected`, then one `{code, detail, fields}` item (`core.exceptions.error_body`, shared with the REST
handler). `server_version` is the row's new version after create/update/delete, the current one for a no-op, and null for
`create_batch` and for rejections. The response is **200 with a status per item**; a 400 is only for a bad envelope (no
`device_id`, `mutations` not a list, more than 1000). Items are validated one by one, so a malformed item (also a non-object) is rejected, not a
reason to fail the batch; its `mutation_id` is echoed only when it is a UUID. `client_created_at` needs a UTC offset (`core.serializers.UTCDateTimeField`); handlers must do the
same for datetimes in their payloads.
`services.push` is one `transaction.atomic(durable=True)` with a savepoint per mutation. Errors are caught outside the inner
`atomic()` (Django needs that to keep the outer transaction usable): DRF `APIException`, `Http404`, Django
`PermissionDenied` and `ValidationError`, `IntegrityError` (`integrity_error`) and `DataError` (`invalid_data`: a value too long
or out of range), so one bad value cannot poison the batch. **Any other exception propagates**, so the
whole batch rolls back with a 500 and the phone retries later; a bug shows in the logs and is not stored as a rejection.
A per-user advisory lock (`pg_advisory_xact_lock(727275, hashtext(user id))`, two-key form so it never meets the global lock
727274 of D-029) makes a retry of a still-running batch wait and then see `duplicate`, instead of applying everything twice.
`sync_mutation` stores `applied` and `rejected` (also `merged`/`conflict` for T027); `duplicate` exists only in responses.
A stored **applied** result comes back as `duplicate`; a stored **rejection comes back as `rejected`**, unchanged, because
`duplicate` reads as "already applied" (this narrows the ticket text). A rejected change is retried under a new `mutation_id`. Malformed items and a `mutation_id` that belongs to another user
(`mutation_id_taken`, never leaks the other result) are not stored. `prune_sync_mutations --older-than 180d` deletes old rows.
**Handler slot:** `SyncEntity.push: PushHandlers | None` (`apps/sync/handlers.py`, a leaf module that imports only `core`, so
app services can import it). The framework has checked the shape, deduplicated, removed server-owned fields, turned a create
of an existing id into an update, loaded the row `FOR UPDATE`, checked ownership (`created_by` or admin) and `base_version`.
`create_batch` gets none of the row checks (`entity_id` is the parent): the handler checks that the user may add rows to it.
The handler calls the entity's service function, which owns validation (T055), project membership, the visit lock (T042),
section assignment (T048) and quality flags (T056), and saves with `PUSH_REASON = "sync push"` (`save_pushed`,
`soft_delete_pushed`). **Every type registered today has `push=None`** and answers `read_only_entity`; T034, T036, T044 and
T049 register theirs. A missing callable is `operation_not_allowed`.
**Server-owned fields** dropped from every payload: `id server_version created_by updated_by updated_at deleted_at
quality_flags`, any `validation_*` or `locked_*`, and `SyncEntity.server_owned` (e.g. `distance_walked_m` for T036).
`created_at` is kept: the phone sets it for records created offline. In `create_batch` rows `id` is kept.
**`create_batch`:** `entity_id` is the parent record (the visit), `payload.rows` holds 1 to 1000 rows that carry their own
`id`; the handler uses `insert_batch` (`bulk_create(ignore_conflicts=True)`, `ON CONFLICT DO NOTHING`), which writes no history
and returns no `server_version` (right for track points, CONVENTIONS A.5.7).
**`stale_version` is the stand-in until T027:** an `update`/`delete` whose `base_version` differs from the row's
`server_version`, and a `create` of an existing id (null `base_version`), is rejected with `stale_version`. T027 replaces
it with merge or a `SyncConflict`. A `delete` of an already deleted row is `applied` and changes nothing; an `update` of a
deleted row is rejected `deleted`.
**Known gap for T027:** a `create` of an existing id is `stale_version` even when it is the phone's own resend, for example
after the stored mutation row was pruned (180 days) or when the phone re-queued the create under a new `mutation_id`. T027
should treat a create of the user's own existing row as an update against the current version, or a no-op.
Shown by hand with `tmp/t026/smoke.py` and temporary handlers (no type the phone writes exists yet; D-021): savepoints and
order, resending a batch, concurrent retry from two threads, 1000-row batches, ownership, history reason, server-owned
fields. 500 updates took about 3.3 s on the laptop; the real measurement is T074.

## D-051 · App sync queue: write helper, coalescing only unsent items, sync_state keys
2026-10 · accepted · T029
`SyncRepository.write` (`lib/core/sync/sync_repository.dart`) is the only code that changes a synced row. `entityType` is both
the server's entity type and the local Drift table name (`survey_visit`, ...), so the helper can mark a row with plain SQL
(`UPDATE "<entityType>" SET sync_status = ? WHERE id = ?`) without knowing the table class. The helper sets `sync_status =
pending` itself; the caller's `writeRow` only upserts the data. One Drift transaction, **queue item first**, then the row, so an
exception anywhere rolls back both. `SyncColumns` (mixin: `serverVersion`, `syncStatus`, `deletedAt`) exists but no table uses
it yet; T034 and later add it.
**Coalescing only into an unsent item**: the latest queue item of the entity (highest `seq`) is merged into only when it is
`queued` with `retryCount == 0`. Once an item has been sent, the server may already have applied its `mutation_id`; merging new
changes into it would make the server answer `duplicate` and the changes would be lost. Rules: update + update gives one update
(payload merged, first `baseVersion`, `mutationId` and `seq` kept); create + update gives one create; create + delete removes
the item and hard-deletes the local row, because the server never saw it (soft delete is for synced rows only). Anything else
inserts a new item. The old `seq` is kept so a visit's create still goes before the observations queued after it.
**T030 obligation:** the runner must raise `retryCount` or set `inFlight` before it sends an item.
**Track points** go through `writeBatch` as `create_batch` items with `entity_id` = the visit (D-050), at most 500 rows per item.
An unsent batch of the same parent is filled up to 500 first; the rest goes into new items.
**`sync_state` keys** (`SyncStateRepository`, table `sync_state`): `deviceId` (UUID v4), `cursor:<projectId>` (int as text; missing
means never pulled, cursor 0), `lastSuccessfulSyncAt` (UTC ISO-8601), `lastSyncBytes` (int as text). `deviceId` is created
lazily on the first read (in practice the first launch that syncs), inside a transaction so two callers cannot make two ids.
"Remove data" (`LocalDataRepository.clearAll`) deletes every table, so it also wipes the queue and `deviceId`; a new id is made
on the next read. `LastSyncNotifier` stays on shared_preferences for the login screen; T030 decides how it joins
`lastSuccessfulSyncAt`.
Schema is now v4 (`from3To4` creates `sync_queue`, `sync_state` and the index `sync_queue_entity` on `entity_type, entity_id, seq`,
which `_latestItem` uses on every write). Shown by a temporary smoke test (in-memory database,
throwaway tables, nine cases for coalescing, atomicity, batching and `sync_state`) and a v3 to v4 upgrade check with Drift's `SchemaVerifier`
(`tmp/t029/`); nothing committed (D-021).
`SyncRepository.unsyncedCount()` counts every item still in the queue (`queued`, `inFlight`, `conflict`, `rejected`), because
items leave the queue only when the server accepted them; T030 feeds it into the pending-changes badge.
**Open points found in review, for later tickets:**
- **T034/T035:** deleting a visit whose create was never sent drops only the visit's own queue item. Queued children
  (observations, `create_batch` track points) stay and would be pushed without a parent. Their repositories must cancel or
  delete them in the same transaction.
- **T034:** `write()` uses `customUpdate` without `updates:`, so Drift streams on feature tables do not refresh from it. Fix it
  where the table classes exist (pass `updates:` or call `markTablesUpdated`).
- **T030/T027:** `write()` sets `pending` on any edit, which clears `conflict` or `rejected` on a row. Decide how a local edit
  of such a row behaves; the stale `baseVersion` will conflict again.
- **T030:** `syncStatus` defaults to `pending`, so pull must set `synced` explicitly when it inserts or updates rows.
- **T036:** `writeBatch` rewrites the whole unsent batch JSON on each call, so the track recorder should buffer GPS fixes and
  call it every few seconds, not per fix.
- **Remove data:** `clearAll` also wipes unsent changes. The Remove-data screen should warn when `unsyncedCount()` is above 0.

## D-052 · Conflicts: three-way merge on the sync serializer, create resend against the creation version
2026-10 · accepted · T027, *amends D-050*
A stale `update`/`delete` (`base_version` ≠ the row's `server_version`) is no longer rejected `stale_version`. `sync.services._merge`
compares three states: the **base** (the history row at `(id, server_version = base_version)`, D-040), the **current** row, and the
client **payload**. Non-overlapping changes merge (status `merged`); an overlap creates a `SyncConflict` and applies nothing
(`conflict`). `SyncConflict` (`sync_conflict`, audited, pulled to its owner as entity type `sync_conflict`) is the ticket's model; an
admin resolves it in T028. Shown by hand with `tmp/t027/smoke.py` and temporary `transect` handlers (no type the phone writes
exists yet; the ticket's `count` is `name`, "admin validated the taxon" is an admin change of `description`; D-021).
- **Merge applies only the client-changed fields**, never the whole payload: the phone may send unchanged fields with their old
  values, and applying them would revert the admin's change. The handler's `update` gets `{k: payload[k] for k in client_changed}`.
- **Comparison is on the sync serializer's JSON form** (`entity.serializer`, the one schema of D-049). `_json(v)` =
  `json.loads(JSONRenderer().render(v))`. Base and current snapshots are `_json(serializer(instance).data)` (for the base,
  `historical_row.instance`). *Server-changed* = keys of the current snapshot, after the T026 server-owned/bookkeeping exclusions
  (`SERVER_OWNED_FIELDS`, `validation_*`, `locked_*`, `entity.server_owned`), whose value differs from the base. *Client-changed* =
  payload keys that are **writable** fields of the sync serializer and whose normalised value differs from the base; a value is
  normalised with `_json(field.to_representation(field.to_internal_value(v)))`, and one that fails that is compared raw (so it
  counts as changed and the handler rejects it if it is applied). Read-only and unknown keys are not compared. **Later tickets:** a
  field the phone writes (geometry in T036/T044) must be writable in its sync serializer, or it is never conflict-checked.
- **Missing snapshot** (no history row at `base_version`, or the model is not audited): conflict with `base_snapshot = null` and
  `conflicting_fields` = every key of the current snapshot ("whole record").
- **Stale delete is always a conflict**, even when only server-owned fields changed; `conflicting_fields` are the server-changed
  fields and may be empty.
- **`update`/`delete` with a null `base_version`** is a validation error (`{"base_version": ["Required for update and delete."]}`),
  not a conflict.
- **No client changes at all** on a stale update (an identical resend): `merged`, nothing saved, `server_version` = the current one.
- **Create of an existing row (the D-050 gap):** treated as an `update` whose base is the row's *creation* version (`server_version`
  of its first `history_type="+"` row), then merged. It always goes through the merge, even when the row is untouched since the
  create, so an exact resend changes nothing and does not bump the version. Admin edits since the create are kept; a real overlap is a
  conflict; no creation history row means the snapshot is missing, so a conflict.
- **`SyncConflict.operation`** is what the server would apply: `update` or `delete` (a create resend is stored as `update`), so
  T028's "accept client" can run it through the handler. `base_version` is the effective base (0 when no creation row was found).
- **Project of a conflict:** new `PushHandlers.project_of(instance) -> Project`, required for every type that registers `create`,
  `update` or `delete` (a resent `create` is merged like an update). `PushHandlers.__post_init__` raises `ImproperlyConfigured`
  without it, so a type that forgets it fails when the registry is imported, not on the first conflict.
- **Unstorable conflict payload:** the conflict row is saved in its own savepoint together with its mutation. If the database refuses
  it (`DataError` for a `\u0000` in a string, which jsonb cannot hold; `IntegrityError`; `ValueError`), the mutation is stored as
  `rejected` (`invalid_data`) and the rest of the batch goes on, instead of a 500 that rolls the batch back and is retried forever.
- **Duplicates:** a stored `conflict` comes back unchanged as `conflict` (like `rejected`), with no second `SyncConflict`; `merged`
  comes back as `duplicate`. The conflict row is saved with the stored mutation (`mutation` is a one-to-one `PROTECT`), so
  `prune_sync_mutations` skips mutations that have a conflict.
- **History index:** `HistoryVersionIndex("historical_<table>")` (`core.migration_ops`) creates `historical_<table>_version_idx ON
  historical_<table> (id, server_version)`. It is applied to every audited synced table (catalogues `0003`, projects `0005`, transects
  `0003`, `sync_conflict`) and must be added with the migration of every later audited synced table. `project_membership` is audited
  but not a synced entity, so it has none.
- **Limits:** field-level merge is top-level only (a geometry is one field). History rows from before T018 keep their stale versions
  (D-040), so a base looked up for an old reference row may be wrong; none of those types is pushable. A historical instance's derived,
  read-only values (`length_m` of a transect) are computed from the current row, so they can show the current value in a base snapshot;
  the stored geometry in the same snapshot is the historical one. The "whole record" field list therefore also contains derived fields.
- **Deferred:** the Drift `SyncConflicts` mirror (ticket section c) to T030, whose criteria already consume `sync_conflict` rows.

## D-053 · Conflict resolution: read-only admin screen, accept client applies only the client's changes
2026-10 · accepted · T028
`SyncConflictAdmin` (`apps/sync/admin.py`) lists conflicts, shows a read-only change view with a diff table (field | base | server |
client; conflicting rows highlighted; the three JSON fields are not shown as form fields) and two buttons, **Accept server** and
**Accept client**. Each opens a form with a required note and calls `sync.services.resolve_conflict(conflict_id, side, user, note)` in one
transaction. Shown by hand with `tmp/t028/smoke.py` and temporary `transect` handlers (no type the phone writes exists yet, so Accept
client in the browser only shows the "cannot be changed by the app" error; D-021, D-052).
- **Accept client applies only the client-changed fields**: the payload keys that differ from `base_snapshot` (`_client_changed`, the
  same rule as the merge). Without a base snapshot the whole payload is applied. A `delete` conflict runs the handler's `delete`. The
  handler is called directly, so `_merge` and the `base_version` check are bypassed. Sending the whole payload would revert admin
  changes to fields the client never touched, as in D-052.
- **History reason:** handlers save through `save_pushed` / `soft_delete_pushed`, which read the reason from a `ContextVar`
  (`handlers.push_reason(reason)`, default `PUSH_REASON`). Accept client wraps the handler call in
  `push_reason("conflict resolved: client")`. A handler that saves another way keeps its own reason, so every pushable type must use the two helpers.
- **The handler runs as the resolving admin**, so the entity's history shows who applied it; admins pass the ownership and membership checks.
- **Locked visit:** T042's services raise code `visit_locked`; Accept client shows "unlock it first" and any other handler error shows
  its detail and fields. The conflict stays open and everything rolls back. T028 adds no lock check of its own.
- **Accept server touches the entity**: `save_with_reason(row, admin, "conflict resolved: server")` on the row loaded with
  `select_for_update` through `_base_manager`. The trigger bumps `server_version` even with no field change, so the phone pulls the server
  state (a tombstone if the row is deleted).
- **Refusals** (`ResolutionError`, shown as a form error, nothing saved): blank note, conflict not open, unknown entity type, missing
  row, `push=None` type or an operation the handler lacks, Accept client `update` on a soft-deleted row ("restore it first"). Accept
  client `delete` on an already deleted row resolves without calling the handler. A handler `ValueError` is also a refusal here (in a push it stays a bug, D-050).
- **The note** is stored in `resolution_note`; the conflict is saved with reason `"conflict resolved: <side>"`, so its history holds the
  note, the status change and the reason. The entity's history reason is exactly the ticket's string.
- **Read-only:** `has_add_permission` and `has_change_permission` are False, so there is no edit form and the soft delete / restore actions
  disappear. Resolving needs `sync.change_syncconflict` (the admin group has it) and `status = open`; a researcher has no admin access.
- **Changed since the conflict:** while a conflict is open and the row's `server_version` differs from `server_version_at_conflict`, the
  change view and the form warn (not after resolving, which touches the row itself). The diff always shows the stored snapshots.
- **Limits:** buttons on the change view only, no bulk actions; no per-field mixed resolution (ticket); the diff compares top-level
  fields as JSON text.

## D-054 · App sync runner: batch rules, rebase after push, pull apply, triggers
2026-10 · accepted · T030
`SyncRunner.run` (`lib/core/sync/sync_runner.dart`) is one run at a time (a second call joins the running Future). It does:
`recoverInFlight`, the push loop, the photo placeholder, `ProjectRepository.refreshFromServer`, the pull per project, then the
bookkeeping. It never throws: a failure comes back as a `SyncResult` with `ok` false. A manual run (button, pull-to-refresh)
ignores the back-off delays; automatic runs do not. A manual call that finds an automatic run going waits for it and then runs
again, so the request is not lost.
- **Reference tables** (schema v5): `project_protocol`, `taxon_list_version`, `taxon`, `plant_taxon`, `habitat_type`,
  `management_type`, `transect`, `transect_section`, and the `sync_conflict` mirror. Written only by pull, so they have `serverVersion`
  and `deletedAt` but no `syncStatus`; `sync_conflict` is the exception (it needs `pending` for the rule below). Foreign keys are
  `<name>Id` text columns; `created_at`/`updated_at` are not stored (except `sync_conflict.createdAt`); decimals are `real`,
  geometry and lists are JSON text. `rank` and `status` are plain text, not `textEnum`: the server values (`species_group`,
  `resolved_server`) are not Dart enum names. SQLite foreign keys are off, so a page may hold a child before its parent.
- **All local projects are pulled** until T031 narrows it to downloaded ones. `refreshFromServer` is now the project-discovery step
  of every run; its failure ends the run with an error.
- **Batch rules** (`nextBatch`): `queued` items in `seq` order, at most 100. An entity with a `conflict` item is held (its items are
  skipped). The batch stops, not skips, at the first item that is not due yet (unless manual) and before an `update`/`delete` of an
  entity already in the batch, so later items never overtake earlier ones. A `rejected` item does not hold later items.
- **Rebase:** an `update` queued after a create has `baseVersion` null (the row has no version yet) and the server rejects that
  (D-052). So `applyPushResults` sets the returned `server_version` on the row and gives the entity's remaining `update`/`delete`
  items that version as `baseVersion`. **Guidance for T034+:** update payloads carry only the changed fields, so a rebase after
  `merged` cannot revert server changes. The row becomes `synced` only when no other item of the entity is left.
- **Sending:** `markSending` flips the batch to `inFlight` and returns the rows as the queue holds them at that moment; the run
  sends those, not the rows `nextBatch` read, because an edit can be merged into a still-queued item in between. Any exception from
  `push` (a reply the app cannot read, not only a network error) goes through `markNetworkFailure` and ends the run, so the batch
  backs off and does not stay `inFlight`.
- **`recoverInFlight`** runs at the start of each run: items left `inFlight` go back to `queued` with `retryCount + 1`, so they no longer
  count as unsent (D-051) and keep their `mutationId`. A missing result for an item is treated as a network failure.
- **Pull apply** (`PullApplier`): one transaction per page, with the cursor `cursor:<projectId>`. `sync_conflict` is applied first.
  Live rows are upserted and reset `deleted_at`; a tombstone only sets `deleted_at` and `server_version` (D-049). Types without a
  local table are ignored. For tables with `sync_status` (today `sync_conflict`) an incoming row is dropped when the local row is
  not `synced` (`pending`, `conflict` or `rejected`), so a local change the server has not accepted is never overwritten. Pulled
  rows are written `synced`. A page that says `has_more` but does not advance the cursor ends the run with an error.
- **Conflict release:** acts only when the queue still holds a `conflict` item for the entity, so a re-pull does nothing.
  `resolved_server` deletes that item and every later item of the entity and sets the row `synced`. `resolved_client` deletes the
  conflict item and sets the row `synced`, or `pending` when other items are still queued (the plan said only `synced`; leaving
  `conflict` would mark the row for ever). The row is touched only if its table is in `_db.allTables`.
  **Known limits:** a local edit made while a conflict was open, with the row on an earlier page than the resolution, keeps
  stale data. After `resolved_client` the released update keeps its old `baseVersion`; check in the manual run (step 11) that the
  server does not conflict it again.
- **`ok`** means no error and nothing sendable left (`nextBatch(ignoreBackoff: true, max: 1)` is empty). Held, `conflict` and
  `rejected` items do not count, so an open conflict does not make every run fail. The run saves `lastSyncBytes` always and
  `lastSuccessfulSyncAt` plus `lastSyncProvider` only when `ok` (this joins the two stores, D-051).
- **Byte counter:** `TransferCounter`, a dio interceptor after the auth interceptor. It counts request bodies as encoded JSON,
  responses by `content-length` or encoded body, and error responses; headers, URLs and bodies that are not text or JSON (a `FormData`
  upload, T050) are not counted. It is reset at the start of a
  run, so the figure covers the whole run, project refresh included.
- **Triggers** (`syncTriggersProvider`, watched in `App`): login or app start (profile null to non-null, `fireImmediately`), app
  resume plus a 15-minute timer while in the foreground, and connectivity going from none to some (the starting state is read once).
  All need a profile (an offline session counts). `connectivity_plus` is the one new dependency.
  `TODO(T040)`: the finish-visit flow calls `run()`. `TODO(T050)`: photo upload goes between push and pull.
- **UI:** `pendingChangesProvider` and `projectPendingChangesProvider` are streams of `watchUnsyncedCount`; a "Sync" tile in Settings
  and pull-to-refresh on the project list call `syncNowProvider`; a progress bar shows under the project list's app bar while a run goes.
- **Shown by** a temporary smoke test (`tmp/t030/`, ten cases: batches, results, back-off, drop after apply, rebase, recovery, pull,
  release, mutex, bookkeeping; in-memory database, fake server); nothing committed (D-021). The release case cannot check the
  entity row's `sync_status`, because its throwaway table is not in `_db.allTables`; the first real synced table (T034) does.
- **Open, for a later ticket (found in review):** every `DioException` from a push, including a permanent 4xx (400, 413), goes
  through `markNetworkFailure`, so such a batch is retried for ever with growing back-off and, because `nextBatch` stops at an item
  that is not due, blocks the items behind it. The plan chose "retry" (a 500 rolled the batch back). A later ticket should treat
  non-retryable statuses (4xx except 401, 408, 429) differently, for example by marking the items `rejected`. Also open: a pull
  downloads the global catalogues once per project until T031 narrows the pull to downloaded projects.
- **Closes from D-051:** the runner raises `retryCount`/sets `inFlight` before sending; pull sets `synced` explicitly; `LastSyncNotifier`
  and `lastSuccessfulSyncAt` are written together. **Still open:** a local edit of a `conflict`/`rejected` row sets it `pending`
  again (`write()`); T034 must make `write()` refresh Drift streams (`updates:`).
- **Who wrote what:** the developer wrote the tables, the transfer counter, `SyncApi`, the queue methods (`recoverInFlight`,
  `nextBatch`, `markSending`, `markNetworkFailure`, `backoffDelay`), the runner and the triggers. Claude wrote, at the developer's
  request: `PullApplier` and its mappers, `applyPushResults` with its helpers, `watchUnsyncedCount`, tidy-ups of `nextBatch` and
  `recoverInFlight`, the connectivity start check, the Settings tile, the project-list changes, the doc comments, and the smoke test.

## D-055 · Offline package: reference version, downloaded flag, download through the runner
2026-10 · accepted · T031
**Reference tables** are every pull entity except `sync_conflict`: `project`, `project_protocol`, `taxon_list_version`, `taxon`,
`plant_taxon`, `habitat_type`, `management_type`, `transect`, `transect_section`. They carry `reference=True` on `SyncEntity`
(`sync/registry.py`); the user data of T034+ leaves it False. `reference_version` is the max `server_version` over the pull scopes of
those entities, deleted rows included (a deletion counts as an update), 0 when empty.
**Endpoints:** `GET /api/v1/projects/{id}/offline-package` (the first pull page from cursor 0 plus `reference_version`, one snapshot) and
`.../offline-package/status` (`{reference_version}`); a non-member gets a 404 (D-036). `sync.services.pull` was split into
`_pull_snapshot` (the transaction and its isolation level, D-049), `_pull_page` and `_reference_version`; `pull` itself behaves as before.
**The app does not call the `offline-package` alias.** It downloads with `POST /sync/pull`, page by page, so `PullApplier.applyPage` saves
the cursor after every page; that is what makes cancel and resume work. The alias is there for the outline §14 API. The app calls only
`.../offline-package/status`.
**Local state** (`sync_state`, no schema change): `downloaded:<projectId>` = `1`, set when a download reaches `has_more = false`. The
existing `cursor:<projectId>` is the local version.
**Status** (`ProjectRepository.offlinePackageStatus`, wrapped by `offlinePackageStatusProvider`): no flag is `notDownloaded` (a cancelled, half-done download too; Download continues from
the saved cursor). With the flag, the server's `reference_version` greater than the local cursor is `updateAvailable`, else `ready`. If the
status request fails (offline) the answer is `ready`. The provider watches `syncRunnerProvider.select((s) => s.last)`, so it is
recomputed after every run and download.
**Only downloaded projects are pulled** by the sync runner. This closes the open point of D-054 ("all local projects are pulled until T031").
A project pulled before T031 has a cursor but no flag; pressing Download once resumes from the cursor and sets the flag.
**One pull at a time:** `SyncRunner.download(projectId)` waits for any run in progress (`_current`), then runs and sets `_current` with
no `await` in between. While a download runs, a manual `run()` waits and then runs (the download is not manual), and an automatic
`run()` joins the download's Future and is skipped until the next trigger. `cancelDownload()` cancels a dio `CancelToken`; the cursor of
the last applied page stays.
**A download is not a sync run:** it does not push and does not touch `lastSuccessfulSyncAt`, `lastSyncBytes` or `lastSyncProvider`. It does
replace `SyncRunState.last`, which only the status provider watches.
**Catalogues are still downloaded once per project**, because cursors are per project: the first download of a second project pulls the
global catalogues again. So the D-054 point is closed only in part: projects that were never downloaded are no longer pulled.
**Checklist:** `docs/testing/offline-checklist.md` is written in full; steps 1-4 are run in T031, the rest by the tickets that add the screens
(list under T031 in TICKETS.md). T060 (MBTiles) is `todo`, so that criterion does not apply yet.
**Found in the manual run: circular provider dependency on token refresh.** `authRepositoryProvider` watched `dioProvider`, and the dio's
`AuthInterceptor` refresh callback reads `authRepositoryProvider`, so every 401 (an expired access token) ended in a
`CircularDependencyError` and no sync could run until the next login. `AuthRepository` now takes a `Dio Function()` and reads the
authed dio only in `fetchProfile`. Checked with a throwaway test (local server answering 401, then the refresh, then 200;
`tmp/t031/auth_refresh_repro_test.dart`, not committed, D-021). Dates from T012/T030.
**Open points from the review (not fixed, for later):** the status call maps every `DioException` (a 404 or 500 too) to `ready`; only a missing
response (offline) should. A project pulled before T031 has a cursor but no `downloaded` flag, so it is not synced until Download is
pressed once. Every run re-asks the status of each downloaded project (one GET each). A cancel during the last page is ignored: the download
completes. `GET .../offline-package` returns only the first page, so it is not a complete package by itself.

## D-056 · Sync status screen: per-project counts, local conflict project, retry under a new id, discard resets the cursor
2026-10 · accepted · T032
**The screen is per project** (`/projects/:id/sync`, opened from the **Unsynced data** tile). Its total is `projectPendingChangesProvider`,
the query behind the tile's badge, so the two always match. The per-type rows (`SyncStatusRepository.watchPendingByType`) group the same
rows by `entityType`, in any status; a `create_batch` counts as one, as in the badge. `SyncStatusRepository` only reads; every write stays in
`SyncRepository`.
**`sync_conflict.projectId` is local** (schema v5 → v6, nullable). The server's conflict rows carry no project, so `PullApplier.applyPage`
adds `project_id` to each incoming conflict map from the page's project. Nothing changes on the server. The v6 step also deletes every
`cursor:%` row in `sync_state` (the `downloaded:` flags stay), so the next sync pulls each downloaded project from 0 once and fills
`projectId` on the old conflict rows. The cost is one full re-pull per project after the upgrade.
**Retry uses a new `mutationId`.** The server answers a resent rejected id with the same rejection (D-050). `SyncRepository.retry` sets the
item `queued` under a new UUID, `retryCount` 0, no back-off and no `lastError`, and the row `pending`. `retryCount` 0 makes the item
"unsent" again, so new edits may merge into it; that is correct because nothing has been sent under the new id. The screen syncs at once
after a retry.
**Discard drops every queue item of the entity** (later ones were built on the discarded one), in one transaction. A `create_batch`: its
child rows are deleted. A rejected create the server never had (`server_version` null): the row is deleted. Otherwise the row becomes
`synced` and the project's pull cursor goes to 0, so the next sync pulls the whole project again and the server version overwrites the
discarded change (the applier skips only rows that are not `synced`). The cost is a full re-pull of that project. Child rows of a deleted
parent (track points of a visit) are not handled: `TODO(T036)`.
**Live progress:** `SyncRunState` gains `phase` (`pushing` / `pulling`) and `sent`; `received` already existed. `_run` emits after each
push batch and, in `onPage`, after each pulled page. Every emit repeats `running` and `last`, because a new state resets what it leaves
out. The project list's progress bar reads only `running`.
**Error messages:** `syncErrorMessage` reads the first `{code, detail, fields}` of `lastError` and maps the code: `validation_error` (with the
field names), `not_found`, `permission_denied`, `deleted`, `visit_locked` (raised from T042), `read_only_entity` / `unknown_entity_type` /
`operation_not_allowed` (one text), `integrity_error`, `invalid_data`, `mutation_id_taken`. An unknown code shows `detail`; text that is not
JSON is shown as it is. The list was checked against `apps/sync/services.py` and `apps/core/exceptions.py`. `entityTypeLabel` has names
for the reference types only; visits and observations are `TODO(T034)`.
**The screen** (`SyncStatusScreen`) is a `ListView` in a `SafeArea` (`top: false`), so the system navigation buttons do not cover the last
card: the Sync now card with progress, a Waiting to sync card (total, one row per type, photos, last successful sync, bytes of the last
sync), Errors, Conflicts. The last sync shows as "5 minutes ago" / "2 days ago" (`_timeAgo`, computed when the screen builds, it does
not tick). A redesign from Mobbin references (one status card, hiding empty sections) was tried and reverted at the developer's request:
the plain layout shows all the data the ticket asks for. Section titles carry the same 4 px as a `Card` margin, so they line up.
**Known risks (found in the review, accepted for T032):**
- *Old resolved conflicts after a re-pull.* A pull from cursor 0 (after the v6 upgrade, or after any Discard) delivers resolved conflicts
  again, and `PullApplier._releaseConflicts` matches a held queue item by entity only. If the same entity has a newer open conflict (it
  conflicted, was resolved, was edited again and conflicted again) and the re-pull comes before that one is resolved, the old
  `resolved_server` conflict drops the newer held item and its later items, and the row becomes `synced`: the change is lost locally while
  the conflict stays open on the server. Fix for a later ticket: send `mutation_id` in the conflict pull, store it locally (schema bump)
  and release only the item with that id. A time check against `created_at` was rejected: it trusts the phone's clock.
- *Discard during a sync.* The screen refuses a Discard if a run started while its dialog was open, but a run starting between that check
  and the transaction can still overwrite the reset cursor. The window is a few milliseconds.
- *Discard in a project that is not downloaded:* only downloaded projects are pulled, so the row stays `synced` with the discarded values
  until the project is downloaded.
- `retry` does not check that the item still exists; the stream-driven UI cannot call it with a stale item. `retry` and `discard` write
  entity rows with `customUpdate` and no `updates:`, so streams on entity tables refresh late (the D-051 gap, relevant from T034).
- After the v6 step every downloaded project shows `updateAvailable` until the first sync (the cursor is 0).
- `discard` of a `create_batch` deletes the child rows of every batch of the parent (their queue items go too); checked in the smoke test.
**Photos waiting is a placeholder** (`pendingPhotosProvider`, 0 and 0 bytes) until T050 (`TODO(T050)`).
**Who wrote what:** the developer wrote the `projectId` column, the v6 step, the applier change, the three read queries, `retry` and the
first version of the runner state and emits. Claude wrote, at the developer's request: the doc comments in `sync_conflicts.dart`,
`sync_status_repository.dart`, `retry` and the runner; the return statement of `watchPendingByType`; the batch branch and then the whole of
`discard`; the fix of the pull emits in the runner; and, so the developer could test the UI, the providers, `sync_error_message.dart`,
`SyncStatusScreen`, the route and the tile `onTap`, then the `SafeArea`, `_timeAgo` and the section-title padding. The throwaway smoke test and the debug seed patch are in `tmp/t032/` (not committed).

## D-057 · Transect list and detail: package flag as "downloaded", nearest-vertex distance, warnings shared with T035
2026-10 · accepted · T033
**Screens:** `TransectListScreen` at `/projects/:id/transects` (opened from the **Transects** tile) and `TransectDetailScreen` at
`/projects/:id/transects/:transectId`. They read Drift only, through `TransectRepository` (read-only: transects, sections joined to
`habitat_type`, the project protocol), so they work offline.
**"Downloaded" flag:** a transect is on the phone only after a pull, so each row shows the project's `downloaded:<projectId>` flag
(D-055) through `projectDownloadedProvider` (`project_stats.dart`, recomputed after every sync run and download). There is no
per-transect download (T031: no partial packages).
**Distance:** straight line from the last known position (`lastKnownPositionProvider`, `getLastKnownPosition`, never waits for a fix) to
the nearest vertex of the transect line, with latlong2's `Distance`. The app bar's location button takes a fresh fix
(`currentPositionProvider`), which the screen keeps and prefers. Without a position the distance is "—" and the distance sort falls
back to code.
**Map:** flutter_map 8.3.2 and latlong2 0.10.1 (approved for T033), OSM tiles with `userAgentPackageName: rs.amilojkovic.butterfly`.
The whole line is a wide grey band, and each section is drawn over it in a colour from an 8-colour palette by walking order
(`sectionColor`, also used for the dots in the section list). flutter_map 8.x caches the tiles it has shown by default
(`BuiltInMapCachingProvider`, VERIFY done in T033), so an area seen online usually still has a basemap offline. Otherwise the lines are
drawn on a plain background. The offline basemap proper is T060.
**Season and time-window warnings** are `seasonWarning` / `timeWindowWarning` in `features/transects/domain/protocol_window.dart`, and
the summary is the `ProtocolSummary` widget. T035 reuses both. The season is compared by local calendar date, with both ends counting as
inside. The day window uses local wall-clock time. Start visit is disabled for an inactive transect; outside the window it asks
"Start anyway" and does not block.
**Placeholders:** own visit count, last visit and history come from `transectVisitStatsProvider` / `transectVisitsProvider`
(`visit_stats.dart`, `TODO(T034)`), which emit no visits until the phone has a `survey_visit` table. Start visit ends in a snackbar
until the start-visit form exists (`TODO(T035)`). The outline's "filter po području" is not in the criteria and was not built.

## D-058 · Visit lifecycle: a dict table, `transition()` does not save, push-only synced step, two spec tests
2026-10 · accepted · T034
**State table:** `apps/surveys/state.py` `TRANSITIONS = {(from, to): actor}` with actor `app` (the visit's creator, or an admin acting
for them), `server` (`actor=None`, the push service itself) or `admin`. The same table is `visitTransitions` in
`mobile/lib/features/visits/domain/visit_status.dart`; the spec both copy is `docs/requirements/visit-states.json`. `transition(visit, to,
actor, reason=None)` checks the move and the actor and sets fields **on the instance only**; callers save with their own history reason
(`sync push`, `REST API`, `marked reviewed`). `reason` is the `cancel_reason` for `cancelled` (must be a `CancelReason` value) and the lock
reason for `locked`, which also sets `locked_at`/`locked_by` (the DB constraint needs them; the lock UI is T043). Leaving `locked` clears
the three lock fields; the history keeps them. `InvalidTransition` is a DRF `APIException` (409, code `invalid_transition`), so push
stores it as a rejection and REST returns the standard body; the app's `syncErrorMessage` names it.
**Several moves in one push:** the phone works offline and its queue merges unsent updates (D-051), so one push can carry several app
moves: a new visit first pushed as `completed`, or a synced draft that was then started and finished offline and arrives as one update
`draft → completed`. `state.steps_between(from, to)` gives the direct move when the table has one, otherwise the shortest chain of app moves
(draft → in_progress → completed), or None. `state.move_to(visit, to, actor, reason)` walks it, each step through `transition()`; both
`build_new_visit` (from `draft`) and `apply_visit_changes` use it. Admin and server moves are never chained, so a status the app cannot reach
(`synced`, `reviewed`, `locked`) is still `invalid_transition`. (Found in code review: the first version chained moves only for creates.)
**`completed → synced`** happens only in the push handlers (`mark_synced_if_completed`, in the same save as the change), never in REST,
admin or a signal (ticket d). So `POST /survey-visits/{id}/complete` leaves a visit `completed`. **A pushed `status: completed` for a visit
that is already `synced` is no change**, not a move back: a phone that has not pulled since its push still holds `completed`.
**Services:** `apps/surveys/services.py` builds a change on the instance (`build_new_visit`, `apply_visit_changes`) and saves through
`save_visit`, which runs `validate_constraints()` first so a broken CHECK comes back as a field error, not `integrity_error`, and reloads
`server_version` after the save (the trigger writes it, D-029), so REST answers the real version. Push, REST and admin all call these. `sync.handlers.current_push_reason()` was added so a service that saves on its own still uses the push reason
(D-053). The REST views read input with `SurveyVisitSyncSerializer` (the push schema) and answer with `SurveyVisitSerializer` (adds the
server-owned fields). `deleted_at` is read-only in the sync serializer: push strips it anyway, but REST validates with the same class, and
a client must not delete a visit. The visit endpoints accept **JSON only** (`parser_classes = [JSONParser]`, a form body is 415) and refuse a
body that is not an object (400). `POST /survey-visits` takes the client's `id` (or makes one); an existing id is a 400.
`GET /transects/{id}/visits` lives in the surveys app (surveys depends on transects, not the other way round) and sorts
`started_at DESC NULLS LAST`, so unstarted drafts come last as on the phone. The admin action "Mark as reviewed" reloads each visit with
`select_for_update()` inside its own transaction, so it never saves an older copy over a push that landed meanwhile.
**Rules chosen with the developer:**
- *Observer:* a researcher's visit always has `observer = caller` (left out, it defaults to the caller; anything else is a
  `validation_error`). An admin may name any member of the project or another admin.
- *Visit count and last visit:* live visits not in `draft` or `cancelled` (`COUNTED_STATUSES`, the same list in `VisitRepository`); last
  visit = latest `started_at`. Researchers count their own (`created_by`), admins all. `with_stats` takes the visit count and last visit
  from subqueries on `surveys.services.counted_visits(user)`, not from a second join: joining sections and visits together would build
  sections × visits rows per transect.
- *No delete handler:* a visit is cancelled, not deleted, so a pushed `delete` is `operation_not_allowed`. A local create that was never
  sent can still be removed by the queue's create + delete coalescing (D-051).
- *Tests:* the ticket's "test on both sides" is written, an exception to D-021 the developer chose: `backend/apps/surveys/tests.py`
  (`SimpleTestCase`, no database; `manage.py test apps.surveys`) and `mobile/test/visit_status_test.dart`. The django container now mounts
  `./docs/requirements` read-only at `/docs/requirements` (`compose.dev.yaml`), so the test finds the file at `BASE_DIR.parent / "docs"`
  in the container and on the host.
**Scopes:** pull = the project's visits with `created_by = user`, deleted rows included; REST = `visits_for(user)` (live, in
`projects_for(user)`, researchers only their own). Not reference data (`reference=False`). `distance_walked_m` is server-owned (T036).
**App:** Drift `survey_visit` (schema v7, `from6To7`), `SyncColumns` mixin (its first user), plus `createdOffline` from the server and
local-only `pausedAt`. `PullApplier` maps it; the pending-row guard already applies because the table has `sync_status`.
`SyncRepository`'s raw SQL writes now pass `updates: _tablesOf(entityType)`, so streams on feature tables refresh after `write`, `retry`,
`discard` and push results (closes the D-051/D-054/D-056 point). `VisitRepository` is read-only (T035 adds writes); the transect list and
detail read it, and the detail shows `visitStatusLabel`.
**VERIFY done:** `sqlmigrate surveys 0001` shows `visit_cancel_reason_consistent` as `(status = 'cancelled' AND cancel_reason IN (...)) OR
(NOT (status = 'cancelled') AND cancel_reason = '')`, as the ticket's DDL. The model also has `visit_survey_method_valid` (the DDL's
inline CHECK).
**Shown by hand:** `tmp/t034/smoke.py` (53 checks, all passing after the review fixes: push lifecycle, offline-completed create, draft → completed in one update, illegal moves, observer, cancel reason, delete,
ownership, history reasons, pull scope, the four REST endpoints, no `/lock`, transect list and stats, the admin action and its refusal),
run in the container; it soft-deletes its visits. The Drift v6 → v7 step was checked with the generated migration test, kept in
`tmp/t034/drift_migration_test/` (not committed).
**Obligation for T035 (from the code review):** update payloads must carry only the fields the phone changed (D-054). The conflict merge
(D-052) does not know that `completed` on the phone equals `synced` on the server, so an update that resends an unchanged
`status: completed` after the server moved the visit on (for example to `reviewed`) would be a conflict on `status`.
**Found on the way (not fixed, for a later ticket):** the admin group's permissions are granted on accounts' `post_migrate`
(D-034), which runs before Django creates the permissions of apps listed after `accounts`. A new app's permissions reach the group only on
the next `migrate`. Here a second `migrate` fixed it; a fresh database would need the same. Fixed in T109 (D-085).

## D-059 · Start-visit form: one draft per transect, what Start needs, one visit in progress, changed-fields updates
2026-10 · accepted · T035
**Screen:** `StartVisitScreen` at `/projects/:id/transects/:transectId/start`, opened from Start visit on the transect detail after its
season/time-window dialog (D-057); the form shows the same warnings again as a card that does not block. It reads Drift and the
in-memory profile only, so it opens offline; measured 200–260 ms from the tap (debug build).
**Draft:** the form opens the logged-in user's newest `draft` of the transect (`transectDraftProvider`), and Save draft / Start
update that row instead of making a second one. Drafts and the visit in progress are filtered by `observer_id` = the current user,
because logout keeps the local database, so another user's visits can still be on the phone. The detail button then reads "Continue draft". Without this a draft could not be reached again: the
visit history lists only started visits. Nothing is required for a draft.
**Start needs** temperature, wind, cloud cover and the protocol checkbox. The cloud slider starts "Not set" (null) and gets a value only
when touched, so 0 % is never stored by accident. It sits at 0 while "Not set", and `Slider.onChanged` skips a value equal to its
position, so `onChangeEnd` sets the value too (otherwise 0 % could not be picked; found in code review). The observer count stops at
20 (no protocol limit; guards against a stuck finger). The checkbox is a gate only; no column stores it.
**Weather check:** `failedWeatherThresholds` (`features/visits/domain/weather_check.dart`) returns the failing thresholds as sentences:
precipitation other than `none` unless `allow_precipitation`, wind above `max_wind_beaufort`, and below `sunny_temperature_c` either
temperature below `min_temperature_c` or cloud above `max_cloud_cover_pct_if_cool`. `weather_suitable` is the result (true/false), or null
while the weather is incomplete (drafts only). Unsuitable weather needs "Start anyway" and is stored `false`. No `weather_missing_reason`
is asked for here (T040/T055, V05). Beaufort 0–12 labels and field hints and the precipitation labels are in `beaufort.dart`.
**One visit in progress:** Start is refused (dialog naming the transect) while the user has a local visit `in_progress`, because
tracking (T037) follows one visit. The form checks first, for the dialog; `VisitRepository.start` checks again inside its write
transaction and throws a `StateError`, so any later caller is held to the rule too. Until T040/T041 can finish or cancel a visit, a started test visit blocks new starts on that phone; an admin can
cancel it on the server (`state.move_to(visit, "cancelled", admin, reason)`), and the next pull brings that back.
**Writes** (`VisitRepository.saveDraft` / `start`, through `SyncRepository.write`): a new visit queues a `create` with every field the
phone sets (`project`, `transect`, `observer`, `protocol_version` and `survey_method` from the project protocol, `device_id` from
`sync_state`, `created_at`, `status`, `started_at` and the form's fields). An existing draft queues an `update` with only the fields that
differ from the draft **as the form opened it** (D-058 obligation): a pull may change the row while the form is open, and comparing
with the fresh row would send those server values back as the user's edits. `baseVersion` and the status check use the row as it is
now, read in the same transaction (the runner's rebase fills in the version after a create, D-054); a draft that was deleted or moved
on meanwhile is a `StateError`. The local row gets all of the form's columns; the server's merged row comes back on the next pull.
Nothing changed queues nothing. An unsent create absorbs the update (D-051). `start` checks `appMayMove(status, 'in_progress')`.
**Riverpod 3 pauses a provider nobody listens to**, so `ref.read(someStreamProvider.future)` from a button handler can wait for ever
(found on the phone: Start did nothing). The form `watch`es `visitInProgressProvider` (and that visit's transect) in `build` and reads
`.value` in the handler. Use the same pattern elsewhere.
**The form stays up** while a provider reloads (`hasValue`, not `is AsyncData`), so typed values are not lost; without a profile it
says "You are logged out", not "download the project".
**Placeholders:** `TODO(T037)` start tracking in `VisitRepository.start`; `TODO(T039)` after Start the app returns to the transect detail
with a snackbar; `TODO(T073)` the `visit_form_open` event; a comment marks the T085 "Auto-fill weather" slot in the weather card.

## D-060 · Track points: batch-only entity, not pulled, distance from the track with the phone's figure as fallback
2026-10 · accepted · T036, *amends D-050 and D-058*
**Model:** `SurveyTrackPoint` (`survey_track_point`, `apps/surveys/models.py`) as the ticket's section a, with the sync trigger and no
history (CONVENTIONS A.5.7). Points are never thinned, simplified or deleted by the server: they are the raw input for T088.
**Push only:** the registry entry has `PushHandlers(create_batch=surveys.push_track_points)` and nothing else, so a single `create`,
`update` or `delete` is `operation_not_allowed` and no `project_of` is needed. The pull scope is empty (`pull_track_points` returns
`none()`), so the pull's `survey_track_point` key is always `[]`. The phone that recorded a route already has it, and pulling every
pushed batch straight back would double the track traffic (T074). The cost: after Remove data or a reinstall, old routes exist only on
the server (T059's route layer shows local points).
**Batch handler:** the visit must be live (else `not_found`), the caller's own (or an admin's) and in a project the caller is a member
of. Rows are validated with `SurveyTrackPointSyncSerializer(many=True)`; **one bad row rejects the whole batch**, and the error names
the row (`fields: {"rows[3].heading_deg": [...]}`) so the phone's sync error message says which point. `geometry` is a GeoJSON Point
(`core.serializers.WritableGeoJSONField`, also meant for T044); the phone sends its `lat`/`lon` that way. `heading_deg` is checked in
the serializer too, so it is a field error and not `integrity_error`. `insert_batch` (`ON CONFLICT DO NOTHING`) makes a resend harmless;
it also **silently skips** a new id that reuses a `(visit, sequence_number)` pair. The visit lock (T042) is not checked yet.
**Distance (amends D-050 and D-058):** `distance_walked_m` is no longer server-owned. The phone may send its own figure (T040), and the
server replaces it whenever it has at least two usable points: `walked_distance_m` = `ST_Length(ST_MakeLine(geometry ORDER BY
recorded_at, sequence_number)::geography)` over live points with `accuracy_m` null or at most `2 × protocol.gps_accuracy_warning_m`
(raw SQL: Django's `MakeLine` cannot order), rounded to 0.1 m. `sequence_number` only breaks ties. It runs in `push_create`,
`push_update`, REST `update_visit` and `complete_visit` when the visit ends up `completed` or `synced` (`set_distance_if_finished`), and **after every
batch** for a visit already finished (`refresh_distance`). The second path is needed because a visit started and finished offline
reaches the server as one `create(status=completed)` *before* its track batches: the queue merges the finish into the unsent create and
keeps its `seq` (D-051). That save uses the push reason and happens only when the value changed, so a resend writes no history row;
a visit finished offline gets one history row per batch that changes its distance. The column does not record whether a stored value
came from the server or the phone.
**Admin:** the visit page ends with a read-only "Route" field (`route_map`): the route of every live point in recorded order, unfiltered
(`surveys.services.route_geojson`), drawn solid over the dashed transect line by `surveys/route_map.js` with the OpenLayers build
Django's map widget loads (`OSMWidget().media`), plus the point count. Fewer than two points shows "No route".
**App:** Drift `survey_track_point` (schema v8, `from7To8`), as section c: `lat`/`lon`, `serverVersion`/`syncStatus` but no
`deletedAt` (so not the `SyncColumns` mixin), unique `(survey_visit_id, sequence_number)` and a provider CHECK. `SyncRepository.discard`
of a visit create the server never had now also deletes that visit's track points and their queued batches, which would otherwise be
pushed for a visit the server never gets (closes the `TODO(T036)` of D-056). The sync screen names the type "Track points". Writing
points is T037.
**Shown by** `tmp/t036/smoke.py` (55 checks, run in the container: 1000-row batch in 0.27 s, 1001 rejected, resend and duplicate,
bad rows, ownership, not-found, single operations refused, empty pull, distance with an outlier left out and one at exactly 2× kept,
client value kept with 0, 1 or only inaccurate points, the offline-finish path, REST complete, the admin page). It keeps one visit
("t036 demo route") for the admin map and soft-deletes the rest with their points. The Drift v7 → v8 step was checked with the generated
migration test, and `discard` with a throwaway test (both in `tmp/t036/`, not committed; D-021).

## D-061 · GPS tracking: follows this phone's visit, buffered writes, resume marker, permissions before Start
2026-10 · accepted · T037, *amends D-054*

**Driver:** `TrackingController` (`features/visits/domain/tracking_controller.dart`, a `NotifierProvider` kept alive by `App`) follows
`deviceVisitInProgressProvider`: the `in_progress` visit whose `device_id` is this phone's, by any user. It does not follow the
logged-in user's visit, so an expired session or a logout does not stop the recording of a walk. Only Remove data, or the visit leaving
`in_progress` (finish T040, cancel T041, or a pull), ends it, and a visit walked on another phone is never tracked here. The provider
is rebuilt when the user changes so the device id is read again after Remove data. The controller acts only when the visit id changes
(`_handledVisitId`), so edits to the row do not restart tracking. `stop()` (for T040) flushes and does not restart for the same visit.
**Source:** `LocationSource` / `GeolocatorSource` (`core/location/location_source.dart`): `AndroidSettings(high, intervalDuration,
distanceFilter: 0, ForegroundNotificationConfig(setOngoing, enableWakeLock))`. The notification reads "Visit in progress: <code>". `WAKE_LOCK`
is in the manifest because `enableWakeLock` needs it. `ACCESS_BACKGROUND_LOCATION` is not requested (T037 VERIFY). Swiping the app away
stops the service, since geolocator binds it to the Flutter engine, and the next start resumes. T072 adds a replay source.
**Interval:** the per-device override (`gps_interval_override_s` in SharedPreferences, Settings) or the protocol's `gps_interval_s`, or 5 s
when the protocol is missing. It is read when tracking starts.
**Buffer:** fixes are numbered from `MAX(sequence_number) + 1` and written every 10 points or 30 s through `TrackPointRepository.addPoints`
(`writeBatch`, one transaction with the queue item). Writes run one after another. A fix not newer than the last stored or buffered one
(the cached position some phones deliver first) is dropped, so `recorded_at` and `sequence_number` stay in the same order. Writes are
skipped when the visit is no longer on the phone. Points are stored as `provider = 'fused'` and rounded to the server's decimals,
with out-of-range values sent as null, because one bad row rejects the whole batch (D-060). Up to 30 s of buffered fixes are lost if
the process dies.
**Resume:** a visit whose `started_at` is before the controller was created (an earlier run of the app) gets "Tracking interrupted
<last point or start>–<first new fix>" on the tracking card. The marker is not stored: gaps can be computed from the points (T038/T040).
**Card:** `TrackingStatusCard` on project home and transect detail shows the transect, interval, point count and last fix, the
interruption, a location problem (cleared by the next fix, with Try again only when GPS is not running) and a save problem (kept).
T039's active visit screen takes it over.
**Permissions:** `prepareTracking` runs before `VisitRepository.start`, so the service starts while the app is in front (Android 14).
It asks for location if unanswered, then for notifications (Android 13+), and once per install (`battery_optimisation_prompted`) shows
an explanation, then `Permission.ignoreBatteryOptimizations.request()` (`permission_handler`, CONVENTIONS A.4). The controller itself
does not ask for location, so a refusal is not asked twice.
**Sync runner (amends D-054):** a run is `ok` if no item that was in the queue when it started is left over (`SyncRepository.lastSeq()`).
Otherwise track batches queued during the run, including the last flush after a pull ends the visit, made it report "Sync did not
finish".
**Not done (code review):** the buffer is not written when the provider is disposed, which happens only when the app goes away. A gap
inside one app run (location off, then Try again) shows no interruption; that is T038's banner.

## D-062 · Visit lock: a push guard before the merge, `ensure_unlocked` for every child, admin edits unlocked visits, locked pulls reject queued changes
2026-10 · accepted · T042, *amends D-050, D-058 and D-060*
**Error:** `surveys.state.VisitLocked` (409, code `visit_locked`; the detail names who locked it, when and why) and
`ensure_unlocked(visit)`. Every service that changes a visit or one of its records calls it with the parent visit:
`apply_visit_changes` (REST PATCH, push update, Accept client), `complete_visit` (before its status check, so the answer is
`visit_locked`, not `invalid_transition`), `push_track_points`, `mark_reviewed` and `admin_save_visit`. **Later child tickets
(T044 observations, plant resources, habitat features, T049 photos) must call it in their create, update and delete services**,
with the visit loaded `FOR UPDATE`.
**Push guard (amends D-050):** `PushHandlers.guard(user, instance)`, optional. `sync.services._apply` calls it after the ownership
and deleted checks and *before* the resend/`base_version` branch. Without it, a stale update of a locked visit went to `_merge` and
became a `SyncConflict` (or a silent `merged` with no change) instead of a rejection. `survey_visit` registers
`guard=surveys.guard_visit`; a child type registers a guard that checks its visit (e.g. `ensure_unlocked(obs.survey_visit)`).
`create_batch` gets no row checks, so its handler checks the lock itself. A visit cannot be created locked (`move_to` from `draft`
refuses it) and has no delete (D-058). Order: another user still gets `permission_denied` before `visit_locked`; an admin's push is
refused too. Accept server in conflict resolution still touches a locked row (an admin action); Accept client fails with "Unlock it
first" (D-053).
**"Mark as reviewed" refuses a locked visit.** `locked → reviewed` is the unlock, which T043 does with a reason; the bulk action used
to clear the lock silently.
**Admin edits (amends D-058):** an unlocked visit is now editable. Fixed fields (`SurveyVisitAdmin.fixed_fields`): `status`,
`cancel_reason`, `project`, `distance_walked_m`, `locked_*`, `quality_flags`, `device_id`, `created_offline`, `deleted_at`, plus the
sync fields. That is more than the TICKETS note listed: a visit cannot change project, the cancel reason belongs to the cancel flow,
and the device and offline flag record where the visit came from. `SurveyVisitAdminForm.clean()` reloads the row `FOR UPDATE`
(Django admin validates and saves in one transaction, so the lock holds until the save), refuses a locked row first, then compares the
hidden `opened_version` (the `server_version` the form was opened with) and refuses with "changed after you opened it, reload" if the
row moved on: Django's `changed_data` compares the POST with the *reloaded* row, so without this a form opened before a phone push
would write its old values over it (code review). Then `services.check_admin_edit` (transect in the project, observer a member) runs on
the reloaded row with only the changed fields set; a refusal is a form error, not a 500. The table's constraints are left to the
ModelForm (none mixes an editable field with a read-only one). `save_model` saves that row through `services.admin_save_visit` with the
change-reason dialog's text (`admin edit` when blank). `opened_version` is added to the fields only on an edit form (a read-only page
would fail to look it up). The distance is not recomputed. A locked visit: `has_change_permission(obj)` is False (read-only page, a POST is 403), and
`admin/surveys/surveyvisit/change_form.html` shows "Locked by X on Y: reason" in `form_top`. **Child admins (T044+)** return
`not services.is_locked(obj.survey_visit)` from `has_change_permission`.
**App:** no schema change; the lock arrives as `status = locked` (D-058). `visitIsLocked(status)` in `visit_status.dart`.
`PullApplier._rejectChangesToLockedVisits` runs for every pulled `survey_visit` with status `locked`, before the pending guard: the
visit's never-sent items (`queued` with `retryCount` 0: its updates and its `survey_track_point` batches, both with `entityId` = the
visit) become `rejected` with
`lastError = [{code: visit_locked, ...}]`, and the row becomes `synced`, so the guard lets the locked server row in. Items the server
already rejected keep their own message. An item sent before (`retryCount` > 0, e.g. its reply was lost) stays queued, because the
server may already have it and then answers `duplicate`; Discard of it would delete points the server holds (code review). `conflict`
items stay (they are settled on the server); while one exists the row keeps its
local values and shows as locked only after the conflict is resolved. `TODO(T044)`: observations' queued changes. The rule lives in
`PullApplier` (which already rewrites queue items in `_releaseConflicts`), not in `SyncRepository` as first planned.
`VisitRepository._update` throws `StateError` for a locked visit, and `TrackPointRepository.addPoints` writes nothing for one. The
transect's "My visits" list shows `Icons.lock_outline` with "Locked". The sync screen hides Retry on a rejected item while its visit is locked on the phone
(`lockedVisitIdsProvider`, matched on `entityId`), whatever the error code; after an unlock is pulled, Retry comes back (the code review
found that keying it on the stored `visit_locked` code hid Retry for good). The message: "An admin has locked this visit, so this
change was not accepted. Discard it, or retry after the visit is unlocked." (true for both the pull-time and the server rejection). Discarding a rejected
track-point batch deletes those points locally (D-056); the server keeps what it had.
**Closes D-060's "the visit lock (T042) is not checked yet".**
**Shown by hand:** `tmp/t042/smoke.py` (43 checks, run in the container): push update with a current, a stale overlapping and a stale
non-overlapping version, an empty update, a resent create (all `visit_locked`, no new conflict, nothing changed), the track batch,
another user and an admin, REST PATCH and `/complete` (409), Accept client, Mark as reviewed (service and action), admin permission,
banner, 403 on POST, the edit form (valid edit, observer outside the project, a lock that lands while the form is open), and after an
unlock the same pushes applied. It leaves one visit "t042 locked demo" locked for the browser. The pull rule was checked with a
throwaway Drift test (`tmp/t042/locked_pull_test.dart`, 6 cases; not committed). "Tests for each child entity type" was skipped
(D-021). The admin form part of the smoke script also covers a push while the form is open (refused, push kept), a reload then an
edit (only that field changes) and a broken time constraint.
**On the phone (Galaxy S24, USB):** (a) a synced FG3 visit locked on the server showed the lock icon and "Locked" after a sync, with
no queue items. (b) A walk on FG4 was tracking (created on the server with this phone's device id, so the tracker picked it up), the
USB link was cut while a 10-point batch queued, the visit was completed and locked on the server, and on reconnect the server rejected
the batch with `visit_locked`; the visit became `locked`/`synced`, tracking and its notification stopped, and the card showed the message
with Discard only. After a server unlock (`reviewed`) and a sync, Retry appeared and sent the 10 points.
**Late track batches (open, for T040/T043):** a lock never comes from losing signal; it is an admin action on a finished visit. But
a visit finished offline can reach the server before all its track batches (one push carries at most 100 items), and a lock in that
gap would refuse the rest. Chosen with the developer: T040 sends the phone's track point count on finish, and T043's Lock warns or
refuses until the server has that many points (notes under both tickets in TICKETS.md). Accepting late batches on a locked visit was
the alternative; it contradicts T042's criterion.
**Code review findings not taken:** a DB trigger instead of the per-service calls (a larger change than this ticket; the per-entity
guard and `ensure_unlocked` are the rule for T044+), batching the per-visit queries in the pull (few locked visits per page),
`visitIsLocked` in `PullApplier` (`core/` would import `features/`), and the repeated checks in `complete_visit` / after the form
(cheap; the service keeps the rule in one place).

## D-063 · Active visit screen: pause stops GPS, `paused_seconds` sent on Resume, current section and distance on the phone
2026-10 · accepted · T039, *amends D-059*
**Screen:** `ActiveVisitScreen` (`features/visits/ui/active_visit_screen.dart`) at `/projects/:id/visits/:visitId`, nested under
project home. After Start, the start form is replaced by it (`pushReplacement`), so back goes to the transect detail. The tracking card
on project home and the transect detail opens it. Leaving the screen does not end the visit. It reads only Drift and the tracker, so
it works offline (the basemap needs cached tiles, T060). A visit that is no longer `in_progress` (pulled as cancelled or locked) shows
only a message.
**Pause (chosen with the developer):** Pause sets the local `pausedAt` (`VisitRepository.pause`, a plain Drift update with nothing
queued; the pull leaves the column alone because its companion value is absent). `TrackingController` follows the row and **stops the
GPS stream** while `pausedAt` is set. That also removes the foreground service and its notification, and saves battery. Resume
(`VisitRepository.resume`) adds `now − pausedAt` to `pausedSeconds`, clears `pausedAt` and queues an `update` with only
`paused_seconds` (D-059's changed-fields rule; the server accepts it, it is not server-owned). The tracker then starts GPS again,
without a "Tracking interrupted" marker, because Resume is pressed in the foreground, which Android 14 needs. An app start with a paused
visit leaves GPS off until Resume. `stop()` (T040) now sets `_stopped`, so a later resume of the same visit does not restart
tracking. While paused, Add butterfly/plant/habitat first ask "Record anyway?".
**Consequences for later tickets:**
- T040 must close an open pause before computing `duration_seconds`.
- T038's banner must stay quiet while `TrackingState.paused`.
- Only the *total* paused time is stored, so a pause cannot be told apart from a GPS gap in the points. T038, T040 and T056's
  "outside pauses" have to settle that; notes are under those tickets (developer's choice: not widened here).

**Header:** walking time = now − `startedAt` − `pausedSeconds` − the running pause (`walking_time.dart`), redrawn every second. A
gap from a killed app counts as walking time.
- **Distance** = `routeLengthM` (`route_length.dart`) over the stored points, with the server's accuracy rule (D-060: accuracy null
  or ≤ 2 × `gpsAccuracyWarningM`), geodesic per step. Stored points arrive with the buffer (≤ 30 s, D-061), so the figure and the
  drawn route lag that much. The route line runs on to the newest fix, which `TrackingState.lastPosition` now carries on every fix.
- **Current section** = the nearest section line within `maxDistanceFromTransectM` (20 m when the protocol is missing), as a
  point-to-segment distance on a local equirectangular plane (`distanceToLineM` in `geo_line.dart`). Otherwise it is "—".
  `currentSectionProvider(visitId)` is for T045 to store the section.
- **Observation count:** 0 until T044 (`visitObservationCountProvider`, `TODO(T044)`).

**Map:** `TransectMap` takes an optional `currentSection` (drawn wide with a white border) and `overlays`: the route (all stored
points, unfiltered, as the admin map, always black: it is recorded data), plus the newest fix with an accuracy circle, grey while
paused or when GPS is not running. When GPS starts again (Resume, Try again) `lastPosition` is cleared until the first new fix, so an
old spot never counts as the current position or section. After an app start while paused there is no position until Resume.
**Keep screen on:** an app-bar toggle, stored per device (`keep_screen_on` in SharedPreferences, `keep_screen_on.dart`). The screen
calls `WakelockPlus.toggle` while it is open and `disable` when it closes. A tap shows a 2 s snackbar saying which way it went (developer's request: a
tooltip only shows on a long press, which a thumb in the field never does); the tooltip stays as TalkBack's label. `wakelock_plus` is pinned at 1.8.0 (CONVENTIONS A.4):
1.8.1+ needs `dbus ^0.8`, which conflicts with `geolocator_linux`'s `^0.7`.
**Tracking messages:** the interruption, problem and save-problem rows moved from `TrackingStatusCard` into `TrackingMessages`, used
by both the card and the screen.
**Placeholders:** Add butterfly (`TODO(T045)`), Add plant (`TODO(T052)`), Add habitat (`TODO(T054)`) and Finish (`TODO(T040)`) show
"coming in a later version".
**From the code review:**
- Only `WalkingTimeFigure` ticks every second, so the map is rebuilt only when data changes.
- Pause/Resume is disabled when this phone does not record the visit's route, since another phone would send its own `paused_seconds`.
- A "Tracking interrupted" still waiting for its first fix survives a pause.
- `saveProblem` stays for the rest of the visit, across pauses.
- `visitRouteProvider` and `currentSectionProvider` are `autoDispose`.

**Cloud cover starts at 0 % (developer's request, amends D-059):** the start form's slider sat at 0 while showing "Not set", which
looked like a value. Now the value is 0 % from the start (a draft without one opens at 0 %), so the screen and the stored value agree.
Start no longer asks for cloud cover; the hint reads "Fill in temperature and wind".
**Empty lines (found by the developer):** flutter_map asserts when a `Polyline` has no points (it builds its bounding box from them).
Right after Start the route is empty until the first fix, so the map flashed a red error. The route layer is drawn only from two
points, and `TransectMap` skips an empty transect or section line, which can occur while it is still loading.

Not taken: returning the section index from `currentSectionProvider` instead of finding it again in the screen (a few sections, a
cheap search). Also not taken: drawing the route when `TransectMap` has no transect line: a visit starts from a transect on the phone,
so the line is there.

## D-064 · Mobile UI: one widget per file, screens in `ui/`, the rest in `ui/widgets/`
2026-10 · accepted · T039 (developer's request)
Screen files had grown to 300–600 lines with several widgets each, which made them hard to read. Now:
- `features/<feature>/ui/` holds the screens (the widgets the router opens) and UI helpers that are not widgets
  (`tracking_permissions.dart`, `project_period.dart`).
- `features/<feature>/ui/widgets/` holds every other widget, **one public widget per file**, the file named after the widget
  (`VisitHeader` → `visit_header.dart`). A `State` class stays in the file of its widget, and a private helper (a formatter, a
  constant) stays in the file of the one widget that uses it.
- Dart privacy is per file, so the moved widgets lost their `_`: names say where they belong (`FormSectionTitle`,
  `DetailSectionTitle`, `SyncSectionTitle` are kept apart rather than shared, since they differ or belong to one screen each).
- The loaded body of a screen that first waits for data is a `…View` widget (`ActiveVisitView`, `TransectDetailView`,
  `ProjectHomeView`); `StartVisitForm` is the start-visit form's.
- `TransectMap`, `ProtocolSummary` and `TrackingStatusCard` moved into `ui/widgets/`. `trackingTime` moved with `TrackingMessages`,
  and the sync screen's operation label became `operationLabel` beside `entityTypeLabel` (`sync_error_message.dart`), since both
  cards use it.
Not taken: `part` files (they keep `_` names but split one library over files, which reads worse) and one folder per screen.

## D-065 · Butterfly observations: rules in `observations.services`, validation status on create only, first push delete, skeleton removed
2026-10 · accepted · T044, *builds on D-049, D-050, D-052, D-053, D-058, D-062*
**Services (`apps/observations/services.py`)** copy the shape of `surveys.services`: build or change the instance
(`build_new_observation`, `apply_observation_changes`), then `save_observation` (checks the table's constraints, so a broken rule is a
400 with a message, then `save_with_reason`). REST, push and admin call them.
- **Context (`_check_context`):** the project is live; the user is an admin or a member (else 403); the taxon is not soft-deleted
  (a *retired* taxon is allowed, D-043); a visit must be visible through `visits_for(user)` (so a researcher cannot add to someone
  else's visit), in the same project, and unlocked; the section must be live and on the visit's transect, or, with no visit, on a live
  transect of the project.
- **Recorder (`_check_recorder`):** a researcher records as themselves (the default when `recorded_by` is left out); an admin may name
  any project member or admin.
- **Lock (amends D-062's list):** `_lock_visit` loads the visit `FOR UPDATE` and calls `ensure_unlocked` first in update, delete and
  push delete. `guard_observation` is the push guard, so a stale update or delete of an observation of a locked visit is
  `visit_locked`, not a conflict. `project` and `survey_visit` cannot change (400 "Cannot be changed"); a changed section, taxon or
  recorder is checked again.
- **Admin:** `check_admin_edit` / `admin_save_observation` as for visits. No add; an observation of a locked visit opens read-only;
  `behaviour` is a checkbox field; the validation fields, `quality_flags`, project, visit and `photo_count` are read-only.
**`validation_status` is set on create only (decision 2026-10-28):** `pending` for confidence `photo_required`,
`expert_review_required`, `unknown` or `genus_only`, or when the taxon has `photo_required` (a new observation never has a photo yet);
else `not_required`. A value the client sends is never read (the sync serializer has no such field). A later PATCH of the confidence
or taxon does not recompute it, and neither does a photo arriving in T049: re-evaluation belongs to T055 (W01) and T057.
**Server-owned fields:** the sync serializer excludes `created_by`, `updated_by`, every `validation_*` field and `quality_flags`, so
push, REST POST and REST PATCH ignore them; the pull row has none of them either. `photo_count` is a computed output field
(`services.photo_count`, always 0 until T049, `TODO(T049)`); there is no column.
**First push `delete` and REST DELETE:** push delete uses `soft_delete_pushed` (D-053) and a second delete is `applied` again (D-050).
REST `DELETE /observations/{id}` is 204 with reason "REST API"; the row then leaves `observations_for`, so a second call is 404.
There is no list endpoint (outline 14).
**`contained_by` VERIFY:** Django 5.2 renders `models.Q(behaviour__contained_by=Behaviour.values)` in a `CheckConstraint` correctly,
as `CHECK ("behaviour" <@ (ARRAY['flying', ...])::varchar(20)[])`, so no `RunSQL`. The serializer maps the array to
`ListField(child=ChoiceField)` and `validate_behaviour` drops repeated values, keeping the order; the model field keeps `blank=True`,
or DRF would reject an empty list.
**Names:** index names are shortened (`butterfly_obs_*`, Django allows 30 characters); a GIN index on `quality_flags`, as on visits.
**Skeleton drop:** `core/0004_drop_skeleton_ping` drops the view `geo.skeleton_pings`, then the model; reversing recreates the view.
The pygeoapi `skeleton-pings` collection is removed in T044, not T068 (`resources: {}` until T068 adds the real ones; pygeoapi starts
and lists no collections). The `/skeleton/pings` endpoint, the Drift table, the debug screen and its route are gone.
`docs/architecture/skeleton-findings.md` stays as the historical record.
**App (schema v9):** `butterfly_observation` table (name equals the entity type), filled by pull; no entry UI until T045. `from8To9`
drops `skeleton_ping`, creates the table and clears the pull cursors (as `from5To6`), so observations the server sent before the
upgrade are pulled again. A locked visit's queued, never-sent observation changes are rejected like the visit's own (D-062). The
header's observation count reads the table (`watchObservationCount`). Not done: dropping a never-sent visit's observations on discard
(`TODO(T045)`), since rows exist only from T045.


## D-066 · Quick butterfly entry: stored `searchText`, a fix of its own when there is no live one, Undo is a sync `delete`
2026-10 · accepted · T045, *builds on D-063, D-064, D-065*
**Sheet:** Add butterfly opens `QuickButterflySheet` (`features/observations/`). A tile only selects, so a repeat species is open, tap, Save
(3 taps; T073 measures it). The count starts at 1 each time. Recent (last 8 used in the project) and Favourites show while the search is
empty. The sheet returns `(id, label)`, and the active visit screen shows "Saved: name × count" with Undo for 10 s (`persist: false`: in
Flutter 3.47 a snackbar with an action never closes by itself otherwise). Undo uses the repository captured before the sheet opened, so it
works after the screen is left.
**Search:** `taxon.searchText` is a **stored column** (as T019 specified), built on pull and backfilled by the v10 migration. It holds the
scientific, Serbian and English names lower-cased without diacritics (`search_text.dart`). **`đ` becomes `dj`**, so typing a plain "d" does
not find it. Taxa are filtered in memory on every key. Measured on the phone (debug build, 300 taxa): at most 0.46 ms, against the 100 ms
criterion. The picker lists taxa that are `active`, not retired and not deleted.
**Position:** the newest fix is used only when it is **live** (same visit, recording, not paused): `lastPosition` is kept during a pause, so a
paused "Record anyway" would otherwise store an old spot. Without a live fix, Save asks `currentPositionProvider` for one fix (up to 15 s,
then the last known position) behind a spinner, and stays open with the reason if that fails. The sheet cannot be closed while it waits.
**Section (decided with the developer):** with a live fix it is `currentSectionProvider`. With a fresh fix it is worked out from that fix
(`sectionAt`, extracted from the provider), not read from the tracker, whose position is stale or cleared in that case. Accuracy is rounded to
one decimal (`Decimal(6,1)` on the server). Confidence is `confirmed_in_field`, source `transect`, recorder the signed-in user.
**Undo:** a sync `delete`. A create the server never saw disappears with its queue item. A synced row is soft-deleted and a `delete` with
`baseVersion` is queued (shown on the phone, then in the server). The usage is recorded in the same transaction as the create, so Undo does
not roll back "recent". The sync screen's "Sync finished" snackbar replaces the Undo one: pressing Sync now within the 10 s loses the Undo.
**`taxon_usage`** is local only (no `SyncColumns`, no foreign keys): favourites are per device (ticket text).
**Discard (closes D-065's open point):** discarding a never-sent visit create also deletes the visit's observations and their queue items
(an observation cannot reach the server before its visit).
**Shown by hand** on the phone and with throwaway tests in `tmp/t045/` (not committed, D-021): the v9 to v10 migration and backfill, the
discard rule and the rounding. A Niš test project (`tmp/t045/seed_nis.py`, not committed) puts a transect under the developer's test spot.


## D-067 · Validation rules: pure rule modules called from `save_*`, rule IDs as messages, V06 split, zone on the protocol
2026-10 · accepted · T055, *builds on D-050, D-058, D-059, D-065, D-066; narrows the ticket text*
**Spec and code:** `docs/requirements/validation-rules.md` lists every rule (V01-V08, W01-W04, W06, W07; W05 is out of scope). The server rules
are pure functions in `observations/rules.py` and `surveys/rules.py` (no database, so `SimpleTestCase` runs them); the app has the same in
`lib/core/validation/` (`observation_rules.dart`, `visit_rules.dart`). Each rule is one small function with a `# V04`-style comment.
**Called from the services, not the serializers (narrows the ticket's "called by DRF serializers and the push service"):** REST, push and admin
all reach `save_observation` and `save_visit`, so the rules run there, before `validate_constraints()`. One place covers every caller.
**The message is the rule ID.** A violation is `ValidationError({"observed_at": ["V04"]})`, which `error_body` already turns into
`{"code": "validation_error", "fields": {...}}`; push stores the same body (D-050). The serializers the rules sit behind give the IDs too
(`count` `min_value` = V01, required `observed_at`/`geometry` = V02, `invalid_choice` = V07, `WritableGeoJSONField` `wrong_type`/`invalid` = V08;
`behaviour` is a plain list of strings checked in `validate_behaviour`, so a bad item is one `["V07"]` and not one error per index). The app's
`ruleMessages` map the IDs to sentences, and `syncErrorMessage` shows "Not accepted: <sentence> (<field>)."
**V03** accepts `in_progress`, `completed`, `synced` and `reviewed` (`synced` and `reviewed` are "completed" seen from the server: a phone that
pushes after the visit moved on must still be accepted). A locked visit is already `visit_locked` before the rule runs. A transect
observation with no visit is V03 as well.
**V04** applies to every observation that has a visit, whatever its source (the ticket text names no source).
**V06 is split.** The server enforces only "confirmed zero but has observations": it rejects a visit with `zero_observation_confirmed` that has
live transect observations, and a new or changed transect observation on such a visit. "Completed with 0 observations needs the tick" is in
Dart only (T041 calls it on Finish; the admin sees it at review, T043). Reason: a visit never sent before it was finished reaches the server as
one coalesced create with `status = completed` (D-051), ahead of its observations in the queue, so the server would see 0 and reject a good visit.
**W01** is the existing `validation_status = pending` on create (D-065); `initial_validation_status` calls the rule function. `photo_count` is
0 until T049. **W03/W04** fire on `oviposition` and on `life_stage = larva` and always will until T051 adds the host-plant link
(`TODO(T051)` on both sides); there is no UI for them yet (`TODO(T046)`, the quick entry cannot set behaviour or life stage). The server has
`visit_warnings` (W06, W07) for the spec and tests; no service calls it because warnings are not stored.
**Time zone (decided with the developer):** every stored time is UTC. Only the protocol's wall-clock settings (the daily window and the season
dates) need a zone, so `ProjectProtocol.time_zone` (an IANA name, validated with `zoneinfo`, default `Europe/Belgrade`, set per project in the
admin) holds the study site's zone and W07 on the server reads it. A project abroad picks its own. The app first used the phone's zone for
W07; since T104 it reads the protocol's zone too (see D-094). Existing protocol rows kept their `server_version`, so phones were not sent the
new field until a row changed; D-094 resets the pull cursors to fix that.
**App wiring:** `createQuick` and `VisitRepository._create`/`_update` run the rules and throw a `StateError` with the messages (today only
V07 can fire on a visit write, because the app cannot complete a visit before T040). `PositionLine` uses `isPoorAccuracy` (W02). The quick
sheet shows the W01 line for a photo-required species. `weather_check.dart` (W06) and `protocol_window.dart` (W07) moved from the visits and
transects domains to `core/validation/` (`git mv`), and the visit codelists (statuses, cancel reasons, precipitation) moved there too (`visit_values.dart`), so nothing in `core/validation` imports from `features/`.
**`mark_reviewed` and locking now go through V05** (they save through `save_visit`): an old visit without end weather and without a reason gets
a field error in the admin. Intended.
**Tests (an exception to D-021, as D-058, asked for by the ticket):** `observations/tests.py` and `surveys/tests.py` (`SimpleTestCase`, 37
tests), `test/validation/*` and `test/sync_error_message_test.dart` (plain Dart, no Drift; `flutter test`, 50 in all).


## D-068 · Finish visit: pause list, track point count, coverage and gaps on the phone
2026-10 · accepted · T040, *builds on D-051, D-060, D-061, D-062, D-063, D-064, D-066, D-067*
**Two new `survey_visit` fields (decided with the developer), sent by the phone.** `pauses` (server `JSONField`, Drift text column, default
`[]`) is the list of `{"started_at", "ended_at"}` in UTC. `VisitRepository.resume` appends the pause it closes and sends `pauses` in the same
`update` as `paused_seconds`; Finish does the same for a pause still running. It closes D-063's "only the total paused time is stored" point
for T038, T040 and T056: the Finish screen leaves pauses out of the GPS-gap warning, and T056's `gps_gap` ("outside pauses") reads the same
list. `track_point_count` (nullable integer) is how many points the phone recorded, sent on Finish; it closes D-062's "T040 sends the count",
and T043's Lock compares it with the points the server has. Null for a visit finished before T040 or through REST.
**`validate_pauses`** (sync serializer, so push and REST): a list of at most 500 dicts with exactly `started_at` and `ended_at`, both ISO 8601
with a UTC offset, `ended_at` not before `started_at`. They are stored as UTC strings with a `Z`. A bad value is a 400 with `fields.pauses`.
Both fields are read-only in the admin (`fixed_fields`). A stale update carrying `pauses` merges with a server edit (`_merge` compares the
lists as JSON; checked in `tmp/t040/smoke.py`). Drift is at schema 11; no cursor reset, the defaults agree with the server's.
**Finish order:** (1) `VisitRepository.checkCanFinish` runs the V05/V06/V07 rules without writing and without touching the tracker; a
`VisitRuleError` (field to rule IDs) is worded for the observer by the screen; (2) when this phone recorded the route,
`TrackingController.stop()` flushes the buffer; (3) `VisitRepository.finish` closes a running pause (`closePause`, shared with Resume),
works out `duration_seconds` (never below 0), counts the points and sums the distance, checks the same rules again, and queues one `update`
with only the fields that changed; (4) a sync starts without waiting; (5) go to the transect detail with "Visit saved". **If the save is
refused after the tracker was stopped** (an admin's lock or a cancel arrived by a pull in those seconds), `TrackingController.restart()` starts
tracking again; it does nothing when the visit is no longer in progress.
**Count and distance only from the recording phone:** `finish` sends `track_point_count` and `distance_walked_m` (one decimal, the server's
`Decimal(8,1)`) only when the visit's `deviceId` is this phone's. A visit walked on another phone has no points here; the Finish screen then
shows "The route was recorded on another phone." instead of coverage and gaps. The screen decides this from `deviceVisitInProgressProvider`.
**Coverage** is defined in `protocol.md` §6 (samples every 10 m plus the end point, usable point within the limit, fewer than 2 usable points
gives none), in `route_coverage.dart`, and is only a warning. The accuracy rule is `isUsablePoint`, extracted from `routeLengthM`.
**GPS gaps** (`gps_gaps.dart`): for each pair of consecutive points (all points, recorded order) the time between them minus its overlap with
the pauses; a gap when that is more than `gps_gap_s`. The stretch from the last point to now is checked as well (`trailingGpsGap`), with a
pause still running counted as a pause; it is worked out on each build because it moves with the clock. The screen lists at most 5 and counts
the rest. The slow parts (distance, coverage, the pair gaps) are `RouteStats`, worked out once per route and not on every keystroke.
`parsePauses` skips a bad item instead of returning an empty list, because the list is sent back on Resume and Finish.
**True zero moved here from T041:** with 0 live `source = transect` observations the screen shows T041's checkbox ("No butterfly was seen
during the complete standardised visit.") and sets `zero_observation_confirmed`; without it rule V06 (Dart) blocks Finish. T041 keeps the
cancel reasons, the export outcome and its tests. **Cancel visit** is a placeholder until T041 (`TODO(T041)`).
**Moved out of the start form** so both screens use them, without changing the start form: `temperatureFormatter` and `parseTemperature`
(`ui/temperature_input.dart`) and the Beaufort sheet (`ui/widgets/wind_picker_sheet.dart`). Cloud cover starts at 0 % (D-063);
precipitation is one column for the whole visit and is not asked again.
**Warnings** (none blocks): end weather missing or outside the protocol (V05/W06 for the end values only), coverage, GPS gaps, outside the
season or the daily window (for `startedAt`), and observations a hard rule would refuse today (`ObservationInput.fromObservation`,
`visitStatus: 'completed'`). Coverage and gaps read the stored points, which lag the live position by up to 30 s (D-061).
**Checked without the UI** (the developer runs the phone steps, `tmp/t040/UI_TESTS.md`): `tmp/t040/smoke.py` (push with both fields, a bad
`pauses`, a coalesced completed create, the admin page) and throwaway Dart tests in `tmp/t040/mobile_tests/` (the v10 to v11 migration,
coverage and gaps cases, the pauses round trip). Not committed (D-021).

## D-069 · Cancel flow: V09, observations of an aborted visit kept, outcome from the flag, "not conducted" from the start form
2026-10 · accepted · T041, *builds on D-051, D-054, D-067, D-068*
**Four reasons, two groups (decided with the developer).** `not_conducted` is for a visit that was never started, `aborted_weather`,
`aborted_other` and `invalid_protocol` for one that was. New hard rule **V09**: `cancel_reason = not_conducted` exactly when `started_at`
is empty (error on `cancel_reason`). It reads `started_at`, not the previous status, because `steps_between` takes a visit that was created
offline and cancelled from draft straight to `cancelled`, even if it was started. The app offers only the fitting reasons
(`startedCancelReasons`); the server rejects a mismatch. `surveys.services.check_admin_edit` now runs the visit rules too, so an admin edit
that breaks V05, V06 or V09 is a form error and not an exception from `save_visit` after the form. In the admin the rule ID is never
shown: `core.admin.add_validation_errors` replaces it with a sentence and marks an editable field in red (V09 marks *Started at*, because
*Cancel reason* is read-only there). The visit admin and the observation admin both use it; the sentences are in each `admin.py`.
**Observations of an aborted visit are kept.** V03 (both sides) also accepts a transect observation on a `cancelled` visit with a
`started_at`. Without it, a visit aborted offline loses its butterflies at sync: the coalesced create (`cancelled`) reaches the server
before the observation creates (D-051). A not-conducted visit still takes none. The quick entry stays in-progress only (D-066). The visit
is not a valid visit (protocol §6), but its records stay in species lists and exports.
**Outcome from the flag.** `SurveyVisit.outcome` is `true_zero` or `completed_with_records` from `zero_observation_confirmed`, not from a
count: the app enforces V06 both ways on Finish (D-067) and an export costs no query per row. Cancelled gives `cancelled:<reason>`, a draft
or a visit in progress `""`. T064 puts it in the exports; the admin shows it as a read-only column and field.
**The note is the `notes` field** (no new column, no migration). The sheet starts with the visit's notes and `notes` is sent only when it
changed (D-054).
**Not conducted is recorded from the start-visit form** ("Not conducted…" in the app bar), with or without a saved draft: no draft creates
a `cancelled` visit with no `started_at` and the default values (the form's weather is not stored, the walk did not happen); a draft is
cancelled and keeps its stored values. No tracking permission is asked. The transect's "My visits" list now also lists cancelled visits
without a `started_at`, dated by `created_at` (`watchListedVisits`).
**One end-of-walk calculation.** `VisitRepository._endOfWalk` (closed pause, `duration_seconds`, and when recorded here the track point count
and distance) is shared by `finish` and `cancel`; `finish` behaves as before. `cancel` leaves the end weather and the true-zero flag alone,
and the Finish screen stops the tracker first, as for Finish.

## D-070 · Lock and unlock actions: a reason for each, refuse a short track, unlock goes to `reviewed`
2026-10 · accepted · T043, *builds on D-058, D-062, D-068; closes D-062's open point on the lock and missing track points*
**Services:** `surveys.services.lock_visit(visit, admin_user, reason, allow_missing_points=False)` and `unlock_visit(visit, admin_user,
reason)`, next to `mark_reviewed`. Both move the status on the instance (`transition()`) and save through `save_visit` with the admin's
reason, so the history row's `history_change_reason` is the text as typed. The caller holds the visit row `FOR UPDATE`; `push_track_points`
locks it too, so the point count and the lock cannot interleave with a batch. Locking a locked visit fails in `transition()` (the table
has no (locked, locked)); `unlock_visit` refuses a visit that is not locked with `InvalidTransition("This visit is not locked.")`. No API
endpoint (the ticket: locking is admin-only).
**Unlock goes `locked → reviewed`** (the table's move; `transition()` clears `locked_at`, `locked_by` and `lock_reason`, the history keeps
them). **Unlock does not run the input rules** (`save_visit(check_rules=False)`; the table's constraints still run): a rule or protocol threshold
that tightens after the lock must not leave the visit locked, because its page is read-only and the admin could not fix it first. Lock still runs them. The lock reason is the reason typed in the action; the unlock reason lives only in the history row.
**Missing track points: refuse, with an override (decided with the developer).** `missing_track_points(visit)` is `(server, phone)` when
`track_point_count` is set and the server has fewer live points, else None. `lock_visit` refuses such a visit with "The server has N of M
track points; wait for the phone to sync, or tick 'Lock even if track points are missing'" (a DRF `ValidationError`, code
`track_points_missing`, on the field `track_point_count`). The lock form has that checkbox, unticked by default. A visit with no count
(finished before T040, or through REST) is never blocked. The Lock page lists the shortfall per visit before the admin confirms.
**Admin:** one loop, `SurveyVisitAdmin._apply_to_each` (it posts the success count only when something changed or nothing was refused), for Mark as reviewed, Lock and Unlock: each visit in its own transaction, reloaded
`select_for_update()` (never the changelist queryset: `FOR UPDATE` does not combine with its `GROUP BY` count), an `APIException` is
collected as `<visit> (<sentence>)` in one ERROR message and the others still change. A rule ID (`V05`...) in a refusal is turned into
its sentence with `_explain_rule`. Lock and Unlock ask for the reason on an intermediate page
(`admin/surveys/surveyvisit/visit_reason.html`, the pattern of `synonymise_into_existing`): `VisitReasonForm` (at least 10 characters after
trimming) and `LockVisitForm` (adds the override). Opening the page changes nothing; the form posts back with `apply`.
**List:** columns transect, observer, start, duration (`h:mm`), distance, observation count (annotation counting live observations),
status, flags, then outcome, project and last modified (the count is annotated on the list only, not on the change and history pages). Filters: project, transect and observer (only those with visits), status, start
date, and flag. `QualityFlagFilter` takes its values from the distinct flags in use on live visits (`unnest(quality_flags)`), so it shows nothing until
T056 sets a flag and needs no change then. **Inline:** `ObservationInline` is a read-only summary of the live observations, ordered by
time, with a "View" link to each (Django shows view, not change, for an inline that cannot be changed); the route map was already on the
page (T036). The inline is shown on a locked visit too. Saving an unlocked visit with the inline present was checked.
**Shown by hand:** `tmp/t043/smoke.py` (run in the container, not committed, D-021).

## D-071 · Battery saver and GPS gap banner
2026-10 · accepted · T038, *builds on D-061, D-063, D-068*
**Mode.** Battery saver records at the protocol's `gps_interval_battery_saver_s` (default 15 when the protocol is not on the phone) with
`LocationAccuracy.medium`; normal mode keeps `high`. `LocationSource.positions` now takes the accuracy. The per-device interval override
(Settings, T037) does not apply in saver mode: the observer asked for the saver explicitly. The notification reads "Battery saver:
recording the route every N s".
**Remembered across a restart (decided with the developer).** While the mode is on, the visit's id is stored in `SharedPreferences`
(`battery_saver_visit_id`, `core/location/battery_saver_visit.dart`, same shape as the interval override). `TrackingController._start` starts
in saver mode when the stored id is the visit's id; turning the mode off removes the key. An id left from an old visit matches no new visit.
**Switching** restarts the GPS stream through the `_change` chain (`setBatterySaver`), without `resume`, so no "Tracking interrupted"; the
map dot is gone until the next fix, as after a pause. On a paused visit or with GPS not running only the mode is stored and the next start
uses it. `survey_visit.battery_saver_used` is queued as an `update` the first time the mode is turned on (`VisitRepository.markBatterySaverUsed`)
and never cleared: "used" means at any point of the visit. It is written before the mode changes, so a visit that cannot take the write
keeps the old mode.
**Automatic switch.** `battery_plus` (A.4) is read when tracking starts and then every 60 s. Below 20 % the mode turns on, once per visit
in each run of the app (`_autoSwitchedVisitId`), so an observer who turns it off again is not overruled. The screen shows the snackbar
"Battery below 20 %: battery saver is on" from the `batterySaverAuto` flag, which stays set until the screen has shown it. A phone that
cannot report its level skips the check.
**Banner.** `GpsGapBanner` shows "No GPS fix for N s" when more than `gps_gap_s` (default 60) seconds passed since the newest fix arrived (the phone's clock at
receipt, `TrackingState.fixReceivedAt`, not the fix's own time, which can be old: a cached first fix, a replay), or since
GPS started (`TrackingState.recordingSince`) when none has come yet. It rebuilds every second, stays quiet while paused or when GPS is not
running (the "Try again" problem row covers that), and goes with the next fix. It is live feedback only; the stored gaps are the Finish
warnings (T040, `gps_gaps.dart`, pauses left out) and the server's `gps_gap` flag (T056).
**Gaps on the visit summary** (criterion 4) was already met by T040; nothing was built for it.
**Testing the automatic switch.** battery_plus reads `BatteryManager.BATTERY_PROPERTY_CAPACITY` (the real charge), so `adb shell dumpsys battery set
level 15`, which only changes the battery broadcast, does not trigger it. To try it on a phone, raise `_lowBatteryPercent` above the real level for one run.
**Found in review.** The "battery below 20 %" listener must not show its snackbar during `initState`, so a flag set before the screen opened is handled after
the first frame. The snackbar of the toggle is shown after the change, with the interval GPS uses. The automatic switch is skipped when GPS is not running
(for example after a pause) and sets `_autoSwitchedVisitId` only when it goes ahead. The toggle's state flips at once, before GPS has restarted.

## D-072 · Photos: upload steps, dedup by SHA-256, relative upload_url, no lock on upload, MinIO user
2026-10-29 · accepted · T049, T050, *the T049 part of D-026 is done*
**Scope.** The ticket asks for push `create` only. T049 also registers `update` and `delete` (plus a read-only
Photo admin and a photo inline on the observation admin): a resent `create` of an existing row becomes an update in
`_merge` (D-052), which fails with a 500 when there is no `update` handler, and T050 needs delete and "mark primary" to
sync. `sha256`, `mime_type`, `file_size` and `observation` cannot change after the create (400 "Cannot be changed.");
`is_primary`, `local_path`, `captured_at`, `width` and `height` can. `observation` is required until T051 adds the plant
parent and the "exactly one parent" CHECK.
**Server-owned fields.** `storage_key`, `upload_status`, `uploaded_at` and `metadata_json` are `server_owned` in the
registry (a push never sets them, and the server's own upload saves never cause a merge conflict). The pull has no
`storage_key` and no `metadata_json`.
**Upload steps.** `init` checks that `sha256`, `file_size` and `mime_type` equal the pushed record (422
`upload_mismatch`; the record is the truth). If a photo with the same SHA-256 and type is already `uploaded` (live or
deleted), the new photo is linked to its `storage_key` at once (`exists`); else `upload_required` with a **relative**
`upload_url` (`/api/v1/attachments/<id>/content`, for the reason of D-013: the phone sees the laptop under different
host names; dio resolves it against its base URL). `PUT` streams `request.stream` in 64 KiB chunks to a temp file,
hashing as it goes, and checks Content-Type (415), a Content-Length (411), the size limit (413), size and hash (422),
the magic bytes, that Pillow can open the file and that it has at most 100 million pixels (422), then stores it. A PUT
with a Content-Length of 0 is a 422 too. `init` links to an existing object only if that object is still in storage. It does not touch the database and may be
repeated until `complete`; after that it is 409. `complete` makes the thumbnail (EXIF orientation applied, 400 px on
the long edge, JPEG quality 85) and sets `storage_key`, `upload_status` and `uploaded_at`; it is idempotent.
**`server_version` in the responses.** `init` (when it links) and `complete` save the row, which bumps
`server_version`. A stale `delete` is always a `SyncConflict` (D-052), so both responses return the new
`server_version`: T050 must store it, or a later delete of an uploaded photo would be a conflict.
**For T050.** `upload_url` is a root-relative path that already starts with `/api/v1`: resolve it against the host (the
base URL's origin), not by appending it to a base URL that ends in `/api/v1`. The one-primary rule is a plain unique
index checked per mutation, so a push that moves "primary" from one photo to another must send the unset first.
**Keys.** `photos/<aa>/<bb>/<sha256>.<ext>` with `.jpg` for JPEG and `.png` for PNG (the ticket says `.jpg`; the object's
name matches its type). `thumbs/<sha256>.jpg`. `put_original` checks `exists()` before `save()` because
`AWS_S3_FILE_OVERWRITE = False` makes django-storages rename a second copy; if a parallel PUT still wins the race, the
suffixed copy is deleted. **Stored objects are never deleted**: several records can share one, and a soft delete keeps its
row; cleaning up orphans is out of scope. Deduplication works across users: anyone who sends the exact bytes' SHA-256
for their own photo record is linked to the object without uploading. That reveals nothing they do not already hold
(they know the hash of the bytes), and they can only reach it through their own record.
**Locked visits.** `init`, `PUT` and `complete` do not call `ensure_unlocked` (D-062). The metadata was accepted before the
lock, and the bytes only fulfil a record whose `sha256` is frozen; refusing them would leave the photo `pending` for
ever. Create, update and delete of the record do call it (`build_new_photo`, `apply_photo_changes`, the push guard).
**`DATA_UPLOAD_MAX_MEMORY_SIZE` is left alone.** Django checks it only when it reads `request.body` or the POST data, and
the PUT view reads `request.stream` (and has `parser_classes = []`). A 14 MB PUT through nginx got through to the hash
check (422 on the random bytes) with the default of 2.5 MB; a 16 MB body gets Django's 413 JSON error and a 21 MB body
nginx's own 413 (`client_max_body_size 20m`).
**Downloads.** `GET /photos/<id>/content` and `/thumbnail` accept JWT or the session login, so the admin pages can show
the images; session auth enforces CSRF only on unsafe methods. Only an `uploaded` photo in `photos_for(user)` (the owner,
or an admin) is served; anything else is 404.
**MinIO user.** Django no longer uses the root user. `scripts/minio-setup.sh` (idempotent; docs/setup/minio.md) creates the
bucket, the policy `butterfly-django` (list the bucket; get, put, delete and multipart on its objects) and the user from
`AWS_ACCESS_KEY_ID` / `AWS_SECRET_ACCESS_KEY`; compose requires both. `restore.sh` runs it after the bucket mirror
(`down -v` wipes MinIO's users). Checked: `create_bucket` with the user's credentials is `AccessDenied`.
**Verification (D-021, no automated tests).** `tmp/t049/smoke.py` (not committed) covers push create, update, resend,
primary rule and pull; init, PUT, complete, GET and thumbnail (200x400 from an 800x400 JPEG with orientation 6); the
dedup of MVP criterion 9 (one stored object for two records); PNG; the limits; a locked visit; and soft delete. The
size paths and a full round trip were run with curl through `:8080`.

## D-073 · Start visit tile: visit in progress, drafts sheet, list by distance; unbuilt tiles disabled
The **Start visit** tile on project home (T105) reads Drift only and decides in this order: (1) a visit in progress opens
its active visit screen; (2) else the user's drafts in the project are listed in a bottom sheet ("Continue draft · code ·
date", plus "Choose a transect"); (3) else, or on "Choose a transect", the transect list opens in distance order
(`/projects/:id/transects?sort=distance`; without a fix this equals code order, so the nearest is on top only when a
position is known). The code is `openStartVisit` and `StartVisitDraftSheet`. The sheet lists one draft per transect (the
newest), because the start form carries on with that one (`watchDraft`). `openStartVisit` reads the repositories' streams
with `.first`, not a provider's `.future`: Riverpod pauses a provider nobody listens to, so the `.future` never completes.
**A visit in progress in another project still opens** (the path uses the visit's own `projectId`). Only one visit is
walked and tracked at a time (T037), so sending the user to a drafts sheet while a walk is running would be wrong. This
goes beyond the ticket's "of this project".
**The start form is still reached only through the transect's checks.** A draft row runs `confirmProtocolWindow` (the
season/time-window dialog, moved out of `TransectDetailView` so both share it) and then `context.go(.../start)`. `go`
builds the whole stack (list, transect detail, form), so Back from the form lands on transect detail. A draft on an inactive
transect is a disabled row ("This transect is inactive"), as the detail view disables its button.
**Unbuilt tiles are disabled**, not silent: a `ProjectHomeTile` without `onTap` is greyed, has no ripple and shows "Coming
later". The ticket that builds a screen gives its tile an `onTap` (Free observation T047, Plants & habitat T052, Map T059,
Statistics T062). The "coming in a later version" snackbars on the active visit screen are untouched.

## D-074 · Visit and observation detail: routes, route stats from local points, extended fields when set
**Two read-only screens (T106), Drift only.** *Visit detail* is `/projects/:id/transects/:transectId/visits/:visitId`, nested
under the transect detail route and not under the active visit route, so Back returns to transect detail even when it is opened
with `go`. *Observation detail* is `/projects/:id/observations/:observationId`, under the project and not the visit, so the map
popup (T059) and observations without a visit (T047) can open it too; the visit's list opens it with `push`, so Back returns to
the visit detail. A My visits row opens: `draft` the start form (never listed today, `watchListedVisits` leaves drafts out; the
arm is there for completeness), `in_progress` the active visit screen, any other status the visit detail.
**Route stats and the route map need at least 2 track points on this phone** (D-060: points are not pulled). Without them the
map shows the transect and "Route not on this phone", and coverage shows "–". The distance falls back to
`distanceWalkedM`. `visitRouteStatsProvider` (`features/visits/domain/visit_route_stats.dart`) computes `RouteStats` once and
Riverpod caches it, so the slow coverage runs again only when the visit, its points, the transect or the protocol change.
A visit that never started ("not conducted") shows no summary, coverage or map.
**"Extended fields when set" means different from what a quick entry leaves**: sex other than `unknown`, life stage other than
`adult`, a non-empty behaviour list, non-empty notes. Microhabitat and flight direction are not shown (the ticket lists four
fields). Codelist values are shown by `observationValueLabel` (`snake_case` to sentence case), not a label table.
The visit summary card draws its divider only when it has section counts; the visit detail passes none, because its
observation list is already grouped by section.

## D-075 · Photos: in the quick sheet and added later, W01 warns but never blocks, upload after push
2026-10-30 · accepted · T050, T046, T107
**Where photos are added (the developer's choice).** In the quick butterfly sheet before Save (its buttons move to T046's
extended section later), and from the observation detail ("Take photo", "From gallery") until the visit is locked. A completed
but unlocked visit still gets photos; the server refuses photo changes only on a locked visit (D-072). The sheet holds
`DraftPhoto`s (a compressed file, no row); Save writes the observation and one `photo` create per draft in one transaction, the
observation first, so the queue sends it first. The first photo is primary. Closing the sheet without Save deletes the draft
files (`dispose` of the sheet state, which every way of closing ends in).
**W01 warns, never blocks.** For a species with `photo_required` Save and Finish work without a photo, because the butterfly may
have flown off and the count must not be lost. The warning shows in the sheet (until a photo is attached), in the observation
detail, and as the Finish screen's "Photos missing" tile with one tappable line per observation (it opens the detail; `push`, so
Back keeps what was typed). `ObservationRepository.watchMissingPhotos` is one query: live observations of the visit, species
`photo_required`, no live photo. The server keeps such observations `pending` validation (D-065). A species without
`photo_required` gets no warning anywhere.
**Compression.** JPEG quality 85, 2048 px on the long edge, EXIF applied (`autoCorrectionAngle`), EXIF dropped. The plugin
shrinks by `max(1, min(srcW / minWidth, srcH / minHeight))` of the raw picture, so asking for 2048 x 2048 would leave the long edge above
2048. The app passes the same `m = shortEdge * 2048 / longEdge` (floored) for both, so the scale is `longEdge / 2048` whichever way the
source size is reported (EXIF orientation may swap width and height), and a picture within 2048 gets `m = shortEdge`, scale 1. Width and height are read from the output file, because a rotation swaps them. The file the picker returns
is its own copy in the app cache, never the gallery original, so it is deleted after compression. The SHA-256 is computed in an
isolate. No `CAMERA` permission: the system camera app takes the picture.
**Upload (`PhotoUploader`), after push and before pull.** Only photos that are `pending`, not deleted, have a file on this phone
and have **no queue item**: a queue item means the server may not have the row yet, or a change is waiting. `init`, then `PUT`
(only for `upload_required`), then `complete`; the new `server_version` of `init` (exists) or `complete` is stored, or a later
delete would be a conflict (D-072). `upload_url` is resolved against the server origin. A 409 on the `PUT` goes on to `complete`.
A network error (no response) stops the loop and is the run's error, but the pull still runs and the run ends with that error
(a photo that times out must not stop the phone receiving data). Any other failure of one photo (a 5xx, an unreadable file) is
logged and the photo stays `pending` for the next run (as D-054).
**Refused uploads.** A 4xx that a repeat cannot fix (422 the file does not match its record, 415, 413, 404, ...) is permanent;
401, 408, 409, 429 and every 5xx are not. For a permanent one the uploader stores the server's error in the local-only column
`photo.upload_error` (the `[{code, detail, fields}]` JSON that `syncErrorMessage` already reads) and skips the photo from then
on. The sync screen's Errors section shows a `FailedPhotoCard` per such photo with **Try again** (`retryUpload` clears the error
and syncs) and **Delete photo**; the observation detail says "upload failed" under it. The column is not the server's `failed`
status, which the server owns and a pull would overwrite. A failed photo is not counted as "waiting". "Upload photos on Wi-Fi only" (Settings, default off) skips the step when the phone is
not on Wi-Fi or ethernet; that is not an error (a connection reported only as `vpn`, such as Tailscale, counts as allowed; `vpn`
with `mobile` does not), and the sync screen says why photos are waiting. The bytes are not in the sync screen's "data of the last sync" (the transfer
counter measures JSON bodies only).
**Primary changes.** `makePrimary` unsets the old primary and then sets the new one, as two queue items in that order (the
server's unique index is checked per mutation). `SyncRepository.write` got `mergeUpdate`: with false an update is never merged
into an unsent item, so "set primary" keeps its place after the unset (merged into an unsent create it could be sent first, and
the server would refuse the create). A deleted primary promotes the oldest remaining photo. A delete now cancels an unsent create **with** its later unsent updates
(`SyncRepository._enqueue`), not only when the create is the last item.
**Delete.** Soft delete through the queue; a create the server never saw is removed with its file. A soft-deleted, synced row
keeps its file until "Remove all local data", which now also deletes the `photos/` folder. Files are deleted after the outermost
transaction commits (`deleteFiles`), so a rolled-back undo never leaves rows without files. `makePrimary` and `delete` read the
row again inside the transaction instead of trusting the object the screen holds.
**Not handled.** Discarding a rejected observation (or visit) create does not clean up its photo rows, queue items and files: the photo
creates are then rejected by the server ("observation not found") and show as errors, and the files stay. Photos pulled from another
phone with `upload_status` pending are counted as "waiting" on the sync screen though this phone cannot upload them (T107). Files left over from an app killed during capture are not cleaned up. A camera result lost when Android kills
the activity is not recovered (`retrieveLostData` is not used). A pulled photo from another phone has a `local_path` with no
file: the detail shows "Photo not on this phone" (T107 downloads it). The pull cursors are reset in the v12 migration, so photo
rows already on the server are pulled once.

## D-076 · Manual environmental snapshots: refreshed in save_visit, Beaufort midpoints
2026-10-30 · accepted · T063
**Hook.** `save_visit` (the one place REST, push, admin edits, Mark reviewed, Lock, Unlock and `refresh_distance` all save through)
calls `environment.services.refresh_manual_snapshots(visit)` after the save when the status is `completed`, `synced` or `reviewed`
(`SNAPSHOT_STATUSES`). Push turns `completed` into `synced` in the same save, so the rows exist once the push returns. `locked` is
left out because a locked visit cannot change; Unlock moves it to `reviewed`, which refreshes the rows with no change.
**Update in place.** `refresh_manual_snapshots` works out the wanted start and end rows from the visit, then creates a missing
row, rewrites a row only when a value changed (with a new `retrieved_at`), and deletes a row whose moment no longer has weather.
A save that changes nothing (Mark as reviewed, Unlock, a new distance from `refresh_distance`) leaves the rows, their ids and
`retrieved_at` alone, so a later export or Phase 2 reference to a snapshot id stays valid. The partial unique constraint
(visit, source, moment) is the second guard against duplicates. Every way a visit changes ends in `save_visit`, including the
conflict resolution "keep client" (`push_update`), so no other hook is needed.
**Values.** Start uses `started_at` and the `_start` weather fields, end uses `ended_at` and the `_end` ones. Wind m/s is the midpoint of
the WMO Beaufort range (0 to 11), and force 12, which has no upper bound, takes its lower bound 32.7. The Beaufort value goes to
`raw_payload_json` as `{"wind_beaufort": n, "precipitation": "<category>"}`; `precipitation_mm` stays null because the visit stores a
category, not millimetres.
**Skipped moments.** A moment is not written when its time is null (`phenomenon_time_start` is NOT NULL) or when temperature, wind and
cloud are all null (the weather is missing, see `weather_missing_reason`): a row of nulls carries no data.
**No backfill.** Visits finished before T063 get their snapshots on their next save. Not a signal, so the table stays derived data
that `save_visit` owns; no trigger and no history (not a `SyncableModel`).

## D-077 · Exports: ORM querysets, help_text dictionary, `format` bypass
2026-10-30 · accepted · T064
**One module.** `apps/exports/` holds `datasets.py` (a `Dataset` per table: queryset, columns, time and project fields), `writers.py`
(CSV, GeoJSON and JSON as generators of text chunks) and `service.py` (`export`, `bundle`, `metadata`, `parse_filters`). The API calls
the service; the admin actions (T065) and the GeoPackage export (T066) will call it too. Querysets are ORM `.values_list()`
over the existing scoping helpers (`visits_for`, `observations_for`, `transects_for`, `sections_for`), read with `.iterator(chunk_size=2000)`,
not raw SQL: the scoping and the live-rows-only rule stay in one place. Rows of soft-deleted visits (and their track points) are not exported.
**Data dictionary.** Every exported model field has a `help_text` (units included); the migrations are `AlterField` only and generate no SQL.
Computed columns (lon, lat, outcome, effective taxon, codes from foreign keys) and the common `SyncableModel` columns (`id`, `created_at`,
`updated_at`) are described in `datasets.py`, so the base model does not change every app's migration. `metadata.json` reads both.
**Outcome.** `surveys.models.visit_outcome(status, cancel_reason, zero_observation_confirmed)` is the single definition (D-069); the
`SurveyVisit.outcome` property and the export row both call it. A draft or in-progress visit has no outcome (`NA`).
**`?format=` bypass.** DRF reads `?format=` as its own renderer override, so `format=csv` would be a 404. The export views use a
`content_negotiation_class` that always picks the JSON renderer (error bodies only); the global `REST_FRAMEWORK` settings are unchanged.
**Values.** CSV: `None` is the missing-value code (`EXPORT_MISSING_VALUE = "NA"`, `?na=` overrides, may be empty), booleans `true`/`false`,
times ISO 8601 in UTC (`+00:00`), decimals as strings, lists joined with `;`, JSON columns as JSON text. JSON and GeoJSON use `null` and
write decimals as numbers. GeoJSON has no `crs` member (RFC 7946, lon/lat); a dataset without geometry (visits, snapshots) has
`"geometry": null`. Points are `lon`/`lat` columns and lines `geometry_wkt` in CSV and JSON; `metadata.json` says `EPSG:4326`.
**Filters.** `project` matches the dataset's project path. `from` and `to` are inclusive UTC days (`>= from 00:00Z`, `< to+1 day 00:00Z`) on
`started_at`, `observed_at`, `phenomenon_time_start` and `recorded_at`; transects and sections ignore them, and `metadata.json` says so.
**Bundle.** `exports/bundle?project=` (required) writes the five CSV files plus `metadata.json` into a spooled temporary file and returns
it. It is not streamed: exports run in the request (D-014). Track points are large and only included with `track_points=1`.
**CSV formulas.** Text cells are written as stored. A note that starts with `=`, `+`, `-` or `@` is read as a formula by Excel and LibreOffice.
Not escaped, because a prefix would change the data and break the round trip; the exports are admin-only and the data comes from known
researchers. Open untrusted exports as text.
**Version columns are text.** `protocol_version` and `taxon_list_version` are strings (`1.0`, `2026.1 (GBIF RS)`). pandas and readr guess a number for
`1.0`, and `1.10` would become `1.1`, so analysts read them as text (`dtype=str`, `col_types`). The round-trip script shows the guess.
**Deferred.** `plant_resources`, `habitat_features` and `validation_history` have no tables yet (T051, T053, T058): 404 "Not available until
T0xx", and listed under `not_included` in `metadata.json`.

## D-078 · geo views: one migration per owning app, soft-deleted parents hidden
2026-11-01 · accepted · T067
**Three views now, two later.** `geo.transects`, `geo.transect_sections` and `geo.butterfly_observations` exist. `plant_resources` and
`habitat_features` have no tables yet (T051, T053), so their views are added by those tickets, as T067's own note says. T068 configures only the three.
**Migrations live in the app that owns the main table:** `transects/0005_geo_views` (two views) and `observations/0004_geo_views`. T051 and T053
add theirs in `resources`. Dropping a column a view uses, or changing its type, also needs the view dropped and recreated (PostgreSQL refuses otherwise).
**Soft-deleted parents are hidden too.** A view row needs its own `deleted_at IS NULL` and a live project (and a live transect for sections), the
same rule as `projects_for` / `observations_for` behind the exports (D-077). Otherwise the transects of a deleted project would be published.
**Labels.** Sections also expose `management_type_name_en`, because the criterion asks for codelist labels. Arrays (`behaviour`, `quality_flags`)
are comma-separated text. `recorded_by_name` is on observations because pygeoapi is admin-only (T069); remove it if pygeoapi is ever made public.
**No explicit `GRANT`.** `core/0001_schemas` sets default privileges for every view `django_app` creates in `geo`, and `core/0004` already relies on it.
**PostGIS objects.** `pygeoapi_ro` can read `geometry_columns`, `geography_columns` and `spatial_ref_sys` in `public`: PostGIS grants them to `PUBLIC`,
we grant nothing, and they hold no project data. That is what "cannot read any `public` table" means in practice.
**Spatial indexes.** A view cannot hold an index. Bbox filters (`ST_Intersects(ST_MakeEnvelope(...), geometry)`, as pygeoapi 0.24 builds them) use the
GiST indexes on the source tables through the view, so the views expose `geometry` unchanged: no cast, transform or wrapper. T102 measures it.
**No automated check (D-021).** The "select one row from every view" test is shown by hand, with `SET ROLE pygeoapi_ro`.

## D-079 · pygeoapi collections: three now, static extents, known limits
2026-11-01 · accepted · T068
**Three collections now, two later.** `transects`, `transect-sections` and `butterfly-observations` read the `geo` views from T067. `plant-resources` and
`habitat-features` have no views yet (T051, T053), and the image's entrypoint runs pygeoapi with `--fail-on-invalid-collection` and exits if a configured
collection is invalid, which would leave nginx waiting for a healthy pygeoapi. T051 and T053 add their collections with their views.
**VERIFY results (pygeoapi 0.24.0).** `time_field` works on a view: `datetime=` filters, queryables report `observed_at` as `date-time`, output is ISO 8601.
CQL2 `filter=` works (`cql2-text`, the default language). The container port is 5000, as compose and nginx already say. The OpenAPI document is regenerated on
every start by the image's `/entrypoint.sh` (`pygeoapi openapi generate`), so no code. There is no `editable`: create and delete answer 400, and `pygeoapi_ro` has no write rights anyway.
**`search_path: [geo, public]`.** The views are in `geo`; PostGIS's `geometry` type is in `public`. The role still has no grant on any `public` table (D-004, D-078).
The connection block is written once as a YAML anchor (`&database`) and reused; the extent as `&spatial_extent`. The anchors sit on the first collection, not in a top-level `x-` key.
**Extents are static metadata and filter nothing.** Spatial: all of Europe (`-25, 34, 45, 72`), chosen on purpose over a box fitted to Serbia (`19.7, 43.32, 21.96, 45.18`): the spatial extent is metadata only (pygeoapi never compares a query with it), so a project abroad would only misplace the initial map, and a wide box needs no edit. The cost is that the collection map and QGIS start zoomed out. A computed extent was rejected for T068 (start-up dependency, empty-view failure). Temporal: the earliest start to the
latest end of the live projects' seasons (2026-03-01 to 2026-12-31), on observations only, since the other two collections have no time field. Widen the temporal one when a season outside it is added.
**Known limits, recorded and not fixed (seven).**
1. `datetime=` on a collection without `time_field` (`transects`, `transect-sections`) answers 500 ("time_field not enabled"): provider behaviour. T070's CITE run may report it.
2. An unknown query property (`?nonsense=1`) is silently ignored and returns everything, so a typo looks like "no filter".
3. Without `sortby` there is no `ORDER BY`, so `OFFSET` paging is not guaranteed stable. Clients paging large data send `sortby=id`; the smoke script does.
4. On a fresh database pygeoapi does not start until `migrate` has created the views, and nginx waits for a healthy pygeoapi. The README's first-start order changed for that. `restore.sh` is unaffected: it restores the database first.
5. pygeoapi reads a view's columns and generates OpenAPI at start, so a migration that changes a view needs a pygeoapi restart afterwards.
6. A `datetime` window wholly outside the collection's temporal extent answers 400 "datetime parameter out of range" (`validate_datetime`), not an empty result. The extent is static, so
   observations dated outside 2026-03-01 to 2026-12-31 (a 2027 season) cannot be queried by `datetime` until the extent in the config is widened. Found by the smoke script's first run.
7. Harmless log noise: `int() argument ... NoneType` at `itemtypes.py:283` when `offset` is absent, and `unknown locale 'bbox'` (and `crs`, `host`, ...) on `f=html`. Only key names are logged.
**`server.url` stays `http://localhost:8080/ogc`**, the ticket's accepted limit: `next`/`prev` links and the HTML pages use it, so they only work from the laptop itself until it is changed (Tailscale name).

## D-080 · pygeoapi behind nginx `auth_request`: admin-only, three credential types, 60 s cache
2026-11-01 · accepted · T069
**Where the check lives.** nginx asks Django about every `/ogc` request (`auth_request /_auth` in both `location = /ogc` and `location /ogc/`; the exact block is needed, or the landing page stays open). Django's `OgcVerifyView` (`GET /api/v1/auth/verify`) answers 204 for an active user in `admin`, 401 with `WWW-Authenticate: Basic realm="ogc"` for none or bad credentials, 403 for a non-admin. It accepts `Basic`, `Bearer <JWT>` and `Token <key>`, in that order, so DRF takes the 401 challenge from the Basic class.
**Token scope.** `rest_framework.authtoken` is installed, but `TokenAuthentication` is **not** in `DEFAULT_AUTHENTICATION_CLASSES`: a personal token opens `/ogc` and nothing else, never the push API. The app is listed before `apps.accounts` so its permissions exist when `sync_admin_group_permissions` runs (the post-migrate ordering bug T109 tracks), and `authtoken` joins that function's labels so a non-superuser admin can create and delete tokens in Django admin (shown with an admin who is not a superuser).
**Deviations from the ticket's nginx block.** Any status from `/_auth` other than 2xx, 401 or 403 becomes a 500 for the client, so each line prevents a silent 500:
`proxy_method GET` (the subrequest otherwise inherits the client's method, and `POST /ogc/...` would hit a GET-only view); `Accept ""` (an OGC client's `application/geo+json` has no DRF renderer, 406); `Host`/`X-Forwarded-Host` from the client (the default Host `django` is not in `ALLOWED_HOSTS`, 400); `Cookie ""`; `proxy_ignore_headers Vary` (DRF sends `Vary: Accept`, one cache entry per Accept value); `proxy_pass http://django/...` through the existing `upstream`, not `django:8000`. No `error_page`, `@ogc_401` or `auth_request_set`: nginx's `auth_request` already copies `WWW-Authenticate` from a 401, and `add_header` could send it twice; checked with `curl -i`, exactly one header. `proxy_pass http://pygeoapi;` keeps no URI (port 5000, SCRIPT_NAME `/ogc`).
**No trailing slash** on `/api/v1/auth/verify`, unlike the ticket's `verify/`, to match `login`, `refresh`, `logout` and `me`. nginx's `/_auth` proxies to the same path, so the two must change together.
**`/api/v1/auth/verify` is 404 from outside** (`location = ... { return 404; }`): only nginx calls it, through `/_auth`, which proxies to the upstream directly.
**Basic has its own failed-login counter.** `OgcBasicAuthentication` counts a wrong password like a wrong login (5 in 15 minutes per email, D-032), but under a separate cache key (`ogc-failures:`), so bad Basic requests to `/ogc` (QGIS retrying a stale password, or anyone) cannot lock a person out of the app login. Without any throttle, this endpoint would be an unlimited password oracle next to the throttled login. A locked email answers 401, not 429, because 429 from `/_auth` would be a 500. The counter is per process and production gunicorn runs 2 workers, so there the real limit is up to 10.
**60 s cache.** `proxy_cache_valid 204 60s`, key `$http_authorization`, only 204 is cached (401 and 403 are not). So a revoked token, a deactivated user, a removed `admin` group membership, a changed password and a just-expired JWT all keep working for up to 60 s. The cache directory is a tmpfs in compose: the key is the header in clear, and nginx writes it into the cache file.
**Known limits, recorded and not fixed (from the T069 review).**
1. Anyone who can reach nginx can lock a person's *Basic* access to `/ogc` for 15 minutes with 5 wrong passwords (their JWT or personal token keeps working, and so does the app login).
2. The failure counters live in `LocMemCache`, whose default `MAX_ENTRIES` is 300: more than 300 distinct bogus emails evict counters, including the app login's. Raise `MAX_ENTRIES` or move to a shared cache if this server is ever exposed beyond Tailscale.
3. Any admin sees every token in Django admin (the `admin` group has all `authtoken` permissions), so an admin can use another admin's key on `/ogc`. Admins already edit any record; revisit if admins stop being trusted.
4. Browser-origin JavaScript clients are not supported: pygeoapi has no CORS configuration, and the CORS preflight (`OPTIONS`, no `Authorization`) would get 401 from `auth_request`.
5. A request with no `Host` header (HTTP/1.0) reaches Django with an empty Host (`proxy_set_header Host $http_host`), which answers 400, and `auth_request` turns that into a 500.
**Editing `default.conf`.** It is a single-file bind mount, and editors and `sed -i` replace the file's inode, so the running nginx keeps the old copy: `up -d nginx` does nothing and `nginx -s reload` reloads the old text. Use `up -d --force-recreate nginx`. Found when `/_auth` still proxied to the old path after the trailing slash was dropped: every `/ogc` request answered 500.
**Smoke script** needs `OGC_AUTH` (the whole header value) and sends it on every call. Without it the "POST/DELETE refused" checks would pass on a vacuous 401.
**VERIFY results.** GDAL 3.13.3: `GDAL_HTTP_HEADERS` is **ignored** by the OAPIF driver (no `Authorization` header sent, 401). `GDAL_HTTP_HEADER_FILE` (a file holding `Authorization: Token <key>`) lists the three collections, and `-oo USERPWD=email:password` works for Basic. The doc uses the header file. QGIS 4.2.3 has the API Header type of authentication configuration and connects with `Authorization: Token <key>` (checked by the developer in the GUI). With a wrong token QGIS shows its own login prompt, answering the `WWW-Authenticate: Basic realm="ogc"` challenge, and an admin's email and password work. Python `requests` run against the stack: 200. R is not installed here, so the `sf` and `httr2` snippets in `docs/setup/ogc-access.md` are **not run**.

## D-081 · Project map (T059): clustered observations, layers and filters, one dependency step
2026-11-02 · accepted · T059
**Dependencies.** `flutter_map_marker_cluster` 8.2.2 (exact) is added and `latlong2` steps down from `^0.10.1` to `^0.9.1`, because the cluster package requires `^0.9.1`. No `dependency_overrides`. The 0.10 changes (`hashCode`, `fromJson`, `isValid`) are not used here. Return to 0.10 when the cluster package allows it. The package compiles against flutter_map 8.3.2.
**Layers.** Transects, sections, observations (clustered), the route of the visit chosen under Filters, and the OSM basemap. **Plants and habitats layers are not built**: the ticket adds them "when T051/T053 are done" and both are `todo`. T052 and T054 each add their layer and an "Open" to the edit form (a `From T059` note is under each).
**Filters** (visit, species, date range, life stage, behaviour, habitat type) **narrow the observations layer only**. The visit filter also selects the route that is drawn. Transects and sections are never filtered. The habitat filter goes through the observation's section, so an observation with no section does not match while it is on. The validation-status filter is dropped (the app does not store it), as the ticket says.
**Dates** are local calendar days; the end is the start of the next day, excluded, built with `DateTime(y, m, d + 1)` and not `+ Duration(days: 1)` (clock changes).
**Stale values.** `effectiveMapFilterProvider` drops a selected visit, species or habitat that is no longer on the phone (a pull can remove it). The badge, the sheets and the map read it, so a dropdown showing "Any" never hides every observation. The stored filter keeps the stale value, so it applies again if the row comes back.
**State lasts while the map is open** (`autoDispose`, not saved). The **camera fits once**, on the first data, so a filter never moves the map; data that arrives after it opens can be off-screen until the user pans. Choosing a visit turns the route layer on.
**Marker memo.** `MarkerClusterLayer` builds its whole tree again when it gets a different `markers` list instance. `filteredObservationsProvider` therefore returns a new list only when observations, sections or filters change, and the view rebuilds markers only when the list is not `identical` to the last one. Routes and lines are memoized the same way.
**Taps.** Lines use `PolylineLayer.hitNotifier` with `minimumHitbox: 15`; the topmost line wins (`hitValues.first`), so a route beats a section and a section beats its transect. A section has no screen, so its Open goes to the transect detail. The popup is a centered dialog (`MapFeatureDialog`) that scrolls; Open pops it and then pushes, so Back returns to the map with its camera and filters. A visit route opens by status: `in_progress` to the active visit screen, any other to the read-only detail (same rule as the transect detail).
**Photo in the popup.** An observation's primary photo (else the newest) is shown when its file is on this phone. A photo from another phone shows nothing until T107.
**Read once from a provider.** A one-off `ref.read(autoDisposeProvider.future)` is disposed while loading and throws; the species are watched in `build` (`projectTaxaProvider`) and read synchronously on tap.
**OSM.** The same `TileLayer` and user agent as `TransectMap`; flutter_map's own tile cache keeps viewed tiles; no prefetch code.
**Checked on the phone.** Layers, the six filters (counts compared with the phone's database: Flying 1690, one day 91, habitat 13), clustering and cluster tap, the four popups with Open and Back, 5,014 markers in a profile build (markers rebuilt in about 92 ms for all, 26-36 ms for a filtered subset), and airplane mode after a restart (cached tiles still show). Frame rate during a pan was not measured numerically; T074 times it formally.

## D-082 · Extended entry and observation editing (T046): Details replace the species list, edit until locked, changes against the opened row
2026-11-02 · accepted · T046, T051, T052, T057, *amends D-074, D-075*
**Details replace the species list.** In the quick sheet a Details button swaps the search and species list for `ObservationDetailsForm`, and back ("Back to species"). The count, the species title and Save stay at the bottom, and the section is collapsed by default, so a repeat species is still 3 taps. The Photo and Gallery buttons, the spinner and `DraftPhotoStrip` moved from the bottom panel into the form (D-075 said they would). The W01 line stays in the panel and has an "Add photo" button that opens the form. The species list is now `TaxonPicker`, shared with the edit sheet. Search text is lost when Details opens (accepted).
**Plant link deferred to T052 (agreed 2026-11-02).** The W03/W04 prompts show in the form with a **disabled** "Link to host plant" button ("Available once plant entry is added"); the working link needs plant records (T051, T052). `w03Applies` and `w04Applies` in `core/validation/observation_rules.dart` are public for this, and both keep `TODO(T051)`. The prompts never block a save. Notes are under T051 and T052 in TICKETS.md.
**Edit scope (agreed 2026-11-02, beyond the ticket's wording).** Edit changes the details, the count **and the species**. Position, time, section and source are not editable. It is `EditObservationSheet`, a separate widget from the quick sheet (no GPS, no fix wait, no drafts, no section lookup), opened from the Edit button of the observation detail.
**Edit is allowed until the visit is locked, and refused on a sync problem.** `ObservationRepository.updateObservation` follows `VisitRepository._update` (D-054): one transaction; the row must be on the phone; `syncStatus` `conflict` or `rejected` is refused ("This observation has a sync problem. Open the sync screen first.": a new update would stack on an item the server refused or that is held back, and the detail shows this as a snackbar without opening the sheet); the visit, when there is one, must be on the phone and not locked (any other status is fine, as in `PhotoRepository.addToObservation`, so this is not `_checkVisit`, which wants `in_progress`); the rules V01-V08 run on the new values with the stored time, position and source. The Edit button shows only for the signed-in user's own observations (logout keeps other users' rows, and the server would refuse them) and while the visit is known and not locked. `_ruleContext` takes a nullable visit (an observation without one, T047, as the server's `_rule_context`).
**Changes are worked out against the opened row, and only changed columns are written.** The sheet keeps the row as it was when it opened; the changed fields are those that differ from it, compared as JSON text (`behaviour` is a list, and `!=` on two lists compares identity). The payload has only those fields, `baseVersion` is the current row's `serverVersion`, and `writeRow` sets only the changed columns, so a value a pull brought in while the sheet was open is neither resent nor overwritten. Behaviour is always kept in `behaviourValues` order. Nothing changed: nothing is queued. Checked on the phone with the admin changing `count` while the phone edited `notes` (merged, history reason `sync push`), and both changing `count` (conflict, then the snackbar above).
**An edit after a failed push is its own `update`.** `SyncRepository` merges an edit into an *unsent* create or update only; an item that was tried once (`retry_count` 1, for example a push attempted offline) may have been applied, so the edit is queued as a separate `update` with `baseVersion` null and rebased after the create is pushed. Seen on the phone: finish a visit offline, edit its observation, restore the network, and the create, then the update, went through (server count 2). The merge into a never-tried create was not exercised on the phone.
**The dial is in a dialog.** `FlightDirectionDial` is a `CustomPaint` (no dependency); inside the form's scrolling list a vertical drag would lose the gesture arena to the scroll. `degreesFromOffset` rounds and then takes `% 360`, so a touch just west of north is 359, never 360 (the server refuses 360). The dialog has Cancel (keeps), Clear (empty) and OK.
**`photo_required` confidence prompts once.** When the dropdown *changes to* that value and there is no photo, `showPhotoPromptDialog` offers Take photo, From gallery and Later. It never blocks, as W01 (D-075).
**Photos in the edit sheet save right away** (`ObservationPhotoSection`, as in the detail); Cancel does not undo them.
**Detail screen (amends D-074).** The Details card also shows microhabitat and flight direction when set, and the condition around the card includes them.
**Review fixes.** A stored sex, life stage or confidence that is not in the app's codelist is added to its dropdown (the dropdown asserts that exactly one item matches). A touch in the middle of the dial (within 10 % of its size) is ignored, because it has no direction. The detail shows the flight direction as a subtitle, like the other extended fields.
**The dial shows which way the user faces (asked for by the developer; new dependency `flutter_compass` 0.8.1, exact, approved).** A butterfly flying away from the user would otherwise be marked north by mistake. In the entry sheet the dial draws a thin arrow in the phone's heading under the needle, with "You face SE · 151°" and a note that a butterfly flying away flies along that line (`compassHeadingProvider` in `core/location/compass_heading.dart`, `autoDispose`, so the sensor runs only while the dialog is open; whole degrees, `distinct`). The edit sheet shows no facing line (`showFacing` false): the user is no longer at the observation, and the phone's heading then says nothing about it. The heading is only meaningful with the phone held flat; without a reading the dialog says "no compass reading". The compass was not calibrated or compared with a real compass; one live reading (SE, 151°) was seen on the phone, and the line did not move while the phone lay still. Not checked: turning the phone to see the arrow follow.
the per-device GPS interval override (`gps_interval_override.dart`) and the battery saver's remembered visit id plus the `batteryProvider` (`battery_saver_visit.dart`, T038); `compass_heading.dart` (T046): `compassHeadingProvider`, the phone's heading in whole degrees, used by the flight direction dial | (outside the ticket, asked for by the developer).** `WindPickerSheet.show` unfocuses the focused text field first. Without it Flutter gives the focus back to the temperature field when the bottom sheet's route closes, so its keyboard opened again right after picking the wind. The start form and the Finish screen share the sheet, so both are fixed.
**Not handled.** `validation_status` is not recomputed when an edit changes the confidence or species (D-065; noted for T057). A confidence of `photo_required` prompts once, and the Finish screen's "Photos missing" tile still follows the species' `photo_required` flag only (D-075). During a walk the detail, and so Edit, is reached from the map popup and from the Finish screen's "Photos missing" tile only (the active visit screen has no observation list). Closing a sheet with unsaved details loses them without a question, as the quick sheet did. With the keyboard open the form area is small (the bottom panel keeps the count and Save).

## D-083 · Photos not on this phone: thumbnail cache, full image in memory, viewer with actions
2026-11-02 · accepted · T107, *amends D-081 (photo in the popup), builds on D-072, D-075*
**Lookup order** (`PhotoRepository.preview`): the photo's own file (`localPath`), then `<documents>/photo_cache/<id>_thumb.jpg`, then `GET /api/v1/photos/<id>/thumbnail`. The first two need no network. The download is written to `<id>_thumb.jpg.part` and renamed, so a killed app never leaves a half image that counts as cached.
**Placeholder rule.** A 404 means the server has no file yet: "Not uploaded yet". Any other failure (offline, 5xx) says "Photo is on the server" when the row is `uploaded`, and "Not uploaded yet" when it is not. `preview` and `fullImage` return this sentence and never throw, because Riverpod 3 retries a provider that throws.
**The full image is held in memory only** (`photoFullImageProvider`, `autoDispose`): it is fetched each time the viewer opens and dropped when it closes. Only thumbnails are cached.
**Tap design (the developer's choice, changed during the test).** Every photo opens the same full-screen viewer (`showPhotoViewer`, pinch to zoom, up to 5x), with star and delete icons in its app bar. A photo on this phone shows its own file and makes no request; a photo from another phone shows the full image from the server. The first plan kept the old Make primary / Delete sheet for photos on the phone, but two behaviours depending on where the file happens to be confused the user, so the sheet is gone. The icons show in every state (loading, image, unavailable), so an offline photo can still be deleted or made primary. On a locked visit every photo opens the viewer with no icons: seeing a photo is always allowed, changing it is not (before, a locked photo on the phone was not tappable). The viewer returns `'primary'`, `'delete'` or null, and `ObservationPhotoSection` applies the choice in one place. **Zoom limits are our own** (`_ZoomableImage` in `photo_viewer.dart`). The viewer fills the whole body (inside a `Center` the `InteractiveViewer` was only as big as the picture and clipped the zoom to that box). `InteractiveViewer`'s own limit is a rectangle: the screen (the empty bars around a photo can be slid into view) or the picture (it is enlarged to cover the screen and pinned to the top-left, per its source). So `boundaryMargin` is infinite and a listener on the `TransformationController` keeps the picture centred while it is smaller than the screen on an axis, and otherwise stops panning where the picture's edge meets the screen's edge, as in a gallery. It runs on every change, so the end of a fling is clamped too. The picture's size comes from the row's `width` and `height`; without them the limit is the whole screen. Zoom is 1x to 5x. Double-tap zoom is not built.
**The providers are keyed by id, file path and upload status** (`PhotoPreviewKey`, from `photo.previewKey`), not by the whole `Photo` row. A sync that turns `pending` into `uploaded` asks again by itself, but Make primary or an `updatedAt` change does not (keyed by the row, every tile flashed a spinner and a tap during it was swallowed). Closing the viewer invalidates the preview only when it was a placeholder, so a missing thumbnail tries again.
**Hardening (from the code review).** An empty body is a failure, not a thumbnail. A cached thumbnail that `Image.file` cannot read is deleted, so the next time it is fetched again. Each download writes its own `.part` file (a fixed name could collide when two screens ask at once). `storageBytes` skips a file that vanishes while listing, and the viewer shows the "unavailable" sentence for a body that is not an image.
**Map popup.** `MapFeatureDialog` takes the `Photo` and uses the same `PhotoPreviewImage`, so a photo from another phone shows there too (D-081 showed nothing). It is not tappable; Open goes to the observation detail. A thumbnail stretched to the popup's width looks a little soft.
**Cache lifetime.** Deleted on logout (`AuthController.logout`, so also by "Remove all local data"), but not on `sessionExpired`, which keeps local data. A file error while deleting it is only logged and never stops a logout. A soft-deleted photo's thumbnail stays until logout. `storageBytes` counts `photos/` and `photo_cache/`; `photoStorageProvider` is `autoDispose`, so the figure is read again each time the sync screen opens.
**Data counter.** `TransferCounter` counts by `content-length`, so an image fetched while a sync run is going adds to "data used by the last sync". Accepted.
**Not changed.** `FailedPhotoCard` still uses `Image.file`: a refused photo is always this phone's own file. No Drift change, no new dependency.
**Checked on the phone (2026-11-02).** The file moved off the phone and the server answering 404 stood in for a second phone: thumbnail fetched once and then served from the cache, the full image requested on every open and not kept, offline with and without a cached thumbnail, "Not uploaded yet" and the picture after a sync, star and delete from the viewer, a locked visit (no icons), the map popup, the size figure, logout (cache gone, database kept) and the gallery and Edit paths.

## D-084 · Section assignment (T048): the phone's guess, else the nearest section; a null is not a client change
2026-11-02 · accepted · T048, *builds on D-050, D-052, D-070*
**Who wins.** The phone's section (T045) if it sends one, else the nearest live section of the *visit's* transect within the protocol's `max_distance_from_transect_m` (`transects.services.nearest_section_id`, one `ST_DWithin` + `<->` query on `::geography`; on a tie, such as a shared end point, the lower `sequence_number`), else none. An observation with no visit, or with a position that V08 will reject, gets none. A section on another transect is still rejected (`_check_context`, T044).
**Where.** `build_new_observation` fills a missing section on create. `apply_observation_changes` fills it when the payload has an explicit `transect_section: null` (REST PATCH, or an old conflict payload resolved as "client"). `admin_save_observation` does not: an admin who clears the section by hand keeps it cleared. Changing the position by PATCH does not recompute the section.
**A null in a push is dropped before anything compares it.** `SyncEntity.server_fills_null` (here `transect_section` of `butterfly_observation`) names fields where a pushed null means "the server fills this in". `sync.services._apply` removes them from `data` right after `_strip`, for a `create` only (a resent create is still a `create`); an `update` keeps its null, so a phone that clears the section is not ignored. Without that, a resent create (the D-050 gap) with `null` would be merged against the creation row, look like a client change that clears the server's section, bump the version (an exact resend must not) or raise a false conflict after an admin changed the section. It is not done inside `_strip`, because `_merge` also strips the current row's snapshot, and a section cleared on the server must still count as a server change.
**Reassign sections (admin action, D-070 style).** One transaction per row, reloaded with `select_for_update`, saved through `save_observation` with the reason `reassign sections` (no `QuerySet.update`, so history applies). It replaces a hand-set or client section and clears one that is now too far. A row whose section does not change is not saved: no history row, no version bump for phones to pull again. Rows with no visit are counted as skipped. A locked visit (or any refusal) is named in an error message and the rest still run. The save goes through `save_observation`, so the hard input rules run again: a row that now breaks one (V04 after a tolerance change, V06 after the visit was confirmed as zero) is refused and named, not changed.
**The `far_from_transect` flag is deferred to T056 (agreed 2026-11-02).** T048 only leaves the section empty. T056's distance is to the transect *line*, not to sections, so where sections do not cover the whole line an observation near the line can have no section without being flagged.
**No KNN index.** A transect has a few sections, so the query filters by `transect_id` and orders the handful of rows; the GiST index on `geometry` is enough.
**Known limitation:** see `docs/requirements/protocol.md` §5 (GPS error near section boundaries).

## D-085 · Admin group permissions are granted on the last app's post_migrate
2026-11-02 · accepted · T109, *refines D-034, fixes the gap noted in D-058*
`grant_admin_permissions` acts when the sender is the last installed app with a models module, worked out on each call. Django makes each app's permissions in that app's own `post_migrate`, so acting on `accounts` missed every app listed after it until a second `migrate`.
**Why not a named app.** Apps with no `models.py` never send the signal (`reports`, listed last, today), and the last sender changes when one of them gets a model. **Why not every signal.** It would work, but would rebuild the group about 18 times per `migrate` for no benefit.
**Does not rely on signal order.** Before the sync the receiver calls Django's `create_permissions` for every app with models (idempotent), so the result does not depend on `django.contrib.auth` being listed before `apps.accounts` or on the order of the receivers. A `migrate` with nothing to apply still sends the signal, but `set()` writes nothing.

## D-086 · Plant records: entity type, computed area, geometry CHECK, links that survive a delete
2026-11-02 · accepted · T051, *refines D-050 and D-084; the phone part is T052*
**Entity type = table name.** The sync type is `plant_resource_observation`, the table's name, because the phone's tombstone SQL uses the
type as the table name. Push has `create`, `update` and `delete` (the delete is beyond the ticket text: a plant record is user data the phone must be
able to remove). REST is `POST` and `PATCH /api/v1/plant-resources` only, as the ticket lists; there is no GET or DELETE.
**`patch_area_m2`.** The server computes it (`ST_Area` on the geography, rounded half up to one decimal) in `save_plant_resource`, after the rules,
when the stored value is null and the geometry is a polygon, so a bad polygon (longitude 500) is `{"geometry": ["V08"]}` and never reaches
PostGIS. A push `create` registers `server_fills_null={"patch_area_m2"}` (D-084's mechanism), so a resent create with a null area neither clears
the computed value nor conflicts with it. A PATCH that changes the shape (`equals_exact` is false) and involves a polygon (before or after)
without sending a *new* area empties the stored one, so it is computed again (a payload that echoes the stored value, as a full row from the
phone would, does not count as sending one); a moved point keeps an area the client set. An area that does not
fit `numeric(10,1)` (999,999,999.9 m², a square of about 32 km) is a field error on `patch_area_m2` ("This polygon is too large."); the
serializer does not check a server-computed value, so the service does. The phone must not push an area it computed itself.
**Geometry CHECKs: `RunSQL` was used; a `Func` in `CheckConstraint` was not tried.** `plant_res_geom_type` (`GeometryType(geometry) IN ('POINT',
'POLYGON')`) and `plant_res_geom_valid` (`ST_IsValid(geometry)`) are added by `RunSQL` with a reverse in `resources/0001_initial`, as the
ticket's DDL has them. The readable error does not come from them: V08 (`resources.rules.is_valid_plant_geometry`: Point or Polygon, not empty,
valid, no Z, extent inside the longitude and latitude limits) refuses first, and the CHECKs only catch a write that skips the service. Shown by
hand with raw `INSERT`s of a LineString and of a bow-tie polygon.
**No V03 or V04.** A plant record has no visit-status or time-window rule, so only V02, V07 and V08 apply; the visit lock is its one visit rule
(`visit_locked` on update, delete and a new record or photo on a locked visit). "A plant with no taxon needs notes" is a serializer rule with a
plain sentence (not a rule ID), reading the final values (the stored row for a key that a PATCH leaves out).
**Links survive a soft delete.** `SET_NULL` only fires on a hard delete, so a soft-deleted plant record stays linked from its observations. Only a
*new* link is checked (`_check_plant_links`: the record must be one the caller may see, live, in the observation's project), and only when the
value changed, so a full payload that repeats an old link to a record deleted since is not refused. **Role.** A host link takes a plant record
of type `larval_host`, `oviposition_plant` or `unknown_association`, a nectar link `nectar_source` or `unknown_association`; `resting_plant` fits
neither (`PLANT_LINK_ROLES`). The visit is *not* compared: a patch is revisited every round, and a plant record may be made off a visit, so only
the project must match. Changing a record's type later does not re-check existing links. W03 and W04 read `host_plant_record_id` on
the server (a nectar link does not count); the phone still always fires them until T052.
**Photos.** A photo has exactly one parent (`photo_exactly_one_parent` CHECK, plus a field error from the service), and the parent cannot change
after the create. Plant photos get their own one-primary unique index. `Photo.parent` is the one place that picks the parent.
**Three additions beyond the criteria (approved):** push `delete`; a read-only admin page for plant records with the photos inline; and
`host_plant_record_id` and `nectar_plant_record_id` in the `butterfly_observations` export (`geo.butterfly_observations` does not change).
**OGC.** `geo.plant_resources` (`resources/0002_geo_views`) exposes `geometry` unchanged and `geometry_type`. pygeoapi serves it with the generic
`geometry` column, and `f=json` and `f=html` both work when `plant_scientific_name` is null (an unidentified plant).
**Deferred to T052:** every phone part (the Drift table, pull mapping, the W03/W04 link check, the form). Two things T052 must handle are in
TICKETS.md: plant rows pulled before the table exists are skipped and the cursor moves past them, and the Drift table must be named
`plant_resource_observation`.

## D-087 · Plant entry (T052): full-screen capture, one GPS stream, a crossing test that agrees with PostGIS, photos with two parents
2026-11-03 · accepted · T052, *refines D-086 (`created_by` is now pulled); extends D-054, D-064, D-075 and D-082*
**Capture is a full-screen route.** `showGeometryCapture` pushes a `fullscreenDialog` page (Cancel, Done) around `GeometryCaptureWidget`. A map inside a
bottom sheet or a `ListView` loses its drag to the scrolling (the arena problem of D-082's dial), so the form only holds a Location tile. The widget
takes `modes` (`point`, `polygon`, `line`), `initial`, `onChanged` and `referenceLines`; T054 passes `line` as well. `onChanged` gets a
`CapturedGeometry` only when the shape is valid, so Done is disabled otherwise. Changing the method with something drawn asks first.
**One GPS stream (the rule).** geolocator's Android `getPositionStream` returns the stream that already exists and ignores the new settings, so while
the visit tracker records, a "1 s" stream is the tracker's 5 s stream, and cancelling the wrong subscription would stop the tracker. Rule: while
`tracking.recording && !tracking.paused` the capture only listens to `TrackingState.lastPosition` and never calls `getPositionStream`; otherwise
it listens to `walkPositionsProvider` (an `autoDispose` stream, 1 s, best accuracy, no foreground notification), which is released as soon as the
capture stops listening. `TrackingController` is unchanged.
**Walk spacing.** Away from a tracked visit a corner is kept at 2 m or more from the last (and only at ≤ 15 m accuracy). During a visit it uses the
tracker's fixes, so corners are about 6 m apart at 5 s, and the screen says so. Off a visit the screen is kept on with `WakelockPlus` (there is no
foreground service) and the earlier state is restored (`await WakelockPlus.enabled`), so the visit's keep-screen-on toggle is not disturbed. Under about 10 m across the
shape is coarse and the screen suggests tap mode. `Distance(roundResult: false)` is used for the 2 m test: the default rounds to whole metres.
**Crossing test (`core/geo/polygon_math.dart`).** `polygonSelfIntersects` projects lon/lat to metres around the mean of the points with one affine
transform (so "do these edges cross" has the same answer as in the plane PostGIS works in), then checks every pair of non-adjacent edges for a touch or
a cross, and every adjacent pair for a spike (collinear and both going the same way from the shared corner). Under 3 distinct points or an area under
0.01 m² also counts as a problem. A cross product under 1e-9 m² counts as zero. **Compared with PostGIS** (a throwaway script, 13 rings in two
coordinate systems, `ST_IsValid`): square, L shape, triangle, bow-tie, a closing edge that crosses, a spike, three points on a line, a corner on an
edge, a repeated corner next to itself, a repeated corner elsewhere, a collinear extra corner, a ring that repeats its first point, and a closing
overlap. 26 of 26 answers agree. The area is a flat-projection figure for the screen only (about 0.1 % off); the server's `ST_Area` replaces it after sync.
**Search without a column.** `searchPlantTaxa` normalises the three names with `searchTextOf` on the fly. There are about 100 plants, so a stored
`search_text` column (and a migration with a backfill) was not worth it. Deactivated plants leave the picker (`pickerPlantTaxaProvider`) but
`plantTaxaByIdsProvider` still reads them, so a stored record keeps its name. No favourites (they are a butterfly table); Recent comes from the user's own records.
**`PhotoParent`.** A photo has one parent, an observation or a plant record. `PhotoParent.observation/.plant` holds the id, project, visit and the
payload key (`observation` or `plant_resource`), and `PhotoRepository` takes it instead of an observation (`addDrafts`, `addToParent`). Reads
by parent id look in both columns (`observation_id = ? OR plant_resource_id = ?`; UUIDs do not collide), so `photosProvider` is still one family.
`ObservationPhotoSection` became `RecordPhotoSection`.
**Delete is refused while a live observation links the record.** The edit form has Delete. A linked record gives "Linked to N butterfly records. Remove the
link first." (the server's `SET_NULL` never fires for a soft delete, D-086, so a tombstone would leave dangling links). An unsent create disappears
with its queue item and photos; a synced record gets a tombstone.
**`created_by` is pulled (refines D-086).** `PlantResourceSyncSerializer` now excludes only `updated_by`, and `created_by` is read-only. Without it a
second user on the same phone would see the first user's plant records (logout keeps local rows). `_strip` drops it from the merge snapshots, so
a stale update of another field is still `merged`. One serializer line, no migration.
**Admin map (asked for during testing).** The plant record admin stays read-only (D-086), so Django shows the geometry as text. A read-only field `location_map` draws it instead: a `div` with the GeoJSON in `data-geojson`, filled by `core/readonly_map.js` with the OpenLayers build Django's GIS widgets already load. No editing, and no new dependency.
**Never push `patch_area_m2`.** When the shape changes the local value is set to null and the next pull brings the server's figure back.
**Cursors are reset in `from12To13`** (the plant rows and plant photos the server sent earlier were skipped), as `from11To12` did.
**Discard.** Discarding a rejected create deletes the plant row, its photos (rows and queue items) and clears the links in local observations, including
`host_plant_record` / `nectar_plant_record` in their queued payloads, or the server would reject them for an unknown record. Discarding a never-sent visit
also removes its plant records. Photo files of discarded plant photos stay on disk (see below).
**Links.** One tile and picker for host and nectar (`PlantLinkTile`, `PlantLinkSheet`), offering only the types the server accepts; "New plant record" opens
the form over the sheet with `Navigator.push` (the sheet is a pageless route). `w03Applies`/`w04Applies` are false once a host plant is linked.
**Found on the phone while testing (all fixed).** (1) The capture page's Cancel and Done were dark green on the dark green app bar, so invisible; it now has a back arrow and a check icon. (2) A map whose camera was moved from code in `onMapReady` did not request the tiles of the new place until the first touch, so the map started grey; the start camera is now given to `FlutterMap` (`initialCenter`, `initialZoom`, `initialCameraFit`) and only the last-known-position fallback moves it afterwards. (3) A percentage width collapses in the admin's flex layout, so the first admin map was empty; it has a real width (`clamp(...)`). (4) The sixth row (Plants) made the Layers sheet overflow by 9.3 px, because a sheet without `isScrollControlled` is capped at 9/16 of the screen; it is now scroll-controlled and scrolls. (5) Plant points are clustered like butterflies (many records on one spot). **Found in the review before the commit:** (6) a link to a plant record is never merged into an earlier unsent item of the observation (`updateObservation` passes `mergeUpdate: false` for a non-null `host_plant_record` / `nectar_plant_record`). Merged, the link kept that item's `seq` and the plant record queued later reached the server after the observation, which was refused; shown with a throwaway test on the real `SyncRepository` (merged: obs create carries the link at seq 1, plant at seq 2; not merged: link update at seq 3). (7) Walking: the screen lock is restored from a `_wakelockTaken` flag, so leaving the capture right after Start walking cannot leave it on; a non-location error while finding the position now shows a message and no longer leaves Use my position disabled. These fixes were not run on the phone (it was disconnected): to check, go offline, add a butterfly in a visit, Edit it, link a New plant record, then sync and expect no refusal.
**Not handled.** During a visit the walk's corners come at the tracker's rate, and GPS jitter can tangle a walked ring: Close then blocks, and Undo or tap mode
is the way out; no smoothing. A plant record made through the link stays if the quick sheet is then closed without saving: it is a real record. Linked records
are not re-checked when their role changes later (D-086). Photos saved in an edit form are not undone by leaving it (D-082). Species search has no favourites.
Line mode is not on the phone's UI until T054. Photo files of a discarded plant record stay on disk, and the existing discard of a never-sent visit already
leaves its observations' photo rows (`discard` knows no photo files): not changed here.

## D-088 · Habitat features: entity type, three shapes, codelist checks only on change, percentages as field errors, no photos
2026-11-03 · accepted · T053, *extends D-086; the phone part is T054*
**Entity type = table name.** The sync type is `habitat_feature`, because the phone's tombstone SQL uses the type as the table name (D-086). The
Drift table must be named the same. Push has `create`, `update` and `delete`; the delete is beyond the ticket text, as for plant records (D-086).
REST is `POST` and `PATCH /api/v1/habitat-features` only, as the ticket lists: no GET, no DELETE. Nothing is computed by the server, so the sync
entry has no `server_fills_null`.
**Two additions beyond the criteria (approved):** push `delete`, and a read-only admin page with a map (`HabitatFeatureAdmin`). The map and the
read-only behaviour moved from the plant admin into a shared base class, `ReadOnlyGeometryAdmin`; the plant page is unchanged.
**V08 for three shapes.** `resources.rules._is_valid_geometry(geometry, allowed_types)` is the one test (non-empty, valid, two-dimensional,
inside the longitude and latitude limits); plants pass Point and Polygon, habitat features Point, LineString and Polygon. `is_valid_plant_geometry`
had no other caller and was removed. A MultiPolygon, a bow-tie, a line of one point, a line of two identical points, longitude 500 and a Z
coordinate are all `{"geometry": ["V08"]}`, because the rules run before `validate_constraints`. `habitat_geom_type` (POINT, LINESTRING,
POLYGON) and `habitat_geom_valid` are added by `RunSQL` in `resources/0003_habitat_feature`, as for plants; they only catch a write that skips
the service (shown with raw `INSERT`s of a MultiPoint and of a bow-tie).
**Codelists are checked only when the value changed.** `_check_codelists` refuses a soft-deleted habitat or management type that is *new*: on a
create, or when an update changes the id. A full row echoed back by the phone, whose type was deleted since, is accepted (the idea of D-086's
links). An inactive type is allowed everywhere: T020 says deactivating only hides a value from pickers. The plant taxon check
(`_check_plant_taxon`) is not changed and still runs whenever `plant_taxon` is in the payload. `geo.habitat_features` does not filter on a
codelist's `deleted_at` either: the record keeps its value.
**Percentages are field errors.** The serializer sets `min_value: 0, max_value: 100` on the three cover percentages, so a bad value is
`{"shrub_cover_pct": [...]}` with a plain sentence (no rule in validation-rules.md covers it). `habitat_pct_ok` is the safety net for a write
that skips the service. `vegetation_height_cm` of 40000 is a field error too (DRF reads the smallint range from the model).
**No photos.** The ticket's model has none, so `Photo` is untouched and has no habitat parent. If habitat features get photos later, that is a new
ticket (T052 added `PhotoParent` on the phone for plant records only).
**Shared code, plants unchanged.** `_check_context` became `_check_project`, `_check_plant_taxon` and `_check_visit`, called in the old order;
`_validated_changes` (lock the visit, membership, serializer, drop an unchanged `project` or `survey_visit`) and `_store` (constraints, save with
a reason, refresh `server_version`) are shared. The T051 smoke script gives the same answers as before, except one assertion that T052 had
already made stale ("the pull row has no created_by", D-087).
**View, exports, OGC.** `geo.habitat_features` (`resources/0004_habitat_geo_view`; `0005_habitat_view_visit` adds `survey_visit_id` after review, as `geo.plant_resources` has it, by dropping and creating the view) joins the habitat type and left-joins the management type,
hides soft-deleted rows and the rows of soft-deleted projects (D-078) and exposes `geometry` unchanged for the GiST index. The export dataset has
geometry kind `point_line_or_polygon` (`Point, LineString or Polygon` in `metadata.json`) and is in the project bundle. The pygeoapi collection is
`habitat-features`, `title_field: habitat_type_name_en`.
**Deferred to T054:** every phone part (the Drift table, the pull mapping, the form, the rule copies). Two things T054 must handle are in TICKETS.md:
habitat rows pulled before the table exists are skipped and the cursor moves past them, and the Drift table must be named `habitat_feature`.

## D-089 · Habitat feature entry (T054): Record button for covers, every codelist row read, one polygon layer for two record types
2026-11-03 · accepted · T054, *builds on D-081, D-082, D-086, D-087 and D-088*
**Cover fields (shrub, tree, bare ground).** `CoverField` shows "Not recorded" and a **Record** button. Record sets 0 % and shows a slider (0-100,
step 5) with **Clear**, which sets null again. 0 % ("I looked, none") and null ("did not look") are different answers on the server too, and a slider
that always shows a position would save a false value the first time the form is scrolled or saved. A stored 37 (from REST) is shown as 37 until the
user moves the slider.
**Codelist providers read every row.** `habitatTypesProvider` and `managementTypesProvider` return all rows, inactive and deleted ones included, by
`sortOrder`. The form filters them for the picker; tiles and popups use all of them, so an old feature keeps its name when a type is deactivated
(D-088: deactivating only hides a value from pickers). `DropdownButtonFormField` asserts unless exactly one item matches its value and reads
`initialValue` once, and these lists load from Drift, so the form shows a spinner until both lists are there and always puts the selected id among the
items, even when it is inactive, deleted or not on this phone ("Not on this phone").
**One polygon layer, one hit notifier.** Plant patches and habitat areas share one `PolygonLayer` and `_polygonHits` (habitats first, so a plant
patch inside a habitat area is on top and gets the tap). Two layers on one notifier would overwrite each other's hits. Habitat lines go into the
polyline layer above the sections and below the visit route, so a hedge along a transect stays tappable. Points get a third cluster layer, in brown,
below the plants'. The Habitats switch is a new `MapLayer`; filters do not apply (D-081). Shapes flutter_map would assert on (a line under 2 points, a
polygon under 3) are left out.
**A line's centre.** `lat`/`lon` of a habitat feature are the first point of a Point and `polygonCentroid` of anything else, the same as
`CapturedGeometry.centroid`. `_plantResource` only used the centroid for polygons, which would have moved a line's `lat`/`lon` after its first pull.
**Cursor reset.** `from13To14` creates the table and deletes the `cursor:%` rows, because habitat rows sent before this version were skipped and the
cursor moved past them (T053). Queued rows are not touched.
**Locked visits and discard.** `_rejectChangesToLockedVisits` lists the visit's habitat features like its plant records, so a queued change shows the
lock message instead of being pushed and refused. `SyncRepository.discard` of a never-sent visit also removes its habitat rows and queue items.
**Routes.** `/projects/:id/habitats/new?visit=` before `/projects/:id/habitats/:habitatId`. There is no list route: the list is on Plants & habitat.
**Not handled.** Photos (none on the server); other members' features (T112); the server's area and length are not stored on the phone, so the popup's
figure is a local estimate; Polygon (walk) outdoors is still untested (T052's deferral, `GeometryCaptureWidget` is unchanged).
**Found while testing on the phone (2026-11-03).** No bug needed a fix. Two things worth knowing: (1) the sync runner pushes before it pulls, so a lock that
arrives after a push is refused by the server ("visit_locked", with the admin's name and reason) and the pull-side `_rejectChangesToLockedVisits` is only
reached when the pull comes first (the project card's Update). The pull-side habitat case, discard (trap 4), the line centre (trap 7), a cleared nullable
value and tombstones were checked with a throwaway smoke test (`tmp/t054/habitat_smoke_test.dart`, not committed, D-021). (2) Where shapes overlap, the
topmost gets the tap (butterflies, plants, habitats), so a habitat under a plant patch is only reachable from the list.
**Asked for during testing.** The active visit's snackbars name what was saved: "Saved habitat: <type>" and "Saved plant: <name or Unidentified plant>", through
`HabitatRepository.titleOf` and `PlantRepository.titleOf`, with the old wording as a fallback.
**Code review fixes (2026-11-03).** `HabitatEntryScreen._fillPoint` ignores a tracker fix older than 30 s (the tracker runs every 5 s, 15 s in battery saver) and asks for a fresh reading, so a stalled GPS cannot put a feature where the observer was minutes ago; with location off the Location tile says "Not set" and gives the reason (checked on the phone). `PlantEntryScreen._fillPoint` got the same rule (asked for after the review). The habitat tile reads its shape through `CapturedGeometry.fromGeoJson` instead of searching the GeoJSON text.

## D-090 · Validation history (T058): `from`/`to` follow the observation, previous taxon is the validated taxon, `DEFERRED` stays
2026-11-03 · accepted · T058, *builds on D-065, D-077 and D-085; closes the `validation_history` part of D-077's "Deferred"*
**`from`/`to` filter on the observation's `observed_at`**, not on `decided_at` (`time_field="observation__observed_at"`). A decision made in
October on a July observation stays in the bundle for June to August, so a bundle's history matches its observations. The cost: "what was decided
in October" needs `decided_at` filtered after export. `metadata.json`'s date note says so.
**`previous_taxon` is the observation's `validated_taxon` before the decision** (null if none was set), which fits the nullable column;
`new_taxon` is set only for `changed_taxon`. The recorder's taxon stays on the observation. `previous_status` and `new_status` are plain
`varchar(15)` with no CHECK, as the ticket specifies.
**One writer.** `validation.services.record_decision` is the only code that creates a `ValidationEvent`. It reads the previous status and taxon from
the observation, so T057's actions call it *before* changing the observation. It does not change the observation itself. It raises `ValueError` for `changed_taxon` without a `new_taxon` and for a `new_taxon` on any other decision (the DB CHECK only covers the first). T057 calls it in one `transaction.atomic()` with the observation's change, loaded `select_for_update()`; the service does not open the transaction itself because the caller owns the observation's save. Not a `SyncableModel`,
no history table, no sync trigger: server-only and append-only.
**`DEFERRED` stays as an empty dict** (the mechanism is kept for the next dataset); the exports bundle now has `validation_history.csv`. Events of a
soft-deleted observation leave the export, like snapshots (`observations_for` is `.alive()`).
**Read-only by the inline, not by permissions.** The ticket says the admin has no add, change or delete permission for the model, but D-085 gives the
`admin` group every permission of every project model, so the group holds all four here too. What keeps the rows read-only is
`ValidationEventInline` (its `has_add/change/delete_permission` return `False`) and that no `ModelAdmin` is registered; T057 adds the Validation
section and must keep it read-only. Shown with `admin@demo` (staff, not superuser). The inline needs `validation.view_validationevent`, which the
same `migrate` grants. An observation of a locked visit shows its history too.

## D-091 · Validation queue (T057): decided records leave it, re-evaluation for undecided records only, a proxy that is never saved
2026-11-03 · accepted · T057, *closes the re-evaluation notes of D-065 and D-082; builds on D-085 and D-090*
**The queue** is `ValidationQueueItem`, a proxy of `ButterflyObservation` under **Validation**: not deleted, in a project the user sees, and
`validation_status = pending`, or flagged and still `not_required` (`validation.services.queue_filter`). This is narrower than the ticket's "or any
flag": a flag never clears, so a decided record would stay in the queue and it could never empty. A confirmed, unconfirmed or undeterminable record
leaves it; the observation list still finds it by its Validation status.
**Decisions** go through `validation.services.decide(observation_id, decision, user, new_taxon, comment)`: one `transaction.atomic()`, the row loaded
`select_for_update()`, its visit locked and `ensure_unlocked` (a locked visit is `VisitLocked`, nothing is written), `record_decision` first, then the
fields, then `save_with_reason(..., "validation: <decision>")`. It saves with `save_with_reason`, not `save_observation`: it changes server-owned
fields only, so V03 or V04 must not refuse it for reasons that have nothing to do with the decision.
- **Stale decisions are refused under the lock.** `decide` checks, after locking the row, that it still waits for a validator (`queue_filter`), or for a reset that it is
  decided (`DECIDED_STATUSES`), else raises `StaleDecision` (409, named in the admin's "Not changed" message). Two validators, or a double click, cannot both decide a record.
- **Project scope is checked in `decide`.** A user who cannot see the record's project (`projects_for`) gets `PermissionDenied`, so every entry point agrees with the queue; the Send back action also lists only records of the user's projects.
- **Change taxon sets `confirmed`.** `ValidationStatus` has no separate value, and the validator has determined the species.
- **`validated_taxon` follows the latest decision:** the new taxon for `changed_taxon`, null for every other decision. The event keeps the old one in
  `previous_taxon`.
- **Bulk Confirm, Unconfirmed and Undeterminable save an empty comment.** The comment box is on the record's page.
- **The thumbnail** is the primary uploaded photo, else the oldest uploaded one, else `-`.
**Re-evaluation (`observations.services.reevaluate_validation_status`).** A real change of `taxon` or `identification_confidence` on a record whose
status is `pending` or `not_required` works the status out again with `initial_validation_status`; REST, push (conflict resolution included) and the
admin form all reach it. A decided record is never touched, a payload that repeats the stored values counts as no change, and a photo arriving
changes nothing, because an expert still has to look at it. A record a validator has touched (it has any `validation_events`) never drops back to
`not_required`, or a phone edit could silently undo **Send back to queue**.
**Beyond the ticket's criteria (the developer asked):** the **Send back to queue** action on the observation list (required comment, `pending`,
`validated_*` cleared, a `reset` event), and the decision buttons on the record's page (Confirm, Mark unconfirmed, Mark undeterminable with an optional
comment, and Change taxon), hidden for a locked visit. The buttons post to `<pk>/decide/`, which accepts those three decisions only.
**The proxy is never saved.** Django sends `post_save` with the proxy as sender, so a proxy save writes **no history row** (and the sync conflict check
reads past states from history). `decide` always loads `ButterflyObservation`. The admin is a plain `ModelAdmin`: `HistoryAdmin` raises
`NotHistoricalModelError` on a proxy, and the soft delete and Deleted filter of `SyncableAdmin` have no place in the queue. `has_change_permission` is
true without an object (the actions need it) and false with one (the page is view-only). `ValidationEvent` stays without a `ModelAdmin` (D-090);
`ValidationEventInline` moved to `validation/inlines.py` to avoid an import cycle, and the map of the read-only plant and habitat pages is now
`core.admin.ReadOnlyMapMixin`.
**Not handled.** A confirmed record can later show a recorder's species the validator never saw: the recorder's edit changes `taxon`, the decision
stays. The autocomplete lists retired taxa (it searches through `TaxonAdmin`); the form refuses them with "Select a valid choice". A photo that arrives
does not change a `photo_required` taxon's status (`initial_validation_status` counts 0 photos).

## D-092 · User manuals: plain files in `docs/manual`, served at `/manual/` without a login, no upkeep rule
2026-11-04 · accepted · no ticket (the developer asked for it directly; documentation is not ticketed, F85)
`docs/manual/` holds `index.html`, `researcher.html`, `admin.html`, `style.css` and `img/`: plain HTML and CSS in English, no framework, no JavaScript and no build step, one long page per manual, so browser search and printing to PDF cover a whole manual. nginx serves the folder at `/manual/` (a read-only mount in `compose.yaml`). There is no login: the pages hold invented example data only, and the phone's real location, gallery and home screen are kept out of the screenshots. The manuals describe what works today, with "Coming later" boxes for planned features and "For now" boxes for the current laptop, Tailscale and USB setup, because the developer plans a VPS and an APK download site when the project is finished. **The developer chose no rule to keep the manual current** (not in CLAUDE.md or `/finish-ticket`), so it is refreshed on request and may lag behind tickets.

## D-093 · Automatic quality flags (T056): set just before the save, a recompute that can clear them
2026-11-04 · accepted · T056, *amends D-091's "a flag never clears"; builds on D-068 and D-084*
Four flags mark records for an admin and never reject data: `outside_project_area`, `far_from_transect` and `high_count` on observations,
`gps_gap` on visits. They are worked out by `validation/flags.py`, a leaf module (models only, never a `services` module, because
`surveys.services` and `observations.services` import it). The `quality_flags` columns already existed, so there is no migration.
1. **Set just before the save, not after it** (the ticket says "after save"). `save_observation` and `save_visit` compute them once the input rules pass, so
   one save is one history row and one `server_version` (a second save would bump the version twice per push), and REST and admin edits are covered: an admin
   who corrects a count gets the right flag. `decide` saves with `save_with_reason`, so a validation decision leaves the flags alone.
2. **A recompute skips locked visits and their observations** and counts them as skipped. A lock freezes the record (T042); unlock, then recompute.
3. **`gps_gap` is computed only once the walk is over:** `completed`, `synced`, `reviewed`, `cancelled`. A visit in progress may have a running pause the
   server has not been told about, which would raise a false flag and bump the version on each batch. `draft` and `in_progress` have none; `locked` keeps what it has.
4. **Consecutive points only.** The phone's `trailingGpsGap` (last point to the end of the visit) stays a phone warning.
5. **A flag-only save skips the input rules** (D-091's reasoning): it changes a server-owned field, so V03, V04 or V05 must not refuse it, and a track batch is
   never rejected because a flag changed. `surveys.services.refresh_distance` became `refresh_after_points`: if the distance changed it saves through
   `save_visit` (which sets the flags too), else it saves only when the flags differ. That is where a visit finished offline gets its `gps_gap` (its create
   arrives before its points, D-051). No change, no save, no version bump; a resent batch changes nothing.
6. **A recompute leaves `updated_by` alone** (nobody edited the data, and the command has no user). The history row carries the reason `recompute flags` and
   the admin (null from the command); `updated_at` still moves. It saves the instance, never `QuerySet.update()`: with no history row the next stale push
   has no snapshot and becomes a false conflict (`sync.services._history_at`). A stale push still merges, because `quality_flags` and `updated_at` are in
   `SERVER_OWNED_FIELDS` and a history row exists at each version.
7. **The filter keeps the title "flag"** (Django shows "By flag"); `FlagFilter` moved to `validation/filters.py` and the observation list uses it.
   `surveys.admin.QualityFlagFilter` is unchanged: it lists the flags in use, so it picks up `gps_gap` (and T100's `low_coverage`).
8. **Each admin action handles its own rows** (observations or visits); `manage.py recompute_flags --project <uuid>` does both for a project. The ids are read
   first, one transaction per row, so a long run does not block pushes and the visit list's `Count` annotation never meets `FOR UPDATE`. The UUID is the only
   way to name a project: names are not unique.
9. **Definitions.** `outside_project_area` uses `covers`, so a point on the boundary is inside; a null area skips it. `far_from_transect` applies to
   `source = transect` with a visit, in metres on the `::geography`, strictly greater than the limit (a point exactly at the limit agrees with
   `ST_DWithin` of D-084). `gps_gap` compares whole seconds after subtracting the pauses, as the phone's `gps_gaps.dart` does: 60.9 s is not a gap.
**A flag can now clear**, so a record whose flag clears leaves the validation queue unless it is `pending` (`queue_filter`'s docstring is updated).
**Not handled.** A changed threshold, project area or transect line, or a visit moved to another transect (`apply_visit_changes` allows it), needs a recompute of its records; nothing does it automatically. Existing rows have no flags until
`recompute_flags` runs (no backfill migration). The phone's trailing gap stays a phone warning. T100 adds `low_coverage` to `visit_flags`.

## D-094 · App reads the protocol's time zone (T104): `timezone` with the full database, lazy loading, UTC-midnight season dates
2026-11-04 · accepted · T104, *builds on D-067*
The app now evaluates W07 in the protocol's `time_zone`, as the server does.
1. **`timezone` 0.11.2, exact pin, `latest_all`** (about 440 KB). Dart has no IANA database, and the full one means every name the server's
   `zoneinfo` accepts resolves on the phone.
2. **Loaded lazily in `protocol_window.dart`, on first use.** `getLocation` throws `LocationNotFoundException` before initialisation, so a forgotten
   `main()` or test set-up would silently fall back to the phone's zone. Lazy loading rules that out and keeps `core/validation` self-contained.
3. **Unknown zone name: fall back to the phone's zone** (`instant.toLocal()`). The admin refuses invalid names, so this only covers a name the
   database lacks; the unit test covers it.
4. **Pull cursors reset in `from14To15`**, the pattern of `from13To14`: the server added `time_zone` without bumping any `server_version`, so pull
   would never send it. Rows waiting in the queue are not touched; no server data migration.
5. **Season dates are UTC midnight.** The phone stored `DateTime.parse('2026-04-01')` as local midnight with the phone's offset and Drift read it
   back with `.toLocal()`, so a phone whose zone moved west showed 31 March. The pull now parses `${date}T00:00:00Z`, the rules read the stored date
   in UTC (`_seasonDay`), and the migration rewrites existing rows to the first ten characters plus `T00:00:00.000Z`. Added to T104 at the
   developer's request.
6. **Shown** as one line, "Time zone: <zone>", in `ProtocolSummary`, which the transect detail and the start-visit form both use. A name the phone does not know says so on that line ("not known to this app, using the phone's zone").
7. **The admin picks the zone from a searchable list** (added at the developer's request). `ProjectProtocolInline` swaps the text box for a
   `ChoiceField` with `SearchableSelect` (`core/widgets.py`, `core/static/core/searchable_select.js`), which uses the select2 build Django's admin
   already ships, so no dependency. The list is the `Region/City` names from `zoneinfo.available_timezones()` plus `UTC`; legacy aliases (`Cuba`,
   `EST5EDT`, `Etc/*`) are left out; a zone already stored but not in the list is added to the choices (`ProjectProtocolForm`), so the protocol still saves. A form-only change: the model keeps `validate_time_zone`, so there is no migration and the API is unchanged.

## D-095 · Server-side route coverage and the valid-visit view (T100): computed in `save_visit`, `low_coverage` flag, weather justification is `weather_missing_reason`
2026-11-05 · accepted · T100, *reverses the v4 cut of the server-side coverage flag; builds on D-060, D-068, D-084 and D-093*
`SurveyVisit.route_coverage_pct` (`numeric(5,1)`, null) is server-owned: in `_NOT_SYNCED`, `SERVER_OWNED_FIELDS` and the admin's `fixed_fields`, so it is
neither pushed nor pulled, and no Drift change was needed. `surveys/coverage.py` computes it in SQL with the definition of the phone's `route_coverage.dart`.
1. **Reverses the v4 cut.** v4 left the coverage flag to the app (T056: "shown in app only"). Without a server value T061 and T101 cannot filter on valid visits,
   and comparing the app with the server is Q7 evidence. `low_coverage` is set when the stored, rounded value is strictly below `min_coverage_pct`; it never rejects.
2. **Two fixes to the issue's SQL.** `r.n` (the count of usable points) is returned, and fewer than 2 gives null: the issue's version gave `0.0` for no points and
   mishandled exactly one. `NULLIF(ST_Length(...), 0)` stops a zero-length transect from dividing by zero, which would have rejected a track batch;
   `LEAST` then ignores the NULL and gives one sample at fraction 1.0, the phone's one sample.
3. **`reviewed` computes** although `FINISHED_STATUSES` (distance) leaves it out: late batches already refresh a reviewed visit's `gps_gap`, and the recompute
   must fill the reviewed rows that exist. `FINISHED_STATUSES` is unchanged. `locked` keeps its value; other statuses get null.
4. **In `save_visit`**, outside `check_rules`, right before the flags: one place covers REST, push, admin edits (including a changed transect), mark reviewed and
   unlock. `refresh_after_points` saves with `save_with_reason`, skipping the input rules, when coverage or flags changed, so a track batch is never refused for
   them (D-093.5); no change, no save, no version bump. `recompute_visit` forces the instance save when coverage changed. A batch that changes the distance still
   goes through `save_visit` and its input rules, as before T100; a visit that breaks V05 refuses such a batch (shown in the smoke check, not changed here).
5. **Weather justification is `weather_missing_reason` only.** Protocol §6 mentioned an admin "review note"; there is no such field and none was added. An admin can
   edit `weather_missing_reason` on the visit page. §6 is reworded.
6. **The view `public.survey_visit_validity`** (`survey_visit_id`, `is_valid`, `reasons`) is the valid-visit rule: reasons `cancelled`, `not_finished`, `weather`,
   `no_coverage`, `low_coverage`. Weather mirrors `weather_suitable` and W06: an incomplete set is skipped and every complete set must pass. **A visit with no complete
   set counts as not within**, so only a justification makes it valid. The `weather_suitable` column is not used: the phone sets it at the start only (51 of 514 dev
   rows). It is in `public`, not `geo`, with no grant to `pygeoapi_ro` (`public` has no default grant); `report_transect_indicators.valid_visits` belongs to T061.
7. **Export:** `route_coverage_pct` is a column of the visit export, next to the distance (outside the ticket's criteria, agreed).
8. **Checked against the app** on 13 dev visits (`evaluation/results/coverage-check.md`): largest difference 1.0 percentage point (one sample of 102 on a visit with 4
   usable points; the phone measures on the sphere, the server in UTM). The replay comparison through the phone is a note under T072.
**Not handled.** No backfill migration: locked rows from before T100 keep `null` and show as `no_coverage` until unlocked and recomputed. A changed transect line or
protocol threshold still needs a recompute (D-093). The view depends on columns of `survey_visit` and `project_protocol`; changing one needs a hand-written drop and recreate.

## D-096 · Free observations (T047): one generalised sheet, GPS at Save or a placed point, no section, no server change
2026-11-05 · accepted · T047, *builds on D-084 and D-074*
A butterfly seen outside a visit is saved with `survey_visit = null` and a source of `incidental`, `larval_search` or `host_plant_search`.
1. **One widget, a screen for free records.** `QuickButterflySheet` takes a nullable `visit` (and a `projectId`) so the species list, count, Details and Save are not
   copied. `show` keeps the bottom sheet of the active visit; `showFree` pushes it as a full screen with an app bar ("Free observation"), because a sheet
   stops below the app bar and the source and location block left no room for the species list when the keyboard opened (developer's call during the phone test).
   On that screen the count and Save are hidden while the keyboard is open, and picking a species closes it. T108 reuses it.
2. **Position.** The default is the GPS, read at Save. "Place on map" opens `showGeometryCapture` in point mode (tap, drag, "use my position"). A map long
   press starts the sheet with that point placed. Any placed point has `location_accuracy_m = null`, including one from the capture's "use my position",
   because `CapturedGeometry` carries no accuracy.
3. **`observed_at` is the moment of Save.** There is no time picker; the ticket does not ask for one.
4. **Section is always null** for a free record, on the phone and on the server (D-084). The phone does no section lookup.
5. **Source picker is a dropdown**, default `incidental` (chips reflow the form, as found on T035).
6. **No server or Drift change.** `survey_visit` was already nullable and only `source = transect` needs a visit (`obs_transect_needs_visit`); V03, V04
   and V06 skip a free record; exports and the `geo.butterfly_observations` view already carry `source` and join the visit optionally.
7. **Indicators:** per-km and per-hour figures count `source = transect` only; species lists include free records (notes under T061 and T062).
8. **Free observation starts the GPS fix when the screen opens**, so Save is usually instant; Save uses a fix under 30 s old, else asks again, and "My position" always
   asks again. Small changes made on the developer's request during the phone test, outside the ticket's criteria: the "Location is off, please turn it on."
   wording (shared `locationMessage`), the species shown under Change species in the Edit sheet (T046), and the species picker's selected colour clipped to its
   list (`taxon_picker.dart`, T045), which the keyboard had made spill over the Details row.

## D-097 · Observations added after a visit (T110): a full screen, a placed point, the zero flag cleared in the same transaction, server unchanged
2026-11-05 · accepted · T110, *builds on D-096 and D-074*
A researcher can add a butterfly to their own finished visit (`completed`, `synced` or `reviewed`) from the visit detail. It is a `transect` observation on that visit.
1. **No server change.** V03 already accepts the finished statuses, V04 checks `observed_at` against the visit with the protocol tolerance, and a locked visit is refused.
   `created_at` is the time of writing, so a late entry has `created_at` after `ended_at`. The list shows "added after the visit" from that; there is **no quality flag**.
2. **One widget, third mode.** `QuickButterflySheet` gets `afterVisit` and `showAfterVisit`: a full screen "Add to visit" (like D-096, the map picker and the time row need the room).
   No live fix is read or watched.
3. **Position is required and placed on the map.** The capture shows the transect, its sections and the walked route (if its points are on this phone). Accuracy is null.
   The section is the nearest one (`sectionAt`). Save stays disabled until a point is placed.
4. **Time.** Default is the visit's end. The picker works in local time; the date is the local date of `started_at` (plus one day if the time is before the start, for a visit across midnight).
   A time outside start..end is refused without the protocol tolerance, so the server's V04 always agrees. The picker has no seconds, so a pick in the start minute is
   moved to `started_at` itself (found on the phone: 21:19 on a visit that began 21:19:55 was stored 55 s before the visit).
5. **Zero flag.** Rule V06 refuses a transect observation on a visit with `zero_observation_confirmed = true`. After a confirm dialog the repository writes, in one transaction,
   a visit `update {zero_observation_confirmed: false}` and then the observation `create`, so the queue sends them in that order and the server's V06 passes.
   **Undo of the observation does not put the flag back:** the visit then has no butterflies and no zero flag. A true zero cannot be re-confirmed outside Finish; accepted for a "should" ticket.
6. **Figures.** Route coverage, distance and walking time come from track points and the stored duration, so they do not change. Species and individual counts in the visit detail do.
   The Finish screen is not shown again. Server coverage and the visit flags (`gps_gap`, `low_coverage`) do not read observations.
7. **Locked while the phone is behind (shown by hand).** If an admin locks the visit before the phone syncs, the phone still accepts the entry locally. The push is refused
   with `visit_locked` and the item shows under Errors of that project's Unsynced data screen, with Discard local change and Retry (after an unlock). Nothing reaches the server.
8. **Not built:** an admin add (draft T113, D-065 still holds until it is filed).

## D-098 · Route proposals (T108): not a visit, not a transect on the phone; the server owns the review
2026-11-05 · accepted · T108, *builds on D-042, D-086 and D-049* (backend and app halves)
A researcher who finds a transect unwalkable records a **proposal**; an admin turns it into an inactive transect.
1. **A proposal is neither a visit nor a transect on the phone.** Transects are reference data that the phone only pulls (D-042), and a Pollard walk repeats a
   fixed route with sections, so a transect made in the field would not fit the method. `TransectProposal` (`transect_proposal`, in `apps/transects/`) is user data
   like a plant record: pushed, pulled for its own creator, soft-deleted.
2. **The proposer is `created_by`.** `SyncableModel` has it, the server sets it from the request, and push ownership and the pull scope already use it. There is no
   `proposer` column; the admin labels the column "Proposer".
3. **Server-owned fields.** `status`, `review_note`, `reviewed_by`, `reviewed_at`, `created_transect` and `length_m` are in `SyncEntity.server_owned` and the
   serializer's `read_only_fields`, so a push neither sets them nor conflicts on them. `length_m` is `ST_Length(geometry::geography)`, worked out on every save.
4. **Only a pending proposal may change.** `guard_proposal` raises a 409 `proposal_reviewed` before the merge, so a late phone update after an admin's accept is
   refused instead of becoming a conflict. Push `update` and `delete` exist on the server; the app only creates.
5. **Rules.** V02, V07, V08 (`transects/rules.py`): a LineString of at least two distinct points, in range, two-dimensional, checked before PostGIS (the table also has
   `proposal_geom_valid` and `proposal_geom_points`). A self-crossing line is valid: a walked route can cross itself.
6. **Code uniqueness counts deleted transects.** `transect_code_unique` has no `deleted_at` condition, so `transect_code_taken` looks at `_base_manager`; the Create
   transect form checks it and the admin never sees an `IntegrityError`.
7. **Accept = a new inactive transect.** `accept_proposal` creates a `Transect` with the proposal's line and `active = false`, sets the proposal to `accepted`, and
   only sets the replaced transect to `active = false` (optional, default on). Its line stays, so no visit changes. The admin then cuts sections (T022) and activates it.
   `reject_proposal` needs a note of at least 10 characters. Both lock the row and require `pending`; every change is `save_with_reason`.
8. **Admin.** A read-only page (the change permission exists for the list actions only) with the line on a map and the replaced transect dashed, through an optional
   `data-reference-geojson` in `readonly_map.js` and the `location_map_reference` hook of `ReadOnlyMapMixin`.

**App half (mobile session):**
9. **A recording is local state, resumed after a kill.** `route_recording` and `route_recording_point` are local-only tables (schema 16, `from15To16` also resets the pull
   cursors). At most one recording exists, and the row is the truth: `RouteRecorder` (kept alive from `app.dart`, modelled on `TrackingController`) follows
   `openRecordingProvider`, subscribes when the row is not paused, and continues the sequence numbers. Buffered fixes (10, or 30 s) are lost if the app is killed.
10. **One GPS stream (D-087).** `RouteRecordingRepository.start` refuses while a visit is in progress, `VisitRepository.start` refuses while a recording is open, and
    the recorder does not subscribe if a visit runs. `GeometryCaptureWidget` listens to the recorder's last fix while it records, as it does for the visit tracker, so a
    plant polygon walk does not cancel the recording's stream.
11. **Fixes are all stored and filtered when read** (D-060, `isUsableAccuracy` in `core/location/usable_fix.dart`, also used by `isUsablePoint`): unusable fixes and fixes at
    the same position as the one before are left out when the line is made. `recorded_from` and `recorded_to` are the times of the first and last fix in the line.
12. **The phone only creates.** My proposals is read-only; the status, review note, `length_m` and the new transect come back by pull. An unsent create can be discarded on the
    sync screen. A Withdraw button would need nothing new on the server (push `delete` exists).
13. **Draw on map (added with the app half, 2026-11-05).** A route that cannot be walked can be drawn instead: `openDrawProposal` reuses `showGeometryCapture` in line mode, with
    the project's transects as guide lines, then the same details sheet, and `ProposalRepository.createFromDrawing` (same rules, same payload; `recorded_from` and `recorded_to`
    are both the time of saving). It needs no GPS, so it is allowed during a visit or a recording and works offline. The server and the admin cannot tell drawn from walked, by
    decision (a proposal is only a suggestion). Drawn only: a recorded line cannot be edited afterwards.
14. **The new transect's code is looked up locally** by `created_transect` in the transects table; until the pull brings the transect the row says "Accepted. Sync to get the new
    transect." The notification channel of the recording is still named "Visit tracking" (`location_source.dart`).

## D-099 · Indicators (T061): three views in `public`, local-time years and weeks, transect-only figures, a small CSV action
2026-11-05 · accepted · T061, *builds on D-094, D-095 and D-096*
`report_transect_indicators`, `report_species_phenology` and `report_behaviour_counts` are created in `reports/0001_initial` (`CreateView`, in `public`, no grant to
`pygeoapi_ro`, never `security_invoker`). `apps/reports` has three unmanaged models over them (single-column key `row_id`, `project` and `transect`/`taxon` as
`DO_NOTHING` foreign keys without a constraint, so the admin shows names and filters on them) and read-only admins limited to `projects_for(user)`.
1. **Year and ISO week are in the project's time zone** (`project_protocol.time_zone`, D-094): `started_at AT TIME ZONE time_zone`. A visit at 23:30 UTC on 31 December
   belongs to January at the study site. Phenology uses `isoyear` and `week` (ISO week 1 can start in December), so its `year` is the ISO year.
2. **Transect indicators:** only finished visits (`completed`, `synced`, `reviewed`, `locked`, not deleted) and only live `source = transect` records for individuals,
   observations, species, confirmed, to-review, per-km and per-hour. Effective taxon is `COALESCE(validated_taxon_id, taxon_id)`. `confirmed_obs` is
   `validation_status = 'confirmed'`, `to_review_obs` is `'pending'`. Transects are joined even when soft-deleted, so their history still counts.
   Visits are pre-aggregated, so duration and distance are not counted once per observation.
3. **`valid_visits`** counts rows of `survey_visit_validity` (D-095) with `is_valid`; a visit with no row there counts as not valid.
4. **Phenology and behaviour** use records of every source, free records included (D-096), and skip deleted records and records of a cancelled or deleted visit.
5. **Behaviour view has a `year` column** (project × year × behaviour) so the admin's year filter works. One row per distinct value in a record's `behaviour`, plus a
   synthetic `reproductive` row: `behaviour && {courtship, mating, oviposition}` or `life_stage` in egg, larva, pupa. `records` counts observation records, so a record
   with two behaviours is in two rows, and `reproductive` is not the sum of anything.
6. **CSV:** the three admins get their own action "Export selected as CSV" (`csv_chunks` of `apps/exports/writers.py`, relations as `project_id`, no `row_id`).
   T065 may replace it with the shared export service. The `admin` group gets add/change/delete permissions on the models like on any model (D-085); the admin
   classes refuse them, and the action needs only `view`.
7. **The ticket's automated-test criterion is skipped (D-021).** `tmp/t061/smoke.py` (not committed) seeds a fixture in a rolled-back transaction and checks 37 numbers; the
   fixture is written under T062 so the Dart test can use it.
**Not handled.** Unconfirmed and undeterminable records still count (a known limit; filter by `validation_status` in the admin to see them). No per-section figures,
no statistical modelling (done in R). The views read columns of `survey_visit`, `butterfly_observation`, `project_protocol` and `transect`: changing one needs a
hand-written drop and recreate.

## D-100 · App statistics (T062): own records only, the same definitions as D-099, taxon as recorded, `fl_chart`
2026-11-06 · accepted · T062, *builds on D-099, D-094 and D-096*
`StatisticsScreen` at `/projects/:id/statistics` (the project home's Statistics tile). The figures are pure functions in `lib/features/statistics/domain/` over two small
classes, `StatVisit` and `StatRecord`, built from Drift rows; the screen reads the existing visit, observation, protocol and taxon providers (`statisticsDataProvider`), so it
works offline.
1. **Period = calendar year in the project's time zone** (the same as T061's `year`), from `startedAt` of the visit. The year picker lists the years with a finished visit,
   newest first, and defaults to the current site year if it has data. No custom date range. The zone code is `siteTimeIn` in `core/validation/protocol_window.dart`.
2. **Finished visit** = `completed`, `synced`, `reviewed` or `locked`, not deleted, with a start time.
3. **Transect figures** count live `source = transect` records of those visits. Hours and km are summed per visit (null counts as 0). Per km is null (shown "–") when km is 0,
   per hour when hours are 0. Shown with 2 decimals.
4. **Top 10** = most individuals; ties by more records, then scientific name.
5. **Phenology** follows T061's `_RECORDS`: every source (free records too), not deleted; a record with a visit counts only when that visit is on the phone, not deleted and
   not `cancelled` (draft and in-progress visits count). ISO weeks of the local date, ISO year. The species picker lists every taxon with such a record. The chart's x axis
   runs from the ISO week of the protocol's `seasonStart` to that of `seasonEnd`, widened when there is data outside it.
6. **The phone uses `taxonId` as recorded.** Pull never sends validation data (`_NOT_SYNCED`), so the phone has no `validated_taxon_id`. In T061's fixture, O2 "B, validated as C"
   shows as B on the phone. Species and individual counts stay the same.
7. **`fl_chart` ^1.3.0** is added for the bar chart (CONVENTIONS A.4). `test/statistics_test.dart` feeds T061's fixture to the functions, an agreed exception to D-021.
8. **Year of a record differs between the two sections on purpose.** The indicators take the year from the visit's start (as the server view does); phenology takes the ISO year
   of the record's own local time (as its view does). A visit started on 31 December with records after midnight is in one year in the indicators and in the next in phenology.
**Not handled.** Behaviour counts, valid visits, and confirmed/to-review counts (the phone has no validation data); project-wide figures (admin reports); a custom date range.

## D-101 · Admin export actions (T065): selection = filter through the export service, a read-only validation events list
2026-11-06 · accepted · T065, *builds on D-077, D-090, D-091 and D-099*
`apps/exports/admin_actions.py` has `ExportActionsMixin` (Export selected as CSV / as GeoJSON, `permissions=["view"]`) on the admins of visits, observations, plant resources,
habitat features, transects and validation events; the three report admins use it too.
1. **Selection = filter.** The action passes the selected rows (or all rows of the filtered list with "Select all") to `service.export(..., selected=queryset)`. The service
   narrows the dataset's own queryset with `pk__in=selected.order_by().values("pk")`, so scoping, columns and ordering stay the API's: selecting all rows of project X gives
   the same bytes as `GET /api/v1/exports/<dataset>?project=X`.
2. **Soft-deleted selected rows are left out** (an export has live rows only, D-077), with no message because the answer is a file.
3. **API defaults, no options**: `parse_filters({})` (NA code, no BOM, no dates). Filenames are the API's (`survey_visits.csv`).
4. **`ValidationEventAdmin`** is new: a read-only list under Validation (no add, change or delete), limited to the user's projects, with the export actions. This reverses
   "no ModelAdmin is registered" in D-090/D-091. The rows stay read-only because both the admin and `ValidationEventInline` refuse writes.
5. **Plant and habitat lists** keep no soft delete, but now show checkboxes with only the two export actions (`ReadOnlyGeometryAdmin.get_actions`).
6. **Reports**: a report view is not an export dataset, so `ReportAdmin` overrides `export_response`. CSV now uses the missing-value code (`NA`) instead of T061's empty cells;
   GeoJSON has `"geometry": null` and the feature id is the view's `row_id`. "Identical to the API" does not apply to them.
7. **Project bundle**: an "Export project bundle (ZIP)" link in the project change page's object tools (`/admin/projects/project/<uuid>/export-bundle/`), for the whole project
   with the API defaults (no dates, no track points). Two bundles never match byte for byte (ZIP entry times, `exported_at`); the CSVs inside and `metadata.json` apart from
   `exported_at` do.
**Not handled.** Transect sections have no actions; no date or option form in the admin; the checked-by-hand soft-deleted case had no data in the demo project.

## D-102 · Offline basemap (T060): a MBTiles file per project, downloaded on Download/Update, drawn over OSM
2026-11-06 · accepted · T060, *builds on D-013, D-036, D-055, D-063, D-081 and D-083*
1. **Storage.** `Project.basemap` is a `FileField` on the default (MinIO) storage with key `basemaps/<project id>/<sha256>.mbtiles` (`max_length=200`; the default 100 cut the key).
   `basemap_size` and `basemap_sha256` are `editable=False` columns that the admin fills from the upload (`projects.services.inspect_basemap`, 1 MiB chunks). The admin refuses a file that is
   not named `.mbtiles`, does not start with the SQLite header, or lacks a `tiles` table or a `metadata` table with `name` and `format` rows (the package needs them, see 9).
   `services.set_basemap` does the same for a shell. Clear sets size and hash to null/empty. The old object stays in MinIO, as for photos (D-072). Saving bumps `server_version`, so phones show Outdated.
2. **Not in the pull.** `ProjectSyncSerializer` excludes the three fields, so a pull never carries a MinIO URL. `ProjectSerializer` (REST) lists its fields and has none of them.
3. **Status.** `offline-package/status` returns `{reference_version, basemap: null | {size, sha256}}`. The phone compares the hash with the one of its file.
4. **Download.** `GET /api/v1/projects/{id}/basemap` (an action of `ProjectViewSet`, so a non-member gets 404, D-036; no basemap gets 404). It streams the object through Django, no presigned URL (D-013),
   with `Content-Length` set to `basemap_size` for the progress bar.
5. **nginx.** The global `client_max_body_size` stays 20m. Only `location /admin/projects/project/` allows 200m. `/api/v1/sync/push` still answers 413 for a big body.
6. **On the phone.** The file is `<documents>/basemaps/<projectId>.mbtiles` (`BasemapStore`); its hash is in `sync_state` under `basemap:<projectId>`, so there is no Drift schema change. A download writes a `.part` file,
   checks size and SHA-256, then renames it (as D-083 does for thumbnails). It is package data like the Drift database: logout keeps it, "Remove all local data" deletes the folder.
7. **When it downloads.** Only in `SyncRunner.download` (Download / Update), after the pull and `setDownloaded`. The automatic `run()` never fetches it. If the server has no basemap the local file is deleted. A cancel keeps the project
   data; the status is Outdated while the hashes differ, so Update fetches the file again. The status is also Outdated for a basemap upload or removal, and a not-yet-downloaded project asks the server for the size, so the button
   reads `Download (48 MB)`. Offline the status is `ready`/`notDownloaded` as before (D-055).
8. **Drawing.** `basemapLayers(mbtiles)` returns the OSM `TileLayer` (below) and, when the phone has a file, the MBTiles layer on top with `minZoom` and `maxNativeZoom` taken from the file's `minzoom`/`maxzoom` metadata (0 and 18 when absent): below the file's range it is not drawn, above it its top level is stretched (blurry, not blank). A tile that is not in the file is transparent, so the cached OSM tiles show through
   outside the area or the zoom range. The five maps use it: project map, transect map (detail, active visit, visit route map), proposal map and the geometry capture. `mbtilesProvider(projectId)` opens the file read-only; the
   runner invalidates it after a download.
9. **Package choice.** `flutter_map_mbtiles` **1.1.0** (exact), with `mbtiles` **0.5.0**. `mbtiles` 0.5.1 needs latlong2 ^0.10, and `flutter_map_marker_cluster` 8.2.2 keeps us on latlong2 0.9.1 (D-081). `mbtiles` is not a direct dependency.
10. **VERIFY (package source read, `flutter_map_mbtiles` 1.1.0 and `mbtiles` 0.5.0).** `MbTilesTileProvider.fromPath(path:)` opens the file read-only (`MbTiles(path:)`, `OpenMode.readOnly`) and `dispose()` closes it when the provider
    opened it itself. The tile row is flipped from XYZ to TMS inside the package. **A tile that is not in the file:** with `silenceTileNotFound` true the image provider decodes a transparent image; with false it throws an exception
    (a failed image load, not a crash). The default is `!kDebugMode`, so a debug build would throw for every tile outside the file. The app passes `true` explicitly. **A file without a `name` or `format` metadata row:** the
    constructor throws (an `assert` in debug, a null-check error in release), so `mbtilesProvider` catches it and draws OSM only, and the admin refuses such a file. The query is synchronous on the UI isolate (one row per tile).
    Run on the phone afterwards: tiles drawn offline on the project map, transect detail and plant capture; a tile outside the file is transparent; past the file's `maxzoom` the top level is stretched.
11. **Upload limits (from the T060 review).** `inspect_basemap` also refuses a file over 200 MB (the same limit as nginx, for the dev port and the shell helper) and a `format` that is not `png`, `jpg`/`jpeg` or `webp`
    (a vector `pbf` file would open but draw nothing). The download falls back to the storage size when `basemap_size` is null.
**Not handled.** Vector MBTiles; several basemaps per project; deleting replaced objects from MinIO; resuming a half-downloaded file; tile attribution from the file's metadata.


## D-103 · GeoPackage export (T066): `ogr2ogr` per layer, spatial layers from the `geo` views, the other tables from dataset SQL
2026-11-06 · accepted · T066, *builds on D-077, D-069, D-101 and the `geo` views of T067*
`format=gpkg` on `GET /api/v1/exports/bundle` and `?format=gpkg` on the admin project button (`/admin/projects/project/<uuid>/export-bundle/`, a second link next to the ZIP)
return a bare `.gpkg` (`application/geopackage+sqlite3`, `butterfly-export-<project>-<stamp>.gpkg`, no `metadata.json`). Code: `apps/exports/geopackage.py`.
1. **Layers.** Eight spatial layers, each `SELECT * FROM geo.<view> WHERE …` with `-nlt <type> -a_srs EPSG:4326 -lco GEOMETRY_NAME=geometry`: `transects`, `transect_sections`
   (filtered by `transect_id IN (SELECT id FROM geo.transects WHERE project_id = …)`, the view has no `project_id`), `butterfly_observations`, `plant_resources_points` / `_polygons`,
   `habitat_features_points` / `_lines` / `_polygons`. **"Split by type" is by geometry type** (a GeoPackage layer holds one), not by `habitat_type`. Three non-spatial tables
   (`-nlt NONE`): `survey_visits`, `environmental_snapshots`, `validation_history`.
2. **Non-spatial tables from dataset SQL.** There is no `geo` view for them, so the SQL is the T064 `Dataset` queryset (`service.scoped_queryset`) `.values()` over `dataset.columns`,
   compiled with `query.sql_with_params()` and `connection.ops.compose_sql`, wrapped to give the CSV column names. Columns, user scoping, project/date filters and order are the
   CSV bundle's; the PostgreSQL types carry over (no CSV type guessing).
3. **`outcome`** is computed in Python in the CSV path (`_outcome_post` → `visit_outcome`, D-069). For the GPKG it is an ORM `Case` (`geopackage._OUTCOME`), the SQL twin of
   `visit_outcome`; **both must change together**. A draft or in-progress visit gives NULL (the CSV writes `NA`).
4. **Filters.** `project` is required (`service.require_project`, shared with the ZIP). `from`/`to` filter `observed_at` on the observation, plant and habitat layers (the
   `service.DATE_NOTE` rule; same UTC day bounds) and the dated non-spatial tables through the dataset queryset; transects and sections ignore them. `na`, `excel` and `track_points`
   are ignored (real NULLs; no `geo` view for track points); the Swagger text says so. The admin button uses the API defaults (D-101).
5. **Security.** `ogr2ogr` runs through `subprocess.run` with a list (no shell); the project id and dates are written into the SQL by the driver's quoting (`compose_sql`), never by
   f-strings. The DB password goes in `PGPASSWORD` in the child's environment, not in argv or logs. On a failure the layer name and stderr are logged and the error re-raised (a 500).
   `bundle_format` is validated by `service.parse_bundle_format` (400 otherwise).
6. **Built in the request** (D-014) into a temporary folder and copied to a spooled temporary file (50 MB in memory), like the ZIP.
**VERIFY.** (1) GDAL 3.6.2 is in the image and `ogrinfo --formats` lists `GPKG -raster,vector- (rw+vs)`. (2) A layer whose query returns 0 rows **is created, with its fields**
(`habitat_features_lines` in the Showcase project, all plant/habitat layers in an empty date range), so no workaround. (3) `compose_sql` exists on psycopg 3.3 / Django 5.2 and quotes
a UUID (`'0000…0001'`), a timestamptz (`'2026-01-01 00:00:00+00:00'::timestamptz`) and text (`'o''x'`) correctly (`tmp/t066/check.py`).
**Checked by hand** (`tmp/t066/check.py`, `check2.py`, outputs in `ogrinfo-summary.txt`, `check2-output.txt`). `format=gpkg` → 200, `application/geopackage+sqlite3`, `.gpkg` attachment, SQLite header;
`format=xyz` → 400; no project → 400; researcher → 403; `csv` and no format still give the ZIP; the project page shows both links; the admin link gives a GeoPackage. Spatial layers are EPSG:4326
with the planned geometry types; `observed_at` and other timestamps DateTime; booleans `Integer(Boolean)`; numeric Real; counts Integer. Feature counts equal `metadata.json` `row_counts`
(Showcase: 4 / 22 / 1400 / 74 / 148 / 0; Niš: plants 11 + 3 = 14, habitat 5 + 2 + 2 = 9, visits 43, validation 7; User Manual: plants 4 + 2 = 6, habitat 4). `survey_visits.outcome`
counts equal the CSV's, with the CSV's `NA` as NULL. `from=2100-01-01` gives empty observation and visit layers and the same transects. **QGIS:** the developer opened the file; all layers and attributes are present (screenshot not taken).
**Not handled.** Track points; `metadata.json` in the file; `na`/`excel`; a progress indicator for big projects (built in the request). Known limits from the review: layers are separate `ogr2ogr` connections, so a sync push between two layers can make them differ slightly; the DSN is built from NAME/HOST/PORT/USER only (no `OPTIONS`/`sslmode`, an empty HOST fails); a cancelled visit with a NULL `cancel_reason` would read `cancelled:` here and `cancelled:None` in the CSV (none exist).

## D-104 · Close a project (T099): no new or changed data after `closed_at`
2026-11-06 · accepted · T099, *builds on D-049 (pull scope) and the visit lock of T042*
An admin closes a finished project in the Django admin. A closed project accepts **no new and no changed data** from the app or the REST API: no new visit, observation, plant record, habitat
feature, route proposal or photo, and no update or delete of anything in it, existing visits and their track points included. Nothing is deleted and the members stay. To change anything, an admin
reopens the project with a reason, which is kept in its history. Reopen is the only way back.
1. **Fields.** `Project.closed_at` (nullable `timestamptz`) and `closed_by` (FK to the admin, `PROTECT`), both `editable=False` and audited. `active` stays a separate switch and is not merged with them.
2. **Grace rule.** A change is refused with `project_closed` (409) when the time the phone made it is not before `closed_at`. That time is the push mutation's `client_created_at`
   (`sync.handlers.push_client_time`, `current_client_time`), so offline work queued before the close still syncs, a draft saved before the close included. This trusts the phone's clock.
   REST has no such time, so a REST create or update in a closed project is always refused. No time at all is refused.
3. **Where the check runs.** One function, `projects.services.ensure_project_open(project, made_at)`. Updates, deletes and resent creates of every pushed entity: once in `sync.services._apply`,
   before the entity's guard. Creates: in `build_new_visit`, `build_new_observation`, `build_new_plant_resource`, `build_new_habitat_feature`, `build_new_proposal` and `build_new_photo`.
   Track point batches: in `push_track_points`. REST updates: `update_visit`, `complete_visit`, `update_observation`, `update_plant_resource`, `update_habitat_feature`.
4. **Admin work is not affected.** The Django admin saves through its own services (`admin_save_visit`, validation `decide`, mark reviewed, lock/unlock, recompute flags), which do not call these checks.
   Validation and review normally happen after a project is closed.
5. **Admin.** "Close project…" and "Reopen project…" ask for a reason of at least 10 characters (`ProjectReasonForm`); `close_project` / `reopen_project` save through `save_with_reason`, so the
   reason is the history reason. Closing a closed project or reopening an open one is refused per row. The list has a Closed column and a Closed filter.
6. **API and pull.** `ProjectSerializer` lists `closed_at` and `closed_by`; `ProjectSyncSerializer` uses `exclude`, so the pull carries both. The phone stores only `closedAt`.
7. **Phone.** Drift schema 17 adds `project.closed_at`; `from16To17` also resets the pull cursors (as `from13To14` / `from15To16` did), so a project closed before the update still arrives.
   `projectClosedProvider` is the shared flag. Start visit, Free observation, Propose a route, Draw a route and Record/Draw a replacement are greyed out; the Start visit form, the Add plant / Add
   habitat buttons and the plant and habitat screens are disabled or read-only (no Save, Delete or photo buttons, `RecordPhotoSection.readOnly`), and so is an observation's Edit and photo section.
   My proposals and the lists stay.
8. **A visit in progress when the project closes** cannot be finished or cancelled on the server. The Start visit tile still opens it, and its screen shows `ClosedVisitBar` ("This project is
   closed, so this visit cannot be finished", Cancel visit) instead of the visit buttons. `VisitRepository.cancelInClosedProject` cancels it **on the phone only**, with nothing queued: it drops
   the visit's queue items and its unsent records (observations, plants, habitats, photos with their files, pending track points); a visit the server never had is deleted, otherwise the row becomes
   `cancelled` (`cancel_reason` `other`, never sent) and what the server already has stays. The sync screen's Discard would not do: it resets the pull cursor and the server's `in_progress` comes back.
   The server keeps the visit as it was at the close; an admin can complete or cancel it in the Django admin (admin work is not blocked), or reopen the project.
**Out of scope.** Closing at the season end automatically; exports and pygeoapi are unaffected. (The wider rule above was set at the developer's request on 2026-11-06; the ticket text asked only
for new visits.)
**Checked by hand** (curl with a JWT for the admin steps, and pushes through `/sync/push` with a `client_created_at` an hour before and an hour after `closed_at`). A 5-character reason is refused,
a longer one closes (the history shows it); the list shows Closed and the filter works; closing twice is refused. `GET /projects` and the pull show `closed_at` and `closed_by`. Reopen clears both.
Creates (draft visit, observation on a visit, free observation, plant, habitat, proposal): applied before, `rejected project_closed` after. Updates of a visit, an observation, a plant (with or
without a visit), a habitat, a photo: applied before, rejected after; deletes after the close are rejected; a track point batch after the close is rejected.

## D-105 · Linear referencing (T103): positions along the transect in the views; T048 keeps nearest-section
2026-11-06 · accepted · T103, *builds on D-046 (UTM for metres), D-084 (section assignment) and D-099 (reports)*
The `geo` views and one report view give each section and each transect record a position along the transect. Views only: nothing is stored, and sync and the phone are unchanged.
1. **Columns.** `geo.transect_sections` gains `start_m` and `end_m` (`transects/0007`). `geo.butterfly_observations` gains `distance_along_m` and `offset_m` (`observations/0006`), filled for
   `source = 'transect'` records with a visit and null for every other record.
2. **UTM for positions, geodesic for the offset.** Start, end and distance along are planar, in the transect's own UTM zone (D-046), using the rule of `apps.core.geo.utm_srid` (centroid of the
   transect line) written inline in SQL, because a `geo` view must not depend on an object in `public` (D-004). `offset_m` is `::geography`, the same measure as T056's `far_from_transect`
   (protocol.md §5), so `offset_m > max_distance_from_transect_m` exactly when the flag applies. This was checked on the dev data: no record differs.
3. **Reversed sections.** `start_m` is `LEAST` and `end_m` `GREATEST` of the two end points' positions, so a section drawn against the line's direction still has `start_m <= end_m`.
4. **Profile.** `public.report_transect_profile` (`reports/0002`) has one row per transect × year × 50 m bin (`BIN_M`, also the column `bin_m`), with observations, individuals and species. Bins with no
   records are included (zeros), and a record exactly at the end of the line goes into the last bin. It reads `geo.butterfly_observations`, so there is one definition of the position: **a later change to
   that view must drop and recreate this view too.** No grant to `pygeoapi_ro`. It has an unmanaged model and a read-only admin like the T061 reports, with the shared export actions (added at the
   developer's request; the ticket text asked only for the view).
5. **T048 keeps nearest-section (the developer's choice).** `transects.services.nearest_section_id` stays the rule (D-084). `distance_along_m` is a reporting and cross-check value. Reasons: nearest-section
   does not depend on the sections tiling the line (two dev transects, `NI12` and `T21`, do not), it is already in place, and changing it would widen the ticket. The `offset_m <= max_distance_from_transect_m`
   check is kept either way.
6. **Loop-back limit.** On a transect that comes back near itself, `ST_LineLocatePoint` returns the closest pass, which can be the wrong one: then `distance_along_m`, the interval section and the profile
   bin are wrong. Nearest-section has a weaker form of the same risk. On a closed loop the shared start/end point can locate at 0 instead of the full length, so the last section's `end_m` comes out small. On the dev data `NI12` (12 pairs of non-adjacent sections within 2 × the limit) and `T21` (1) loop back; neither has records.
7. **Evidence, to redo.** On the dev data (1 121 records, 2026-11-06) the interval and nearest-section agree on all 1 110 records that have a section, and disagree on none; 11 are beyond the limit.
   The dev data has no noise at section boundaries, so this does not separate the methods. Rerun `evaluation/results/section-assignment.sql` on the simulated season after T071.
   Results: `evaluation/results/section-assignment.md`.

## D-106 · Plant records editable in admin (T111)
2026-11-06 · accepted · T111, *refines D-086 and D-087; follows D-003*
Admin only: push, REST and the phone are unchanged (D-086's "no re-check" of links stays for them). HabitatFeature admin stays read-only.
1. **A change of relation is refused when it breaks a link.** If live observations link the record as host or nectar plant and the new `resource_type` no longer fits `PLANT_LINK_ROLES`, the form
   error names up to five (date and species), then "and N more".
2. **Soft delete is refused while a live observation links the record** (as the phone does, D-087), and both Soft delete and Restore refuse a locked visit. This page overrides the shared
   `SyncableAdmin` actions and handles each record on its own, naming a refused one.
3. **Add** only for a member of the chosen project; a visit must be live, in that project and made by that researcher (the rule of the phone's pull). `created_by` stays the researcher, so the record
   reaches their phone and they can still edit it there; `updated_by` is the admin. History reasons: "admin add", "admin edit" (or the dialog text), "admin restore".
4. **Shared rules moved** so both paths use them: `PLANT_LINK_ROLES`/`PLANT_LINK_ROLE_NAMES` and `plant_notes_errors` to `resources/rules.py`, the "a changed shape empties the area" rule to
   `services.clear_stale_area`. `save_plant_resource` only fills an empty polygon area.
5. **An untouched map changes nothing.** The widget's Web Mercator round trip moves coordinates slightly and `has_changed` hides it, so when `geometry` is not in `changed_data` the stored value is put back.
6. **Exact coordinates are a separate GeoJSON box** (`geometry_geojson`, longitude/latitude WGS 84), not Django's `display_raw`: that box holds Web Mercator metres, and typed `[20.45, 44.81]` was
   saved near 0°, 0° with no error. A filled box replaces the map's shape. `geometry` is not required in the form for that reason; a missing shape is still V02.
7. **Checks run in `_post_clean`**, not `clean()`: `clean()` comes before the values are put on the instance, so it would check the old ones.
8. **Restore re-checks its parents** (project, visit and plant live; constraints validated) so a restored record never sits under a deleted visit. The GeoJSON box reads JSON first and accepts only a
   bare geometry object (no WKT/hex, Feature or `crs`), so a declared other CRS is never taken as WGS 84.
9. **Line button hidden** with CSS (`.type-LineString`, `resources/plant_admin.css`), since V08 refuses a line.
**Checked by hand** (Django test client against the dev database, rolled back): untouched save keeps the geometry exactly; species change with and without a dialog reason; point to polygon fills
the area, polygon to point empties it; `[20.45, 44.81]` is stored at 20.45 E 44.81 N; a line and junk in the box give field errors; unidentified plant without notes; a relation change that breaks a
nectar link is refused with the observation named; add refused for a non-member, a visit of another project and a locked visit, and a valid add saved; locked-visit and soft-deleted pages open
read-only; soft delete refused for a linked record and allowed otherwise, Restore works, locked visit refuses both; a non-superuser admin (Admin group) sees Add and saves.

## D-107 · Shared project records (T112)
2026-11-06 · accepted · T112, *amends D-086, D-087 and D-100* · *amended by D-142: observation photos are now shared*
Inside a project, members see each other's plant records (with uploaded photos), habitat features, butterfly observations and finished visits, read-only. Writes stay own-only; an admin can still edit everything.
1. **Read scope and write scope are two functions.** `plant_resources_for` and `habitat_features_for` return every live record of the user's projects (the link check, `_check_plant_links`, and the exports dataset use them; D-086's
   "a link stays in the observation's project" holds). `own_plant_resources_for` and `own_habitat_features_for` are the old bodies (all rows for an admin, `created_by = user` otherwise) and decide `_plant_or_404`,
   `_habitat_feature_or_404` and `build_new_photo`. Widening alone would have let any member PATCH another's record or add a photo to it, since those only test visibility. `photos_for` stays the scope of the
   upload steps; `viewable_photos_for` (it plus the photos of every visible plant record) is used only by the content and thumbnail downloads.
2. **Pull rules.** Plant records, habitat features and observations: every row of the project, tombstones included (D-049), with `select_related` so no query per row. Visits: every visit of the project in any status (changed at the phone test: data collected on a transect belongs to the project, so no visit is private; this replaces T112 decision 6's "finished ones only"). Photos: the user's own, plus photos of other members' plant records
   **only once `upload_status = uploaded`** (a pending one would show as an upload in progress in this phone's Sync status; `complete_upload` saves the photo, so its version moves on and it arrives then).
   Observation photos (shared since D-142) and track points are not shared. `visits_for`, `counted_visits` and `observations_for` stay own-only, so REST and write checks are unchanged.
3. **Names.** `created_by_name` (plant, habitat) and `recorded_by_name` (observation) are output-only serializer fields and join `SERVER_OWNED_FIELDS`, so they are never a merge difference. They are three Drift
   columns (`createdByName` ×2, `recordedByName`), not one, because the map popup says "Recorded by". Visits carry no name. Text on the phone: "You" for the user's own, else the name, else "Another researcher".
4. **Drift schema 18.** `from17To18` adds the three columns and deletes the `cursor:%` rows, as `from12To13` did: the cursor is already past other members' older rows and they would never arrive.
5. **Membership check on the phone.** Logout keeps local rows, so every shared provider (`plantRecordsProvider`, `linkablePlantsProvider`, `habitatFeaturesProvider`, `allProjectVisitsProvider`,
   `allProjectObservationsProvider`, `otherObservationsProvider`) returns nothing unless `UserProfile.isMemberOf(projectId)` (from `/auth/me`). Found at the phone test: the project list and `projectProvider`
   were not filtered either, so a user who was not a member saw the stored projects of another user; both now filter by membership (the project then opens as "missing"), and the sync runner re-reads `/auth/me`
   (`checkSession`) and pulls only member projects, since the server answers 404 for the others.
6. **Own lists stay own.** `watchCountedVisits` and `watchListedVisits` filter by `observerId`; `watchProjectVisits` and `watchProjectObservations` already filtered by owner. Drafts, in progress, the
   Unsynced badge, Sync status and the visit detail only ever see the user's own rows.
7. **Map.** A layer "Other members' observations" (purple, on by default, with a legend dot per point layer in the Layers sheet). The Filters sheet applies to it except the visit filter. The popup is read-only
   (species × count, Seen, Recorded by; no Open, no photo until D-142). **An observation on a visit that is not on the phone is hidden** (rare now that every visit is pulled: a visit soft-deleted on the server). One with no visit is always shown. The species options include species only another member saw; "x of y" and the Visit options stay own.
8. **"Linked to N" on delete** counts only observations with `recordedById` = the plant's `createdById`. Another member's link is a server fact this phone may not have pulled, and the creator may delete
   anyway (D-086 keeps links on a soft delete); a link to a missing record already shows "Not on this phone".
9. **Statistics.** A "My records / Whole project" switch; `statisticsDataProvider` is a family over `({projectId, wholeProject})`. Whole project runs the same pure functions (D-100) on all pulled rows, so
   figures follow T061's definitions with taxon as recorded (no validation data on the phone). The old note "Your records only…" is gone (decided at the phone test: with the switch on screen it is redundant and its pointer to the admin reports is stale).
10. **Read-only for others.** `PlantEntryScreen` and `HabitatEntryScreen` are read-only (no Save, Delete, photo add, star) unless the user created the record or is an admin, with a "Recorded by" line.
**Not handled:** a renamed user keeps the old name until the record changes; sensitive-species locations are visible to
all members (decision 1 of T112).

## D-108 · Admin adds butterfly observations and manages photos (T113)
2026-11-06 · accepted · T113, *refines D-065, D-072 and D-106 (supersedes its read-only photos)*
Admin only: push, REST and the phone are unchanged; no migration. Habitat features get nothing.
1. **The recorder is the visit's researcher.** On add, `recorded_by` must be `visit.created_by`; empty means them, anyone else is the form error "Must be the visit's researcher (…)". `created_by` is set to the
   same person, so the record is "mine" on their phone (`recordedById`) and they can still edit it there (push ownership is `created_by`); `updated_by` is the admin. The researcher must still be a project
   member. This narrows the ticket's "chosen from the members of the visit's project".
2. **The edit path is fixed too.** `ButterflyObservationAdminForm` called `check_admin_edit` in `clean()`, which runs before `construct_instance`, so it checked the old values and a bad edit failed in `save_model`
   with a 500. Both checks now run in `_post_clean` (D-106 point 7).
3. **Photo owner = the parent's `created_by`**, never the admin: `pull_photos` sends observation photos only to their `created_by`, and `photos_for` reads the same field.
4. **Visit statuses that accept an admin add:** `in_progress`, `completed`, `synced`, `reviewed`. `draft` and `cancelled` are a `survey_visit` form error; `locked` is refused by `ensure_unlocked` (also on
   `survey_visit`). Stricter than V03, as the ticket asks.
5. **`source` is not on the add form** (model default `transect`). Admin saves skip `ensure_project_open` (D-104).
6. **Zero flag (D-097).** A visit with `zero_observation_confirmed` needs the `clear_zero_flag` tick (error on that field otherwise). The tick clears the flag in memory so V06 passes, and `admin_add_observation`
   saves the visit with the reason "admin add" before the observation, in the one atomic admin request.
7. **`count` below 1** is a field error (a validator on the form field), not the table constraint's message.
8. **Photos.** `admin_store_photo_file` reads the type from the first bytes (JPEG, PNG), hashes with `chunks()` and calls `store_content`, so the size, hash, magic and pixel checks stay in one place; a refusal is a form
   error on `upload`. Bytes stored for a form that then fails are orphans (D-072). `admin_add_photo` saves the row pending ("admin add photo"), then `complete_upload` ("photo upload"): two history rows, one transaction.
   The first live photo, or one ticked "Make primary", is primary (the old primary is unset first: the one-primary index is checked per save). Soft delete of the primary makes the oldest remaining live photo primary,
   as the phone does. Never a hard delete. A deleted or locked-visit parent refuses every photo change.
9. **Two inlines**, `PhotoInline` (existing rows: ticks Make primary and Soft delete) and `PhotoAddInline` (file, captured at, Make primary), applied by `PhotoInlinesMixin.save_formset` through the photo services, not
   `formset.save()`. `PhotoInline` is listed first so removals run before adds. Both hide on a read-only page. `PhotoAdmin` (the standalone page) stays read-only.
10. **Size.** nginx allows 20 MB per request and a photo may be 15 MB; the help line says to add large photos one at a time. nginx is unchanged.
**Checked by hand** (`tmp/t113/verify.py`, Django test client against the dev database, rolled back): add on a reviewed visit, refusals (draft, cancelled, locked, other recorder, V04, V01, V08), the zero flag
with and without the tick, the edit path, photo add / make primary / bad files / soft delete on observation and plant pages, a locked page, and a non-superuser admin.

## D-109 · Simulated season generator (T071)
2026-11-06 · accepted · T071
1. **One generator, two senders.** `simulation/plan.py` builds push-format mutation dicts; only the transport differs. Default: an in-process DRF `APIClient` with a JWT minted per request (access tokens last 15 minutes), one request per visit, photos through the three attachment endpoints. `--direct`: `sync.services.push` with up to 1000 mutations per call and `init_upload` / `store_content` / `complete_upload`. Never inside an outer `atomic()` (push is `durable`), so the command is not atomic.
2. **Determinism.** Every stream is `random.Random("<seed>:<transect code>:<visit>:<purpose>")`; taxon parameters come from SHA-256 of the taxon id (never `hash()`); entity and mutation ids are uuid5 of project, seed and key; every time is simulated. A rerun is all `duplicate`, and two projects with the same transects and taxa give identical exports (checked by hand, push against `--direct`).
3. **`simweather`** is stdlib-only and pure, in `simulator/simweather/`, mounted at `/simulator` (compose change, no dependency) so T079 imports it from its own container. The command is dev only.
4. **Visit shape.** One create per visit (completed or cancelled, the server walks the chain to `synced`), then track batches, observations, photos, plants and habitats. No `in_progress` step, so no `base_version` handling.
5. **Placeholder photo** is one JPEG for all `photo_required` records, so every upload after the first answers `exists`.
6. **Far records** are 40-150 m (flag `far_from_transect`); one or two at about 400 m are meant to leave the project area (hull plus 300 m), but a point inside the hull stays inside, so `outside_project_area` can be fewer than injected. Gaps remove fixes so that neighbours are 61-125 s apart (the flag needs more than 60 s).
7. **Ids ignore the dates and visit count.** They are uuid5 of project, seed and `CODE:index`, so the command checks the stored visits (start, status, start temperature) against the plan before sending and stops with an error if they differ (same seed, other `--start`, `--end` or `--visits-per-transect`); otherwise the server would answer `duplicate` and drop the new data. A transect without live sections is an error; sections without a habitat type get no habitat features.
**Limits:** plausible, not realistic (docs/setup/simulation.md). The "test compares exports" criterion is skipped under D-021 and done by hand.


## D-110 · Research-question views (T101): Q1, Q3, Q4 in `public`, Q6 in `geo`, host plants from a table, constants in the migrations
2026-11-07 · accepted · T101, *builds on D-095, D-099, D-101, D-105 and D-109*
All four questions were built (the supervisor has not yet picked which go in the thesis). `report_habitat_richness`, `report_specialist_host_plants` and `report_reproductive_microhabitat`
are in `reports/0003` (`public`, no grant, never `security_invoker`, unmanaged models and read-only admins with the shared export actions); `geo.observation_hexgrid` is in `observations/0007`
and is a pygeoapi collection (`observation-hexgrid`, no temporal extent).
1. **Host plants.** `taxon_host_plant (taxon, plant_taxon, source)` is a server-only table (`catalogues/0004`, no sync, no history), seeded by `seed_host_plants` from `database/seeds/host_plants.csv`
   (47 pairs, 29 species whose plants are in `plants.csv`). Taxa are versioned, so a row is saved for every live species of that name. **The pairs come from the model's knowledge of Tolman & Lewington (2008)
   and must be checked against the book before the thesis cites them.**
2. **Specialist = all host plants of the taxon in one plant genus** (`split_part(name, ' ', 1)`), derived in the view; `Taxon` is unchanged. Limit: Gonepteryx rhamni (Rhamnus and Frangula, both Rhamnaceae) counts as a
   generalist, because the rule is on genus, not family.
3. **Constants in the migrations, also columns:** the Q3 radius (`RADIUS_M = 50`, column `radius_m`) and the Q6 hexagon edge (`HEX_SIZE_M = 100`, column `hex_size_m`), like `BIN_M` (D-105). No protocol field. `ST_HexagonGrid`'s size is the **edge length**.
4. **Q1 (project × habitat × year).** Transect records of valid visits take their section's habitat (no section or no habitat: `unknown`); records of any other source take the live polygon `habitat_feature` of the same project that
   contains them (the latest `observed_at`, then the smallest id), else `unknown`. `individuals_per_km` uses transect records only, because incidental records have no effort. `effort_km` is the section lengths summed over the valid visits
   (UTM, the transect's zone). `sections` and `section_km` count the sections of transects that have a valid visit that year. A record whose section was soft-deleted keeps that section's habitat. Rows exist for any key with effort or records.
5. **Q3 (section × year).** One row per live section and local year with at least one valid visit, zeros kept. A patch is a live `larval_host` plant record of the same project, **of any specialist's host plant** (not only of the species seen
   in that section), in the section's local year, within 50 m (`&&` with `ST_Expand` first, then `ST_DWithin` on geography), and not on a cancelled or deleted visit. Abundance midpoints: 1, 6, 55.5, 550.5, 1000 (`>1000` is a floor); no class counts 0.
   A section next to a host section also sees its patches (distance-based, as it should; see the results). A patch is a record: the same patch recorded again on every visit counts again (the phone has no patch identity), so `host_patches` follows recording habits as well as host-plant availability.
6. **Q4 (project × habitat type), no year, no buffer.** Area is the union per type in the UTM zone of the project's polygons (overlap in one type counts once; overlap between types counts in both). A record in two types' polygons counts for both;
   `record_share` r is against the distinct reproductive records in any polygon of the project. `jacobs_d` is null without such records. Records follow D-099.4 (live, any source, no visit or a visit neither deleted nor cancelled). GPS error blurs small polygons (documented limit).
7. **Q6 (project × hexagon).** The lattice is built over the extent of a project's live records in the UTM zone of its study area (else of its records); cells are the same whatever the extent is. A point on a shared edge counts in both cells (rare).
   Records outside the study area still count; projects without records have no rows. **Speed:** the lattice covers the extent, so a project with a stray record far away (one demo project had five, 200 km off) has about 220 000 cells and the view took 3.2 s;
   it is 11 ms for a normal project and 77 ms for the whole dev database once those five records were soft-deleted. It stays a plain view (the developer's choice over a `MATERIALIZED VIEW`); revisit it if real data has such outliers.
   pygeoapi's bbox filter is applied on top of the whole view, so it does not reduce the work.
8. **Simulator `--planted-effects`** (`simulation/planted.py`): host sections, patches, specialist ×4 boost, reproductive bias towards one habitat, and one polygon per typed section; separate `stream(..., "planted", ...)` streams, so the plain
   season is unchanged (checked: the exports of a plain run equal those of the earlier season). Visits get the device id `simulator-t071-planted`, and `check_same_arguments` compares it, so mixing plain and planted on one project stops with the usual error.
9. **Results** (`evaluation/results/research-questions.md`): Q3 and Q4 recover the planted effects (specialists 6.4× per visit in host sections; wet-meadow is the only habitat with positive Jacobs' D, 0.654 against an expected 0.842). **Q1 does not recover
   the encoded habitat ranking clearly**: the encoded differences are about 20 % and one season is noisier than that. A stronger planted effect would be a generator change; none was made. The plans of the spatial joins are in `research-questions-plans.md` for T102.
10. **Skipped:** the ticket's automated-test criterion (D-021); the views are checked by hand in `tmp/t101/smoke.py` (49 checks, one rolled-back transaction, not committed).
**Not handled.** No statistics (R through the export); no buffer variant of Q4; Q6 has no map in the admin (QGIS reads it from pygeoapi); the dev data has no incidental records in the simulated season, so Q1's incidental half is checked on the paper case only.

## D-111 · Spatial indexes (T102): keep GeoDjango's GiST, no new index or query rewrite
2026-11-07 · accepted · T102, *builds on D-084, D-093, D-095, D-105 and D-110*
Benchmarked on scratch databases restored from a T010 backup, simulated season at scale 1 (8 visits per transect) and scale 10 (80), configs A (GiST dropped), B (as is), C1 (extra index) and
C2 (rewritten query); median of 10 warm runs. Method, files and numbers: `evaluation/benchmarks/spatial/`, `evaluation/results/spatial-indexes.md`. T096 reuses the runner.
1. **No index change; one view change, applied.** Only one C variant was 2× faster at scale 10 and not slower at scale 1: Q3 without its `&&` prefilter (3.9× at scale 10, 4.6× at scale 1, identical rows; point 4). The `::geography` casts in `nearest_section_id`, `_is_far_from_transect` and the Q3 view do not block
   a useful index: the `transect_id` or project id btree picks a few rows first (section assignment: about 24 µs per observation at scale 10). A `gist ((geometry::geography))` expression index was
   no faster on section assignment and 2.5× slower on the nearest-host-plant KNN; a `&&` prefilter on section assignment was 44 % slower.
2. **Rule (what was measured).** Every geography filter measured (section assignment, KNN, `far_from_transect`, Q3) comes after a btree lookup of a few rows or on a tiny table, and there
   neither an expression index on `geography` nor a prefilter helped (section assignment, KNN) or the prefilter hurt (Q3). A geography filter that is the **first** filter on a large table was not
   measured: no query here has that shape, and the largest table has about 110 k rows. Do not read this as "geography filters are fine at any size"; run `run.sh` on a new query before adding an index.
3. **GiST pays off** for `ST_Intersects` on `butterfly_observation` (Q4 14×, OGC bbox on `geo.butterfly_observations` 1.4–2.9×, `geo.observation_hexgrid` wide bbox 5×). Those use the existing index.
4. **Q3's view is 7–12× slower with GiST than without (55 against 7.3 ms at scale 10).** The planner puts the index scan of the 246-row plant table under a nested loop. Dropping the view's `&&` prefilter
   (C2, same rows) takes it to 14 ms. **Applied: `reports/0004_q3_drop_bbox_prefilter`** recreates the view without the `&&` term (the exact geography `ST_DWithin` stays). Checked on the scale-10 scratch database: the view's output is identical before and after (md5 of the ordered rows), the migration reverses, and the view now takes 13.6 ms. Q3's definition in `0003` is unchanged (applied migrations are not edited); `0004` imports its SQL and removes the prefilter, so a later change to the view starts from `0004`.
   `geo.observation_hexgrid` takes 0.6 s whatever the bbox (D-110.7).
5. **Historical GiST indexes:** 7 on `historical_*` tables, 680 kB in total (12 % of all GiST indexes); nothing queries history spatially. Recommendation: drop them, as a separate follow-up ticket (needs a
   change to how the history models index the geometry field, plus a `DROP INDEX` migration). Not done here; keeping them is harmless.
**Limits.** One laptop, one generator run, same four transects at both scales; plants, habitat and sections do not scale, so the KNN and habitat joins are barely stressed.
**Skipped:** the ticket's automated-test items (D-021); none were asked for.

## D-112 · GPS replay (T072): debug build only, bundled GPX, mocked positions stored as `simulated`
2026-11 · accepted · T072, *builds on D-061*
1. **"Dev flavour" is the debug build.** There are no product flavours (D-030), so the Settings card is shown only when `kDebugMode`, and `locationSourceProvider` ignores the stored setting in release builds.
2. **Bundled GPX, no file picker.** The criterion allows either; a picker needs a new dependency. `database/seeds/transects.gpx` is copied to `mobile/assets/replay/transects.gpx` and listed under `flutter: assets:`. If T071's generator is rerun the copy is refreshed by hand.
3. **Track:** the one whose `<name>` equals the visit's transect code (`LocationSource.positions(trackName:)`), else the first. Route proposals pass none.
4. **Time:** each position is stamped with the phone's clock when it is emitted. The GPX times set only the pace (gap ÷ speed: 1× = 5 s, 5× = 1 s, 20× = 0.25 s); the tracker's `intervalS` is ignored. The GPX dates would fall outside the visit's window.
5. **Provider:** replayed positions have `isMocked: true`; `TrackPointRepository` stores `provider = isMocked ? 'simulated' : 'fused'`. A mock-location app on a real phone is also stored as `simulated`, which is correct.
6. **Values:** accuracy 5 m (usable, D-060); speed (m per GPX second) and heading (0–360) from consecutive points; altitude 0.
7. **End of track:** the last point is repeated at the same pace with fresh times, so the GPS gap banner (T038) stays quiet.
8. **Each stream restarts at the first point** (pause/resume, battery saver, app restart). Accepted for a dev tool.
9. **No foreground service** (Dart timers can stall with the screen off): keep the app open.
**Skipped:** the `integration_test` criterion (D-021; it would also need the `integration_test` dev dependency). Replaced by a replayed visit by hand and `tmp/t072/check_visit.py`.

## D-113 · OGC interop and CITE (T070): second pygeoapi for the suite, six collections, evaluation venv
2026-11-07 · accepted · T070, *builds on D-079 and D-080*
**`server.url` from the environment.** `pygeoapi-config.yml` has `url: ${PYGEOAPI_SERVER_URL:-http://localhost:8080/ogc}` (pygeoapi 0.24's `yaml_load` expands `${VAR:-default}`).
The main service sets nothing, so its links are unchanged (checked: `next` still starts with `http://localhost:8080/ogc`).
**Second instance for CITE.** Compose profile `test` has `pygeoapi-cite` (same image, config and role, `PYGEOAPI_SERVER_URL=http://pygeoapi-cite:5000/ogc`, no port, no nginx, no auth)
and `ets-features`. The suite follows `self` and `next` links, and against the main instance those say `localhost:8080`, which inside the suite's container is the suite itself.
A plain `up` starts neither (checked with `ps`).
**VERIFY results.** Image `ogccite/ets-ogcapi-features10` exists on Docker Hub. Tags: `1.9-teamengine-6.0.0-RC2` (2025-01-03, a release candidate), `1.8-teamengine-5.7` (2024-11-29, newest stable), `latest` (= the RC).
Pinned **`1.8-teamengine-5.7`**: stable, and never `latest`. REST: `GET http://localhost:8081/teamengine/rest/suites` lists `ogcapi-features-1.0`; the run is
`GET /teamengine/rest/suites/ogcapi-features-1.0/run?iut=<landing page, percent-encoded>&noofcollections=-1` with basic auth `ogctest:ogctest`. `noofcollections` defaults to 3, so `-1` is needed for all six.
`Accept: application/xml` gives TestNG XML, `application/rdf+xml` (also `*/*`) gives EARL, and `text/html` gives **406**: the suite's own HTML report is only in the web UI. `report.html`
is therefore a summary generated from the XML by `evaluation/interop/cite/make_report.py`. The suite takes about 30 s.
**Result.** First run: 887 passed, 9 failed, 36 skipped. The 9 failures were one cause: `datetime` not advertised in OpenAPI for `transects`, `transect-sections` and `observation-hexgrid`
(no `time_field`, D-079 limit 1). **Fixed at the user's request**: `transects/0008` adds `created_at` to `geo.transects` and `geo.transect_sections`, `observations/0008` adds `last_observed_at`
(`max(observed_at)` of the records in the cell) to `geo.observation_hexgrid`, and the config sets `time_field` on all three. Views are dropped and recreated from the earlier migrations' SQL plus the column (reverse restores them).
Second run: **896 passed, 0 failed, 36 skipped** (the 36 skips are the suite's own: 6 "free-form parameters supported", 30 bbox cases whose derived box returns no features). `datetime=` now returns 200 on all six.
These three collections get **no static temporal extent**, so D-079 limit 6 (400 for a window outside the extent) does not apply to them. `last_observed_at` makes a `datetime` filter on hexagons mean "newest record in the window", not "any record in the window".
`migrate` also applied the pending `reports/0004` (T102). The suite reports no `ORDER BY`, extent or limit-6 problems. `report.html` is a summary from the XML.
**Six collections, not five.** The ticket says 5; `observation-hexgrid` (T101) is the sixth, and all six are covered by the notebook, QGIS and CITE.
**Evaluation venv** at `evaluation/.venv` (gitignored), `evaluation/requirements.txt`: geopandas, pyogrio, requests, matplotlib, jupyterlab; T074 and T075 reuse it. Versions get pinned from the user's `pip freeze`.
Scripts read the token from `OGC_KEY` (GDAL from the file named in `OGC_HEADER_FILE`), never from the repository.
**After the review (T070).** The two `0008` migrations hold the new view SQL in full (checked byte-identical to the `.replace()` version by hash); 0005/0007 are imported only for the reverse. `pygeoapi-cite` shares the `pygeoapi`
service through the `x-pygeoapi` anchor in `compose.yaml` (rendered services unchanged), so the CITE run cannot drift from the deployed config. The ETS tag is in `CONVENTIONS.md` A.4. `datetime=` per collection is in `docs/setup/ogc-access.md` § Known limits.
`testng-results.xml` (3.4 MB) is gitignored; `earl.rdf` and `report.html` are committed.


## D-114 · Evaluation instrumentation (T073): local `eval_event` table, fire-and-forget logging, CSV export
2026-11-07 · accepted · T073
1. **Table.** `eval_event` (`lib/core/db/eval_events.dart`, schema 19, `from18To19` creates it). Local only: no `SyncColumns`, no queue, no pull cursor reset. Columns: `seq`, `session_id`, `event_type`, `entity_id`, `at` (UTC), `duration_ms`, `payload` (JSON).
2. **Logging never blocks or throws.** `EvalLogger.log` returns `void`, checks the mode in memory and starts the Drift insert without awaiting it, with a `catchError` that only writes a debug log. `driftDatabase` runs SQLite on a background isolate, so the UI thread only pays for the message send. Measured on the phone (Samsung SM-S921B, Android 17, debug build) as the time `log()` takes on the UI thread, over 30 quick taps in the observation sheet: min 0.26 ms, median 0.30 ms, max 0.77 ms (limit 5 ms). No visible jank.
3. **Sessions.** A new UUID the first time Evaluation mode is switched on and on **New session**; stored in SharedPreferences with the on/off flag. Switching off and on again keeps the id, so a hand-over mid-study stays one session. The export holds every row; each row has `session_id`, and the header names the current session. **Clear events** deletes all rows after a confirmation.
   The sheet logs an error only when its message differs from the last one logged in that opening, so pressing Save again on the same failure counts once; taps are tracked per pointer id, so a second finger does not corrupt the first tap.
4. **Errors are logged in two flows only:** the start-visit form ("To start, fill in…" and a failed save) and the observation sheet (every message put in `_error`, through `_showError`). These are the flows the metrics measure. The visit-in-progress and weather "Start anyway" dialogs are not errors.
5. **Time to start** is `visit_started.duration_ms`, from the form's `initState`. **Entry time and taps per record** are `obs_saved.duration_ms` and `obs_saved.taps`.
6. **Tap rule.** A `Listener` around the sheet's content counts a tap when the pointer goes up within `kTouchSlop` of where it went down, so a scroll is not a tap. Only the observation sheet (live, free and after-visit entry) counts taps; dialogs opened from it are separate routes and are not counted.
7. **Sync.** `sync_start` (`manual`) and `sync_end` (`ok, pushed, pulled, bytes, error, cancelled`, `duration_ms`) in `SyncRunner._run`. `bytes` is the transfer counter's and leaves out photo file bodies (`_size` returns 0 for bytes). `download()` is not logged.
8. **Export.** `eval_<first 8 of session>_<UTC yyyyMMddTHHmm>.csv` in the temporary directory, shared with `share_plus`. Header lines start with `#`: `session_id`, `exported_at`, `device` (`device_info_plus`), `android` (release and SDK), `events`. Then `seq,session_id,event_type,entity_id,at,duration_ms,payload`; a value with `,`, `"` or a newline is quoted and inner quotes are doubled.
9. **Debug builds only.** The Settings card is inside `if (kDebugMode)`, like the replay card (D-112): the study runs on debug builds, and the release build has no way to switch the mode on.
10. **Dependencies (approved):** `share_plus` 13.3.1, `device_info_plus` 13.3.0.

## D-115 · Performance, robustness and battery evaluation (T074): measured once with throwaway tooling, results kept in `performance.md` only
2026-11 · accepted · T074, *builds on D-021, D-109, D-112 and D-114*
1. **Server run on gunicorn.** django was started from `infrastructure/compose.yaml` alone (gunicorn, 2 workers, DEBUG off) for the run, then the dev stack was restored. `performance.md` names the mode.
2. **Bench data in dedicated projects** of the dev database ("T074 benchmark", "T074 season", "T074 map 5k"), copied from the demo project with `evaluation/benchmarks/spatial/clone_project.py` and filled by `simulate_season` and by the push test. They were **deleted again after the run** (2026-11-09, at the developer's request; rows removed leaf-first with a one-off script, including their history rows, environmental snapshots and stored push mutations; a database backup was taken first). Django's own delete refuses (PROTECT foreign keys, soft delete only), so a project cannot be removed through the app.
3. **Measured with throwaway tooling, then removed.** A host script (push, pull, endpoint and OGC timings, resend check), debug-only app code (a one-shot fault-injecting dio adapter, a 1000-insert benchmark on a `VACUUM INTO` copy of the database, map and photo timing events, a Settings card) and adb helpers were written for the run (2026-11-09) and **deleted afterwards at the developer's request**: T075 uses only the T073 evaluation mode, and the app should not carry test code. The numbers are in `evaluation/results/performance.md`; nothing is re-runnable, and the ticket's "re-runnable scripts" wording is not met. The app has no `integration_test`, `pytest-benchmark` or new dependency (D-021).
4. **Phone figures are debug-build figures**, so upper bounds (T059's profile-build marker rebuild was about 92 ms), taken over USB, with the taps and swipes driven by adb.
5. **Fault injection.** The two modes were `failNextPush` (connection error before the request is sent) and `dropNextPushResponse` (the request is sent and the server applies it, then a connection error replaces the response). The adapter sat below the auth interceptor, which matters: an expired access token turns the dropped answer into a `401` and the app's refresh-and-retry never runs, so the first drop attempt was invalid (see `performance.md`).
6. **Battery: deferred** (2026-11-09, the developer's call) to a follow-up ticket; the planned method was two 60-minute screen-off runs at 5 s and 15 s with the same accuracy, measured with `dumpsys batterystats`.
**Limits:** one laptop, one phone (SM-S921B, Android 17), simulated data, debug-build phone figures. Photo upload over Tailscale and the manual airplane-mode run were not done.

## D-116 · T075 (usability kit and Part 1 evaluation run) deferred and downgraded to `could`; T114 deferred; Phase 2 starts
2026-11-09 · accepted · T075, T114
The T075 session needs a biologist and an outdoor walk with planted species cards, and neither is available. At the developer's request the ticket moves from `must` to `could` and gets the new status `deferred` (TICKETS.md): it is out of the build order, so `/next-ticket` does not pick it. The ticket text is unchanged and can be taken up later. Phase 1 evaluation rests on T070 (OGC interop), T073 (evaluation mode) and T074 (performance). The SUS, task timing and paper-vs-digital results, and `evaluation/analysis.ipynb`, will be missing from the thesis unless T075 is done. T114 listed T075 as a dependency; the developer agreed to remove it (TICKETS.md), so T114 was ready, but the developer then deferred T114 as well ("this part is done"). Both are `deferred`, off the build order. **Phase 1 is treated as finished and the next ticket is the first of Phase 2 (E12, starting with T076).** `deferred` tickets do not count as open Phase 1 work for the rule "no Phase 2 before Phase 1 is done" (`.claude/commands/next-ticket.md`, CLAUDE.md).

## D-117 · SensorThings mapping (T076): STA 1.1 on FROST 2.8.2, feature of interest per Observation, MQTT kept on and reinstated as T115
2026-11-25 · accepted · T076; affects T077, T078, T079, T080, T081, T083, T115 · *builds on D-004, D-018 and D-109*
Study note: `docs/standards/sensorthings.md`. Sources and page numbers were in `tmp/t076/notes.md` (not committed). Where a point contradicts the text of a later ticket, this entry wins (`TICKET_DETAILS.md` is not edited).
1. **STA 1.1, not 2.0.** SensorThings API 2.0 (OGC 23-019) was published on 2026-11-04. The project stays on 1.1 (OGC 18-088): the tickets are written for it, 2.0's Batch and DataArray extensions are not published yet, and pygeoapi 0.24.0's SensorThings providers hard-code the 1.1 names (`@iot.id`, `@iot.nextLink`, `FeaturesOfInterest`). FROST's V2 plugins stay off. 2.0 is future work.
2. **Four shared ObservedProperties**, created once. `definition` is the CF standard name (table version 95) as a NERC Vocabulary Server URI, and units are UCUM (version 2.2): air temperature (`https://vocab.nerc.ac.uk/standard_name/air_temperature/`, °C, `Cel`), relative humidity (`…/relative_humidity/`, %, `%`), wind speed (`…/wind_speed/`, m/s, `m/s`), global solar radiation (`…/surface_downwelling_shortwave_flux_in_air/`, W/m², `W/m2`). `unitOfMeasurement.definition` uses one UCUM link style for all four. Datastreams use `OM_Measurement`.
3. **Feature of interest per Observation.** In 1.1 a FeatureOfInterest links only to Observations, never to a Thing or Datastream. So T078 creates the station's FeatureOfInterest with its own POST (the habitat polygon if linked, otherwise the station point) and stores its id in `metadata_json["sensorthings_foi_id"]`, which needs no schema change. **T079 sends `FeatureOfInterest/id` in every DataArray row**: without it FROST makes a point feature from the station Location, and the habitat rule silently fails.
4. **T078:** no HistoricalLocation is ever posted (FROST creates it, Requirement 8). A deep insert is all or nothing and a second one makes a second set, so "re-run updates" means PATCH on the stored ids. The Sensor's `encodingType` is `text/plain`.
5. **T079:** posts **instants** (`phenomenonTime` is a time, not an interval) and leaves `resultTime` out (null). pygeoapi's EDR provider uses `resultTime` before `phenomenonTime`, so a backfill would otherwise show the posting date. It checks every element of the `CreateObservations` response for `"error"`, not only the 201. Wind from `simweather` (Beaufort 0–6) is converted with v = 0.836·B^1.5 m/s (Icelandic Meteorological Office), and the Weibull (k = 2) scale is λ = v / Γ(1.5) ≈ v / 0.886. The simulator keeps HTTP (DataArray for backfill, POST for live mode); it does not publish over MQTT, because a 1.1 MQTT publish gets no reply.
6. **FROST for T077: `fraunhoferiosb/frost-server:2.8.2`** (the all-in-one image, the newest GitHub release, 2026-10-25). `2.8.3` is on Docker Hub without release notes, and `latest` is a 2.9.0 snapshot. **Pending the developer's approval of the tag**; T077 then updates CONVENTIONS A.4. Settings, as environment variables with dots replaced by `_`: `persistence_autoUpdateDatabase=true`; ids stay at the defaults (`plugins_coreModel_idType=LONG`, `persistence_idGenerationMode=ServerGeneratedOnly`); DataArray and BatchProcessing on (defaults); MultiDatastream, Actuation, OData and V2 off; `defaultTop` 100 and `maxTop` 10000 (defaults). The heap is set through Tomcat's `JAVA_OPTS` (`-Xmx768m`; FROST's docs don't say, VERIFY in T077).
7. **Root URL (replaces T077's `serviceRootUrl=http://localhost:8080/sta`).** FROST builds absolute `selfLink`s and `nextLink`s from `serviceRootUrl`, so a fixed external root would send internal clients to `localhost`, which is their own container. Instead: `serviceRootUrl` empty, `http_requestDecoder_autodetectRootUrl=true` and `http_requestDecoder_useXForwardedHeaders=true`, and nginx `/sta/` sends `X-Forwarded-Host`, `-Path` and `-Port`. Internal clients use `http://frost:8080/FROST-Server/v1.1` (Tomcat's context path). VERIFY in T077.
8. **MQTT kept on; F51 reinstated as T115** (the developer's decision, 2026-11-25). T077 leaves MQTT on (`mqtt_Enabled=true`), with ports 1883 and 9876 reachable only on the Compose network, so nothing outside can connect. This replaces T077's "MQTT disabled". From T115, the phone subscribes over a WebSocket through nginx `/mqtt` to `v1.1/Datastreams(<id>)/Observations?$select=phenomenonTime,result`. FROST has no setting to turn off create-by-publish (only the `create` role controls it), so **T115 turns on FROST's `BasicAuthProvider`** with `auth_allowAnonymousRead=true`, gives `create` only to the simulator's user, and sets `auth_mqtt_topicAllowList`. That replaces T077's "FROST's own auth plugins are not used" from T115 on. The first ticket that turns MQTT on updates CONVENTIONS A.1 (F51 from Removed to Phase 2); until then this entry is the exception to A.1.
9. **pygeoapi (0.24.0, read from the installed source).** Both providers are read-only (no collection is `editable`). T080's `sta-datastreams` gets its geometry from the Thing's Location (the station point), because its `expand` loads no FeatureOfInterest. The providers contact FROST when they load, and the image builds its OpenAPI at start with "fail on invalid collection", so T080 adds `depends_on: frost` (healthy) (VERIFY). SensorThingsEDR registers only `items`, `locations`, `cube` and `area`, which confirms E13. Its location id is the FROST Thing id, and `parameter-name` is the ObservedProperty's `@iot.id`. It does not follow `nextLink` in nested Observations (a `TODO` in the source), so a range is cut at FROST's `defaultTop` (100 values, about 17 hours). **T083 uses short `datetime` ranges or raises `defaultTop`.**
10. **T081:** follows `@iot.nextLink`; sets `is_simulated = true` explicitly (the model default is false). The unique constraint `env_snapshot_unique_visit_moment` allows one `sensorthings` row per visit and moment, so one station per visit.
**Open, for the ticket that builds it:** which station T081 uses when a transect has several linked stations (nearest linked, or the one whose habitat matches); whether plain distance is the right fallback when none is linked (habitat may matter more); whether the `environmental_snapshots` export gets a `station_link_id` column (T081 only says "the new rows"). QGIS's native SensorThings provider is not checked (T095).

## D-118 · FROST deployment: own database, X-Forwarded headers off, nginx rewrites the `/sta/` links
2026-11-25 · accepted · T077; affects T078, T079, T080, T081, T083, T115 · *builds on D-004; replaces D-117 point 7*
Checked against the image `fraunhoferiosb/frost-server:2.8.2`, with throwaway containers and then on the stack.
1. **Root URL (replaces D-117 point 7; the developer's choice, 2026-11-25).** With `http_requestDecoder_useXForwardedHeaders=true`, FROST builds the root URL from `X-Forwarded-Proto`, `-Host` and `-Port` with no fallback, so a request without them (every internal client) gets `null://null:null/FROST-Server/...` links, with status 200. So: `serviceRootUrl` empty, `http_requestDecoder_autodetectRootUrl=true`, headers **off**. FROST builds links from each request, so containers get `http://frost:8080/FROST-Server/v1.1/...` with nothing extra to send. nginx `/sta/` proxies to `/FROST-Server/` and rewrites `http://<Host>/FROST-Server/` to `<scheme>://<host>/sta/` in bodies of every type (`sub_filter`) and in `Location` (`proxy_redirect`), with `Accept-Encoding` cleared. Not taken: every internal client sending the three headers; a fixed `serviceRootUrl` (the gis-standards research sandbox does this: containers then get `localhost` links, and pygeoapi swaps only scheme and host of a `nextLink`, keeping `/sta/...`, which is a 404 on FROST).
2. **Service root URLs.** FROST 2.8.2 lists the entity sets as `/v1.1/<Set>` with no host when `serviceRootUrl` is empty. nginx makes them absolute under `/sta/`; **internally they stay paths**, so internal code builds entity-set URLs from its base URL.
3. **`mqtt_exposedEndpoints=mqtt://frost:1883` is required.** With `serviceRootUrl` empty and MQTT on, `GET /v1.1` answers 500 ("URI is not absolute") because FROST derives the MQTT address from that URL. The value is only advertised in `serverSettings`, from outside too; T115 sets the address the phone uses.
4. **Consequences of the rewrite.** A stored string holding exactly the internal prefix for the request's own host, or `"url":"/v1.1/`, would be rewritten on `/sta/`. An upgrade that adds a version (`/v2.0`) or new link forms needs this checked again. Renaming Tomcat's context to `/sta` was ruled out: the image's `tomcat` user cannot write `webapps`.
5. **Environment names** (FROST setting names with dots as underscores), only where the default does not do: `persistence_db_driver`, `persistence_db_url` (FROST does not start without either), `persistence_db_username`, `persistence_db_password`, `persistence_autoUpdateDatabase`, `mqtt_exposedEndpoints`, `http_requestDecoder_autodetectRootUrl` (it would switch itself on with a warning), and Tomcat's `JAVA_OPTS`. Left at their defaults, and relied on: `serviceRootUrl` empty, `http_requestDecoder_useXForwardedHeaders=false`, `mqtt_Enabled=true` (D-117 point 8). Ids and plugins stay at the defaults too (D-117 point 6). nginx sends FROST only `Host`, no `X-Forwarded-*`. MQTT listens on 1883 and 9876; neither is published.
6. **Heap and health.** `JAVA_OPTS=-Xmx768m` reaches the Java command line (the idle container used 340 to 570 MiB). The image has `curl` and `wget`; the health check is `curl -f` on `/FROST-Server/v1.1/Things?$top=1`, which reads a table and answers 500 without a usable database. The service root is no use for this: it answers 200 with no tables. Tomcat logs one `SEVERE` "Unable to create directory for deployment: .../conf/Catalina/localhost" at start; the app deploys anyway.
7. **Database.** `infrastructure/db-init/02-frost.sh`, not the ticket's `02-frost.sql`, because a `.sql` file cannot read the password from the environment. It is safe to repeat, and `scripts/create-frost-db.fish` (fish, not the ticket's `.sh`, the developer's choice) runs the same file on an existing volume. Only the `frost` role (and the superuser) can connect to `frost`. `backup.sh` and `restore.sh` needed no change.
8. **nginx** waits for `frost` only to be started (the hostname must resolve), not healthy. `/sta/` has the same `auth_request` as `/ogc/` and **allows writes** by admins. Kept that way on purpose (the developer's choice, 2026-11-25), so admins can edit entities from outside; the ticket asks for admin-only, not read-only.
**Check before T079:** the research sandbox saw `datetime` queries come back empty from pygeoapi's SensorThingsEDR when Observations had no `resultTime`. In the 0.24.0 source the provider's `time_field` is `Datastreams/Observations/resultTime` (feature query filter), while `locations`, `cube` and `area` filter nested Observations by `phenomenonTime`. D-117 point 5 (leave `resultTime` null) may need to change; not tested here.

## D-119 · Sensor stations (T078): registered from the admin, fixed to one project, synced read-only
2026-11-25 · accepted · T078; affects T079, T080, T081, T115 · *builds on D-042, D-117 and D-118*
Code: `backend/apps/environment/` (`frost.py`, `services.py`, `admin.py`, `signals.py`).
1. **FROST client.** The `FROST_URL` setting (default `http://frost:8080/FROST-Server/v1.1`). The shared ObservedProperties are found by `definition` and the Sensor by `name` (created once, PATCHed when the code's text changes). The keys of `sensorthings_datastream_ids` are `air_temperature`, `relative_humidity`, `wind_speed` and `solar_radiation`; the FeatureOfInterest id is `metadata_json["sensorthings_foi_id"]`. Each unit links to the paragraph of the UCUM specification whose table defines it (`ucum.html#para-28`, `-29`, `-30`: D-117 point 2's one link style). The Thing is named `<code> — <station name> (simulated)` (the developer's choice).
2. **A stored id alone proves nothing.** Ids start again when the `frost` database is made anew or restored without `frost.dump`. So the Thing (in addition to the ticket's properties), the Datastreams and the FeatureOfInterest carry `properties.station_link_id`; register PATCHes, and check reports OK, only when it matches. Otherwise a new Thing or feature is created. A Datastream deleted in FROST is created again under the Thing.
3. **Re-runs update.** No second deep insert. A moved station PATCHes its Location in place, so FROST adds no HistoricalLocation.
4. **Concurrency and failures.** One registration at a time (advisory lock 727276). The FROST calls hold no row lock; afterwards only the ids are written onto the freshly locked row, and an admin form save takes the ids from the stored row, so neither undoes the other. Ids made before a failure are saved. Both actions stop at the first request FROST does not answer.
5. **Habitat.** An empty `habitat_type` is filled from the linked habitat polygon; a differing type is allowed (the developer's choice). The feature of interest is the linked feature only while it is a live polygon, otherwise the station point, with a warning (the phone can delete or redraw it).
6. **A station stays in its project** (the developer's choice, 2026-11-25). The pull is scoped by the current project, so a moved station would stay on the old project's phones. The project is read-only after creation; **Copy to another project** makes a new, unregistered station with the name, point, habitat type and flags, and without the polygon, transects and FROST ids. The admin offers only the project's polygons and transects, and keeps a link to a transect soft-deleted since. (The transect admin still lets a transect change project; not changed here.)
7. **Sync.** `sensor_station_link` is reference data with no push. A row carries `transects` as ids, soft-deleted transects included (**T080 joins on live transects**), and no FROST ids or metadata. A change of the transect links re-saves the station (`m2m_changed`), so one admin save can make two versions. `sensorthings_thing_id` defaults to `""`. The Drift table has no `syncStatus` (D-042), although the ticket lists one; schema 20 (`from19To20`) resets the pull cursors.
8. **For T079.** Soft-deleting a station leaves its entities in FROST, so the simulator skips deleted stations. It sends the stored `FeatureOfInterest/id` (D-117 point 3). How it reads stations (there is no REST endpoint) is T079's choice.
9. **Known, left open by the developer.** (a) `/sta/` (T077, D-118 point 8): a browser that remembers the Basic login sends it with another site's POST, and FROST accepts writes of any content type, so such a page could create and change entities. DELETE, PATCH and `$batch` did not go through. Tested 2026-11-25 in two parts (headless Chromium against a stand-in server; FROST directly), not end to end. Proposed fix: nginx refuses a POST to `/sta/` unless its content type starts with `application/json` or `multipart/mixed`. (b) A FROST that answers very slowly, rather than not at all, can still exceed gunicorn's 30 s with several stations selected.


## D-120 · Sensor data simulator (T079): stations from Django, series from the season start, skip by time, `resultTime` = `phenomenonTime`
2026-11-30 · accepted · T079; affects T080, T081, T083, T115 · *builds on D-080, D-109, D-117 and D-119; replaces the `resultTime` sentence of D-117 point 5*
Code: `simulator/sensorsim/`, `simulator/plot_week.py`, `backend/apps/environment/views.py`.
1. **`resultTime` is sent, equal to `phenomenonTime`** (the developer's choice; replaces "leaves `resultTime` out" in D-117 point 5 and closes D-118's "Check before T079"). pygeoapi's SensorThingsEDR filters features by `resultTime`, and the research sandbox saw empty `datetime` queries without it. The same value avoids the posting date that D-117 wanted to keep out. Not tested against pygeoapi here (T083).
2. **`CreateObservations` on FROST 2.8.2 (VERIFY, 2026-11-30): accepted.** 201 with a list of relative selfLinks. A refused row still answers 201, with a text starting `error ` in its place. FROST stores the same `phenomenonTime` twice, so the client must skip.
3. **`GET /api/v1/stations?project=`**, admin group only, JWT or a personal token: the one REST path that accepts a personal token (D-080), because the simulator runs unattended. It returns the project (id, protocol time zone, weather point) and its live, active, simulated stations that have a Thing id, four Datastream ids and a FeatureOfInterest id. The weather point is the mean centroid of the active transects, computed as `simulate_season` does. Compose adds `django` to `ALLOWED_HOSTS`, the name containers call it by.
4. **Models** (10-minute instants; local day and hour in the project's time zone; daily values from `simweather`):
   - temperature: `t_mean + (t_max − t_mean)·sin(2π(h − 9)/24)` + habitat offset (dry-grassland +1.5, ruderal +1.0, mesic-grassland 0, shrubland −0.5, wet-meadow −0.5, forest-edge −1.0, other or none 0 °C) + AR(1) noise (φ 0.9, sd 0.5 °C);
   - relative humidity: `65 − 3.5·(T − t_mean)`, +15 on a rain day, AR(1) noise (φ 0.9, sd 3), clamped to 20–100 %;
   - wind: Weibull (k = 2), λ = v / Γ(1.5), v = 0.836·B^1.5 (D-117) × an afternoon factor `0.84 + 0.5·max(0, cos(2π(h − 15)/24))`;
   - solar: Haurwitz clear sky `1098·sin e·exp(−0.057/sin e)` × Kasten–Czeplak `1 − 0.75·c^3.4` (daily cloud c), elevation e from the NOAA equations at the station point; 0 with the sun down.
5. **Determinism.** Each station and property has its own numpy generator, seeded from SHA-256 of `"<seed>:<station id>:<property>"` and used for one array. Series always start at local midnight of `--season-start`, so a longer run begins with the values of a shorter one and live mode agrees with the backfill. Seed and season start must equal `simulate_season`'s `--seed` and `--start` for the sensors to match the visits' weather. A change of the active transects (weather point), or of a station's point or habitat, changes later values. numpy is pinned exactly: its streams are not promised across versions.
6. **Idempotency is by time only:** per Datastream the existing `phenomenonTime`s of the range are read (paged) and skipped; values are not compared, so another seed adds nothing to times already filled. To make them again, delete the Datastream in FROST and register the station again. FROST has no uniqueness rule, so two runs over the same times at once could double them.
7. **Before writing**, the simulator checks that the stored Datastreams and FeatureOfInterest carry this station's `station_link_id` (D-119 point 2). A station that fails is left out and logged, and a backfill then exits 1.
8. **Container** `sensor-sim`, compose profile `live`, default command `live` (restarts unless stopped); a backfill is `run --rm sensor-sim simulate …`. `plot_week.py` runs in `evaluation/.venv` and reads through nginx `/sta/`.
**Known limits** (they follow from the formulas above; not changed here): the daily values switch at local midnight, so temperature, humidity and wind step there; and wind values are independent of each other, so the series is spiky (seed 42 reaches 36 m/s on a windy day). T081 and T115 read single values, which matters for T115's alerts.

## D-121 · Station snapshots (T081): habitat match first, 5 km fallback, fetched after the commit
2026-11-30 · accepted · T081; affects T084, T086, T115 · *builds on D-076, D-117, D-119 and D-120; closes D-117's "Open" line*
Code: `backend/apps/environment/sta_snapshots.py` (choice, values, trigger), `frost.fetch_observations`, the command `fetch_sta_snapshots`, the visit admin action.
1. **Station choice** (points a–c are the developer's decisions, 2026-11-30). Eligible: the visit's project, live, active, registered in FROST.
   a. With stations linked to the visit's transect, one whose habitat type is the transect's **main habitat** wins (the nearest such one), else the nearest linked one. A linked station wins at any distance.
   b. With none linked, the nearest eligible station within **5 km**, plain distance in metres from the transect line (habitat plays no part). Otherwise no station, logged as a warning.
   c. The export gets `station_link_id`.
   **Main habitat:** over the transect's live sections with a habitat type, the type with the largest summed length; a tie goes to the lowest habitat type id. Nearest ties go to the lowest station code. The choice is stored in the payload (`selection`: `linked-habitat`, `linked-nearest`, `nearest-5km`).
2. **Rows.** Per visit and source one `visit_mean` (arithmetic mean over `[started_at, ended_at]`), one `start` and one `end` (per property, the value in that window nearest the time), upserted, so a new fetch replaces values and keeps ids. `phenomenon_time_start` of the start and end rows is the visit's own start and end; the time of each chosen value is in the payload. A property without values stays empty; with none at all, nothing is written. All four are read before anything is written.
3. **One row reads four Datastreams**, so `source_uri` holds the four exact query URLs, one per line, in the order of `frost.OBSERVED_PROPERTIES`. `raw_payload_json` holds, per property, the Datastream id, its URL and every response page as received (`@iot.nextLink` followed), on each of the three rows. `is_simulated` is set to true explicitly. Before reading, each stored Datastream must carry this station's `station_link_id` and measure the property (`frost.check_datastream`; D-119 point 2, as the simulator does, D-120 point 7). Otherwise the fetch fails and asks for "Register in FROST"; no other station is tried.
4. **`at_observation`** (developer's decision to build the optional criterion): setting `STA_AT_OBSERVATION_SNAPSHOTS`, off by default, passed to the container in `compose.yaml`; the command's `--at-observation` forces it. One row per live observation inside the window, each property linear between the neighbouring values and the nearest value outside them. Its payload keeps only the neighbours and the URLs.
5. **Locked visits are included**, unlike manual rows (D-076): these rows are the server's own data about the visit and change nothing the lock protects. Fetched for completed, synced, reviewed and locked visits with both times.
6. **Trigger.** `transition()` marks the instance when a visit becomes `completed` (a push goes on to `synced` in the same save), and `save_visit` registers `transaction.on_commit`. So REST, push and `simulate_season` fetch, a rolled-back change does not, and later saves do not. The call runs in the request after the commit: 5 s per request, and the first unanswered one ends that visit's fetch. `fetch_after_commit` catches and logs **every** error, because the visit is already saved. `robust=True` is not used: its error handler in Django 5.2.18 fails on a `partial` (it reads `__qualname__`), which would answer 500 and drop the later callbacks. A failure is only logged; the command (`--missing`: no visit-level `sensorthings` row) and the admin action are the retry. The command exits 1 when FROST does not answer or any visit failed.
7. **Schema.** `station_link` is an ordinary Django foreign key (`environment/0004`): `SET NULL` is applied by Django, not by the database, and the index keeps Django's name (the ticket's DDL differs).
**Known limits.** (a) A push that completes several visits waits for each fetch in turn, so with a FROST that does not answer, six or more can pass gunicorn's 30 s: the data is committed and the phone's retry is a `duplicate` (D-119 point 9b is the same kind of limit). The admin action has it with many visits selected. (b) Only values inside the window are read, as the ticket's query says: `start` can be up to 10 minutes late, and a visit shorter than 10 minutes may find none. (c) A visit completed before its values exist gets no rows until the command runs; observations pushed after the visit's completion get no `at_observation` row until `--visit … --at-observation`, which `--missing` does not look for. (d) Nothing removes rows when a visit's times or station, or an observation, change; a new fetch replaces the visit's rows and those of observations still in the window, and a deleted observation's row stays in the export. (e) `at_observation` has no unique constraint: two fetches of one visit at the same moment could write it twice. (f) A linked station far from its transect is still preferred (demo data: S03 is 14 km from FG3, with S01 at 1 km). (g) A linked or near station with `is_simulated` off is eligible although the simulator writes nothing for it.

## D-122 · Station map layer and OGC collections (T080): one FROST request for the latest values, SensorThings bridge in pygeoapi, square markers
2026-11-30 · accepted · T080; affects T083, T095, T115 · *builds on D-078, D-113, D-117, D-118, D-119 and D-120*
Code: `backend/apps/environment/` (`views.py`, `services.latest_values`, `frost.fetch_latest`, `0005_geo_sensor_stations`), `pygeoapi/config/`, `mobile/lib/features/stations/` and `features/map/`.
1. **`GET /api/v1/stations/{id}/latest`** (JWT; a live station of a project the user may see, otherwise 404, D-036). 200 `{station_id, registered, values}`: `values` always holds one `{property, name, unit, value, phenomenon_time}` per property in the order of `frost.OBSERVED_PROPERTIES`, with nulls when there is no observation, and is empty with `registered: false` (an id not stored, or the Thing missing or another station's). 503 `Sensor server not answering` when FROST does not answer within 5 s per request, 502 for another FROST error; both are logged as warnings.
2. **One FROST request** (VERIFY held on 2.8.2): `Things(id)?$expand=Datastreams($expand=ObservedProperty($select=definition),Observations($filter=phenomenonTime le <now>;$orderby=phenomenonTime desc;$top=1))`. Observations after the request's time do not count, because a backfill up to today also posts the hours still to come. A Datastream counts only when its id is the stored one, its `station_link_id` is this station's (D-119 point 2) and it measures the property (as for the snapshots, D-121 point 3); otherwise that value is null. The Observation parsing is shared with the snapshots (`frost.parse_observation`).
3. **Phone.** `StationRepository.latest` never throws (a provider that throws is retried by Riverpod). With no network at all (`connectivity_plus`) it says `Latest values need a connection` at once; the same for a connection error or a timeout. So over USB (`adb reverse`) a phone with Wi-Fi and mobile data off counts as offline although the server is reachable. 503, 404, `registered: false` and other answers have their own sentences. Nothing refreshes by itself: live values are T115, which reuses `StationLatestValues(stationId)`.
4. **Inactive stations are shown, greyed out** (the developer's choice); their popup asks for nothing. So `geo.sensor_stations` carries `active`, beyond the ticket's column list (with `project_name`, both habitat type columns and `created_at` for `time_field`, D-113). No FROST ids and no `metadata_json`. The view is not part of the GeoPackage export (not asked for).
5. **Map.** A station is a rounded square with its code (grey with `sensors_off` when inactive; every record marker is a circle), in a plain marker layer above the other record layers and below the user's own observations. The marker takes the long press, so none starts a free observation under it. The label ignores the system font size (fixed marker size). **The camera fit leaves stations out**: S03 is 14 km from FG3 (D-121 f).
6. **`sta-datastreams` options, checked in the installed 0.24.0 source.** `data`, `entity` and `expand` as in the ticket; `expand` goes to `$expand` unchanged and replaces the provider's default for Datastreams; `id_field` defaults to `@iot.id`; `title_field: name`. `time_field` is read from the config (only the EDR provider fixes `resultTime`): **`Observations/phenomenonTime`**, so `datetime` keeps Datastreams with a value in the window, because a Datastream's own `phenomenonTime` is an interval that FROST compares as a whole. The geometry is the Thing's Location (D-117 point 9). **Limits of the provider:** links in the properties are internal (`http://frost:8080`), no `numberMatched` on a list, 500 for an unknown item id and for a date-only `datetime`, and every Datastream in FROST is listed, those of stations deleted in Django too.
7. **pygeoapi waits for FROST** (`depends_on: frost: service_healthy`, VERIFY D-117 point 9 held): with FROST stopped it cannot generate its OpenAPI and restarts in a loop. So nginx now waits for FROST's health through pygeoapi (D-118 point 8 asked only for a started container), and the stack does not come up with an unhealthy FROST. While running, only `sta-datastreams` items fail without FROST; `/collections`, `/openapi` and the other collections answer.
8. **OGC CITE with eight collections** (2026-11-30): 1165 passed, 0 failed, 61 skipped. The committed `earl.rdf` and `report.html` are still the six-collection run of D-113.

## D-123 · MQTT to the phone (T115, server half): FROST BasicAuthProvider, anonymous read, nginx `/mqtt` for project members
2026-11-30 · accepted · T115; affects T083, T095 · *builds on D-004, D-080, D-117, D-118 and D-119; replaces "FROST's own auth plugins are not used" (D-117 point 8) and the pass-through of the client's `Authorization` header to FROST (D-118 point 8)*
Code: `infrastructure/` (`compose.yaml`, `nginx/default.conf`, `frost/users.sh`), `scripts/frost-users.fish`, `backend/apps/accounts/`, `simulator/sensorsim/`. How to set up and test: `docs/setup/mqtt.md`.
1. **FROST auth.** `BasicAuthProvider` with `auth_allowAnonymousRead=true`, `auth_autoUpdateDatabase=true` and its users in the `frost` database. Two users, written by `infrastructure/frost/users.sh`, which deletes every other one: `FROST_ADMIN_USER` with all five roles (Django; `/sta/`) and `FROST_SIM_USER` with `create` only (the simulator). Anyone who reaches FROST may read; containers can no longer write without a login. **`auth_plainTextPassword=false`**: bcrypt through PostgreSQL's `crypt()` (the default is plain text, which would also sit in `frost.dump`). **The script runs in the one-shot service `frost-users`** (the database image, for `psql`; FROST's database role) on every `up`, and nginx waits for it to succeed (`service_completed_successfully`): the users FROST seeds would otherwise work over `/mqtt` until someone ran a script by hand (found by `/code-review`, changed with the developer's go-ahead, 2026-11-30; replaces the plan's manual step). So the four variables are required. `scripts/frost-users.fish` only runs the service on demand, and `restore.sh` checks the variables before it deletes anything.
2. **`/sta/` stays writable by admins** (the developer's choice, 2026-11-30). `OgcVerifyView` answers with `X-Frost-Authorization: Basic …` when the settings are set, and nginx sends that to FROST in place of the client's header. `/api/v1/auth/verify` is closed from outside, now also because of that header. The D-119 point 9a risk (cross-site POST with a remembered Basic login) is unchanged.
3. **`/mqtt`** proxies to `frost:9876/mqtt` behind `auth_request` to `GET /api/v1/auth/mqtt-verify` (`MqttVerifyView`: JWT only; an active user with `projects_for(user)` not empty, so admins pass; 204, 401 or 403). FROST gets no `Authorization` header and sees an anonymous client. Port 1883 is not published.
4. **A cache zone of its own** (`auth_mqtt_cache`, tmpfs). A key prefix in the shared zone (`mqtt:<header>`) would not do: `/ogc` and `/sta` use the raw header as their key, so a member sending `Authorization: mqtt:Bearer …` would hit the cached 204 of `/mqtt` (reasoned from the config, not tried; with the separate zone that request gets 401).
5. **Token source:** the `Authorization: Bearer` header; without one, `?access_token=`. `/mqtt` has `access_log off`; the query is not sent on to FROST or Django. Which one the phone uses is decided with the Flutter half.
6. **VERIFY results** (FROST 2.8.2: `docs/settings/auth.md` and source at tag `v2.8.2`, and the running image, 2026-11-30).
   - Settings: `auth.provider` (`de.fraunhofer.iosb.ilt.frostserver.auth.basic.BasicAuthProvider`), `auth.allowAnonymousRead`, `auth.autoUpdateDatabase`, `auth.plainTextPassword` (default **true**), `auth.db.driver/url/username/password`, `auth.mqtt.topicAllowList`; as environment variables with underscores.
   - Allow list: a Java regex that must match the whole path after the version, **with** the leading slash and without the query: `^/Datastreams\([0-9]+\)/Observations$` (`$$` in Compose). It applies to users without the `read` or `admin` role, so to anonymous ones; wildcards are refused before it. Tried: the Datastream topic, with `$select`, and under `v1.0` are granted; 16 other paths and wildcards get SUBACK 128. **`$expand` in the query is accepted and delivered** (`mqtt.allowExpand` is on by default; left on, the developer's choice, 2026-11-30).
   - WebSocket: port 9876 (`mqtt.WebsocketPort`), path `/mqtt`. With a query string on it, or on another path, the connection is closed, so nginx drops the query.
   - Users: tables `"USERS"` (`USER_NAME` 25 characters) and `"USER_ROLES"`. Liquibase seeds `admin`, `read` and `write` with their names as passwords, also with hashing on. A checked login is cached for 60 s.
   - MQTT login: anonymous connections are accepted; a wrong password gets CONNACK 4; an empty client id gets CONNACK 2.
   - Publish: an anonymous one creates nothing (QoS 0 dropped, QoS 1 and 2 never acknowledged; FROST logs `not authorized to publish`). The same publish with the simulator's login creates the Observation, so only the `create` role holds it back.
   - The simulator needs no `read` role: `CreateObservations` and single POSTs work with `create` alone.
   - nginx: `auth_request_set` is filled from a cached 204 too (one call to `verify`, then POSTs and DELETEs through `/sta/` all authorised).
7. **Sync.** Station rows carry `sensorthings_datastream_ids` (`{}` when not registered); the Thing id and `metadata_json` stay on the server. No migration. A phone gets the field only for rows it pulls again, so the Drift migration of the Flutter half resets the pull cursors.
8. **The subscriber checks the owner** (requirement for the Flutter half). The pull sends the stored ids without asking FROST, and ids start again when FROST's database is made anew (D-119 point 2). The topic is `v1.1/Datastreams(<id>)/Observations?$select=phenomenonTime,result&$expand=Datastream($select=properties;$expand=ObservedProperty($select=definition))`, and a value counts only when `Datastream.properties.station_link_id` is the station's id and `Datastream.ObservedProperty.definition` is the property's (`frost.OBSERVED_PROPERTIES`). Tried on `frost:1883`: both arrive in the message. This relies on `mqtt.allowExpand` staying on.
**Limitations.** Any project member can subscribe to any station's Observations, also another project's, and through `$expand` read what is linked to them (nginx sees no MQTT topics; per-project rules need FROST's fine-grained MQTT auth). A token is checked when the WebSocket opens (cached up to 60 s) and not again until the next connection. If the `frost` database is made anew under a running stack, the seeded users work from the first login until `up -d` or `scripts/frost-users.fish` runs, also over `/mqtt` for a member who tries them. nginx's error log can hold a `?access_token=` request line.

## D-124 · MQTT to the phone (T115, phone half): visit or popup station, Bearer header, "same property twice", local notification
2026-11-30 · accepted · T115; affects T083, T095 · *builds on D-117, D-119, D-120, D-121, D-122 and D-123*
Code: `mobile/lib/features/stations/` (`data/live_station_client.dart`, `data/condition_notification.dart`, `domain/live_station_controller.dart`, `domain/visit_station.dart`, `domain/condition_alerts.dart`), `core/validation/weather_check.dart`, `features/visits/ui/widgets/station_strip.dart` and `station_condition_banner.dart`. How it behaves and how to check it: `docs/setup/mqtt.md`.
1. **Drift schema 21:** `sensor_station_link.sensorthingsDatastreamIds` (JSON object, default `{}`). `from20To21` resets the pull cursors, because an unchanged station row is not sent again.
2. **Topic and owner check** (D-123 point 8). The phone subscribes to the four topics of one station and maps a message to a property by its topic. It uses the value only when `Datastream.properties.station_link_id` is the station row's id **and** `ObservedProperty.definition` is that property's (the definitions are in `station_properties.dart`, as `frost.OBSERVED_PROPERTIES`); anything else reaches neither the values nor the alert and is logged once per topic and connection. A value counts only when it is newer than the one the phone has for the property, not more than 5 minutes ahead of the phone's clock (a backfill also posts hours to come; `/latest` leaves them out too, D-122) and not older than 30 minutes (FROST also publishes a value just filled in or edited, which must not alert about past weather). A connection counts as open only when FROST granted every topic; a refusal is a failed try. The WebSocket address is built from the parsed server URL, so a typed `Http://` works.
3. **Token:** `Authorization: Bearer` header on the WebSocket (not `?access_token=`). Before each connect the access token is refreshed when it expires within 2 minutes; a 401 refreshes once and tries again. The single-flight guard moved from the dio interceptor into `AuthRepository.refresh()`, so dio and MQTT never rotate the refresh token at once (`test/auth_test.dart` now goes through the repository). MQTT never ends the session itself: after a refused refresh it keeps backing off until dio's next request logs out. `AuthRepository.logout()` waits for a running refresh and refuses new ones, so no token is saved after the session is cleared (found by `/code-review`; dio alone could already hit this).
4. **Which station.** During a visit on this phone only the visit's station, chosen as the server's `choose_station` does (D-121); a visit without one subscribes to nothing, also with a popup open. Otherwise the station of the open map popup. Active stations with four Datastream ids only. Differences from the server: the phone cannot see the Thing and feature ids, and measures on a flat plane on a sphere (`distanceToLineM` of `geo_line.dart`, as for the current section), so a station within about 0.3 % of the 5 km limit or of another's distance could be chosen differently. Both chose the same station for all 36 dev transects (2026-11-30).
5. **Condition.** `beaufortFromMs`: B = round((v / 0.836)^(2/3)), at most 12, the inverse of T079's formula (D-117 point 5). In the order of W06: wind above the maximum → unsuitable; t ≥ `sunnyTemperatureC` → suitable; t < `minTemperatureC` → unsuitable; else check cloud cover. Both reasons are listed when both fail. No temperature or no wind value: no condition. Precipitation is never evaluated or claimed.
6. **Alert rule** (the developer's choice, 2026-11-30). A condition is evaluated after each temperature or wind message and confirmed when **two evaluations in a row caused by the same property** agree. This replaces "any two evaluations in a row": live mode posts temperature then wind every 10 minutes, so one gust would be evaluation 1, the next temperature (still seeing it) evaluation 2, giving an alert and 10 minutes later the opposite one; and a temperature change would confirm itself within one post. The first confirmed condition is the baseline (no alert); each later change is one alert. In live mode the baseline comes with the second post, and a change alerts with the second post that shows it, about 10 minutes after the first.
7. **Lifecycle.** Connected while a station is wanted and either the app is in the foreground or a visit is in progress and **not paused** (a paused visit has no GPS foreground service). The visit row is used, not the tracker's `recording`, which drops for a moment when the battery saver restarts GPS. Retry after 2, 4, 8 … 60 s; reset on success and on app resume. Keep-alive 30 s, dead after 10 s without a ping answer. A lost connection, a disconnect or another station clears the live values, the condition and the banner, so the next connection starts with a new baseline. `/latest` is asked again when a connection opens or is lost, and after the first failed try.
8. **Notification:** `flutter_local_notifications`, channel "Survey conditions", one notification id, only for an alert during a visit while the app is not resumed. A tap opens the app (the plugin's launch intent). It is removed when the banner is closed and when the visit ends or pauses, not when the connection is lost (a short outage must not take away an unseen alert). Own small icon `ic_notification` with `res/raw/keep.xml`; no manifest change (the plugin adds its two permissions; receivers are only for scheduled or action notifications). The permission is the one asked at visit start (T037). The plugin requires core library desugaring: **`desugar_jdk_libs:2.1.4`**, approved by the developer (the plugin's own version; 2.1.5 was the newest).
9. **Demo:** a change needs **two** posted Observations (point 6). Without live mode the baseline must be posted first (one wind value, two temperatures).
10. **VERIFY results** (package sources in the pub cache and FROST source at tag `v2.8.2`, 2026-11-30).
    - `mqtt_client` 10.14.0, `MqttServerClient`: WebSocket with `useWebSocket` and a `ws://`/`wss://` URL as the server; its `port` **replaces** the URL's port, so it is passed apart. `websocketHeader` sets the handshake headers, so Bearer works. The default offers three subprotocols; set to `['mqtt']`. The default protocol is 3.1; `setProtocolV311()` is called. A refused upgrade makes `connect()` throw `dart:io`'s `WebSocketException` with `httpStatusCode` (401 seen through nginx). `disconnect()` during a running `connect()` does not stop it (the handler opens another socket on the next attempt), so `maxConnectionAttempts: 1`, and a client is closed only after `connect()` returned; after a failed one `disconnect()` stops its keep-alive timer. `connectionTimeout` bounds the upgrade, `connectTimeoutPeriod` the CONNACK. SUBACK calls `onSubscribed` per granted topic and `onSubscribeFail` for 128; `connect` waits for them. Its auto-reconnect is not used (it cannot take a new token). A closed socket is noticed in about 1 s, a silent one in about 40 s (tried through a local proxy).
    - FROST 2.8.2 (`MqttManager.notifySubscription`, `AbstractSubscription.getTopic`): without fine-grained auth it publishes on the subscribed topic string, query included.
    - `flutter_local_notifications` 23.0.4: built with `isCoreLibraryDesugaringEnabled`, so the app must enable it (README, "Gradle setup"); `compileSdk` ≥ 37 (met), AGP ≥ 9.1.1 (9.2.1); `initialize(settings:)` and `show(id:, title:, body:, notificationDetails:)` take named arguments; minimum Android 7.0.
**Checked on the laptop** (throwaway scripts in `tmp/t115/`, not committed): the rules of points 2, 4, 5 and 6; the 19→21 and 20→21 migrations; the client against the running FROST (connect, four topics granted) and nginx (401); the controller against a fake broker (popup, visit, background, pause, owner check, alert, backoff, refresh).
**Checked on the phone** (2026-11-30, Galaxy S24, debug build, over USB; the developer, with the log and screenshots read along): live values in the popup and in the visit screen's strip; baseline without a banner, then the "unsuitable" banner; the background notification, its tap and its removal; the connection kept in the background during a visit; an unplugged cable (lost at once, retries after 2, 4 and 8 s, connected again) with the offline text; off when a paused visit went to the background and when the visit was cancelled. Not checked: Tailscale (`wss`, deferred), airplane mode (it does not cut the USB connection), a large system font, battery use. The latency from the simulator to the phone was not measured (deferred by the developer).
**Limitations.** A change during an outage raises no alert (new baseline). A phone clock more than 5 minutes slow, or 30 minutes fast, leaves out every live value (logged in debug builds), although `/latest` still shows values. A popup shows live values but no alert. Station values are single instants, and the simulated wind is spiky (D-120), so two windy posts in a row do alert. A refresh whose answer is lost leaves a rotated-out refresh token (as before; MQTT can now refresh during a visit in the background too).

## D-125 · EDR re-plan: auto-fill from the visit's station through EDR, two weather-source columns, a real forecast as T117, FMI as the outside EDR server
2026-12-01 · accepted · re-plan of E13 (T083, T084, T085, new T117), T095 and the E12 text; docs only · *builds on D-018, D-117 point 9, D-120, D-121, D-123 and D-124*
Ticket text: `TICKET_DETAILS.md` (E12, E13, T095, D.1, D.2, D.4, D.6) and `TICKETS.md`. Where this entry and an older ticket text differ, this entry wins.
1. **T085 reads the visit's station through EDR** (the developer's choice). As first written, T085 read the `weather-grid` collection, because SensorThingsEDR has no `position` query (D-117 point 9). That grid is a fixed NetCDF the simulator exports for the simulated season (May–August), so a real walk outside it would get no values, and the auto-fill would not read SensorThings at all. Now the server picks the station with `choose_station` (D-121), refactored to take a transect because at visit start the visit exists only on the phone, and queries `weather-stations/locations/{thing_id}?datetime=<now − 30 min>/<now>&parameter-name=…`. The short range stays under the 100-value cut of `defaultTop`. The grid is used only when there is no station and the time is inside it. Not taken: filling from the T115 MQTT values on the phone. EDR would then play no part in the thesis's auto-fill, nothing would be filled at finish without an open connection, and T115 lists filling the visit's weather as out of scope.
2. **Fields.** The visit has `temperature_*_c`, `wind_beaufort_*`, `cloud_cover_*_pct` and one `precipitation`, and no humidity, so humidity is dropped. Wind is converted with `beaufortFromMs`'s formula (D-124 point 5), written once in Python on the server. Cloud cover is an **estimate** from solar radiation, the inverse of the simulator's Kasten–Czeplak factor (D-120 point 4), null with the sun below about 10°, and marked as an estimate in the form. Precipitation is never filled from sensors.
3. **`weather_source_start` and `weather_source_end`** (the developer's choice), each `manual` | `edr_autofill` | `edr_autofill_edited`, nullable (NULL = manual). They match the existing start and end fields. Not taken: one column with a combining rule, which loses which set was filled.
4. **Real weather stays out of T084 and out of the manual vs STA vs EDR comparison.** The simulated visits, counts and manual weather come from `simweather` (D-018), so real weather for May–August would not match them. Not taken: real weather in T084.
5. **T117, `should`, 2 d, new feature F90 (walk forecast)** (the developer's choice of priority). A management command downloads the ECMWF open-data IFS forecast (CC-BY-4.0) for the project's bounding box, pygeoapi publishes it with `xarray-edr` as `weather-forecast`, and the phone shows an hourly strip judged with `failedWeatherThresholds`, cached for offline use. Everything is labelled as real model data. The phone reads it through a Django endpoint because `/ogc/` is admin-only (T069). The command runs by hand or from a host timer, with no worker (CLAUDE.md). Not taken: INCA (Austria only) and forecast images or tiles (they would bring in OGC API – Maps or Tiles, a fourth standard); auto-fill from the forecast.
6. **T095 runs the EDR client against FMI** (`https://opendata.fmi.fi/edr`, collection `ecmwf`), with a `position` query on the study area, as the evidence that the client is not tied to pygeoapi (+0.5 d). On 2026-12-01 `/collections/ecmwf` answered without a key and listed position, area, cube, corridor, radius, trajectory, locations and instances; the parameter names are still VERIFY.
7. **Not taken: a custom corridor provider** for along-transect queries. F54 stays removed. It would be pygeoapi provider work outside the thesis's scope, and the transect midpoint is enough for transects of about 1 km (T084).
8. **E12's text is annotated, not rewritten.** Dated notes on the epic, T076 and T077 point to D-117 point 8, D-123 and D-124 (MQTT on, F51 reinstated, FROST's `BasicAuthProvider` from T115). D.1 now counts T115 in E12, and T096 as `must` (the TICKETS.md change of 2026-10-27, which D.1 and D.4 had missed).
9. **Estimates.** T085 1.5 → 2 d, T095 2 → 2.5 d, T117 2 d (new). Phase 2 goes from 37.5 to 43.5 d (36.5 Must, 7 Should), including T115's 3 d. Cut line B: Keep 28.5 d (now with T115, the FMI check and T096), Drop 15 d (now with T117). D.3 (the October capacity check) is not recomputed.

## D-126 · EDR study (T082): EDR 1.2 as the reference, what pygeoapi 0.24.0's two EDR providers really do
2026-12-01 · accepted · T082; affects T083, T084, T085, T117, T095 · *builds on D-117 and D-125*
Study note: `docs/standards/edr.md`. Source files and line numbers were in `tmp/t082/notes.md` (not committed). Facts come from the pygeoapi source in the running image or from running its code on synthetic data in memory; **no EDR request has been sent over HTTP yet**. Where this entry and an older ticket or decision text differ, this entry wins.
1. **Version.** The thesis cites **OGC API – EDR 1.2** (OGC 19-086r9, published 2026-09-08). pygeoapi 0.24.0 declares only `ogcapi-edr-1/1.0/conf/core`, and the project claims no more than that.
2. **Query types.** `SensorThingsEDR`: `items`, `locations`, `cube`, `area`. `xarray-edr`: `position`, `cube`. There are no other EDR providers, and nothing serves `radius`, `trajectory`, `corridor` or `instances`.
3. **Formats.** CoverageJSON (default, `f=json`) and HTML. CSV (`f=csv`) only with pygeoapi's CSV formatter on the collection (`formatters: [{name: CSV}]`, or automatic when the default provider is a feature provider), and only for point results. GeoJSON only for the `locations` list and `items`. No NetCDF or Zarr output.
4. **Images.** `geopython/pygeoapi:0.24.0` has `xarray` 2024.2.0, `netCDF4` 1.6.5 and `zarr` 2.17.0, so **T083 needs no pygeoapi Dockerfile**. The simulator image has neither `xarray` nor `netCDF4` (new dependencies: ask first). The pygeoapi image has no `cfgrib` or `eccodes`.
5. **Internal address:** `http://pygeoapi:5000/ogc/collections/…`, not `http://pygeoapi/collections/…` as T084 and T085 write it (port and `SCRIPT_NAME` in `compose.yaml`).
6. **`SensorThingsEDR` (T083, T085).**
   a. `locations`, `cube` and `area` filter by **`phenomenonTime`**. Its `time_field` (`resultTime`) is read only by the feature query's filter, so what E13's risk note and D-120 point 1 say about filtering by `resultTime` does not hold for these three queries. Sending `resultTime` stays (it fills the `t` axis, equal to `phenomenonTime`); T083's `datetime` test stays.
   b. `parameter-name` is sent to FROST as a quoted string (`@iot.id eq '1'`) although the ids are numbers. **VERIFY first in T083**; T085 depends on it.
   c. Response parameters and ranges are keyed by the ObservedProperty **name** with `+` for spaces (`Air+temperature`), not by the id in the request.
   d. A cut range returns the **oldest** 100 values, silently. May–August is 17 712 values per Datastream, above `maxTop` (10 000) too (VERIFY whether it limits a raised `defaultTop`).
   e. A data query that matches no values answers **204** with no body (both providers). Exceptions: the `locations` list answers 200 with no features, and a grid `cube` box outside the grid answers 500.
   f. `items` needs a second provider (`type: feature`, `name: SensorThings`, `data: …/v1.1/Things`, `title_field: name`).
7. **`xarray-edr` (T083, T084, T117).**
   a. `position` with a **single timestamp returns nothing**; send `start/end` (or a date, for the whole day), in UTC with `Z` (an offset answers 500). Send one POINT: MULTIPOINT and LINESTRING answer 200 with wrong data.
   b. The exported file must have **latitude descending**, or `cube` output is mirrored north to south.
   c. Set `extents.temporal` in the collection's config: it is not read from the file, and T085 needs it. A `datetime` wholly outside it answers 400.
   d. The file must exist when pygeoapi starts (it refuses to start with a collection it cannot load), and needs at least two cells along x and y. A variable without `units` is left out.
   e. `position` returns the nearest cell however far the point is; check the extent in the caller. Response times have no `Z`.
8. **T095:** FMI's `ecmwf` metadata (2026-12-01) lists `temperature`, `humidity`, `windums`, `windvms` and `precipitation1h` among its parameters, with no cloud cover and no units, and its `observedProperty` objects have no `id` (EDR 1.2 requires one). No data query was run.
9. **Distance to EDR 1.2** (note §6; a reading of Annex A plus an in-memory run, not a conformance test). pygeoapi 0.24.0 fails several SHALL requirements: no `ogcapi-edr-1/1.2/conf/core`; no `output_formats` or `cube` `height_units`; `observedProperty.label` is a language object; lists and repeating intervals in `datetime` are not accepted, nor are time offsets on the grid. It also returns nothing for a single instant on the grid, wrong data for MULTIPOINT, and 500 for several bad requests. The project **claims no EDR 1.2 conformance** and patches nothing in pygeoapi; callers (T084, T085, T117, T095) work around it.

## D-127 · EDR collections (T083): `defaultTop` 10 000, a grid from the simulator's model, a placeholder file, `datetime` shown to match FROST
2026-12-01 · accepted · T083; affects T084, T085, T095, T117 · *builds on D-126*
How to run it: `docs/setup/edr.md`. All results below are from 2026-12-01 on the demo project (FROST 2.8.2, pygeoapi 0.24.0).
1. **Collections.** `weather-stations`: `SensorThingsEDR` over `http://frost:8080/FROST-Server/v1.1/`, plus a `SensorThings` feature provider on `…/Things` for `items`. That one has `time_field: Datastreams/Observations/phenomenonTime`: without a `time_field`, `items?datetime=` answers 500. A window between two values matches no station, so FROST holds both bounds to the same Observation. It covers every station in FROST, whatever the project. `weather-grid`: `xarray-edr` on `/data/weather_grid.nc`, one project.
2. **VERIFY, `parameter-name` (D-126 6b): FROST accepts the quoted id.** `@iot.id eq '1'` returns the same ObservedProperty as `eq 1`; `locations/{thing}?parameter-name=1,3` returns those two. Nothing to work around.
3. **VERIFY, `datetime`: the answers match FROST exactly.** `locations/{thing}` and `area` against `frost.fetch_observations`, station S01, all four properties, times and values identical: 08:00/08:30 on 15 July (4 values, both edges included), 08:05/08:35 (3), 08:00:01/08:29:59 (2), the whole day (144), and the last 10 minutes with the simulator live (the value of 12:30Z on 2026-12-01). E13's fallback for T085 is not needed.
4. **Range limit: FROST's `defaultTop` raised from 100 to 10 000** (= `maxTop`; env `defaultTop` on the `frost` service, VERIFY: it takes effect, a request without `$top` returns 10 000 rows and a `@iot.nextLink`). One `weather-stations` answer holds at most 10 000 values per Datastream, about 69 days; a May–August request returns 2026-05-01T00:00Z to 07-09T10:30Z, the oldest, with no notice (D-126 6d: `maxTop` was not raised). Such a request for one station is 3.3 MB; a `cube` over every station without `datetime` 12 MB, both under 1 s.
   **Other FROST clients:** Django (`frost.py`) sends `$top` with every Observation query, and its lists without one hold a station's four Datastreams; the simulator and `plot_week.py` send `$top=10000`; `sta-datastreams` and the feature providers send `$top`; the health check and `frost-users` use `$top=1`; the phone takes values over MQTT. What changes: someone browsing `/sta/` without `$top` gets pages of up to 10 000 rows instead of 100.
5. **Grid export** (`sensorsim export-grid`, `grid.py`): the values come from the model (`models.station_series`), not from FROST, so the same seed and season start give the backfilled values (D-120). Inverse-distance weighting, power 2, distances on a flat plane, at least 1 m. Cell centres over the stations' box plus 1 km, at least two per axis, **latitude descending**. Hourly = the model's instants on the UTC hour. float32, zlib, chunks of 24 steps, `Conventions: CF-1.8`, units in CF spelling (`degC`, `%`, `m s-1`, `W m-2`). Written to `<out>.tmp` and renamed. It needs no FROST user.
   Demo: 54 × 56 cells, 2952 steps (2026-04-30T22:00Z to 08-31T21:00Z), 67.5 MB. Station value against the nearest cell at 2026-07-15T08:00Z: 31.2/31.19, 29.6/29.61, 28.4/28.40 °C. A `cube` value equals `position` at the same coordinate (not mirrored). A season at one point: 2950 steps from 05-01T00:00Z, 0.6 MB.
6. **Config.** `weather-grid`'s `extents.temporal` is the exported range and is changed by hand with it (D-126 7c). Its spatial extent is the shared Europe box (D-079), so **no metadata gives the grid's own extent**: T084 and T085 must check that the point is inside the grid, for example from the axes of a `cube` over the whole world at one time step, as `scripts/edr-smoke.sh` does. Seen over HTTP, as D-126 7 expected: a single instant answers 204, a time offset 500, a point in Niš 200 with a corner cell's values, a box outside the grid 500. `cube?bbox=` without `datetime` works and answers the whole season for the box (3 × 4 cells: 4.9 MB, 0.5 s).
7. **VERIFY, re-opening: `xarray-edr` reads the file on every request.** After an export over the placeholder, without a restart, queries answered from the new file. A restart is needed only after a config change.
8. **Start-up:** pygeoapi stays strict (`--fail-on-invalid-collection`). A committed placeholder (`pygeoapi/data/weather_grid_placeholder.nc`, 12 kB) is copied to `data/edr/weather_grid.nc` when that is missing, through a `.tmp` file, by a wrapper entry point of both pygeoapi services (the image has no `CMD`). The placeholder has **no weather variables**, only one called `placeholder`, so a request for `tas` answers 400 and nothing it holds can be taken for weather. Weather variables full of NaN were tried and rejected: pygeoapi answers 500 for any missing value (`data.fillna(None)`, then `np.isnan(None)` in `xarray_.gen_covjson`), which also binds T117: its file must have none. The copy is owned by root; the export replaces it, because `data/edr/` belongs to the developer (committed `.gitkeep`). Shown by hand: file moved aside, stack up, placeholder copied, healthy.
9. **Dependencies** (sensor-sim image, approved): `xarray==2026.9.0` and `netCDF4==1.7.5.1.post1`; `pandas`, `cftime`, `certifi` and `packaging` come with them, unpinned. pygeoapi's own `xarray` 2024.2.0 and `netCDF4` 1.6.5 read the file.
10. **OGC CITE (T070) with this config:** 1165 passed, 0 failed, 61 skipped (1226), over the eight collections with a feature provider first. `/collections` gives the two EDR collections no `itemType` and no `items` link (pygeoapi describes a collection by its default provider), so the suite does not test them, and a Features client is not told that `weather-stations` has items, although `/collections/weather-stations/items` answers. Left as it is.

## D-128 · EDR snapshots (T084): the grid at the transect's midpoint, a window widened to whole hours, guards before the query
2026-12-01 · accepted · T084; affects T085, T095 · *builds on D-018, D-121, D-125, D-126 and D-127*
Code: `backend/apps/environment/edr.py` (client), `edr_snapshots.py` (values, trigger), the command `fetch_edr_snapshots`, `evaluation/edr/`. How to run it: `docs/setup/edr.md`.
1. **Address:** setting `PYGEOAPI_INTERNAL_URL`, default `http://pygeoapi:5000/ogc` (D-126 point 5, not the ticket's `http://pygeoapi/…`), set in `compose.yaml` like `FROST_URL`. Django calls pygeoapi directly, past nginx, so without the T069 credential.
2. **Point:** the transect line's midpoint, `interpolate_normalized(0.5)` (along the line, in degrees; enough for transects of about 1 km, the ticket's stated limit). Its coordinates and the returned cell's are in the payload.
3. **Window and values.** The grid is hourly, and a visit shorter than an hour can hold no step (D-126 point 7a). The query asks from the whole hour at or before `started_at` to the whole hour at or after `ended_at`, UTC with `Z`; that URL is the `source_uri` of all three rows (one request reads the four parameters). `start` and `end` are linear between the hourly values around the visit's own times (`sta_snapshots._interpolate`); `visit_mean` is the time-weighted mean of that piecewise-linear line over `[started_at, ended_at]`. Not taken: the plain mean of the hourly steps inside the visit, which most visits do not have more than one of.
4. **Guards, in order,** because the provider answers outside its grid (D-126 point 7): the widened window must lie inside the collection's configured `extent.temporal` (one GET per fetch), else skipped; the midpoint must be inside the grid's axes, at most half a step beyond the outer cell centres, else skipped (a point outside gets the nearest cell; every visit of another project ends here); a 204 is "no grid values in the window". The axes come from a `cube` over the whole world at the first configured hour (D-127 point 6), **read on every fetch**: the plan's per-process cache was dropped after the code review (the developer's go-ahead, 2026-12-01), because a running Django would keep an old extent after an export over another area and could store the values of a wrong cell. The placeholder file (400 `Invalid parameter-name` for `tas`) and a configured start the file does not hold (204) are **failures** with their own message, not skips, so the command exits 1.
5. **Rows:** as D-121 point 2, one `visit_mean`, `start` and `end` upserted on visit, source and moment; `source_type = edr`, `is_simulated` true explicitly, `station_link` empty. Fields and precision as the station rows. `raw_payload_json`: the URL, midpoint, cell, the CoverageJSON answer, and on `start` and `end` the hourly neighbours. The same statuses are fetched, locked visits included (D-121 point 5). No migration; the export already carries every `source_type`.
6. **Trigger and backfill** as D-121 point 6: `save_visit` registers a second `on_commit` after the station one, which logs every error and never raises; 5 s per request. `fetch_edr_snapshots --missing | --visit` stops when pygeoapi does not answer and exits 1 on any failure. No admin action (not asked for).
**First comparison** (demo project, 29 visits, 2026-12-01; all simulated): EDR − SensorThings mean temperature +0.53 °C (MAE 0.68), almost all from FG3, whose station is 14 km away (D-121 f): +1.9 °C there over 8 visits, within ±0.2 °C on the other transects. Wind speed MAE between the two 1.2 m/s for the visit mean.
**Known limits.** (a) EDR and SensorThings share one model (D-127 point 5), so their agreement says nothing about real accuracy. (b) A file that holds less than the configured range gives a visit across its edge the nearest hourly value, with nothing to show it but the payload's times. (c) Nothing removes rows when a visit's times or transect change; a new fetch that stores values replaces them, and one that skips the visit or finds no values leaves the old rows. (d) A completion now waits for both fetches in the request, so the D-121 limit (a) is reached sooner: an EDR fetch is up to three requests of 5 s each, and the first unanswered one ends it. A push answered later than the phone's 20 s receive timeout shows as a failed sync although the data is committed, and the retry is a `duplicate` (D-121 limit a): with only pygeoapi hanging that takes four completions in one push, with FROST hanging too, two. (e) `--missing` lists the visits the grid cannot serve on every run. (f) Re-exporting the grid does not change stored rows.

## D-129 · Weather auto-fill (T085): the station through EDR, cloud cover estimated from radiation, a source column per weather set
2026-12-01 · accepted · T085; affects T095, T117 · *builds on D-018, D-120, D-121, D-124, D-125, D-126, D-127 and D-128*
Code: `backend/apps/environment/` (`weather_now.py`, `edr.py`, `views.CurrentWeatherView`), `surveys/0007`; `mobile/lib/features/stations/`, `features/visits/`, `core/http/online_provider.dart`. How to run it: `docs/setup/edr.md`.
1. **Endpoint** `GET /api/v1/weather/current?transect=<uuid>&time=<iso>` (JWT; `time` defaults to now; a transect outside the user's projects is 404, D-036; a `time` outside the years 1900–2100 is 400, because the ends of the datetime range would overflow when the window is taken off). 200 with `temperature_c`, `wind_ms`, `wind_beaufort`, `cloud_cover_pct_estimate`, `source`, `station`, `selection`, `window`, `query_url`, `simulated: true` and `reason`. Any value may be null; `reason` is set only when all of temperature, wind and cloud are: **No station near this transect** (no station, and the grid does not cover the time or the midpoint) or **No values in the last 30 minutes** (a station or the grid was asked and gave nothing; `source`, `station` and `query_url` are then filled). A transect with a station never falls back to the grid. Nothing is stored.
2. **Errors:** 503 `weather_server_unreachable` ("Weather server not answering") when pygeoapi does not answer within 5 s per request **or answers 5xx**, which is how a FROST outage shows: seen with FROST stopped, a 500 after 4–8 s, so either branch can be the one that fires. Any other pygeoapi error is 502 `weather_server_error` (the placeholder grid file too, D-127 point 8). Both are logged as warnings. A station call is two requests, a grid call three. With FROST stopped the grid still answers.
3. **Station:** `choose_station` now takes a transect (T081 calls it with the visit's). **Three** ObservedProperties are asked for, not the ticket's four: the visit has no humidity field. Their ids are read from the `weather-stations` description's `parameter_names`, matched by name (`frost.OBSERVED_PROPERTIES`), so no FROST call; the answer is keyed by name with `+` (D-126 6c), one coverage per Datastream. Temperature and wind are the arithmetic means of the window. `edr.station_locations` gives `(url, None)` on a 204, like `edr.position`, so a "no values" answer still names its query.
4. **Grid** (the fallback): `time` inside the collection's configured temporal extent and the transect midpoint inside the grid (the guards of D-128 points 2 and 4). The grid is hourly, so the query is **widened to the whole hours** around `[time − 30 min, time]` (D-126 7a, D-128 point 3); `query_url` is that query, `window` stays the 30 minutes. Temperature and wind are linear between the hourly values at `time`.
5. **Grid cloud cover is not worked out from interpolated radiation**, as the plan had it (G interpolated to `time`, against the clear sky at `time`). Between two hours the clear sky follows a curve and the interpolated G a straight line, which reads as the wrong cloud cover. The code compares the **mean of the hourly values on either side of `time` with the mean clear sky at those same hours**. Measured with station S01's values on the hour (the grid's values, D-127 point 5), May–August, every 10-minute time with the sun at 10° or more: the plan's way was off by −32 to +30 points and within 10 points for 84–94 % by elevation band; the chosen way within 10 points always (mean absolute error 2.3–2.5).
6. **Formulas** (`weather_now.py`, written once). Beaufort: B = round((v / 0.836)^(2/3)), at most 12, **half rounded up** as Dart's `round()` does in `beaufortFromMs` (D-124 point 5), from the unrounded mean. Cloud: c = ((1 − G / G_clear) / 0.75)^(1/3.4), the base clamped to 0–1, in steps of 10 % (half up); G the mean radiation, G_clear the mean Haurwitz value at the same times (the NOAA solar equations of `sensorsim.models`, for one instant). Null without radiation values or with the sun below 10° at `time`.
7. **VERIFY, the 10° cut-off: kept.** `cloud_estimate` on the May–August backfill of S01–S03, every 10-minute time with the sun up, window of 30 minutes, against `simweather`'s cloud cover of that local day (seed 42, D-120 point 5). Error in percentage points by sun elevation:

   | Elevation | Mean absolute error | Within 10 points | Worst |
   |---|---|---|---|
   | 0–3° | 9.9 | 83 % | 100 |
   | 3–5° | 2.8 | 98.6 % | 20 |
   | 5–8° | 2.6 | 99.8 % | 15 |
   | 8–10° and above, every band to 90° | 2.2–2.5 | 100 % | 10 |

   About 2.5 is what rounding to steps of 10 gives by itself. **The check is circular:** it inverts the simulator's own model, with the same clear-sky formula and no sensor noise, so it only shows that the rounding of the stored radiation does no harm above about 8°. A real pyranometer is worse at low sun; nothing here measures that, so the cut-off keeps its margin.
8. **Source columns** `survey_visit.weather_source_start` and `weather_source_end`: nullable `varchar(20)` with a CHECK each (`visit_weather_source_start_ok`, `_end_ok`), `manual` | `edr_autofill` | `edr_autofill_edited`, synced both ways; an unknown value is V07, an empty text breaks the CHECK. **Phone rule:** auto-fill sets `edr_autofill`; any later hand change of temperature, wind or cloud of that set makes it `edr_autofill_edited`, also in a reopened draft and also for a field the answer did not fill. Precipitation never counts and is never filled, and picking the wind force already set changes nothing. The phone does not write `manual`: null means manual. A field the answer leaves null keeps what it held, and the set still reads auto-filled; pressing the button again sets `edr_autofill` again. The admin's visit form shows both as editable fields (the developer's choice, 2026-12-01); editing the weather there changes neither.
9. **Phone.** The button is hidden without any network (`onlineProvider`, the test of D-122 point 3, so over USB with Wi-Fi and mobile data off it is hidden although the server is reachable). `StationRepository.currentWeather` never throws; the answer or the error sentence goes into a snack bar when there is nothing to fill. The "auto" / "auto · estimate" tags live only in the open form, as does the badge "Simulated data S01" (or "Simulated data weather grid"; the developer took out the separator of the plan), which shows while a tag is left. A **reopened draft** whose start weather is `edr_autofill` or `edr_autofill_edited` has no tags but shows the badge (the developer's choice, 2026-12-01), as plain "Simulated data" because the visit stores no station; it stays while that form is open, since which values are still the auto-filled ones is not stored, also after all three are typed over. **While a request runs** the form's temperature, wind and cloud fields and its save buttons (Save draft, Start, Not conducted; Finish and save) are locked, so an answer cannot replace a value typed meanwhile or arrive after a save; Cancel visit stays usable. The button is off while the form saves. A hanging request keeps them locked until the phone's 12 s timeout (found by `/code-review`). The tags wrap below their titles in a large font. `onlineProvider` is not `autoDispose`, so a button built again after scrolling has the answer at once. The start form's **Not conducted…** (T041) moved from a text button in the top bar into a **⋮ menu** (the developer's choice, 2026-12-01): its text had the bar's own green, so it could not be seen until the lock greyed it. While the form is blocked only the menu item is greyed. No flag guards the temperature field's `onChanged`: Flutter does not call it for text set in code. Drift schema 22, `from21To22` adds the two columns with **no cursor reset** (every older row is null on both sides).
**Known limits.** (a) The Thing id is not checked against FROST (unlike D-121 point 3): after the `frost` database is made anew and before "Register in FROST", it could be another station's. (b) Only the source is stored: not the station or the query URL behind an auto-filled set. (c) The exports do not carry the two columns (not in the criteria). (d) With a pygeoapi that answers each request slowly but within 5 s, a grid call can outlast the phone's 12 s timeout. (e) Like the sensors, every value is simulated, also in live mode outside the simulated season.

## D-130 · Walk forecast (T117): ECMWF open data at 0.25° in one file, an EDR collection, a member-only endpoint, a cached card on the transect
2026-12-01 · accepted · T117 · *builds on D-018, D-124, D-125, D-126, D-127, D-128 and D-129*
Code: `backend/apps/environment/` (`forecast.py`, `walk_forecast.py`, `fetch_weather_forecast`, `views.WalkForecastView`, `edr.py`), `weather-forecast` in the pygeoapi config; `mobile/lib/features/transects/` (`data/walk_forecast_api.dart`, `data/walk_forecast_repository.dart`, `domain/walk_forecast.dart`, `ui/widgets/walk_forecast_card.dart`), `core/db/walk_forecast_caches.dart`. How to run it: `docs/setup/weather-forecast.md`.
1. **Choices of the developer (2026-12-01).** The GRIB stack goes in the Django image (not a separate one). One file for the **last project fetched**: `data/edr/weather_forecast.nc` with `weather_forecast.json` (`project_id`, `run_time`, `bbox`, `steps` as the file's valid times, `fetched_at`, `source`); not one file per project, as the ticket's "per project" could be read. The card is on the transect detail screen, before Protocol.
2. **Resolution: 0.25°** (the developer's choice, for the download size). 0.1° is offered since 2026-10-20 (`ifs/0p1/oper/…-oper-fc-sfc.grib2`, cells of about 11 × 8 km at 45° N, published 2 h later), at 12.2 MB against 2.6 MB per step, about 230 MB against 51 MB per fetch.
3. **VERIFY, download.** `https://data.ecmwf.int/forecasts/<YYYYMMDD>/<HH>z/ifs/0p25/oper/<YYYYMMDDHH>0000-<step>h-oper-fc.grib2`, one global file per step, with `.index` (JSON lines: `param`, `levtype`, `_offset`, `_length`). `Range` answers 206; an unpublished step 404. Plain `requests`, no `ecmwf-opendata`. Steps: 00 and 12 UTC 0–144 h by 3, then 150–360 by 6; 06 and 18 UTC 0–144 by 3 (all seen on 2026-12-01; ECMWF's Confluence page says 90 h, the files and its open-data page 144). Step 48 appeared 7 h 34 min after 00/12 UTC and 6 h 27 min after 06/18. The server keeps a few days of runs. The command takes the newest of today's and yesterday's runs whose last needed step has an index; steps from the one at or before now to the one at or after now + 48 h, plus one before for the precipitation. A body is read only after a 206, so a server ignoring `Range` cannot send the whole file. Timeout 30 s per request, no retry. `ECMWF_OPEN_DATA_URL` (passed on by compose) can point at a mirror.
4. **VERIFY, fields.** `2t` (K), `10u`, `10v` (m s**-1), `tcc` (**0–1**, not %), `tp` (**m, accumulated since the run start**), all `levtype sfc`; CCSDS packing, no missing values; latitude 90 → −90, cfgrib gives longitude −180 → 179.75. The decoded values equal ecCodes' own at a rainy point, for a window from step 0 and from step 3.
5. **VERIFY, packages** (approved: `cfgrib==0.9.15.1`, `eccodes==2.50.1`, `xarray==2026.9.0`, `netCDF4==1.7.5.1.post1`, `numpy==2.5.5`). The wheels import and decode in `python:3.12-slim-bookworm` **without apt packages** (ecCodes library 2.50.0). Unpinned with them: `eccodeslib` 2.50.0.34, `eckitlib` 2.5.0.34, `findlibs`, `cffi`, `pycparser`, `click`, `pandas`, `cftime`, `packaging`. The django image grew from 1.43 to 2.08 GB. Only the command imports `forecast.py`, so the web server loads neither numpy nor xarray.
6. **File.** `tas` (degC), `wind_speed` (m s-1, `hypot(u, v)`), `clt` (%), `pr` (mm in the 3-hour step ending at `time`: difference of `tp`, not below 0; `cell_methods: "time: sum"`); latitude descending (D-126), float32 with zlib as the grid; `forecast_reference_time`, `source`, `license`, `attribution` as global attributes. **A missing value fails the run** (D-127 point 8). Both files are written to `.tmp` and then renamed; a failed download, decoding or write leaves the old pair and is reported as the command's own error. The two renames are not one step: a kill between them leaves a mismatched pair until the next fetch. A fetch holds an `flock` on the data directory, so a second one stops at once. `data/edr/` is mounted into `django`, and the path is fixed (pygeoapi reads it).
7. **Collection** `weather-forecast` (`xarray-edr`), title and description say real ECMWF data, with a licence link. Temporal extent fixed and wide (2026 to 2030), because it is not read from the file; a window the file does not hold answers 204. Before the first fetch the entry point copies the grid's placeholder (no weather variables). **VERIFY: re-read without restart** — pygeoapi started on the placeholder answered from the fetched file, and again after a second fetch. Behind `/ogc/` auth (401 without a credential).
8. **Endpoint** `GET /api/v1/projects/{id}/walk-forecast?transect=` (JWT; a project the user is not a member of, or a transect not of that project, is 404). `edr.position` and `edr.grid_axes` take a `collection`. Point: the transect's midpoint; no sidecar, another project, or a point outside the grid: **No forecast for this project**; no hour inside the steps: **The forecast has no values for the next 48 hours**. The query runs from the current hour − 3 h to the current hour + 48 h + 3 h (the plan's "end = start + 49 h" would have stopped short of now + 48 h). Whole hours from the current one to + 48 h that have a step at or before and one after: temperature, wind and cloud linear between steps; precipitation a third of the step the hour starts in (the first ending after it), rounded **up** to 0.01 mm (to 0.0001 first), so that more than 0.1 mm is never sent as the dry 0.1 (found by `/code-review`; the plan had 0.1 mm); Beaufort from the unrounded wind (D-124 point 5, D-129); `daylight` = the sun above the horizon at the hour, worked out on the server because the app has no sun helper. Errors as D-129 point 2 (503, 502), 5 s per request.
9. **Attribution:** ECMWF's own wording for services (VERIFY: the licence asks for no "Copernicus" text): "This service is based on data and products of the European Centre for Medium-Range Weather Forecasts (ECMWF). © <year> ECMWF, CC BY 4.0. Modified: cut to the project area and converted. ECMWF does not accept any liability for errors or omissions in the data." It is in the file, the endpoint's answer and (in substance) the collection's description. **The app does not show it, and the card's label is "Forecast: ECMWF"**, not the ticket's "Forecast: ECMWF, real model data" (the developer, 2026-12-01, both). So the card does not say the data is real or modified and names no licence; ECMWF's terms ask for a displayed attribution, which the card does not give in full.
10. **Phone.** Drift schema 23: `walk_forecast_cache` (local only, the answer's text and the phone's fetch time; `from22To23`, no cursor reset). A provider asks again when the card appears, or the network returns, and the cache is 30 minutes old or missing; a failure there is silent, one after the refresh button is a snack bar. While either request runs, the button shows a spinner and is off. The strip's height and cell width grow by `textScaler.scale(14) / 14`: Android 14+ scales fonts non-linearly, and scaling the layout sizes themselves overflowed (found by `/code-review`). Before the first answer the card holds only **Get forecast**. Shown: the daylight hours that have not started, in the protocol's time zone, with the day above the first of each day; colours `primaryContainer` / `errorContainer` plus a check or cross icon. **Precipitation mapping (VERIFY):** ≤ 0.1 mm per hour `none`, ≤ 0.5 `drizzle`, ≤ 2.5 `light_rain`, else `rain`; only `none` against the rest changes W06.
11. **Smoke:** the forecast checks are in `scripts/edr-smoke.sh`, with the other EDR collections; `ogc-smoke.sh` (named by the ticket) only points there.
**Checked on the laptop** (2026-12-01; throwaway scripts in `tmp/t117/`, not committed): a fetch for the Fruška Gora demo (run 06 UTC, steps 9–60 h, 4 × 4 cells, 19 s, 51 MB); a bad host and a run-less URL leave the files unchanged; `position` and `cube`; the endpoint's cases, with the 49 hours recomputed from the file; 502 with the placeholder, 503 with pygeoapi stopped; the 21/22 → 23 migrations and the card with a recorded answer in a throwaway widget test. After a code review (2026-12-01): the fetch's failure paths and lock offline, the card's busy buttons and font sizes (an approximation of Android's non-linear 200 %).
**Seen on the developer's side** (nginx log, 2026-12-01): `edr-smoke.sh` with a credential (every forecast request 200, the one without a credential 401; its output was not seen here), and the app asking the endpoint (200). The app on the phone was built before the review fixes, the shorter label and the removal of the attribution. Not checked on the phone: those changes, the offline cache and the never-fetched card (both seen in the widget test). The systemd units were checked with `systemd-analyze verify`, not installed.
**QGIS** (asked by the developer; 4.2.3, its EDR plugin 1.1.0, the plugin's loader run headless on answers to requests built as it builds them, without a credential): `cube` becomes one raster layer per parameter and step, values on the right cells, but **the plugin reads pygeoapi's times, which have no `Z` (D-126 7e), as local**, so in CET the temporal controller is 1 h early (for T095). `weather_forecast.nc` added as a mesh layer shows the right times.
**Known limits.** (a) One cell of about 28 km covers the study area. (b) One project at a time. (c) Green is weather only: season and daily window are not checked. (d) The strip shortens as the file ages. (e) The current hour, already begun, is not shown. (f) nginx resolves pygeoapi only at start, so a recreated pygeoapi can need `restart nginx` (seen; not new with this ticket). (g) The unpinned binary ecCodes packages can change on a rebuild.

## D-131 · Moving Features study (T086): Part 1 1.0 and MF-JSON 1.0 as the reference, no conformance claim, MobilityDB's MF-JSON reshaped
2026-12-02 · accepted · T086; affects T087–T095 · *builds on D-010, D-016, D-017, D-126*
Study note: `docs/standards/moving-features.md`. Working notes with section and line numbers were in `tmp/t086/notes.md` (not committed). Standards facts come from the published OGC HTML. MobilityDB facts come from `mobilitydb--1.3.0.sql` in this project's image (copied out, no database started) and from the v1.3.0 C source; **no MobilityDB function has been run yet**. Where this entry and an older ticket text (E14 risk note, T087, T092, T093) differ, this entry wins.
1. **Versions.** The thesis cites **OGC API – Moving Features – Part 1: Core 1.0** (OGC 22-003r3, approved 2024-06-10, published 2024-10-24) and **MF-JSON 1.0** (OGC 19-045r3, published 2020-06-02). No Part 2 is published, and no MF executable test suite exists in TEAM Engine.
2. **No conformance claim.** Part 1 makes POST/PUT/DELETE SHALL requirements in both main classes (Req 2, 7, 8, 15, 20, 26, 30, 37, 42, 43, 48), on top of the draft Features Part 4. The project's MF endpoint is read-only (D-010), so it **declares no MF conformance class**: `conformance` lists only the OGC API – Common and Features classes actually met (the developer's decision, 2026-12-02), and the documentation describes the GET subset, and T095 tests against Annex A by hand and with the JSON Schema. This replaces T093's "partial where applicable".
3. **pygeoapi core has no Moving Features support and none planned:** issue #1872 and PR #1871 were closed as stale (2025-07-13, unmerged); not in the 0.25.dev0 docs. The E14 risk note's "on the roadmap" no longer holds.
4. **Own MF API (the developer's decision, 2026-12-02).** No existing server is used: option B of T092/T093. The AIST servers are stale (`aistairc/pygeoapi-mf-api`: pygeoapi 0.19.dev0, last commit 2024-12-14; `aistairc/mf-api`: last commit 2024-02-28, MobilityDB 1.0 on PostgreSQL 14), create their own five tables and expose writes. The developer's earlier study (`gis-standards-research`, November 2026) already dropped the AIST server and wrote a read-only FastAPI service of about 350 lines on MobilityDB 1.3.0 (note §7.1). T087's criterion to clone and run the fork is dropped with the developer's agreement when T087 starts. **DRF, not FastAPI** (the developer's decision): a Django app `backend/apps/mfapi/` (`apps.mfapi`, label `mfapi`) in the existing `django` container, under `/api/v1/mf/`, reusing the JWT and admin-token authentication; no new service or dependency.
5. **MobilityDB 1.3.0 names** (image has 1.3.0; upstream 1.3.2 of 2026-11-12 fixes CVE-2026-102639, an image change to ask about): `tgeompoint(geometry(Point), timestamptz)`, `tgeompointSeq(tgeompoint[], text DEFAULT 'linear', lower_inc, upper_inc)`, `tgeompointSeqSet`, `asMFJSON(tgeompoint, options, flags, maxdecimaldigits) → text`, `tgeompointFromMFJSON(text)`, `length`/`cumulativeLength`/`speed`/`stops` for both `tgeompoint` and `tgeogpoint`, `transform(tgeompoint, int)`, `atTime`, `valueAtTimestamp`. Cite the 1.3.0 script, not the online manual (already 1.4).
6. **`asMFJSON` is not plain MF-JSON** (from the source; `+00`, `sequences` and precision as the 4th argument also seen in the earlier study): datetimes from PostgreSQL's `timestamptz_out` (session time zone, `+00`, not RFC 3339); `crs` as `EPSG:4326` whenever the SRID is set; `lower_inc`/`upper_inc` members; a sequence set as a `sequences` array; an instant with `interpolation` `None`; a nested `bbox` with `period`; alphanumeric types as `MovingFloat`/`MovingText` objects instead of ParametricValues `Measure`/`Text`. T093 reshapes every response: `Z` timestamps, an `id` per temporal geometry, one MovingPoint per sequence (the earlier study merged sequences into one; split here so a gap is not drawn as a line), ParametricValues for properties, a flat `bbox` and `time`.
7. **API details for T092–T093.** Collections carry `itemType: "movingfeature"`. `items/{id}` returns static data only. Clipping to a window is `subTrajectory=true` with a bounded `datetime`; position at t is `leaf=`; a plain `datetime` only filters. Property listings use `TReal`/`TText`/`TBoolean`/`TInteger`/`TImage`; inside `temporalProperties`, MF-JSON's `Measure`/`Text`/`Image`. Speed of a linear track is `Step`, not `Linear`.
8. **Schema for T093:** `https://schemas.opengis.net/movingfeatures/1.0/MF-JSON_Prism.schema.json`. It spells the cubic curve `Cube`, wants at least two instants and string datetimes, so serve `Linear`/`Step`/`Discrete`, two or more instants and RFC 3339 `Z` strings.
9. **Focal follows are the observer's track** where `position_method` is `observer_gps` (phone accuracy 5–15 m, Android's figure is a 68 % radius). Publish `position_method` as a static property and per-point `method` and `accuracy_m` as temporal properties, and report speeds with the follow's median accuracy. Equal timestamps in one session break `tgeompointSeq`; T088/T089 decide which point wins.

## D-132 · MobilityDB spike (T087): `tgeompoint` in 4326 with `::tgeogpoint` for metres, own DRF MF API, `stops()` for stops
2026-12-02 · accepted · T087; affects T088–T096 · *builds on D-016, D-017, D-131*
Full text and numbers: [docs/adr/0001-trajectory-storage.md](adr/0001-trajectory-storage.md); scripts and how to rerun them: `evaluation/mobilitydb/`. Run on a scratch database (`butterfly_mdb_t087`, a restore of the dev database; `butterfly` still has no MobilityDB) on the image `mobilitydb/mobilitydb:17-3.5-1.3`, MobilityDB 1.3.0, benchmark project "T101 plain check" (29 visits, 5,789 simulated points).
1. **Storage.** MobilityDB `tgeompoint`, SRID 4326, linear, for `visit_route_trajectory` and `focal_follow_trajectory`; no blocker found, so the PostGIS-plus-Python fallback is not needed. `tgeompointSeq(array_agg(tgeompoint(geometry, recorded_at) ORDER BY ...))` is correct as T088 planned it; `SRID(trip)` is 4326 for all 235 trips of the scratch copy. T088 may also keep a gap-split value (`tgeompointSeqSetGaps`, split at `gps_gap_s`: 17 of 235 visits) and serialise that one, which gives one MF-JSON shape.
2. **Serving.** Option B, an own read-only DRF app `apps.mfapi` under `/api/v1/mf/` (D-131 point 4). The AIST fork was not run (criterion dropped with the developer's agreement, D-131 point 4). `asMFJSON` is not plain MF-JSON (point 6 of D-131 confirmed by running it), so any server reshapes it.
3. **Metres.** Cast to `tgeogpoint` for `length`, `speed`, `stops`, `cumulativeLength`: length equals PostGIS' geography length exactly; UTM 34N (`transform(trip, 32634)`) is 0.03 % short and stays a fallback. `atGeometry` has no `tgeogpoint` form: clip on the 4326 `tgeompoint`.
4. **Stops (T091).** Use `stops(trip::tgeogpoint, maxdist, minduration)`, `maxdist` at or above the GPS accuracy (15 m start), 30 to 60 s. A speed rule (below 0.5 m/s) found the planted 60 s stop at 1 m of jitter and nothing at 3 m: jitter alone makes a standing walker look slow.
5. **Environment (T088).** `CREATE EXTENSION mobilitydb CASCADE` worked as the superuser with an empty `shared_preload_libraries` and 64 locks, so `command:` arguments are hardening, not a need. Untested: `django_app` as the creator (if refused, create it from a superuser script), 128 locks, backup and restore.
6. **Duplicate timestamps.** `tgeompointSeq` fails with `Timestamps for temporal value must be increasing: <t>, <t>` and one visit aborts the whole statement. The real data has 11 such groups (16 extra points, 4 visits, identical positions). The rebuild removes them: `DISTINCT ON (visit, recorded_at)`, lowest `sequence_number`. T089 applies the same rule to focal-follow points.
7. **The constructor drops instants** that add nothing under linear interpolation (a run of identical positions, collinear instants at constant speed): 49 of 235 visits have fewer instants than points (5,483 of 40,415). Do not compare point counts between the table and the trip.
8. **Queries.** Six queries, both ways, same answers (one pair in query 3 differs by 0.32 s of 169 s, cause in MobilityDB not found). MobilityDB is shorter in SQL (about a third to a quarter of the lines on queries 3 to 6) and faster on every query (1.1 times on the speed profile, 27 times on time-in-polygon); the PostGIS time-in-polygon needed a `ST_Covers` guard because GEOS 3.9.0's `ST_Intersection` lost a segment lying inside the polygon. Query 3 used the project's transect sections buffered by 10 m as habitat polygons (only 4 real polygons cross the routes).
9. **MobilityDB 1.3.0 against a fixed version.** CVE-2026-102639 (an out-of-bounds read in WKB deserialisation, a crash by a database user with crafted input; Mend.io and VulnCheck name 1.3.1 as the first fixed 1.3 version, D-131 point 5 names 1.3.2). Only Django connects to the database and the MF API reads stored trips, so the risk on the laptop is low: stay on 1.3.0 for T088–T096 and fix it before a public VPS. The image tag is unchanged; changing it is the developer's call.

## D-133 · Focal-follow model and sync (T089): app `mobility`, points pulled per project, locked through the session's visit
2026-12-02 · accepted · T089; affects T088, T090, T091, T094 · *builds on D-060, D-086, D-107, D-131, D-132*
1. **App and tables.** `apps.mobility` (label `mobility`), tables `focal_follow_session`, `focal_follow_point` and `trajectory_event` in `public` (D-004, D-132 option B). The ticket's `backend/mobility/models.py` path is stale. Sessions and events are audited; points are append-only without history. The sync entity types are the table names (D-086).
2. **Points are pulled, per project**, unlike track points (D-060): the developer's choice, so other members' follows can be drawn. All three pull scopes are per project, shared with every member, deleted rows included (D-107).
3. **Parent key on the wire.** Points (pull only; a batch names the session in `entity_id`) and events (push and pull) call it `focal_follow_session`, the developer's choice. The model field stays `session` (column `session_id`, phone `sessionId`).
4. **Equal timestamps are kept.** The server neither rejects nor dedupes points with the same `recorded_at`; T088's rebuild takes `DISTINCT ON (session, recorded_at)`, lowest `sequence_number` (D-132 point 6).
5. **Server-owned.** `recorded_by` is the user who creates the session; `derived` is false on every pushed event and only T091 sets it.
6. **Session and observation.** The observation must be one the user may write (own, or any for an admin: `observations_for`, as D-107 keeps writes own-only), alive, in the same project, `source = focal_follow`, with the same taxon and the same visit (or both without one). Checked on create and when the session's observation or taxon changes, so a later correction of the observation does not refuse an end time. `project` and `survey_visit` cannot change.
7. **Writes** to a session's points and events are for its creator or an admin, in a project they are a member of; deleting a session or an event needs membership too. New points and events on a deleted session or in a deleted project are refused. A resent point id is skipped, but a new point with a `sequence_number` its session already uses rejects the batch: `ON CONFLICT DO NOTHING` alone would drop it behind an `applied` (track points still do that). An event cannot end before it occurred (`traj_event_times_ok`, migration `0002`; not in the ticket's models). Deleting a session soft-deletes only the session: its points and events stay.
8. **Locking (T042).** Every push of a session, point batch or event locks the session's visit row and calls `ensure_unlocked`, also in the guard, so a stale change is `visit_locked` and not a conflict. A session with no visit is never locked.
9. **Admin.** A session page opens read-only for a locked visit; otherwise only `individual_label`, `lost_sight` and `notes` are editable. No add, and no soft delete or restore actions. The map draws the positions, their line and the events with a place; events are a read-only inline.
10. **Not built:** REST viewsets, an export dataset and a `geo` view (no criterion asks; push is the write path).
11. **Phone.** Drift schema 24 adds the three tables; only pull writes them. All three have `createdAt`. The session also has `createdById`,
   filled from `recorded_by` (the developer's choice, replacing the ticket's "no `recordedBy`: it is the current user", which pulled
   follows of other members make untrue); points and events belong to their session, so they carry no creator. Left for T090: queue
   writes, rejecting queued focal-follow changes when a pulled visit is locked, dropping them with a discarded visit or observation, and
   their sync error labels.
12. **Known limit, for T090.** The observation link is checked only from the session's side. Deleting the observation, or changing its
   source, leaves the session live and open to new points and events. Settle it when the phone starts creating follows.

## D-134 · MobilityDB and trajectory tables (T088)
2026-12-03 · accepted · T088; affects T091–T094, T096 · *builds on D-016, D-017, D-132, D-133*
1. **The extension needs a superuser.** `mobilitydb.control` is not `trusted`, so `django_app` cannot create it (run in a database with neither extension: `CREATE EXTENSION mobilitydb CASCADE` was refused already at `postgis`). A fresh volume gets it from `infrastructure/db-init/03-mobilitydb.sh`, an older one from `scripts/enable-mobilitydb.fish` (run it before `migrate`). Migration `mobility/0003` keeps `CREATE EXTENSION IF NOT EXISTS mobilitydb CASCADE`, which then does nothing, behind a guard that names the script. Fresh-volume init and `migrate` on the empty database were run in a throwaway container.
2. **`command:` arguments (VERIFY).** MobilityDB 1.3.0 in this image did **not** require them (D-132.5, run). The image's docs (Docker Hub and `MobilityDB-docker`, read 2026-12-03) mention neither; the [v1.3.0 README](https://github.com/MobilityDB/MobilityDB/blob/v1.3.0/README.md) says a source install "should" set both, and that without the preload the library may fail to load. The `db` service sets `shared_preload_libraries=postgis-3` and `max_locks_per_transaction=128` anyway, as hardening (the developer's choice). Both took effect on the existing volume.
3. **Tables.** `visit_route_trajectory` and `focal_follow_trajectory` in `public` (D-132 option B: no `mobility` schema), plain SQL with unmanaged models for the scalar columns, FKs `ON DELETE CASCADE`, GiST on `trip`. Two values each (the developer's choice): `trip`, one linear sequence, and `trip_gaps`, split where two positions are more than `gps_gap_s` apart. T092/T093 serialise `trip_gaps`, which gives one MF-JSON shape. No `geo` view and no grant to `pygeoapi_ro`.
4. **Rebuild.** `rebuild_visit_route_trajectory(uuid)` and `rebuild_focal_follow_trajectory(uuid)` delete the row and insert it again, so a deleted parent, or one with fewer than two usable positions, has no row. Both filter as `walked_distance_m` does (accuracy at most twice the project protocol's warning value; a focal follow uses its project's) and keep, of equal `recorded_at`, the lowest `sequence_number` (D-132.6, D-133.4). `point_count` is what went in; `numInstants(trip)` can be lower.
5. **When.** `on_commit` after a track-point batch, a focal-follow point batch and a pushed session delete (`apps/mobility/trajectories.py`, a leaf module). The callback logs and never fails the push. There is no hook for a deleted visit: nothing soft-deletes one (no push delete, and the visit admin has no delete action). `manage.py rebuild_trajectories [--project | --visit | --session]` builds the rest, and is needed after a change of `gps_gap_s` or `gps_accuracy_warning_m`.
6. **The trip can be shorter than the points.** The constructor also drops instants within about 1e-6 degrees (about 0.1 m) of the straight line, not only exact repeats. On the dev data `length(trip::tgeogpoint)` is up to 5.89 m under the length of the same points (15 of 235 visits by 1 m or more; slow or standing observers), and 7 of 205 finished visits differ from `distance_walked_m` by 1 to 4 m. `distance_walked_m` stays the walked distance. This narrows D-132.3: "length equals PostGIS exactly" held on simulated points, where nothing is dropped. T093 and T096 must expect it.
7. **Backup and restore.** `scripts/backup.sh`, then `pg_restore` into a scratch database as the superuser (as `restore.sh` does): same extension version (1.3.0), same row and point counts, indexes and functions. The focal-follow values were identical, but **11 of 235 visit trips were not**: `pg_dump` writes text, MobilityDB 1.3.0 normalises again on input, and that dropped 15 more of 34,932 instants (length changed by at most 0.26 m; start and end kept). A plain `trip::text::tgeompoint` does the same. After a rebuild in the restored database the checksums of `trip` and `trip_gaps` equalled the source's. So `restore.sh` **runs `rebuild_trajectories` as its last step** (the developer's choice); it skips a backup from before T088 and only warns on a failure (docs/setup/backup.md). The new step was run on its own; the full wipe-and-restore with `restore.sh` was not run.
8. **Known limit (reasoned, not tested).** Two rebuilds of one parent at the same time can end in a unique violation for the second, which is logged and can leave the row without the newest points. One phone pushes one batch at a time; the command repairs it.

## D-135 · App focal-follow session (T090): one GPS stream, GPS or Tap, a Log event sheet, Undo with positions held until the follow ends
2026-12-03 · accepted · T090; affects T091, T094 · *builds on D-060, D-087, D-104, D-133*
1. **Start.** "Focal follow" on project home and "Follow" on the active visit. The `focal_follow` observation (count 1) and the session are created in one transaction at the **first position** (the first usable fix in GPS mode, the first tap in Tap mode), so an observation never lacks a place. Before that there is only a pending follow, dropped when the screen is left.
2. **GPS (D-087).** During the follow's visit it reuses the tracker's fixes at the visit's interval, not the ticket's 1–2 s (developer's choice); otherwise it runs its own 1 s stream. No follow starts off a visit during a route recording, or anywhere else while a visit runs; a route recording and a visit start are refused while a follow is open; the project map and the geometry capture read the follow's fixes while it owns the stream. GPS stays on in Tap mode for the dot and the accuracy banner, but is stored only in GPS mode. A paused visit shows a message and refuses a GPS start.
3. **Modes: GPS and Tap only.** The ticket's **Mixed** was removed after the phone test (developer): the observer's and the butterfly's positions in one path zigzag it, its length and the server trajectory. The mode can be switched during a follow. `position_method` is worked out from the recorded points (one kind, or `mixed` for both).
4. **Screen** (developer, after the phone test). One "Log event" button opens a sheet of large tiles instead of the ticket's button row; the time and place are taken when it is pressed. A slim status bar, the mode as a menu on the map, the offline tiles button, and the map takes the rest of the screen, also on the summary.
5. **Undo** (developer's request) takes back the latest event, rest end or tapped position, worked out from the stored rows, so it survives a restart; the first position stays. The server has no delete for a point, so `SyncRepository.nextBatch` **holds the point batches of a session that has not ended**, and `removeBatchRow` takes a tap out of the unsent batch. Events are sent as usual.
6. **What ends a follow.** Stop; Lost sight; **finishing or cancelling its visit** (developer), in the same transaction, so a follow cannot stay open on a locked visit; a cancel in a closed project and a lock learned meanwhile end it on this phone only. `addPoints` refuses an ended session.
7. **The open follow** is the user's own session with no `ended_at` **that this phone is recording**: its id is in `SharedPreferences` (`PhoneFollows`), added at the start and removed at the end. Pull brings back rows that look open: another phone's running follow, or one whose end never reached the server. Without this the phone would resume them. No schema change.
8. **The observation (settles D-133.12).** Deleting it deletes the session; points and events of a never-sent session are dropped. The summary has "Delete follow" for this. A new species on the phone is also written to the session, as a second queue item after the observation's, neither merged into an earlier one, because the server checks they match. The phone cannot change the source.
9. **Sync.** A pulled locked visit rejects queued follow changes; discarding a never-sent visit, observation or session drops what hangs on it. A plant record named by an event cannot be deleted, and dropping an unsent one clears the event's link, in the row and in the queued payload.
10. **Known limits.** Buffered GPS positions are lost on a kill. An ended follow's summary cannot be reopened (T094). A synced plant record named by an event cannot be deleted on the phone once the follow ended. A species corrected **in admin** leaves the session's species (D-133.6, read-only there). A visit finished on another phone does not end a follow here.
11. **Checked on the phone** (SM-S921B, 2026-12-03): Tap and GPS off a visit, a follow during a visit, all events, Undo, Delete, resume after a force stop, Finish ending the follow, a species change, sync, and `visit_locked` rejection. Not tried there: cancel with a running follow, a closed project, the cross-project block, the plant walk during a follow, and the review fixes for a paused visit, another phone's follow and ended-follow positions.

## D-136 · MF API collections (T092): admin only, static features, Features Core parameter rules, `trip_gaps`
2026-12-03 · accepted · T092; affects T093–T095 · *builds on D-010, D-080, D-131, D-132, D-134, D-135*
1. **Option B only.** The app `apps.mfapi` (no models, no migrations) under `/api/v1/mf/`: landing page, `conformance`, `collections`, `collections/{id}`, `items`, `items/{mFeatureId}`. JSON only. The AIST fork and `/ogc-mf/` are not built (D-131.4). nginx is unchanged: `/api/` already goes to Django.
2. **Admin only** (the developer's decision, 2026-12-03), as `/ogc` (D-010): Basic, JWT or personal token, then `IsAdminGroup`. Django checks each request, so nginx's 60 s auth cache (D-080) does not apply. Basic shares `/ogc`'s failed-login counter.
3. **Conformance:** `ogcapi-common-1` `core`, `ogcapi-common-2` `collections`, `ogcapi-features-1` `core`. No Moving Features class (D-131.2), no `geojson` (items are `application/json` with a null geometry), no `oas30` (not checked). No executable test was run against these claims; that is T095.
4. **Parameters follow Features Core 1.0.1** because that class is claimed (the developer's choice over dropping the claim): an undeclared query parameter is 400 on every endpoint (so is `f` or `format`); `bbox` takes 4 or 6 numbers (heights ignored) and west > east crosses the antimeridian; a `limit` above 10000 is read as 10000; `datetime` open ends are `..` or empty, and an offset or `Z` is required. T093 must declare each parameter it adds.
5. **Which rows.** A live parent (`deleted_at IS NULL`) in a live project that has a trajectory row. `observer-routes` includes visits of every status, cancelled ones too, with `status` as a property. A focal follow whose observation was soft-deleted but whose session was not is still served (D-133.12).
6. **`trip_gaps`** (D-134.3) gives each feature's `bbox` and `time`, the collection extent and the filters. `bbox` = the path touches the box at some time (`eIntersects`); `datetime` = the span from the first to the last position overlaps the window, so a window inside a gap still matches. Both select and never clip. No index pre-filter: the GiST index is on `trip`, and the data is small.
7. **Features** are static (D-131.7): `geometry: null`, `bbox`, `time`, `self` and `collection` links. Properties, `focal-follows`: `project_id`, `survey_visit_id`, `observation_id`, `taxon_id`, `taxon`, `individual_label`, `position_method`, `lost_sight`, `started_at`, `ended_at`, `point_count`. `observer-routes`: `project_id`, `transect_id`, `transect_code`, `transect_name`, `survey_method`, `status`, `started_at`, `ended_at`, `distance_walked_m`, `point_count`. No observer, no notes. `started_at`/`ended_at` are the parent's, `time` is that of the positions used, so they differ.
8. **`updateFrequency`:** 5000 ms for `observer-routes` (the protocol's default `gps_interval_s`; a project can set another, and a visit with the battery saver on records every `gps_interval_battery_saver_s`, 15 s by default). **Left out for `focal-follows`** (the developer's choice): a follow during a visit uses the visit's interval, off a visit 1 s, and tapped positions are irregular (D-135).
9. **Collection extent** is computed on each request and left out for an empty collection (a box of nulls is not allowed).
10. **Paging** by `limit` and `offset`, ordered by `started_at`, then `id`, with `next` and `prev` links that keep the other parameters.

## D-137 · Derived trajectory events (T091): `resting` from `stops()`, `habitat_change` from `atGeometry`, written by the server in the follow's rebuild
2026-12-07 · accepted · T091; affects T093, T094, T096 · *builds on D-104, D-132, D-133, D-134, D-135*
1. **Scope and trigger.** Focal follows only; visit routes get no events. `apps/mobility/derived_events.py` runs inside `trajectories.rebuild_session`, so the push's `on_commit` callback and `rebuild_trajectories` derive them. No migration. The pull takes them to the phone, which already keeps derived events out of Undo and the summary.
2. **Stop rule** (the developer's decision, 2026-12-07; replaces the ticket's "below 0.2 m/s for 10 s"): `stops(trip_gaps::tgeogpoint, 15, interval '30 seconds')` (D-132.4). One `resting` per stretch, with `ended_at`; the place is where the stretch begins. 15 m and 30 s are heuristic, not validated against real behaviour.
3. **Habitat rule.** The project's live habitat features that are polygons, clipped with `atGeometry`. Walking the stays in time order, entering a polygon is an event unless the follow is already in that habitat type, whatever other types overlap it; being inside at the first position is not an entry. A type is left once the follow is seen outside all of its polygons, so the same type after open ground or after another type is a new entry, and adjacent or overlapping polygons of one type are not. **A GPS gap does not leave it**: lost inside A and found inside A is no event. Times within 1 ms count as the same, also against the start of the follow. `notes` = `Entered <name_en> (habitat feature <uuid>)`; there is no foreign key to the feature.
4. **VERIFY, MobilityDB 1.3.0** (run in psql). A stop is a `tgeogpoint` sequence, so `startValue(s)` is a `geography`; `startValue(s::tgeompoint)` is a 4326 `geometry`, which is used. `stops()` returns NULL when there is none. `atGeometry` of a `tgeompoint` returns a `tgeompoint` that `sequences()` accepts, also when it is one instant (a touched corner, an instant piece of the trip), and NULL outside.
5. **Rebuild.** The session row is locked `FOR NO KEY UPDATE`: a full lock could deadlock with an event push, which holds the visit and then needs the session for its foreign key (reasoned, not reproduced). The live derived events are compared with the new set by `(event_type, occurred_at, ended_at, notes)`. Equal: nothing is written. Different: all are soft-deleted and the new set is created (synced rows are never hard-deleted), without a user, history reason `derived from the trajectory (T091)`. Recorded events are never touched. A follow with no trajectory ends with no derived event, so deleting a session now soft-deletes its derived events too (narrows D-133.7). A follow of a locked visit is left as it is. No `ensure_project_open` (server writes, D-104).
6. **Pushes cannot change one.** An update or delete of a derived event is refused with `{"derived": [...]}`, also with a stale `base_version` (no conflict). A researcher gets `permission_denied` first, because a derived event has no `created_by`; only an admin reaches the message.
7. **Criterion 4** (events as MF temporal properties) is deferred to T093 (the developer's decision), which serves them as the `behaviour` property. A recorded and a derived `resting` can cover the same time; `derived` tells them apart.
8. **Measured.** Planted case (a script in a rolled-back transaction; 201 positions at 1 s, A → B → open → A, 60 s standstill from 50 s to 110 s with up to 3 m of jitter): `resting` 50 s to 111 s, entries into B (30 s) and A (170 s), nothing at the start or between two adjacent A polygons; a second rebuild wrote nothing; a case with two GPS gaps gave only the one real entry, one with two B polygons and a second A inside a large A gave A, B, B, and a start 1 mm outside a polygon gave nothing. Real follows (5 with a trajectory, one on a locked visit): **0 `resting`** and 1 `habitat_change` (a tapped follow, 6.3 s after the start). A second tapped follow had one 0.6 ms after its start (first position 6 mm outside the polygon); the 1 ms rule, added after review, removed it. They are short (at most 105 s of positions, few of them), so they say little about the stop thresholds. Then the developer recorded a GPS follow on the phone (162 s, 124 positions used, off a visit) and synced it: the push derived one `resting` of 112 s and **three entries into the same polygon within 15 s** (34, 45 and 49 s after the start), the edge jitter of point 9 seen on real data. The developer checked the events on the map and accepted them.
9. **Known limits.** In `rebuild_trajectories`, a failed derivation also rolls back that follow's trajectory rebuild (one transaction per follow; the error is printed). A new or edited habitat polygon does not change existing follows until `rebuild_trajectories --project <uuid>`; a follow of a locked visit keeps its old events (unlock, then run it). Leaving a polygon that lies inside one of another type gives no entry back into the outer one. The 1 ms start rule only covers a position practically on the edge: a slow follow that starts a few centimetres outside gets an entry. GPS jitter along a polygon edge can give repeated entries. Tap follows are the butterfly's positions and GPS follows the observer's (D-131.9), so a stop means different things; in Tap mode two close taps 30 s or more apart (but within `gps_gap_s`) are a stop.

## D-138 · MF temporal geometry and properties (T093): `asMFJSON` per `trip_gaps` sequence, four properties, `datetime` selects and `subTrajectory` cuts
2026-12-07 · accepted · T093; affects T094, T095 · *builds on D-131, D-134, D-136, D-137*
1. **Endpoints.** `items/{id}/tgsequence`, `tproperties`, `tproperties/{name}` in `apps.mfapi`, same rules as D-136 (admins, an undeclared parameter is 400, JSON only). Unknown feature or property: 404. Every feature links `tgsequence` and `tproperties`. No models or migrations.
2. **Track.** `asMFJSON(s, 0, 0, 7)` for each sequence `s` of `trip_gaps` (7 decimals are about 1 cm), reshaped (D-131.6). Real output of 1.3.0: `{"type":"MovingPoint","crs":{"type":"Name","properties":{"name":"EPSG:4326"}},"coordinates":[[19.83008,45.15205],[19.83048,45.1523]],"datetimes":["2026-12-02T15:43:38.311416+00","2026-12-02T15:44:53.311416+00"],"lower_inc":true,"upper_inc":true,"interpolation":"Linear"}`. The times follow the session's `TimeZone` (`+01` under Europe/Belgrade), so Python parses each and writes it with `Z`. `lower_inc`, `upper_inc` and `crs` are dropped and **`trs` is not sent**: the defaults are CRS84 and ISO 8601, and this avoids `EPSG:4326`'s axis-order question.
3. **Ids and one-instant sequences.** `<feature id>-<n>`, `n` the sequence's 1-based number in `trip_gaps`, counted before any filter. A sequence of one instant is left out (the schema wants two coordinates, D-131.8) and the others keep their `n`. The dev data has one such sequence in each collection. `accuracy_m` and `method` leave it out too; `leaf` can still give its position.
4. **Parameters.** `datetime` selects sequences whose span overlaps the window and never cuts. `subTrajectory=true` (`subTemporalValue=true` on a property) cuts with `atTime` and needs both ends, start before end; the ends are interpolated. A window that only touches a sequence's end gives a one-instant piece, which is dropped. Booleans are exactly `true` or `false`. `leaf`: at most 100 strictly increasing instants (a longer list does not fit in a request line: nginx answered 414 at 400, and gunicorn's default limit is 4094 characters; 100 instants with fractions and offsets, all percent-encoded, can still pass it), `valueAtTimestamp` each, instants outside or in a gap left out, one `Discrete` MovingPoint `<feature id>-leaf` (or an empty list); not with `datetime` or `subTrajectory=true`. `limit`/`offset` count sequences.
5. **Properties** (names, types and which collection: docs/setup/ogc-access.md). `speed` is `speed(s::tgeogpoint)` per sequence: **raw and `Step`** (the developer's decision, 2026-12-07; the ticket said linear, but the derivative of a linear track is a step). MobilityDB 1.3.0 drops an instant that repeats the value, so `speed` can have fewer instants than the track (and the track itself fewer than the points, D-134.6). `accuracy_m` and `method` beyond the ticket's two are D-131.9 (agreed). They read the points with **a copy of the filter of `rebuild_focal_follow_trajectory`** (`queries.follow_points`): a change to that function must be copied there. A follow of tapped positions lists `accuracy_m` with an empty `valueSequence`. The copy reads the protocol's **current** accuracy threshold, so after a change of `gps_accuracy_warning_m` the two can disagree with the track until `rebuild_trajectories` is run.
6. **`behaviour`** (the developer's decision, 2026-12-07): the follow's live events, recorded and derived, **without `habitat_change`** (a place, not a behaviour). The value is the type of the event that began latest, held until the next. When that event has an `ended_at` and is over, an earlier event with an `ended_at` that is still running shows again, otherwise `none`; so a recorded and a derived `resting` that overlap read as one `resting` to the later end. The series runs from the first position to the last, and further where events lie outside them (an event can be logged before the first or after the last usable position). Gaps do not split it.
7. **Not built:** `bbox` on `tgsequence`; `subTrajectory` on `items`; any parameter on the property listing, so no `datetime`, `subTemporalValue` or paging (at most four entries); `leaf` on a property; `tgsequence/{id}/velocity|distance|acceleration`.
8. **Conformance** is unchanged (D-131.2): no Moving Features class, which also answers the ticket's "partial where applicable". The landing page and the docs describe the subset.
9. **Schema check** (a throwaway script, D-021; official `MF-JSON_Prism.schema.json`, `jsonschema` 4.26.0). All 243 features of the dev data (6 follows, 237 routes): 486 MovingFeatures built from the API's answers (whole and cut), 748 temporal primitive geometries (whole, cut and `leaf` with two instants), 535 ParametricValues with 535 property objects: **0 failures**. Three things the schema does by itself, which T095 has to know: (a) `interpolation` is `oneOf` [enum, `format: uri` string], so **unless `format` is checked every named interpolation fails**; the script asserted `uri` as "has a scheme". (b) `temporalProperties` has the draft-07 tuple form of `items`: only the first object is checked. (c) Property members are checked only under names matching `^S_`. For (b) and (c) the script validated every object against `parametricValues` and `measureType`/`textType` on its own.
10. **Offsets.** PostgreSQL refuses a UTC offset of 16 hours or more, which gave a 500 on every `datetime`, also on T092's `items`; it is now the usual 400 (found in review).
11. **Known limits.** A `leaf` answer with one instant is a valid API answer that fails the MF-JSON schema (two coordinates at least). `speed` at 1 s intervals mostly shows GPS error (D-131.9).

## D-139 · Trajectory display (T094): speed and gaps worked out on the phone, a `geo` view of raw positions, a React viewer for the MF API
2026-12-07 · accepted · T094; affects T095 · *builds on D-078, D-113, D-134, D-135, D-136, D-137, D-138*
1. **`geo.focal_follow_points`** (`mobility/0004`, collection `focal-follow-points`): the **raw** live positions of live follows in live projects, with `accuracy_m` and `method` to filter on, and no observer or notes (as D-136.7). This narrows D-133.10 (no `geo` view); the trajectory tables still have none (D-134.3).
2. **The detail screen** is the summary of an ended follow (the T090 route), reopened from the map. This settles that limit of D-135.10.
3. **The phone works the path out itself** from its own points (offline), with the server's filter (D-134.4), gaps at `gps_gap_s` (D-134.3) and the protocol's current values. So it can differ from the server's trajectory until `rebuild_trajectories` is run, and its speeds from the MF `speed` (D-134.6). The header's "Path length" is T090's and unchanged: every position in sequence order, **the jump across a gap included**.
4. **Speed colours:** below 0.5, 0.5–1.5, 1.5–3 and above 3 m/s; a speed on a limit counts as the faster band. In GPS mode it is the observer's speed, and over short steps mostly GPS error (D-131.9).
5. **Events:** the derived ones (`resting`, `habitat_change`) are shown as smaller grey markers; the header counts recorded events only.
6. **Time slider:** linear interpolation, "No position (gap)" inside a gap, local time with seconds, and **play/pause at 10× real time** (the developer's request; the handoff plan had no play button).
7. **Map layer "Focal follows":** every member's ended follows on the phone, one colour, broken at gaps, above the visit route; the filters do not apply, and it is not part of the camera fit. A follow with no line at all (every stretch one position) gets a pin, because the map is the only way back to an ended follow.
8. **Delete** is a trash icon in the summary's app bar (the developer's choice, replacing T090's button beside Done), with the same rule as before. A Delete button in the map popup was built and then removed by the developer.
9. **MF client:** `evaluation/mf-viewer/`, Vite + React + TypeScript + react-leaflet with exact pins (the developer's choice over a single HTML page with a Python proxy). Vite's proxy adds `OGC_AUTH`, from the shell or the folder's `.env`, so the token stays out of the browser; the server listens on `localhost` only.
10. **STINUUM (VERIFY, read 2026-12-07, not run):** no way to send an `Authorization` header was found and the server address is in a config file, so it cannot read this admin-only API without changing its code. Sources in the viewer's README.
11. **Known limits.** In a follow that has lines, a stretch of one position is not drawn, and one in the middle of the follow can practically not be hit with the slider. A follow that moved only a few metres can be covered by its observation's marker on the map. While playing, the app rebuilds the whole summary every 50 ms (not measured on a long follow).

## D-140 · Interoperability evaluation, Part 2 (T095): one client module for two EDR servers, CITE for EDR and STA level 1, OGC's MF schemas
2026-12-07 · accepted · T095; affects T097 · *builds on D-113, D-118, D-122, D-125, D-127, D-130, D-138, D-139*
Code: `backend/apps/mfapi/views.py` (`_feature`), `evaluation/interop/` (`part2_clients.py`, `part2-clients.ipynb`, `timing.py`, `QGIS-PART2.md`, `mf-schemas/`, `cite-edr/`, `cite-sta/`), `infrastructure/compose.yaml` (profile `test`). Results: `evaluation/interop/part2-results.md`.
1. **One module, imported by the notebook and the timing script.** `requests` only, no OGC client library (none was needed, and it keeps "the same code against FMI" literal). The CoverageJSON reader turns both of pygeoapi's shapes into one long table: a `CoverageCollection` with shared `parameters` and one PointSeries per Datastream (`SensorThingsEDR`), and a `Coverage` with regular `start/stop/num` axes (`xarray-edr`).
2. **No `f` on EDR queries; `Accept: application/vnd.cov+json`.** pygeoapi's CoverageJSON is `f=json` and FMI's `f=CoverageJSON`; each refuses the other's value with 400, and both honour the header. That is the one server difference the client had to absorb.
3. **FMI** (`ecmwf`, VERIFY of D-125.6 settled 2026-12-07): no key; parameters `temperature`, `humidity`, `windums`, `windvms`, `precipitation1h` (and four others), no units in the answer, 3-hourly steps; licence CC BY 4.0 per FMI's licence page. The point is the *Dry slope* transect's midpoint, from our own `transects` collection. The credential is never sent to FMI.
4. **CITE images** `ets-ogcapi-edr10:1.3-teamengine-6.0.0-RC2` and `ets-sta10:1.5-teamengine-6.0.0-RC2`, approved by the developer (CONVENTIONS A.4), as services `ets-edr` (port 8082) and `ets-sta` (8083) of the `test` profile. EDR runs against `pygeoapi-cite` with `noofcollections=20`; with `-1` it tests no query.
5. **STA suite: level 1 only, against `frost-cite`.** The suite's level 2 creates, changes and deletes entities and level 3 creates its own before filtering and deletes them all (read from the 1.5 jar), so `ics=1`. `frost` lists relative URLs in its service root (`serviceRootUrl` empty, D-118), which the suite refuses; `frost-cite` is the same image on the same database with `serviceRootUrl` set to itself, autodetect off, no schema or user updates, no MQTT. It has FROST's users, so an anonymous client gets 401 on a write (checked). The suite is STA 1.0; there is none for 1.1.
6. **MF validation against OGC's own schemas**: API – MF Part 1's OpenAPI YAML for each path (they `$ref` the MF-JSON 1.0 Prism schema), copied into `mf-schemas/` as on schemas.opengis.net, downloaded on first use. Two things were needed: format checking (`oneOf` a fixed string and a `format: uri` string matches twice otherwise; `rfc3986-validator`), counting apart the errors from OGC's `temporalPrimitiveValue.yaml`, whose `values` is a scalar while 22-003r3's examples use an array, and OpenAPI's `nullable: true` read as "or null". Found with it: our features' `"geometry": null` fails `movingFeature.yaml` (it refs `geometryGeoJSON.yaml`, no null); so **features no longer carry a `geometry` member** (the developer's decision, 2026-12-07; this changes D-136.7's `geometry: null`). Six dev-data features built by `_feature` then validate (part2-results.md finding 9).
7. **Pins**: `pandas`, `jsonschema`, `pyyaml` (approved by the developer) and `rfc3986-validator` (found needed afterwards, for point 6; approved 2026-12-07) in `evaluation/requirements.txt`, at the versions already installed as dependencies.
8. **Results so far** (part2-results.md): STA CITE level 1 6/0/16 (passed/failed/skipped); EDR CITE 37/3/4, the failures being pygeoapi's missing `output_formats` (the suite then crashes) and the suite checking a Features collection for EDR links; FMI `position` 200. pygeoapi's `xarray-edr` answers 500 for a `cube` that holds no cell centre (outside its file, or a small box between the forecast's 0.25° centres). QGIS 4.4.0 (developer's run): SensorThings provider pass from Locations; EDR plugin 1.1.0 (patched) pass on all five checks with two workarounds (times 2 h off, finding 10; step set by hand). Not changed: they are pygeoapi 0.24.0 behaviour, recorded for T097.
9. **Who runs what.** The token is the developer's (the admin-token rule), so the notebook through nginx, `timing.py` and QGIS are the developer's runs; the notebook's STA and EDR cells were pre-checked through a temporary proxy on the Compose network without nginx or auth, and its MF cells only on documents shaped like the views' answers.
10. **`weather-stations` keeps no temporal extent** (the developer's decision, 2026-12-07): a static range would stop working next year. The cost, seen in QGIS: its EDR plugin greys out the time fields for the collection, so `locations` and `area` ask for everything (the oldest 10000 values per Datastream, FROST's defaultTop). QGIS also showed (part2-results.md finding 10) that the plugin reads pygeoapi's zone-less grid times as local while the Temporal Controller is UTC, 2 h off in July; worked around in the console, not patched.

## D-141 · PostGIS against MobilityDB (T096): a write-up from T087 and the earlier trains benchmark, no new run
2026-12-07 · accepted · T096; affects T097 and the thesis' database chapter · *builds on D-132*
Results: [evaluation/results/postgis-vs-mobilitydb.md](../evaluation/results/postgis-vs-mobilitydb.md).
1. **No new benchmark** (the developer's decision). The earlier study `gis-standards-research` (commit `366f48e`, same image,
   MobilityDB 1.3.0) already compares MobilityDB, ordered points and LineStringM at 1× and 10×, with index and generator variants.
   T087 already ran the six queries on this project's visit routes. T096 cites both rather than repeating them.
2. **What carries over and what does not.** Code size, correctness, storage and the whole-trajectory results agree in both studies.
   The trains study's "MobilityDB is slowest on snapshot queries" does **not** carry over: a train trip has ~9,000 instants, a visit
   route ~150 (under 4 KB), and on visit routes MobilityDB also won the position-at-t query. Cite the trains for scale and indexes,
   T087 for butterfly numbers.
3. **Gaps, stated in the results file:** no rerun on `visit_route_trajectory` or focal follows, no scale 10 on butterfly data, no
   `EXPLAIN (ANALYZE, BUFFERS)` plan nodes, median of 5 (trains) against 10 (T087), different PostgreSQL settings between the parts.
4. **Storage on this project** (dev database, 2026-12-07): `trip` column 0.90 MB for 237 trips (34,957 instants) against 2.00 MB of
   geometry and `recorded_at` for 54,016 points. The first measured storage figure for the trips (ADR 0001 left it open).

## D-142 · Observation photos are shared in the project (T118)
2026-12-14 · accepted · T118, *amends D-107 (points 2 and 7)*
A member who taps another member's butterfly observation on the map sees its photos, read-only. Track points stay unshared.
1. **Pull:** `pull_photos` sends the caller's own photos in any state, plus every **uploaded** photo of the project, of plant records and observations, tombstones included (D-049). A pending one still stays off other
   phones (D-107 point 2). Sync brings rows only: the thumbnail is fetched when the popup first shows the photo and kept in `photo_cache/`, the full image when the viewer opens, not kept (T107).
2. **Read scope only.** `viewable_photos_for` is the live photos of live observations and plant records in `projects_for(user)`. `photos_for` and `observations_for` are not widened: they decide who may upload or add a
   photo, and push refuses another member's photo by `created_by`.
3. **Popup:** the main photo (`mainPhotoOf`: primary, else newest) large, any others as small pictures under it; a tap on any of them opens the viewer with `canEdit: false`. Small pictures instead of a swipe: all are
   visible at once and the dialog keeps no state. The cost is that opening the popup fetches every thumbnail of that observation. The user's own popup is unchanged.
4. **Drift schema 25** changes no table: `from24To25` deletes the `cursor:%` rows, as `from17To18` did, because the cursor is already past photos uploaded before.
**Checked by hand** (`tmp/observation-photos/verify.py`, dev database, rolled back): a member gets the row, thumbnail and content; a non-member 404; the three upload steps 404 and a pushed update or delete is rejected for
another member; a pending photo is not sent; a deleted one arrives as a tombstone.
