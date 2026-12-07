# Conventions

Shared decisions every ticket refers to ("Part A" in the tickets). Copied from GitHub issue #1, which stays the source of truth: if they differ, the issue wins, so update this file to match.

## A.1 Feature list v4 (what these tickets cover)

- **Phase 1 (thesis Part 1):** F1–F4, F6–F37 (except F5), F39–F41, F43–F46, F61 (P1 part), F62–F64, F66–F68, F71–F74, F77–F80, F87.
- **Phase 2 (thesis Part 2):** F47–F53, F55–F60, F61 (P2 part), F69, F70, F89, F90.
- **Removed (no tickets):** F5, F38, F42, F54, F65, F75, F76, F81, F82, F83, F84, F85, F86, F88.
- **Reinstated after v4:** F51 (MQTT), 2026-11-25, Phase 2 (T115, D-117). FROST has MQTT on from T077. From T115 (D-123) project members subscribe through nginx `/mqtt`, read-only; port 1883 stays inside the Compose network.
- **Added after v4:** F90 (walk forecast: a real ECMWF weather forecast published over EDR, and an hourly walk-forecast strip on the phone judged against the protocol), 2026-12-01, Phase 2 (T117, D-125).
- **v4 changes:** two roles (F2, F62); admins create projects and add members (F3); validation, conflicts, exports and pygeoapi are admin-only; lock/unlock lives in Django admin and the API enforces it (F13, F66); MobilityDB is the Phase 2 target (F57 Must; F70 becomes a research and design spike, with plain PostGIS as the fallback); F89 [PROPOSED] adds a Phase 2 study per standard; the laptop is the only server, reached over **Tailscale**.

## A.2 Roles (F2)

| Group | App | Django admin | Data scope |
|---|---|---|---|
| `researcher` | yes | **no** (`is_staff = False`) | projects where they are a member; in the app, only their own visits and observations |
| `admin` | yes (same as researcher) | yes, all models | all projects; only admins validate, resolve conflicts, lock/unlock, export, and use pygeoapi |

There is no custom permission framework. The `admin` group holds all model permissions, granted from `post_migrate` at the end of every `migrate` (T013, T109). DRF permission classes check either project membership or admin-group membership.

## A.3 Runtime layout (all on your CachyOS laptop)

```
Phone (Flutter, Android) ──HTTPS──► Tailscale (tailscale serve, https://<laptop>.<tailnet>.ts.net)
                                         │
                                         ▼
                                   nginx :8080 ─┬─ /api/*, /admin/*  → django (gunicorn) :8000
                                                ├─ /static/*         → collected static files
                                                ├─ /manual/*         → the user manuals, plain files from docs/manual (no login)
                                                ├─ /ogc/*            → pygeoapi :5000 (auth_request → django /api/v1/auth/verify)
                                                ├─ /sta/* (Phase 2)  → FROST :8080 (auth_request, admin-only; nginx sends FROST's admin user)
                                                └─ /mqtt (Phase 2)   → FROST :9876, MQTT over WebSocket (auth_request → django /api/v1/auth/mqtt-verify, project members)
django ──► PostgreSQL 17 + PostGIS 3.5 (+ MobilityDB 1.3 in Phase 2)   [image: mobilitydb/mobilitydb]
django ──► MinIO (S3 API) via django-storages; the phone never talks to MinIO directly
QGIS / R / Python on the laptop ──► http://localhost:8080/ogc/  (admin token or Basic auth)
sensor-sim (Phase 2, compose profile `live`) ──► django :8000 /api/v1/stations (admin token), FROST :8080 (inside the Compose network, FROST user with create)
```

