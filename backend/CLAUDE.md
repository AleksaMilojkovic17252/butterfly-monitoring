# backend/CLAUDE.md

Django 5.2 + GeoDjango, DRF, PostGIS. Rules for the whole repo are in the root
[CLAUDE.md](../CLAUDE.md); database and API rules in full are in
[docs/CONVENTIONS.md](../docs/CONVENTIONS.md) A.5 and A.7.

## Commands

Everything runs inside the `django` container (D-022), from the repo root. Commands that write
files (`ruff format`, `makemigrations`) run as the developer so the files are not root-owned.

```bash
DC="docker compose --project-directory . -f infrastructure/compose.yaml -f infrastructure/compose.dev.yaml"
$DC exec -u $(id -u) -e HOME=/tmp django ruff format .
$DC exec django ruff check .
$DC exec -u $(id -u) -e HOME=/tmp django python manage.py makemigrations   # then review it
$DC exec django python manage.py makemigrations --check
$DC exec django python manage.py migrate
$DC exec django python manage.py check
$DC exec django python manage.py test apps.surveys apps.observations   # no database: visit states vs visit-states.json (T034, D-058) and the input rules (T055)
$DC exec django python manage.py collectstatic --noinput   # after adding static files: nginx serves the collected copy

# Seed data (T024; docs/setup/seed-data.md). Run as the developer: they write the GBIF cache.
$DC exec -u $(id -u) -e HOME=/tmp django python manage.py import_gbif_butterflies --country RS
$DC exec -u $(id -u) -e HOME=/tmp django python manage.py seed_plants
$DC exec -u $(id -u) -e HOME=/tmp django python manage.py seed_codelists
$DC exec -u $(id -u) -e HOME=/tmp django python manage.py seed_demo
$DC exec -u $(id -u) -e HOME=/tmp django python manage.py seed_host_plants   # T101: larval host plants per species (database/seeds/host_plants.csv), for Q3 and --planted-effects

# Sync (T026): drop stored push mutations older than the retry window
$DC exec django python manage.py prune_sync_mutations --older-than 180d

# Simulated season (T071, D-109; docs/setup/simulation.md): dev only, pushes as the project's researcher; --direct skips HTTP.
# Run as the developer: it writes database/seeds/transects.gpx. The same project and seed again is all `duplicate`.
$DC exec -u $(id -u) -e HOME=/tmp django python manage.py simulate_season --project <uuid> --seed 42 [--direct] [--planted-effects]   # T101: plants known effects for Q1/Q3/Q4, on a fresh project

# Quality flags (T056, D-093) and route coverage (T100, D-095): work them out again for a project (<uuid>); after
# changing a protocol threshold, the project area or a transect line. Locked visits are skipped.
$DC exec django python manage.py recompute_flags --project <uuid>   # also redoes the route coverage of visits (T100)

# Trajectories (T088, D-134): visit routes and focal follows as MobilityDB values. Pushes rebuild them; run this for data
# from before T088, a failed rebuild (logged) or a change of gps_gap_s / gps_accuracy_warning_m. restore.sh runs it itself.
# Also rebuilds the follows' derived events (T091, D-137): run it with --project after habitat polygons change.
$DC exec django python manage.py rebuild_trajectories [--project <uuid>] [--visit <uuid>] [--session <uuid>]   # no option: all

# Station snapshots (T081, D-121; docs/setup/sensor-simulator.md): sensorthings rows for finished visits, read from FROST.
# --missing: visits without them; --visit <uuid> (repeatable) fetches again; --at-observation adds a row per observation.
$DC exec -u $(id -u) -e HOME=/tmp django python manage.py fetch_sta_snapshots --missing [--project <uuid>] [--timeout 10]

# EDR snapshots (T084, D-128; docs/setup/edr.md): edr rows for finished visits, read from pygeoapi's weather-grid.
# --missing: visits without them (those the grid cannot serve are listed every time); --visit <uuid> (repeatable) fetches again.
$DC exec -u $(id -u) -e HOME=/tmp django python manage.py fetch_edr_snapshots --missing [--project <uuid>] [--timeout 10]

# Walk forecast (T117, D-130; docs/setup/weather-forecast.md): the latest ECMWF run for a project's area, written to
# data/edr/ for pygeoapi's weather-forecast (one project at a time; about 50 MB).
$DC exec -u $(id -u) -e HOME=/tmp django python manage.py fetch_weather_forecast --project <uuid>
```

