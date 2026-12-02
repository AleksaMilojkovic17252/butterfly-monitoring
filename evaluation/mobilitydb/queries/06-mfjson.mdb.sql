-- title: MF-JSON of the trajectory (MobilityDB)
-- tables: t087_visit_trip survey_visit
-- source: T087 query 6; compares with 06-mfjson.pg.sql
-- One MF-JSON MovingPoint per visit. asMFJSON(tgeompoint, options, flags, maxdecimaldigits): options 0 = no bbox, short crs;
-- 6 decimals. The output has quirks (see the ADR): datetimes in the session time zone with a +00 suffix, lower_inc and
-- upper_inc members, a crs member always written.
select t.survey_visit_id,
       asMFJSON(t.trip, 0, 0, 6) as mfjson
from t087_visit_trip t
join survey_visit v on v.id = t.survey_visit_id
where v.project_id = :'project' and v.deleted_at is null
order by t.survey_visit_id;