- **Tailscale** is a free personal plan (6 users, unlimited devices; no traffic cap documented). It needs the Tailscale app on the phone and "HTTPS certificates" enabled once in the admin console. Command: `sudo tailscale serve --bg https / http://localhost:8080` (check the `--bg` flag in your installed version: VERIFY).
- **USB fallback for demos:** `adb reverse tcp:8080 tcp:8080`, then the app uses `http://localhost:8080`. The dev flavour allows cleartext only to `localhost`.
- **MinIO risk:** the MinIO community edition stopped publishing Docker images in October 2025, went into maintenance mode, and its repository was archived in April 2026. The tickets **pin the last official image** (exact tag: VERIFY). This is acceptable for a laptop that only your own Tailscale devices can reach. Because django-storages talks plain S3, swapping in another S3-compatible store (Garage, SeaweedFS, or a Chainguard MinIO build) is a settings change only. Note it in the thesis as a known limitation.

## A.4 Version pins (all VERIFY at T002/T003; pin exact versions in lock files)

| Component | Target | Note |
|---|---|---|
| Python | 3.12 | also the sensor simulator's image, `python:3.12-slim-bookworm` (T079) |
| Django | 5.2 LTS | LTS until April 2028; safer than 6.x for a thesis |
| djangorestframework | 3.16.x | VERIFY Django 5.2 support |
| djangorestframework-simplejwt | 5.5.x | uses the `token_blacklist` app for logout |
| drf-spectacular | 0.28.x | VERIFY |
| django-simple-history | 3.8+ | VERIFY Django 5.2 support |
| django-import-export | 4.4.1 | CSV import/export of catalogues (T023); approved for T023 |
| django-storages[s3] + boto3 | 1.14.x | |
| psycopg | 3.2.x | |
| requests | 2.34.x | GBIF calls of the seed commands (T024); approved for T024. The sensor simulator pins the same version (T079) |
| numpy (P2) | 2.5.5 (exact) | the sensor simulator's series (`simulator/`, T079, D-120); approved for T079. Its random streams are not promised across versions, so an upgrade changes the values. Also the backend's forecast file (T117, D-130) |
| xarray (P2) | 2026.9.0 (exact) | the sensor simulator's grid export (T083, D-127); approved for T083. Brings `pandas`. pygeoapi's image reads the file with its own 2024.2.0. Also the backend's forecast file (T117, D-130; approved for T117) |
| netCDF4 (P2) | 1.7.5.1.post1 (exact) | the same; brings `cftime` and `certifi`. pygeoapi's image has 1.6.5. Also the backend (T117) |
| cfgrib (P2) | 0.9.15.1 (exact) | reads the ECMWF GRIB forecast through xarray in the django image (T117, D-130); approved for T117 |
| eccodes (P2) | 2.50.1 (exact) | the ecCodes bindings cfgrib uses; the binary library comes as wheels (`eccodeslib`, `eckitlib`, unpinned), no apt package; approved for T117 |
| Pillow | 12.3.0 | thumbnails of uploaded photos (T049); approved for T049 |
| pygeoapi | 0.24.x | 0.24.0 released mid-2026 |
| OGC CITE suite (test profile only) | `ogccite/ets-ogcapi-features10:1.8-teamengine-5.7` | OGC API – Features 1.0 conformance run (T070, D-113); newest stable tag, 1.9 is a release candidate |
| OGC CITE suites, Part 2 (test profile only) | `ogccite/ets-ogcapi-edr10:1.3-teamengine-6.0.0-RC2`, `ogccite/ets-sta10:1.5-teamengine-6.0.0-RC2` | EDR 1.0 and SensorThings 1.0 conformance runs (T095, D-140); the newest tag of each, approved by the developer |
| PostgreSQL / PostGIS / MobilityDB | 17 / 3.5 / 1.3 | image `mobilitydb/mobilitydb:17-3.5-1.3` (built on `postgis/postgis`) |
| FROST-Server (P2) | 2.8.2 | image `fraunhoferiosb/frost-server:2.8.2` (HTTP and MQTT in one); approved for T077 (D-117, D-118) |
| eclipse-mosquitto (manual test only) | `eclipse-mosquitto:2.1.4-alpine` | throwaway MQTT client of the checks in `docs/setup/mqtt.md`, not part of the stack; approved for T115 |
| Flutter | current stable | VERIFY |
| drift / drift_flutter | 2.x | |
| flutter_map + latlong2 | 8.3.2 / 0.9.1 | transect map (T033); approved for T033. latlong2 stepped down from 0.10.1 in T059 because flutter_map_marker_cluster 8.2.2 requires `^0.9.1` (D-081); go back to 0.10 when the cluster package allows it |
| flutter_map_marker_cluster | 8.2.2 (exact) | clustered observation markers on the project map (T059); approved for T059. Brings flutter_map_marker_popup, animated_stack_widget, provider and nested as transitive packages; the app does not use `provider` |
| flutter_map_mbtiles | 1.1.0 (exact) | offline MBTiles basemap (T060, D-102); approved for T060. Brings `mbtiles` 0.5.0 as a transitive package. `mbtiles` 0.5.1 needs latlong2 ^0.10, so 1.1.0 is the last release that works with latlong2 0.9.1 (see the row above); do not add `mbtiles` as a direct dependency |
| geolocator | latest | Android foreground service via `foregroundNotificationConfig` (VERIFY API) |
| flutter_riverpod, go_router, dio, uuid, flutter_secure_storage, image_picker, flutter_image_compress, crypto | latest | |
| connectivity_plus | latest | network-change trigger of the sync runner (T030); approved for T030 |
| permission_handler | 13.0.2 | notification permission and the battery-optimisation dialog of GPS tracking (T037); approved for T037 |
| Android build: AGP / Gradle / compileSdk | 9.2.1 / 9.4.1 / 37 | raised in T037 for permission_handler_android 14 (needs compileSdk 37); `compileSdk` is set in `app/build.gradle.kts`, not taken from Flutter (36) |
| wakelock_plus | 1.8.0 | keep-screen-on toggle of the active visit screen (T039); approved for T039. 1.8.1+ needs `dbus ^0.8`, which conflicts with `geolocator_linux` (`dbus ^0.7`) |
| battery_plus | 7.1.2 | battery level for the automatic battery saver of GPS tracking (T038); approved for T038. Newest version; it resolves next to `geolocator_linux` (`upower 0.7.0`, `dbus 0.7.15`), so no step down was needed |
| flutter_compass | 0.8.1 (exact) | the phone's heading for the flight direction dial's "you face" line (T046, D-082); approved for T046. Reads the magnetometer, needs no permission; the heading is only meaningful with the phone held flat |
| timezone | 0.11.2 (exact) | IANA zone database for rule W07 (T104); approved for T104. Full database, about 440 KB |
| fl_chart | ^1.3.0 | weekly phenology bar chart (T062); approved for T062 |
| mqtt_client (P2) | 10.14.0 (exact) | the phone's MQTT client over a WebSocket (T115, D-124); approved for T115. Brings `event_bus` as a transitive package |
| flutter_local_notifications (P2) | 23.0.4 (exact) | the survey-condition notification during a visit (T115, D-124); approved for T115. Needs `compileSdk` 37 and core library desugaring (next row) |
| desugar_jdk_libs (P2) | 2.1.4 (exact) | `coreLibraryDesugaring` in `app/build.gradle.kts`, required by flutter_local_notifications; approved for T115. The version the plugin builds with |

