-- title: Position at time t (PostGIS)
-- tables: survey_visit project_protocol survey_track_point
-- source: T087 query 5; compares with 05-position-at-time.mdb.sql; the filters of T102's 04-walked-distance.sql
-- Where was the walker at the middle of each visit? t = the midpoint between the first and the last fix. Without a moving
-- point type: find the segment (this fix and the next) that contains t, take the fraction of its duration that has passed,
-- and ST_LineInterpolatePoint at that fraction (constant speed along the segment, as MobilityDB assumes).
with segments as (
    select tp.survey_visit_id,
           tp.recorded_at as t0,
           lead(tp.recorded_at) over w as t1,
           ST_MakeLine(tp.geometry, lead(tp.geometry) over w) as seg,
           min(tp.recorded_at) over (partition by tp.survey_visit_id) as first_t,
           max(tp.recorded_at) over (partition by tp.survey_visit_id) as last_t
    from survey_visit v
    join project_protocol pp on pp.project_id = v.project_id
    join survey_track_point tp on tp.survey_visit_id = v.id
    where v.project_id = :'project' and v.deleted_at is null and pp.deleted_at is null
      and tp.deleted_at is null
      and (tp.accuracy_m is null or tp.accuracy_m <= pp.gps_accuracy_warning_m * 2)
    window w as (partition by tp.survey_visit_id order by tp.recorded_at, tp.sequence_number)
),
mid as (
    select *, first_t + (last_t - first_t) / 2 as t from segments
)
select survey_visit_id, t,
       ST_X(ST_LineInterpolatePoint(seg, extract(epoch from t - t0) / extract(epoch from t1 - t0))) as lon,
       ST_Y(ST_LineInterpolatePoint(seg, extract(epoch from t - t0) / extract(epoch from t1 - t0))) as lat
from mid
where t1 is not null and t >= t0 and t < t1
order by survey_visit_id;
