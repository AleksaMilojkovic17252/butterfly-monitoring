-- title: Time inside each habitat polygon (MobilityDB)
-- tables: t087_visit_trip survey_visit transect_section transect
-- source: T087 query 3; compares with 03-time-in-polygon.pg.sql
-- One row per (visit, polygon) pair that the trip touches, with the seconds spent inside. The polygons are the project's
-- transect sections buffered by 10 m: only 4 habitat_feature polygons cross the routes of the benchmark project, and a
-- section is a line (no inside). ::geography makes the 10 metres; ::geometry because atGeometry has no geography form.
-- eIntersects() keeps the touching pairs; duration(atGeometry(...)) counts only the time inside (not first to last).
select 
	t.survey_visit_id,
	ts.id as section_id,
    extract(epoch from duration(atGeometry(t.trip, p.poly))::interval) as seconds_inside
from t087_visit_trip t
join survey_visit v on v.id = t.survey_visit_id
cross join transect_section ts
join transect tr on tr.id = ts.transect_id
cross join lateral (select ST_Buffer(ts.geometry::geography, 10)::geometry as poly) p
where v.project_id = :'project' and tr.project_id = :'project'
	and ts.deleted_at is null and v.deleted_at is null and tr.deleted_at is null
 	and eIntersects(t.trip, p.poly)
order by t.survey_visit_id, ts.id;