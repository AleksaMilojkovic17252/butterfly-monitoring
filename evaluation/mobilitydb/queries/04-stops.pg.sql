-- title: Stops (PostGIS)
-- tables: survey_visit project_protocol survey_track_point
-- source: T087 query 4; compares with 04-stops.mdb.sql; the filters of T102's 04-walked-distance.sql
-- One row per stop: (visit, from, to). A stop is a run of consecutive segments slower than 0.5 m/s (15 m in 30 s) that
-- lasts at least 30 s in total: a SPEED rule, found with gaps and islands. row_number() over all segments minus
-- row_number() among the segments with the same flag is constant inside a run, so it labels the run.
-- The MobilityDB file uses stops(), a DISTANCE rule, so the two can find different stops.
with segments as (
    select tp.survey_visit_id,
           tp.recorded_at as t,
           lead(tp.recorded_at) over w as next_at,
           st_distance(tp.geometry::geography, (lead(tp.geometry) over w)::geography) as dist_m,
           extract(epoch from lead(tp.recorded_at) over w - tp.recorded_at) as secs
    from survey_visit v
    join project_protocol pp on pp.project_id = v.project_id
    join survey_track_point tp on tp.survey_visit_id = v.id
    where v.project_id = :'project' and v.deleted_at is null and pp.deleted_at is null
      and tp.deleted_at is null
      and (tp.accuracy_m is null or tp.accuracy_m <= pp.gps_accuracy_warning_m * 2)
    window w as (partition by tp.survey_visit_id order by tp.recorded_at, tp.sequence_number)
),
flagged as (
    select survey_visit_id, t, next_at, secs, (dist_m / secs < 0.5) as slow
    from segments
    where next_at is not null
),
runs as (
    select *,
           row_number() over (partition by survey_visit_id order by t)
             - row_number() over (partition by survey_visit_id, slow order by t) as grp
    from flagged
)
select survey_visit_id, min(t) as stop_from, max(next_at) as stop_to
from runs
where slow
group by survey_visit_id, grp
having sum(secs) >= 30
order by survey_visit_id, stop_from;
