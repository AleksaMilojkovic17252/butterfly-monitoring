# Fields per entity

**M** = mandatory (NOT NULL without a usable default, or required by a rule), **O** = optional,
**S** = set by the server (read-only for clients), **D** = has a default.

Every synced entity (marked ⟳) also has the `SyncableModel` columns (CONVENTIONS A.5.6):
`id` (uuid, client-generated), `server_version` (S), `created_at`, `updated_at`, `deleted_at` (O),
`created_by_id`, `updated_by_id`. They are not repeated below.

Sources: outline §8 and the models in the tickets named in each heading.

## User (`app_user`, T011)
`id` M · `email` M unique · `name` M · `organization` O · `password`, `is_active`, `is_staff`,
`is_superuser`, `last_login`, `date_joined` (Django) · `updated_at` S · group `researcher` | `admin`.

## Project ⟳ (T015, T016, T019)
`name` M · `description` O · `owner` M · `start_date` M · `end_date` O · `default_crs` D 4326 ·
`active` D true · `area` O (MultiPolygon) · `taxon_list_version` M (defaults to current).

## ProjectMembership (T015)
`project` M · `user` M · `added_by` O · `created_at` S. Unique `(project, user)`.

## ProjectProtocol ⟳ (T016)
All fields have defaults except `project` M, `season_start` M and `season_end` M.
`protocol_version` D "1.0" · `survey_method` D pollard_walk · `time_zone` D Europe/Belgrade (IANA name, T055) ·
`day_start_time` D 10:00 ·
`day_end_time` D 17:00 · `min_temperature_c` D 13.0 · `sunny_temperature_c` D 17.0 ·
`max_cloud_cover_pct_if_cool` D 40 · `max_wind_beaufort` D 5 · `allow_precipitation` D false ·
`target_visits_per_season` D 8 · `max_distance_from_transect_m` D 20 · `observation_time_tolerance_min` D 5 ·
`gps_interval_s` D 5 · `gps_interval_battery_saver_s` D 15 · `gps_accuracy_warning_m` D 25 ·
`gps_gap_s` D 60 · `high_count_threshold` D 50 · `min_coverage_pct` D 80.

## TaxonListVersion ⟳ (T019)
`version_label` M unique · `source` M · `published_at` M · `is_current` D false · `notes` O.

## Taxon ⟳ (T019)
`scientific_name` M · `author` O · `rank` D species · `genus` O · `family` O · `vernacular_name_sr` O ·
`vernacular_name_en` O · `accepted_name` O · `taxon_source` D gbif · `taxon_source_id` O ·
`introduced_in` M · `retired_in` O · `active` D true · `photo_required` D false ·
`identification_notes` O.

## PlantTaxon ⟳ (T020)
`scientific_name` M unique · `family` O · `vernacular_name` O · `vernacular_name_en` O ·
`taxon_source` D gbif · `taxon_source_id` O · `active` D true.

## HabitatType, ManagementType ⟳ (T020)
`code` M unique · `name_en` M · `name_sr` M · `description` O · `sort_order` D 100 · `active` D true ·
HabitatType also `eunis_code` O.

## Transect ⟳ (T021)
`project` M · `code` M (unique per project) · `name` M · `description` O · `target_length_m` O ·
`habitat_summary` O · `active` D true · `geometry` M LineString.

## TransectSection ⟳ (T021)
`transect` M · `section_code` M · `sequence_number` M (≥ 1) · `habitat_type` O · `management_type` O ·
`notes` O · `geometry` M LineString (within 5 m of the transect).

