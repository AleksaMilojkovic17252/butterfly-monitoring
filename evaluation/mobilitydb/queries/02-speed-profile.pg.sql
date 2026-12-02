-- title: Speed profile (PostGIS)
-- tables: survey_visit project_protocol survey_track_point
-- source: T087 query 2; compares with 02-speed-profile.mdb.sql; the filters of T102's 04-walked-distance.sql
-- One row per segment: (visit, start time of the segment, speed in m/s). LEAD looks at the next point of the visit, so
-- the last point of each visit has no row, as on the MobilityDB side. Two points with the same time would divide by zero;
-- the benchmark project has none.
select survey_visit_id, t, (dist_m / secs)::float8 as speed_m_s
from (
    select tp.survey_visit_id,
           tp.recorded_at as t,
           st_distance(tp.geometry::geography, (lead(tp.geometry) over w)::geography) as dist_m,
           extract(epoch from lead(tp.recorded_at) over w - tp.recorded_at) as secs
    from survey_visit v
    join project_protocol pp on pp.project_id = v.project_id
    join survey_track_point tp on tp.survey_visit_id = v.id
    where v.project_id = :'project' and v.deleted_at is null and pp.deleted_at is null
      and tp.deleted_at is null
      and (tp.accuracy_m is null or tp.accuracy_m <= pp.gps_accuracy_warning_m * 2)
    window w as (partition by tp.survey_visit_id order by tp.recorded_at, tp.sequence_number)
) s
where secs is not null
order by survey_visit_id, t;
