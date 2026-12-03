"""The two moving-feature collections and their reads (T092, D-136). Raw SQL: Django has no field
for `tgeompoint`. A feature is a live parent (in a live project) that has a trajectory row; its
extent and the filters come from `trip_gaps` (D-134.3).

The SQL below is assembled from constants of this module only; every value from a request is a
query parameter."""

from dataclasses import dataclass

from django.db import connection

from apps.projects.models import ProjectProtocol


@dataclass(frozen=True)
class Collection:
    id: str
    title: str
    description: str
    key: str  # the column that identifies a feature
    started_at: str  # the column the items are ordered by
    columns: str  # the feature's id and properties
    source: str  # FROM and WHERE; the trajectory table is `t`
    update_frequency_ms: int | None = None


FOCAL_FOLLOWS = Collection(
    id="focal-follows",
    title="Focal follows",
    description="One butterfly followed for a few minutes. Where position_method is observer_gps "
    "the track is the observer's, not the butterfly's.",
    key="s.id",
    started_at="s.started_at",
    columns="""
        s.id, s.project_id, s.survey_visit_id, s.observation_id, s.taxon_id,
        tx.scientific_name AS taxon, s.individual_label, s.position_method, s.lost_sight,
        s.started_at, s.ended_at, t.point_count
    """,
    source="""
        FROM focal_follow_trajectory t
        JOIN focal_follow_session s ON s.id = t.session_id
        JOIN project p ON p.id = s.project_id
        JOIN taxon tx ON tx.id = s.taxon_id
        WHERE s.deleted_at IS NULL AND p.deleted_at IS NULL
    """,
    # No updateFrequency: there is no one sampling interval (D-135: the visit's GPS interval during
    # a visit, 1 s off a visit, irregular for tapped positions).
)

OBSERVER_ROUTES = Collection(
    id="observer-routes",
    title="Observer routes",
    description="The route the observer walked during a survey visit. Visits of every status, "
    "cancelled ones too: see the status property.",
    key="sv.id",
    started_at="sv.started_at",
    columns="""
        sv.id, sv.project_id, sv.transect_id, tr.code AS transect_code, tr.name AS transect_name,
        sv.survey_method, sv.status, sv.started_at, sv.ended_at, sv.distance_walked_m,
        t.point_count
    """,
    source="""
        FROM visit_route_trajectory t
        JOIN survey_visit sv ON sv.id = t.survey_visit_id
        JOIN project p ON p.id = sv.project_id
        JOIN transect tr ON tr.id = sv.transect_id
        WHERE sv.deleted_at IS NULL AND p.deleted_at IS NULL
    """,
    # The protocol's default GPS interval. A project can set another one, and a visit with the
    # battery saver on records less often.
    update_frequency_ms=ProjectProtocol._meta.get_field("gps_interval_s").default * 1000,
)

COLLECTIONS = {c.id: c for c in (FOCAL_FOLLOWS, OBSERVER_ROUTES)}

_EXTENT_OF_ROW = """
    xmin(t.trip_gaps::stbox) AS xmin, ymin(t.trip_gaps::stbox) AS ymin,
    xmax(t.trip_gaps::stbox) AS xmax, ymax(t.trip_gaps::stbox) AS ymax,
    startTimestamp(t.trip_gaps) AS first_instant, endTimestamp(t.trip_gaps) AS last_instant
"""


def _rows(sql, params):
    with connection.cursor() as cursor:
        cursor.execute(sql, params)
        names = [column.name for column in cursor.description]
        return [dict(zip(names, row, strict=True)) for row in cursor.fetchall()]


def _filters(boxes, window):
    """The `bbox` and `datetime` conditions. They select features and never cut them."""
    sql, params = "", []
    if boxes:
        # The path touches the box at some time (not merely: their bounding boxes overlap).
        # Not ST_MakeEnvelope: of a box with no width or height it makes an invalid polygon, and
        # features are missed. ST_Envelope gives a line or a point then.
        touches = (
            "eIntersects(t.trip_gaps, ST_SetSRID(ST_Envelope("
            "ST_MakeLine(ST_MakePoint(%s, %s), ST_MakePoint(%s, %s))), 4326))"
        )
        sql += f" AND ({' OR '.join([touches] * len(boxes))})"
        params += [number for box in boxes for number in box]
    if window:
        # The time from the first to the last position overlaps the window, gaps included.
        start, end = window
        sql += " AND t.trip_gaps && span(%s::timestamptz, %s::timestamptz, true, true)"
        params += [start or "-infinity", end or "infinity"]
    return sql, params


def count_features(collection, boxes=None, window=None):
    where, params = _filters(boxes, window)
    return _rows(f"SELECT count(*) AS n {collection.source}{where}", params)[0]["n"]


def list_features(collection, limit, offset, boxes=None, window=None):
    where, params = _filters(boxes, window)
    return _rows(
        f"SELECT {collection.columns}, {_EXTENT_OF_ROW} {collection.source}{where} "
        f"ORDER BY {collection.started_at}, {collection.key} LIMIT %s OFFSET %s",
        [*params, limit, offset],
    )


def get_feature(collection, feature_id):
    rows = _rows(
        f"SELECT {collection.columns}, {_EXTENT_OF_ROW} {collection.source} "
        f"AND {collection.key} = %s",
        [feature_id],
    )
    return rows[0] if rows else None


def collection_extent(collection):
    """The extent over all features, or None for an empty collection."""
    row = _rows(
        f"""
        SELECT min(xmin) AS xmin, min(ymin) AS ymin, max(xmax) AS xmax, max(ymax) AS ymax,
               min(first_instant) AS first_instant, max(last_instant) AS last_instant
        FROM (SELECT {_EXTENT_OF_ROW} {collection.source}) features
        """,
        [],
    )[0]
    return None if row["xmin"] is None else row
