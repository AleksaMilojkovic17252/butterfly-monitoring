-- title: Trajectory length in metres (PostGIS)
-- tables: survey_visit project_protocol survey_track_point
-- source: T087 query 1; compares with 01-length.mdb.sql; the filters of T102's 04-walked-distance.sql
-- One row per visit of the project, from the ordered points. No duplicate-timestamp handling: the benchmark project has
-- none, and the MobilityDB side removes them once in build.sql (tgeompointSeq fails on them).
SELECT tp.survey_visit_id,
       ST_Length(ST_MakeLine(tp.geometry ORDER BY tp.recorded_at, tp.sequence_number)::geography) AS length_m
FROM survey_visit v
JOIN project_protocol pp ON pp.project_id = v.project_id
JOIN survey_track_point tp ON tp.survey_visit_id = v.id
WHERE v.project_id = :'project' AND v.deleted_at IS NULL AND pp.deleted_at IS NULL
  AND tp.deleted_at IS NULL
  AND (tp.accuracy_m IS NULL OR tp.accuracy_m <= pp.gps_accuracy_warning_m * 2)
GROUP BY tp.survey_visit_id
HAVING count(*) >= 2
ORDER BY tp.survey_visit_id;
