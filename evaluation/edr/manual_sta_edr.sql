-- T084: per visit, temperature and wind from three sources: the observer's own entry (manual snapshots,
-- T063), the simulated sensor station (sensorthings snapshots, D-121) and the simulated weather grid at
-- the transect's midpoint (edr snapshots, D-128). The manual vs STA comparison alone, with the station
-- code, is evaluation/sta/manual_vs_station.sql.
--
-- Differences are edr minus manual and edr minus station. Manual values exist for the start and the end
-- only, and manual wind is the midpoint of the Beaufort force's range (D-076). Everything here is
-- simulated, the manual entries included (D-018, D-125).
--
-- psql variable `project` (UUID); the CSV goes to standard output. From the repository root (fish;
-- $DC as in docs/setup/edr.md):
--
--   $DC exec -T db sh -c 'psql -X -q -v ON_ERROR_STOP=1 -v project=<uuid> -U "$POSTGRES_USER" -d "$POSTGRES_DB"' \
--       < evaluation/edr/manual_sta_edr.sql > evaluation/edr/manual-sta-edr.csv
--
-- Only live visits with grid values are listed; the station columns are empty for a visit without them.

CREATE TEMPORARY VIEW manual_sta_edr AS
SELECT t.code AS transect_code,
       v.started_at,
       v.id AS survey_visit_id,
       station.code AS station_code,
       manual_start.temperature_c AS manual_start_temperature_c,
       manual_end.temperature_c AS manual_end_temperature_c,
       manual_start.wind_speed_m_s AS manual_start_wind_m_s,
       manual_end.wind_speed_m_s AS manual_end_wind_m_s,
       sta_start.temperature_c AS sta_start_temperature_c,
       sta_end.temperature_c AS sta_end_temperature_c,
       sta_mean.temperature_c AS sta_mean_temperature_c,
       sta_start.wind_speed_m_s AS sta_start_wind_m_s,
       sta_end.wind_speed_m_s AS sta_end_wind_m_s,
       sta_mean.wind_speed_m_s AS sta_mean_wind_m_s,
       edr_start.temperature_c AS edr_start_temperature_c,
       edr_end.temperature_c AS edr_end_temperature_c,
       edr_mean.temperature_c AS edr_mean_temperature_c,
       edr_start.wind_speed_m_s AS edr_start_wind_m_s,
       edr_end.wind_speed_m_s AS edr_end_wind_m_s,
       edr_mean.wind_speed_m_s AS edr_mean_wind_m_s,
       edr_start.temperature_c - manual_start.temperature_c AS diff_edr_manual_start_temperature_c,
       edr_end.temperature_c - manual_end.temperature_c AS diff_edr_manual_end_temperature_c,
       edr_start.wind_speed_m_s - manual_start.wind_speed_m_s AS diff_edr_manual_start_wind_m_s,
       edr_end.wind_speed_m_s - manual_end.wind_speed_m_s AS diff_edr_manual_end_wind_m_s,
       edr_start.temperature_c - sta_start.temperature_c AS diff_edr_sta_start_temperature_c,
       edr_end.temperature_c - sta_end.temperature_c AS diff_edr_sta_end_temperature_c,
       edr_mean.temperature_c - sta_mean.temperature_c AS diff_edr_sta_mean_temperature_c,
       edr_start.wind_speed_m_s - sta_start.wind_speed_m_s AS diff_edr_sta_start_wind_m_s,
       edr_end.wind_speed_m_s - sta_end.wind_speed_m_s AS diff_edr_sta_end_wind_m_s,
       edr_mean.wind_speed_m_s - sta_mean.wind_speed_m_s AS diff_edr_sta_mean_wind_m_s
FROM survey_visit v
JOIN transect t ON t.id = v.transect_id
JOIN environmental_snapshot edr_mean
  ON edr_mean.survey_visit_id = v.id AND edr_mean.observation_id IS NULL
 AND edr_mean.source_type = 'edr' AND edr_mean.moment = 'visit_mean'
LEFT JOIN environmental_snapshot edr_start
  ON edr_start.survey_visit_id = v.id AND edr_start.observation_id IS NULL
 AND edr_start.source_type = 'edr' AND edr_start.moment = 'start'
LEFT JOIN environmental_snapshot edr_end
  ON edr_end.survey_visit_id = v.id AND edr_end.observation_id IS NULL
 AND edr_end.source_type = 'edr' AND edr_end.moment = 'end'
LEFT JOIN environmental_snapshot sta_mean
  ON sta_mean.survey_visit_id = v.id AND sta_mean.observation_id IS NULL
 AND sta_mean.source_type = 'sensorthings' AND sta_mean.moment = 'visit_mean'
LEFT JOIN sensor_station_link station ON station.id = sta_mean.station_link_id
LEFT JOIN environmental_snapshot sta_start
  ON sta_start.survey_visit_id = v.id AND sta_start.observation_id IS NULL
 AND sta_start.source_type = 'sensorthings' AND sta_start.moment = 'start'
LEFT JOIN environmental_snapshot sta_end
  ON sta_end.survey_visit_id = v.id AND sta_end.observation_id IS NULL
 AND sta_end.source_type = 'sensorthings' AND sta_end.moment = 'end'
LEFT JOIN environmental_snapshot manual_start
  ON manual_start.survey_visit_id = v.id AND manual_start.observation_id IS NULL
 AND manual_start.source_type = 'manual' AND manual_start.moment = 'start'
LEFT JOIN environmental_snapshot manual_end
  ON manual_end.survey_visit_id = v.id AND manual_end.observation_id IS NULL
 AND manual_end.source_type = 'manual' AND manual_end.moment = 'end'
WHERE v.deleted_at IS NULL AND v.project_id = :'project';

\copy (SELECT * FROM manual_sta_edr ORDER BY started_at, survey_visit_id) TO pstdout WITH (FORMAT csv, HEADER)