Dependencies are pip + `requirements.txt`, installed in the image: after a change, rebuild with
`$DC up -d --build`. Ruff config (line length 100) is in `pyproject.toml`.

## Layout

- `config/` holds settings, urls, wsgi. Apps live in `apps/<name>/`; import them as `apps.<name>`,
  but the app label stays `<name>` (`accounts.User`, table names, migration dependencies).
- `apps/core/` has the shared pieces: `models.SyncableModel` (with `soft_delete()`),
  `migration_ops` (`CreateView`, `AttachSyncTrigger`, `HistoryVersionIndex`), `history.save_with_reason`, the error
  handler in `exceptions.py`, `geo_files.open_datasource` (reading uploaded GeoJSON/KML/GPX), the admin site, and the admin map widgets in `widgets.py`
  (`EditableMapWidget`, `LineMapWidget`; `setReference()` in `editable_map.js` draws a guide line, D-045). A read-only page shows a geometry with `readonly_map.js` (a `div.readonly-geometry-map` with `data-geojson`, T052); `ReadOnlyMapMixin` adds it
  as `location_map` to a model admin.
- Input rules V01-V09 / W01-W07 (T055, docs/requirements/validation-rules.md) are pure functions in
  `apps/observations/rules.py` and `apps/surveys/rules.py`; `save_observation` and `save_visit` call the hard rules (the warning
  functions are not called by the services),
  and a rejection is `{"<field>": ["V04"]}` (the message is the rule ID).
- Section assignment (T048, D-084): `transects.services.nearest_section_id` finds the section; `observations.services`
  calls it on create, and `SyncEntity.server_fills_null` makes a pushed null section mean "server fills it in".
