-- title: Trajectory length in metres (MobilityDB)
-- tables: t087_visit_trip survey_visit
-- source: T087 query 1; compares with 01-length.pg.sql
-- One row per visit of the project. The stored 4326 tgeompoint is cast to tgeogpoint, so length() is in metres
-- on the ellipsoid (the same value as PostGIS' geography length). t087_visit_trip is built once by build.sql.
select t.survey_visit_id, length(t.trip::tgeogpoint) as length_m
from t087_visit_trip t
join survey_visit v on v.id = t.survey_visit_id
where v.project_id = :'project' and v.deleted_at is null
order by t.survey_visit_id;