## SurveyVisit ⟳ (T034)
Mandatory: `project`, `transect`, `observer`, `protocol_version`.
Defaults: `survey_method` pollard_walk · `paused_seconds` 0 · `observer_count` 1 · `precipitation` none ·
`zero_observation_confirmed` false · `status` draft · `battery_saver_used` false · `created_offline` true.
Optional until the visit progresses: `started_at` (M from `in_progress`), `ended_at` and
`duration_seconds` (M from `completed`), `distance_walked_m` (S on completion), `observer_names`,
`temperature_start_c`/`_end_c`, `wind_beaufort_start`/`_end`, `cloud_cover_start_pct`/`_end_pct`
(start and end weather M from `completed`, or `weather_missing_reason`, V05), `weather_suitable`,
`weather_missing_reason`, `notes`, `device_id`.
Sent by the phone (T040, D-068): `pauses` (list of `{started_at, ended_at}` in UTC, default `[]`) and `track_point_count`
(points the phone recorded, set when the visit is finished; null when finished before T040 or through REST).
`cancel_reason`: M when `status = cancelled`, empty otherwise.
Server-owned: `locked_at`, `locked_by`, `lock_reason`, `quality_flags`, `route_coverage_pct` (T100: percent of the transect covered by the
track, `numeric(5,1)`, null; read-only in the API, neither pushed nor pulled).

## SurveyTrackPoint ⟳ (T036; not audited)
`survey_visit` M · `recorded_at` M · `geometry` M Point · `sequence_number` M (unique per visit) ·
`provider` D gps · `accuracy_m` O · `altitude_m` O · `speed_m_s` O · `heading_deg` O (0–<360).

