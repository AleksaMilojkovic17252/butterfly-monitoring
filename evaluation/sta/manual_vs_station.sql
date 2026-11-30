-- T081: per visit, the weather the observer wrote down (manual snapshots, T063) next to the values of
-- the simulated sensor station (sensorthings snapshots, D-121). Differences are station minus manual.
-- Manual wind is the midpoint of the Beaufort force's range (D-076).
--
-- psql variable `project` (UUID); the CSV goes to standard output. From the repository root (fish;
-- $DC as in docs/setup/sensor-simulator.md):
--
--   $DC exec -T db sh -c 'psql -X -q -v ON_ERROR_STOP=1 -v project=<uuid> -U "$POSTGRES_USER" -d "$POSTGRES_DB"' \
--       < evaluation/sta/manual_vs_station.sql > evaluation/sta/manual-vs-station.csv
--
-- Only live visits with station values are listed.

CREATE TEMPORARY VIEW manual_vs_station AS
SELECT t.code AS transect_code,
       v.started_at,
       v.id AS survey_visit_id,
       station.code AS station_code,
       manual_start.temperature_c AS manual_start_temperature_c,
       manual_end.temperature_c AS manual_end_temperature_c,
       manual_start.wind_speed_m_s AS manual_start_wind_m_s,
       manual_end.wind_speed_m_s AS manual_end_wind_m_s,
       station_start.temperature_c AS station_start_temperature_c,
       station_end.temperature_c AS station_end_temperature_c,
       station_mean.temperature_c AS station_mean_temperature_c,
       station_start.wind_speed_m_s AS station_start_wind_m_s,
       station_end.wind_speed_m_s AS station_end_wind_m_s,
       station_mean.wind_speed_m_s AS station_mean_wind_m_s,
       station_start.temperature_c - manual_start.temperature_c AS diff_start_temperature_c,
       station_end.temperature_c - manual_end.temperature_c AS diff_end_temperature_c,
       station_start.wind_speed_m_s - manual_start.wind_speed_m_s AS diff_start_wind_m_s,
       station_end.wind_speed_m_s - manual_end.wind_speed_m_s AS diff_end_wind_m_s
FROM survey_visit v
JOIN transect t ON t.id = v.transect_id
JOIN environmental_snapshot station_mean
  ON station_mean.survey_visit_id = v.id AND station_mean.observation_id IS NULL
 AND station_mean.source_type = 'sensorthings' AND station_mean.moment = 'visit_mean'
LEFT JOIN sensor_station_link station ON station.id = station_mean.station_link_id
LEFT JOIN environmental_snapshot station_start
  ON station_start.survey_visit_id = v.id AND station_start.observation_id IS NULL
 AND station_start.source_type = 'sensorthings' AND station_start.moment = 'start'
LEFT JOIN environmental_snapshot station_end
  ON station_end.survey_visit_id = v.id AND station_end.observation_id IS NULL
 AND station_end.source_type = 'sensorthings' AND station_end.moment = 'end'
LEFT JOIN environmental_snapshot manual_start
  ON manual_start.survey_visit_id = v.id AND manual_start.observation_id IS NULL
 AND manual_start.source_type = 'manual' AND manual_start.moment = 'start'
LEFT JOIN environmental_snapshot manual_end
  ON manual_end.survey_visit_id = v.id AND manual_end.observation_id IS NULL
 AND manual_end.source_type = 'manual' AND manual_end.moment = 'end'
WHERE v.deleted_at IS NULL AND v.project_id = :'project';

\copy (SELECT * FROM manual_vs_station ORDER BY started_at, survey_visit_id) TO pstdout WITH (FORMAT csv, HEADER)
