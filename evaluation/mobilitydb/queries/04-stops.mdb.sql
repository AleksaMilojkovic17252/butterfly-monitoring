-- title: Stops (MobilityDB)
-- tables: t087_visit_trip survey_visit
-- source: T087 query 4; compares with 04-stops.pg.sql
-- One row per stop: (visit, from, to). stops(tgeogpoint, maxdist, minduration) finds the stretches where the walker stays
-- within 15 m of where the stretch began for at least 30 s (D-131: maxdist above the phone's GPS accuracy). This is a
-- DISTANCE rule; the PostGIS file implements the ticket's SPEED rule (below 0.5 m/s = 15 m in 30 s), so the two answer
-- different questions and can find different stops.
select t.survey_visit_id,
       startTimestamp(s) as stop_from,
       endTimestamp(s) as stop_to
from t087_visit_trip t
join survey_visit v on v.id = t.survey_visit_id
cross join lateral unnest(sequences(stops(t.trip::tgeogpoint, 15, interval '30 seconds'))) s
where v.project_id = :'project' and v.deleted_at is null
order by t.survey_visit_id, stop_from;