## ButterflyObservation ⟳ (T044)
Mandatory: `project`, `observed_at`, `taxon`, `count` (≥ 1), `geometry` (Point), `recorded_by`,
`identification_confidence` (D confirmed_in_field). `survey_visit` M when `source = transect`.
Optional: `transect_section` (the phone's guess, else nearest by the server (T048), or by hand), `location_accuracy_m`, `sex` (D unknown),
`life_stage` (D adult), `behaviour` (list), `microhabitat`, `flight_direction_deg` (0–359), `notes`,
`host_plant_record`, `nectar_plant_record` (T051; a record of the same project that the caller may see, whose
type fits: host = larval_host, oviposition_plant or unknown_association, nectar = nectar_source or unknown_association; only a changed link is
checked, so a link to a plant record that was deleted since stays). `source` D transect.
Server-owned: `validation_status`, `validated_taxon`, `validated_by`, `validated_at`,
`validation_comment`, `quality_flags`. `photo_count` is computed, not stored.

## Photo ⟳ (T049, T051)
Mandatory: `mime_type`, `file_size`, `sha256`, `captured_at`, and exactly one parent
(`observation` or `plant_resource`). Optional: `local_path`, `width`, `height`, `is_primary`,
`metadata_json`. Server-owned: `storage_key`, `uploaded_at`, `upload_status`.
Limits (T049): at most 15 MB (`file_size`), `mime_type` `image/jpeg` or `image/png`; `sha256` is 64 lowercase
hex digits. `observation`, `plant_resource`, `sha256`, `mime_type` and `file_size` cannot change after the
create, so a photo keeps its parent. One primary photo per observation and one per plant record. The phone has
no `storage_key` or `metadata_json` column.

## PlantResourceObservation ⟳ (T051)
Mandatory: `project`, `resource_type`, `observed_at`, `geometry` (Point or Polygon).
Optional: `survey_visit`, `plant_taxon` (if empty, `notes` is M), `abundance_class`,
`patch_area_m2` (S for polygons if empty), `phenology_stage`, `flowering_intensity`, `eggs_present`,
`larvae_present`, `feeding_damage_present`, `notes`.
`patch_area_m2` is worked out by the server (`ST_Area` on the geography, square metres, one decimal) for a polygon
when it is empty. A change that moves a polygon, or turns a point into a polygon or back, empties a stored area
again unless the same payload sends a different one (the stored value echoed back does not count); a moved point keeps an area the client set. A polygon whose area does
not fit the column (999,999,999.9 m², about a 32 km square) is a field error on `patch_area_m2`. The phone must
not push a computed area: leave it null or out.

## HabitatFeature ⟳ (T053)
Mandatory: `project`, `habitat_type`, `observed_at`, `geometry` (Point, LineString or Polygon).
Optional: `survey_visit`, `management_type`, `vegetation_height_cm`, `shrub_cover_pct`,
`tree_cover_pct`, `bare_ground_pct` (0–100), `flower_abundance_class`, `grazing_intensity`,
`mowing_status`, `disturbance_type`, `notes`.
`geometry` must be valid (V08: a Point, a LineString or a Polygon, two-dimensional, inside the longitude and latitude
limits). A cover percentage outside 0–100 comes back as a field error on that field (`vegetation_height_cm` is a whole
number from 0 to 32767). `habitat_type` and `management_type` are checked against the codelist only when the value is new
or changed: a soft-deleted type cannot be chosen, but a record that already has one keeps it, and an inactive type is
allowed (T020). The sync entity type is `habitat_feature`. A habitat feature has no photos.

## EnvironmentalSnapshot (T063)
Mandatory: `source_type`, `moment`, `phenomenon_time_start`, and `survey_visit` or `observation`.
Optional: `source_uri`, `phenomenon_time_end`, `temperature_c`, `relative_humidity_pct`,
`wind_speed_m_s`, `wind_direction_deg`, `cloud_cover_pct`, `precipitation_mm`,
`solar_radiation_w_m2`, `raw_payload_json`, `station_link` (T081: set on `sensorthings` rows, whose `source_uri` holds one
query URL per line and whose `is_simulated` is true). `is_simulated` D false · `retrieved_at` S.

## ValidationEvent (T058)
Mandatory: `observation`, `decision`, `previous_status`, `new_status`, `decided_by`;
`new_taxon` M when `decision = changed_taxon`. Optional: `previous_taxon`, `comment`.
`decided_at` S.

## SyncMutation, SyncConflict (T026, T027)
**SyncMutation** (all S): `mutation_id`, `user`, `device_id`, `entity_type`, `entity_id`, `operation`,
`base_version`, `status`, `result`, `received_at`, `client_created_at`.
**SyncConflict** ⟳ (all S except the resolution fields): `owner`, `mutation`, `project`, `entity_type`,
`entity_id`, `operation`, `base_version`, `server_version_at_conflict`, `client_payload`,
`server_snapshot`, `base_snapshot`, `conflicting_fields`, `status`; resolution (admin): `resolved_by`,
`resolved_at`, `resolution_note`.

## FocalFollowSession ⟳ (T089)
Mandatory: `project`, `observation` (one session per observation), `taxon`, `started_at`, `position_method`.
Optional: `survey_visit`, `individual_label` (≤ 50), `ended_at` (≥ `started_at`), `lost_sight` (D false), `notes`.
`recorded_by` S (the user who created it). The observation is a live one the user may write, of the same project, with
`source = focal_follow`, the same `taxon` and the same `survey_visit` (or both without one); checked on create and when
`observation` or `taxon` changes. `project` and `survey_visit` cannot change. A session of a locked visit refuses every
change, also to its points and events. The sync entity type is `focal_follow_session`.

## FocalFollowPoint ⟳ (T089; not audited)
`session` M · `recorded_at` M · `geometry` M Point · `method` M · `sequence_number` M (unique per session) ·
`accuracy_m` O. Pushed with `create_batch` only (`entity_id` = the session; the pull sends it as `focal_follow_session`).
Equal `recorded_at` values are allowed; a new point with a used `sequence_number` rejects the batch. The sync entity type is `focal_follow_point`.

## TrajectoryEvent ⟳ (T089)
Mandatory: `session` (`focal_follow_session` on the wire; cannot change), `event_type`, `occurred_at`.
Optional: `ended_at` (not before `occurred_at`), `geometry` (Point), `plant_resource` (a record of the session's project; only a changed link is
checked), `notes`. `derived` S (D false; only T091 sets it). The sync entity type is `trajectory_event`.

## Phase 2 entities (listed for the ER diagram only)
`SensorStationLink` (T078), `FocalFollowTrajectory` (T088). Fields are defined in their tickets.
