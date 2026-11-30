"""OGC view for sensor stations (T080), read by pygeoapi_ro from schema geo.

One row per live station of a live project, active or not (`active` says which). The FROST ids and
`metadata_json` stay out. The habitat type is optional, so it is a left join; a station keeps a
codelist value that was soft-deleted. `created_at` is the collection's `time_field`, so `datetime`
is advertised (D-113). `geometry` is exposed unchanged so a bbox filter can use the table's GiST
index (D-078).
"""

from django.db import migrations

from apps.core.migration_ops import CreateView

_SENSOR_STATIONS = """
SELECT s.id, s.project_id, p.name AS project_name, s.code, s.name,
       ht.code AS habitat_type_code, ht.name_en AS habitat_type_name,
       s.is_simulated, s.active, s.created_at, s.geometry
FROM public.sensor_station_link s
JOIN public.project p ON p.id = s.project_id
LEFT JOIN public.habitat_type ht ON ht.id = s.habitat_type_id
WHERE s.deleted_at IS NULL AND p.deleted_at IS NULL
"""


class Migration(migrations.Migration):

    dependencies = [
        ('catalogues', '0003_history_version_index'),
        ('core', '0001_schemas'),
        ('environment', '0004_environmentalsnapshot_station_link'),
        ('projects', '0006_historicalprojectprotocol_time_zone_and_more'),
    ]

    operations = [
        CreateView("geo.sensor_stations", _SENSOR_STATIONS),
    ]