## A.5 Database conventions (apply to every table ticket)

1. **One database `butterfly`.** Django owns schema `public`. Read-only views for pygeoapi live in schema `geo` and are created by Django migrations (`RunSQL`). Role `pygeoapi_ro` has `USAGE` on `geo` and `SELECT` on its views only. FROST (Phase 2) gets its own database, `frost`.
2. **Explicit table names.** Every model sets `db_table` to a singular snake_case name (`survey_visit`, not `surveys_surveyvisit`). Views and exports then read cleanly.
3. **UUID primary keys** for everything created on the phone. The client generates UUID v4, and the server never re-keys a record. Catalogue tables also use UUIDs so they can be referenced offline.
4. **Geometry:** `geometry(<Type>, 4326)` with a GiST index. Distances in metres use a `::geography` cast. Lines and polygons on the phone are stored as GeoJSON text.
5. **Enums:** Django `TextChoices` with a `CheckConstraint`, giving `varchar` + `CHECK (col IN (...))`, **not** native PostgreSQL `ENUM`. *Django limitation:* the ORM has no native enum type, and changing PostgreSQL enum values would need hand-written migrations. A CHECK constraint is regenerated by `makemigrations` when the choices change.
6. **Sync columns** on every table the phone writes or reads (the `SyncableModel` from T005):