- `apps/resources/` (T051, D-086; T053, D-088) holds `PlantResourceObservation` (a point or patch polygon, with `patch_area_m2` computed by
  `save_plant_resource`) and `HabitatFeature` (a point, line or polygon, `save_habitat_feature`), their rules (V02, V07, V08), the REST
  endpoints and the admin. Plant records are editable there (T111, D-106): add, a map editor plus an exact-coordinates GeoJSON box, and
  `admin_save_plant_resource`, `admin_soft_delete_plant_resource` and `admin_restore_plant_resource` (locked-visit and link guards); habitat
  features stay read-only (`ReadOnlyGeometryAdmin`). `PLANT_LINK_ROLES` and `plant_notes_errors` live in `resources/rules.py`. Scopes (T112, D-107): `plant_resources_for` / `habitat_features_for` are the **read** scope (every live record of the user's projects, also for links); `own_plant_resources_for` / `own_habitat_features_for` are the **write** scope (REST PATCH, `build_new_photo`); `observations.services.viewable_photos_for` is the read scope for photo downloads, `photos_for` stays the upload scope. The pulls send every member's rows (every visit of the project in any status; others' photos, of plant records and of observations (T118, D-142), once uploaded). Observations link to a plant record
  (`host_plant_record`, `nectar_plant_record`) and a `Photo` can belong to one (a habitat feature has no photos); `observations.services` imports
  `resources.services`, never the reverse. The observation admin has Add (`check_admin_add` / `admin_add_observation`, T113, D-108: the visit's researcher
  is the recorder and `created_by`), and photos are editable on both pages from the `PhotoInline` / `PhotoAddInline` pair through `admin_add_photo`, `admin_make_primary_photo` and
  `admin_soft_delete_photo`; bytes are checked by `admin_store_photo_file` → `store_content`, and a photo's owner is the parent's `created_by`.
- `apps/mobility/` (T089, D-133) holds the focal follows: `FocalFollowSession` and `TrajectoryEvent` (audited) and
  `FocalFollowPoint` (append-only, `create_batch` only, pulled per project unlike track points). Their pushes, pulls and the
  visit lock are in its `services.py`; the wire name of a point's and an event's `session` is `focal_follow_session`. No REST
  endpoints or export. The view `geo.focal_follow_points` (T094, `mobility/0004`; collection `focal-follow-points`) serves
  the raw positions, without the accuracy filter of the trajectory.
  It also owns the trajectory tables `visit_route_trajectory` and `focal_follow_trajectory` (T088, D-134): server-derived,
  created by `RunSQL` (`0003`) with unmanaged models; `trip` and `trip_gaps` are `tgeompoint`, read with raw SQL. Their SQL
  functions are called through `trajectories.py` (a leaf module, never a `services` import), `on_commit` from the pushes.
  A rebuilt follow also gets its derived events (T091, D-137, `derived_events.py`: `habitat_change` and `resting`,
  `derived = true`; pushes cannot change them). A change to
  `survey_track_point`, `focal_follow_point` or the protocol's GPS fields must be checked against those functions
  (replace them in a new migration).
- `apps/transects/` also holds `TransectProposal` (T108, D-098): a route the phone recorded, pushed like a plant record (the
  proposer is `created_by`; `status`, the review fields, `created_transect` and `length_m` are server-owned; `guard_proposal` refuses
  any change after a review with `proposal_reviewed`). Its rules are `transects/rules.py`, and `services.accept_proposal` /
  `reject_proposal` are the only review path: the admin actions "Create transect" (an inactive transect, the replaced one only
  deactivated) and "Reject" call them. `ReadOnlyMapMixin.location_map_reference()` can draw a second, dashed geometry
  (`data-reference-geojson` in `readonly_map.js`).
- `apps/sync/simulation/` (T071, D-109) builds the season for `simulate_season` (`plan.py` makes push-format mutations, `send.py` sends them through
  the HTTP API or `sync.services.push`, `walk.py` walks the transects, `ecology.py`, `photo.py`, `gpx.py`); `simulator/simweather` (stdlib only, mounted at
  `/simulator`) is the shared weather, also used by the sensor simulator `simulator/sensorsim` (T079, D-120; its own image, ruff with `--config backend/pyproject.toml`). Ids are uuid5 of project, seed and key, so a rerun is a no-op.
- `apps/environment/` holds `EnvironmentalSnapshot` (server-only, T063) and `refresh_manual_snapshots`, which
  `save_visit` calls for a finished visit (D-076). `sta_snapshots.py` (T081, D-121) chooses a visit's station, reads its
  values from FROST and writes the `sensorthings` rows; `save_visit` calls it `on_commit` for a visit that
  `transition()` has just completed, and the admin action and `fetch_sta_snapshots` call it directly. It makes HTTP
  calls, so never call it inside a transaction. It also holds `SensorStationLink` (T078, D-119): a simulated station,
  pulled by the phone read-only (`signals.py` re-saves it when its transect links change). `frost.py` is the FROST client
  (it sets ids on the instance and never saves). The admin actions "Register in FROST" (`services.register_station`, the
  only writer of the FROST ids), "Check FROST status" and "Copy to another project" (`services.copy_station`; a saved
  station's project is read-only). `static/environment/station_project.js` fills the add page's habitat and transect lists.
  `views.py` is `GET /api/v1/stations?project=` for the sensor simulator (T079): admins, JWT or personal token;
  `services.project_weather_point` must keep computing what `simulate_season` computes. It also has
  `GET /api/v1/stations/{id}/latest` (T080, D-122) for the phone: project members, JWT; `services.latest_values` reads
  FROST at the time of the request. The view `geo.sensor_stations` (`environment/0005`) feeds the `sensor-stations`
  collection.
- `apps/environment/edr.py` (T084, D-128) is the client of pygeoapi's EDR collections `weather-grid` and (T085) `weather-stations` (`PYGEOAPI_INTERNAL_URL`,
  no credential; nothing is cached, so a new export counts at once). `edr_snapshots.py` queries it at the transect's midpoint and writes
  the `edr` rows: `save_visit` calls it `on_commit` after the station fetch, and `fetch_edr_snapshots` directly. It reuses
  `sta_snapshots` (`FETCHABLE_STATUSES`, `STORED`, `_interpolate`, `_field_values`) and, like it, must never run inside a
  transaction.
- `apps/environment/weather_now.py` (T085, D-129) answers `GET /api/v1/weather/current?transect=` for the app's auto-fill
  (project members, JWT; nothing stored): the transect's station (`sta_snapshots.choose_station`, which takes a transect)
  through EDR, else the grid, with the Beaufort and cloud-cover formulas. It writes no visit: the phone saves
  `weather_source_start` / `weather_source_end` on the visit.
- The walk forecast (T117, D-130), also in `apps/environment/`: `forecast.py` downloads the ECMWF GRIB fields and writes
  the NetCDF and its `.json` (the only module importing numpy and xarray; only the command imports it), and
  `walk_forecast.py` answers `GET /api/v1/projects/{id}/walk-forecast?transect=` (project members) from pygeoapi's
  `weather-forecast`. Real data: it never fills a visit.
- `apps/exports/` (T064, D-077) builds the admin-only exports: `datasets.py` defines the datasets and columns, `writers.py` the
  CSV/GeoJSON/JSON streams, `service.py` is the single implementation (`export`, `bundle`) that the API views and T065's admin
  actions call. A new exportable table is a `Dataset` there, with `help_text` on its model fields. `geopackage.py` (T066, D-103) runs
  `ogr2ogr` per layer from the `geo` views, and the non-spatial tables come from the dataset SQL.
- `apps/validation/` (T058, D-090; T057, D-091) holds `ValidationEvent`, an append-only record of each validation decision, and the proxy
  `ValidationQueueItem` (the admin queue). Only `services.record_decision` creates events, and `services.decide` is the one way to apply a
  decision (it calls `record_decision` before changing the observation). **Never save a `ValidationQueueItem`**: a proxy save writes no history row, so
  `decide` loads `ButterflyObservation`. The read-only `ValidationEventInline` (in `inlines.py`) on the observation admin and the
  `validation_history` export read the events.
- `apps/validation/flags.py` (T056, D-093) works out the automatic quality flags (`outside_project_area`, `far_from_transect`,
  `high_count` on observations, `gps_gap` and `low_coverage` on visits; the latter reads the stored `route_coverage_pct`). It is a **leaf module** (models only, never a `services` module), because
  `save_observation` and `save_visit` call it and set the flags just before the save. `validation.services.recompute_*` (the admin
  actions and `recompute_flags`) apply it to stored rows: saved as instances so history applies, never `QuerySet.update()`.
- `apps/surveys/coverage.py` (T100, D-095) works out `SurveyVisit.route_coverage_pct` in SQL (a leaf module: models and `core.geo` only).
  `save_visit` and `refresh_after_points` call `refresh_route_coverage`, which is server-owned (`_NOT_SYNCED`, `SERVER_OWNED_FIELDS`, the
  admin's `fixed_fields`). The view `public.survey_visit_validity` is the valid-visit rule of protocol §6 for T061 and T101; it is not in
  `geo`, and `pygeoapi_ro` must not get it. `apps/core/geo.py` holds `utm_srid`, which `transects.services` and `surveys.coverage` share.
- `apps/reports/` (T061, D-099; T101, D-110) has eight unmanaged models over the views `public.report_transect_indicators`, `report_species_phenology`,
  `report_behaviour_counts` (created in `0001_initial`, no `pygeoapi_ro` grant) and `report_transect_profile` (T103, D-105, `0002`; 50 m bins along the transect, built on
  `geo.butterfly_observations`: a change to that view must drop and recreate it too) and read-only admins limited to `projects_for(user)`, with an "Export selected as CSV" action. T101 (`0003_research_questions`) adds `report_habitat_richness` (Q1), `report_specialist_host_plants` (Q3, reads the server-only `catalogues.TaxonHostPlant` = `taxon_host_plant`, seeded by `seed_host_plants`) and `report_reproductive_microhabitat` (Q4), and the model over `geo.observation_hexgrid` (Q6; the view itself is in `observations/0007`). `0004` (T102, D-111) recreates the Q3 view without its `&&` prefilter: take its SQL from `0004`, not `0003`.
  Years and ISO weeks are in the project's time zone. A column change in a source table (`survey_visit`, `butterfly_observation`, `project_protocol`, `transect`) needs a
  hand-written migration that drops and recreates the views.
- `apps/projects/services.py` (T099, D-104): `close_project` / `reopen_project` (the admin actions, with a reason) set `Project.closed_at`. `ensure_project_open(project, made_at)` raises `ProjectClosed`
  (`project_closed`, 409) for a change the phone made after the close: `sync.services._apply` calls it for every update, delete and resent create, the `build_new_*` functions for creates,
  `push_track_points` for track points, and the REST `update_*` services with `None`. `made_at` is the mutation's `client_created_at` (`sync.handlers.current_client_time`). Django admin saves do not call it.
- `apps/accounts/` has `OgcVerifyView` (`/api/v1/auth/verify`, T069, D-080): nginx `auth_request` calls it for `/ogc`, and
  `authentication.py` adds Basic auth with its own failed-login counter. Personal tokens (`rest_framework.authtoken`) are accepted there, by `GET /api/v1/stations` (T079) and under `/api/v1/mf/` (T092) only.
  Its 204 carries FROST's admin credential, which nginx sends for `/sta` (T115, D-123), so keep it closed from outside. `MqttVerifyView`
  (`/api/v1/auth/mqtt-verify`) is the same for `/mqtt`: JWT only, any project member. Both answer 204, 401 or 403 only (nginx turns the rest into a 500).
- `apps/mfapi/` (T092, D-136) is the read-only OGC API – Moving Features subset under `/api/v1/mf/`: no models. `queries.py`
  has the two collections (`focal-follows`, `observer-routes`) as raw SQL over the trajectory tables, `params.py` the query
  parameters and `views.py` the endpoints. Admins only (Basic, JWT or personal token, as `/ogc`). Its `conformance` claims
  OGC API – Features Core, so keep that class's rules: an undeclared query parameter is 400 (add a new one to
  `query_parameters` and to `extend_schema`). `schema.py` describes the Basic authenticator to drf-spectacular.
  T093 (D-138) added `tgsequence` and `tproperties`; the properties are defined in `views.py` (`PROPERTIES`).
  `queries.follow_points` copies the point filter of the SQL function `rebuild_focal_follow_trajectory`: a change
  to that function has to be copied there.
- Business rules go in `apps/<name>/services.py`. Views, serializers, admin and sync push all
  call these service functions; they do not hold rules themselves. Visibility goes through
  `projects.services.projects_for(user)`.

## Models and migrations

- Every model sets `db_table` (singular snake_case) and a client-generated UUID primary key.
  The server never re-keys.
- Enums are `TextChoices` + `CheckConstraint`, never a native PostgreSQL `ENUM`.
- Geometry is `geometry(<Type>, 4326)` with a GiST index; metres via `::geography`.
- **Synced table:** extend `SyncableModel`, and put `AttachSyncTrigger("<table>")` in the migration
  right after its `CreateModel`. Soft delete only, no hard deletes of synced rows.
  An audited synced table also gets `HistoryVersionIndex("historical_<table>")` in its migration
  (T027 reads past states by `(id, server_version)`). `PushHandlers` with `create`, `update` or
  `delete` must set `project_of` (checked at import).
- **Audited model:** `HistoricalRecords(table_name="historical_<table>")`. No `QuerySet.update()`
  on audited models (it skips history); save instances, with `save_with_reason` when a reason is
  required.
- **`geo` views** for pygeoapi are created with `CreateView("geo.<name>", "<select>")` in a
  migration in the app that owns the view's main table. The autodetector does not see them:
  renaming or dropping a column a view uses, or changing its type, needs a hand-written migration
  that drops and recreates the view (PostgreSQL refuses otherwise). `start_m`, `end_m` (sections) and `distance_along_m`, `offset_m` (observations) are computed in the views (T103). Never set `security_invoker` and
  never grant `pygeoapi_ro` anything on `public` (D-004). pygeoapi reads a view's columns at start,
  so restart it after a migration that changes a view; it does not start if a configured view is
  missing, so migrate first.
- Always read a generated migration before applying it. Never edit an applied migration.

## API

- Everything under `/api/v1/`, JSON, JWT bearer auth. OpenAPI at `/api/v1/schema/`.
- Errors use the body `{"code", "detail", "fields"}`.
- Times are UTC `timestamptz`.
