drop table if exists t087_visit_trip;
create table t087_visit_trip (
	survey_visit_id UUID primary key,
	trip tgeompoint,
	trip_gaps tgeompoint,
	point_count int
);

insert into t087_visit_trip (survey_visit_id, trip, trip_gaps, point_count)
select p.survey_visit_id,
       tgeompointSeq(array_agg(tgeompoint(p.geometry, p.recorded_at)
                               order by p.recorded_at, p.sequence_number)),
       tgeompointSeqSetGaps(array_agg(tgeompoint(p.geometry, p.recorded_at)
                               order by p.recorded_at, p.sequence_number), 
                              maxt => make_interval(secs => p.gps_gap_s)),
       count(*)::int
from (
    select distinct on (sv.id, stp.recorded_at)
           sv.id as survey_visit_id, stp.geometry, stp.recorded_at, stp.sequence_number, pp.gps_gap_s
    from survey_visit sv
    join project_protocol pp on pp.project_id = sv.project_id
    join survey_track_point stp on stp.survey_visit_id = sv.id
    where sv.deleted_at is null and pp.deleted_at is null and stp.deleted_at is null
  		and (stp.accuracy_m is null or stp.accuracy_m <= pp.gps_accuracy_warning_m * 2)
    order by sv.id, stp.recorded_at, stp.sequence_number
) p
group by p.survey_visit_id, p.gps_gap_s
having count(*) >= 2;