-- title: Speed profile (MobilityDB)
-- tables: t087_visit_trip survey_visit
-- source: T087 query 2; compares with 02-speed-profile.pg.sql
-- One row per segment: (visit, start time of the segment, speed in m/s). speed(tgeogpoint) is a step function with one
-- instant per point whose last instant repeats the previous value, so the last instant is cut off (a[1:n-1]).
select
    tvt.survey_visit_id,
    getTimestamp(i) as t,
    getValue(i) as speed_m_s
from t087_visit_trip tvt
join survey_visit sv on sv.id = tvt.survey_visit_id
cross join lateral (select instants(speed(tvt.trip::tgeogpoint)) as a) s
cross join lateral unnest(s.a[1:cardinality(s.a) - 1]) i
where sv.project_id = :'project' and sv.deleted_at is null
order by tvt.survey_visit_id, t;