| Column | Type | Meaning |
|---|---|---|
| `id` | uuid PK | client-generated |
| `server_version` | bigint not null | set by a DB trigger from the global sequence `sync_version_seq` on every insert/update; the pull cursor |
| `created_at` | timestamptz | when the record was created (on the phone, if created offline) |
| `updated_at` | timestamptz | last server-side save |
| `deleted_at` | timestamptz null | soft delete (tombstone), so deletions reach other devices on pull |
| `created_by_id`, `updated_by_id` | uuid FK → `app_user` | |

7. **Audit:** django-simple-history on all business tables except `survey_track_point` (high volume, append-only). History tables live in `public` next to their models.
8. **Times:** stored as `timestamptz` (UTC) on the server. The app stores UTC and displays local time. Exports include the offset (ISO 8601).

## A.6 Drift (SQLite) conventions

- **Same column names as the server, in camelCase in Dart.** Drift maps them to snake_case SQL by default, so SQLite column names match the server.
- **Primary key** is `TextColumn id` holding the UUID string. Set `primaryKey => {id}`.
- **Geometry** is a `TextColumn` holding a GeoJSON geometry (`geometry_geojson`). Points also get `lat`/`lon` `RealColumn`s for fast map and bbox filtering without parsing JSON.
- **Dates:** `DateTimeColumn`. Set `store_date_time_values_as_text: true` in `build.yaml`, so values are ISO-8601 strings that are readable in exports and debugging.
- **Local-only sync columns** on every synced table:
  - `serverVersion` (`IntColumn`, nullable until first push)
  - `syncStatus` (`textEnum<SyncStatus>`: `synced`, `pending`, `conflict`, `rejected`)
  - `deletedAt` (nullable)
- **Arrays** (e.g. `behaviour`) are stored as JSON text.
- **Read-only reference tables** (catalogues, transects) are only ever written by pull. The app never enqueues changes for them.

## A.7 API conventions

- **Paths:** base path `/api/v1/`. JSON only. OpenAPI via drf-spectacular at `/api/v1/schema/`, with Swagger UI at `/api/v1/docs/`.
- **Auth:** `Authorization: Bearer <JWT access>`. Access tokens last 15 min and refresh tokens 30 days, with rotation and blacklist on.
- **Errors:** a consistent body, `{"code": "...", "detail": "...", "fields": {...}}`.
- **Sync is the main write path.** The app writes through `POST /api/v1/sync/push`. The outline's REST endpoints (`POST /survey-visits`, etc.) exist as normal DRF viewsets for testing and docs, but share the same service-layer functions, so the rules live in one place.

## A.8 Labels and milestones

**Milestones:** `Phase 1 – Thesis Part 1`, `Phase 2 – Thesis Part 2`.

**Labels:**
- type: `epic`, `backend`, `mobile`, `admin`, `database`, `sync`, `ogc`, `infra`, `research`, `evaluation`, `docs`, `security`
- priority: `must`, `should`, `could`
- `p2-compat`: the ticket contains a note on keeping the Phase 1 design compatible with Phase 2

