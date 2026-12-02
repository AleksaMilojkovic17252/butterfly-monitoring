-- title: Position at time t (MobilityDB)
-- tables: t087_visit_trip survey_visit
-- source: T087 query 5; compares with 05-position-at-time.pg.sql
-- Where was the walker at the middle of each visit? t = the midpoint between the first and the last instant.
-- valueAtTimestamp(tgeompoint, timestamptz) interpolates along the segment at constant speed and returns a point.
select t.survey_visit_id,
       startTimestamp(t.trip) + (endTimestamp(t.trip) - startTimestamp(t.trip)) / 2 as t,
       ST_X(valueAtTimestamp(t.trip, startTimestamp(t.trip) + (endTimestamp(t.trip) - startTimestamp(t.trip)) / 2)) as lon,
       ST_Y(valueAtTimestamp(t.trip, startTimestamp(t.trip) + (endTimestamp(t.trip) - startTimestamp(t.trip)) / 2)) as lat
from t087_visit_trip t
join survey_visit v on v.id = t.survey_visit_id
where v.project_id = :'project' and v.deleted_at is null
order by t.survey_visit_id;
