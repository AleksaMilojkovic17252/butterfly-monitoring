"""The two moving-feature collections and their reads (T092, T093, D-136, D-138). Raw SQL: Django
has no field for `tgeompoint`. A feature is a live parent (in a live project) that has a trajectory
row; its extent, the filters and its track come from `trip_gaps` (D-134.3).

The SQL below is assembled from constants of this module only; every value from a request is a
query parameter."""

from dataclasses import dataclass

from django.db import connection

from apps.mobility.models import EventType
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
    table: str  # the trajectory table
    table_key: str  # its column that holds the feature's id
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
    table="focal_follow_trajectory",
    table_key="session_id",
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
    table="visit_route_trajectory",
    table_key="survey_visit_id",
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


# A `datetime` window, both ends included; its parameters come from `_bounds`.
_SPAN = "span(%s::timestamptz, %s::timestamptz, true, true)"


def _bounds(window):
    start, end = window
    return [start or "-infinity", end or "infinity"]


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
        sql += f" AND t.trip_gaps && {_SPAN}"
        params += _bounds(window)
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


# The reads below take the id of a feature that `get_feature` has found.


def _sequences_of(collection):
    """FROM: one row per sequence `x.s` of the feature's `trip_gaps`. `x.n` is its number from 1,
    counted before any filter, so it stays the same whatever a request asks."""
    return f"FROM {collection.table} t, unnest(sequences(t.trip_gaps)) WITH ORDINALITY AS x(s, n)"


def track_sequences(collection, feature_id, window=None, clip=False):
    """`n` and MobilityDB's MF-JSON of the sequences that overlap the window, or with `clip` of
    their parts inside it. Never fewer than two instants: MF-JSON's schema refuses one (D-131.8).
    Seven decimals of a degree are about a centimetre."""
    source, where, params = _sequences_of(collection), "", [feature_id]
    value = "x.s"
    if clip:
        # The positions at the cut ends are interpolated. NULL outside the window.
        source += f", unnest(sequences(atTime(x.s, {_SPAN}))) AS piece"
        value = "piece"
        params = [*_bounds(window), feature_id]
    elif window:
        where = f" AND x.s && {_SPAN}"
        params += _bounds(window)
    return _rows(
        f"SELECT x.n, asMFJSON({value}, 0, 0, 7) AS mfjson {source} "
        f"WHERE t.{collection.table_key} = %s AND numInstants({value}) >= 2{where} ORDER BY x.n",
        params,
    )


def positions_at(collection, feature_id, instants):
    """The interpolated position at each instant; none for one outside the track or in a gap."""
    return _rows(
        f"""
        SELECT i.moment, ST_X(v.point) AS x, ST_Y(v.point) AS y
        FROM {collection.table} t,
             unnest(%s::timestamptz[]) WITH ORDINALITY AS i(moment, k),
             LATERAL (SELECT valueAtTimestamp(t.trip_gaps, i.moment) AS point) v
        WHERE t.{collection.table_key} = %s AND v.point IS NOT NULL
        ORDER BY i.k
        """,
        [instants, feature_id],
    )


def speeds(collection, feature_id, window=None, clip=False):
    """`n`, `moment`, `value` of the ground speed in m/s per sequence, as `track_sequences` selects
    or cuts them. It is a step value, and MobilityDB drops an instant that repeats the speed."""
    value, where, params = "speed(x.s::tgeogpoint)", "", [feature_id]
    if clip:
        value = f"atTime({value}, {_SPAN})"
        params = [*_bounds(window), feature_id]
    elif window:
        where = f" AND x.s && {_SPAN}"
        params += _bounds(window)
    return _rows(
        f"SELECT x.n, getTimestamp(u.i) AS moment, getValue(u.i) AS value "
        f"{_sequences_of(collection)}, unnest(instants({value})) WITH ORDINALITY AS u(i, k) "
        f"WHERE t.{collection.table_key} = %s AND numInstants(x.s) >= 2{where} "
        "ORDER BY x.n, u.k",
        params,
    )


def follow_points(session_id):
    """`n`, `recorded_at`, `accuracy_m`, `method` of the positions a focal follow's track was built
    from, per sequence of at least two instants. The filter is that of the SQL function
    `rebuild_focal_follow_trajectory` (mobility/0003): a change there has to be copied here."""
    return _rows(
        f"""
        SELECT x.n, p.recorded_at, p.accuracy_m, p.method
        {_sequences_of(FOCAL_FOLLOWS)}
        JOIN (
            SELECT DISTINCT ON (ffp.recorded_at) ffp.recorded_at, ffp.accuracy_m, ffp.method
            FROM focal_follow_session s
            JOIN project_protocol pp ON pp.project_id = s.project_id AND pp.deleted_at IS NULL
            JOIN focal_follow_point ffp ON ffp.session_id = s.id
            WHERE s.id = %s AND s.deleted_at IS NULL AND ffp.deleted_at IS NULL
              AND (ffp.accuracy_m IS NULL OR ffp.accuracy_m <= pp.gps_accuracy_warning_m * 2)
            ORDER BY ffp.recorded_at, ffp.sequence_number
        ) p ON p.recorded_at BETWEEN startTimestamp(x.s) AND endTimestamp(x.s)
        WHERE t.session_id = %s AND numInstants(x.s) >= 2
        ORDER BY x.n, p.recorded_at
        """,
        [session_id, session_id],
    )


def behaviour_events(session_id):
    """The live events of a focal follow that say what the individual did, recorded and derived.
    `habitat_change` is where it went, not a behaviour (D-138)."""
    return _rows(
        """
        SELECT event_type, occurred_at, ended_at FROM trajectory_event
        WHERE session_id = %s AND deleted_at IS NULL AND event_type <> %s
        ORDER BY occurred_at, ended_at NULLS FIRST, id
        """,
        [session_id, EventType.HABITAT_CHANGE],
    )
