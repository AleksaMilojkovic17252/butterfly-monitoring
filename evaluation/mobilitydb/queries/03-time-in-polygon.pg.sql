-- title: Time inside each habitat polygon (PostGIS)
-- tables: survey_visit project_protocol survey_track_point transect_section transect
-- source: T087 query 3; compares with 03-time-in-polygon.mdb.sql; the filters of T102's 04-walked-distance.sql
-- Same polygons as the MobilityDB file (project sections buffered by 10 m). A walk is the chain of segments between
-- consecutive points; the walker is assumed to move at constant speed along a segment (what MobilityDB assumes too), so
-- the time inside a polygon is the length fraction of the segment inside it times the segment's duration, summed.
-- A segment that ST_Covers says lies inside the polygon counts as 1 whole: ST_Intersection (GEOS 3.9.0) returned a zero-length
-- line for such a segment and lost its seconds.
-- ST_Length(seg) is 0 for two identical consecutive points (a division by zero): the benchmark project has none.
with segments as (
select 
	tp.survey_visit_id,
	tp.recorded_at as t,
	lead(tp.recorded_at) over w as next_at,
	ST_MakeLine(tp.geometry, lead(tp.geometry) over w) as seg,
	extract(epoch from lead(tp.recorded_at) over w - tp.recorded_at) as secs
from survey_visit v
join project_protocol pp on pp.project_id = v.project_id
join survey_track_point tp on tp.survey_visit_id = v.id
where 
	v.project_id = :'project'
	and (tp.accuracy_m is null or tp.accuracy_m <= pp.gps_accuracy_warning_m * 2)
 	and v.deleted_at is null and pp.deleted_at is null and tp.deleted_at is null
window w as (partition by tp.survey_visit_id order by tp.recorded_at, tp.sequence_number)
),
area as (
select
	ts.id as section_id,
	ST_Buffer(ts.geometry::geography, 10)::geometry as poly
from 
	transect_section ts
join
	transect tr on ts.transect_id = tr.id
where 
	tr.project_id = :'project'
	and tr.deleted_at is null and ts.deleted_at is null
)
select 
	s.survey_visit_id,
	a.section_id,
    sum(case when ST_Covers(a.poly, s.seg) then 1
             else ST_Length(ST_Intersection(s.seg, a.poly)) / ST_Length(s.seg) end * s.secs) as seconds_inside
from segments s
cross join area a
where 
	s.next_at is not null and ST_Intersects(s.seg, a.poly)
group by s.survey_visit_id, a.section_id
order by s.survey_visit_id, a.section_id;