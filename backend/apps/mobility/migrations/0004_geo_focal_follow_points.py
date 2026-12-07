"""OGC view of the focal follow positions (T094), read by pygeoapi_ro from schema geo, so QGIS can
animate a follow with its Temporal Controller.

One row per live position of a live follow in a live project. These are the raw positions, without
the accuracy filter of the trajectory (D-134.4): `accuracy_m` and `method` are there to filter on.
No observer and no notes, as in the MF API (D-136.7). `recorded_at` is the collection's
`time_field`. `geometry` is exposed unchanged so a bbox filter can use the table's GiST index
(D-078).
"""

from django.db import migrations

from apps.core.migration_ops import CreateView

_FOCAL_FOLLOW_POINTS = """
SELECT pt.id, pt.session_id, s.project_id, p.name AS project_name, s.survey_visit_id,
       s.observation_id, s.taxon_id, t.scientific_name AS taxon, s.individual_label,
       s.position_method, pt.sequence_number, pt.recorded_at, pt.method, pt.accuracy_m,
       pt.geometry
FROM public.focal_follow_point pt
JOIN public.focal_follow_session s ON s.id = pt.session_id
JOIN public.project p ON p.id = s.project_id
JOIN public.taxon t ON t.id = s.taxon_id
WHERE pt.deleted_at IS NULL AND s.deleted_at IS NULL AND p.deleted_at IS NULL
"""


class Migration(migrations.Migration):
    dependencies = [
        ("catalogues", "0004_taxon_host_plant"),
        ("core", "0001_schemas"),
        ("mobility", "0003_trajectories"),
        ("projects", "0008_historicalproject_closed_at_and_more"),
    ]

    operations = [
        CreateView("geo.focal_follow_points", _FOCAL_FOLLOW_POINTS),
    ]
