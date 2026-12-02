-- title: MF-JSON of the trajectory (PostGIS)
-- tables: survey_visit project_protocol survey_track_point
-- source: T087 query 6; compares with 06-mfjson.mdb.sql; the filters of T102's 04-walked-distance.sql
-- One MF-JSON MovingPoint per visit, built by hand from the ordered points: a coordinates array and a datetimes array of the
-- same length, interpolation Linear. Datetimes are written in UTC with Z, which is what MF-JSON asks for.
select tp.survey_visit_id,
       json_build_object(
           'type', 'MovingPoint',
           'crs', json_build_object('type', 'Name', 'properties', json_build_object('name', 'EPSG:4326')),
           'coordinates', json_agg(json_build_array(round(ST_X(tp.geometry)::numeric, 6), round(ST_Y(tp.geometry)::numeric, 6))
                                   order by tp.recorded_at, tp.sequence_number),
           'datetimes', json_agg(to_char(tp.recorded_at at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"')
                                 order by tp.recorded_at, tp.sequence_number),
           'interpolation', 'Linear'
       ) as mfjson
from survey_visit v
join project_protocol pp on pp.project_id = v.project_id
join survey_track_point tp on tp.survey_visit_id = v.id
where v.project_id = :'project' and v.deleted_at is null and pp.deleted_at is null
  and tp.deleted_at is null
  and (tp.accuracy_m is null or tp.accuracy_m <= pp.gps_accuracy_warning_m * 2)
group by tp.survey_visit_id
having count(*) >= 2
order by tp.survey_visit_id;
