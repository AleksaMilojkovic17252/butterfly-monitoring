"""Events the server derives from a focal follow's trajectory (T091, D-137): `habitat_change` at
each entry into a habitat polygon of another type, `resting` for each stop. They are ordinary
`trajectory_event` rows with `derived = true`, so the pull takes them to the phone.

Both rules read `trip_gaps`, so a GPS gap is neither a straight line through a polygon nor a stop.
`trajectories.rebuild_session` calls this after the trajectory. Never a `services` import here:
`trajectories` imports this module, and `surveys.services` imports `trajectories`.
"""

import logging
from collections import Counter
from datetime import timedelta
from itertools import groupby

from django.contrib.gis.geos import Point
from django.db import connection, transaction

from apps.core.history import save_with_reason
from apps.mobility.models import EventType, FocalFollowSession, TrajectoryEvent
from apps.surveys.models import SurveyVisit, VisitStatus

logger = logging.getLogger(__name__)

# A stop is a stretch that stays within this distance for at least this long (D-132.4). Heuristic
# values, not validated against real butterfly behaviour; the distance is above the GPS accuracy.
STOP_MAX_DIST_M = 15
STOP_MIN_DURATION_S = 30

# Crossing times this close are the same moment: two polygons share an edge, or the follow
# starts on one.
ROUNDING = timedelta(milliseconds=1)

REASON = "derived from the trajectory (T091)"

STOPS_SQL = """
    SELECT startTimestamp(s), endTimestamp(s),
           ST_X(startValue(s::tgeompoint)), ST_Y(startValue(s::tgeompoint))
    FROM focal_follow_trajectory t
    CROSS JOIN LATERAL unnest(sequences(
        stops(t.trip_gaps::tgeogpoint, %s, make_interval(secs => %s)))) s
    WHERE t.session_id = %s
    ORDER BY 1
"""

# One row per stay of an unbroken stretch of the trip (`part`) inside a habitat polygon. A stretch
# that touches no polygon gives one row with nulls.
STAYS_SQL = """
    SELECT part.number, startTimestamp(part.trip), endTimestamp(part.trip),
           stay.type_id, stay.type_name, stay.feature_id,
           stay.started, stay.ended, stay.x, stay.y
    FROM focal_follow_trajectory t
    JOIN focal_follow_session fs ON fs.id = t.session_id
    CROSS JOIN LATERAL unnest(sequences(t.trip_gaps)) WITH ORDINALITY AS part(trip, number)
    LEFT JOIN LATERAL (
        SELECT ht.id AS type_id, ht.name_en AS type_name, h.id AS feature_id,
               startTimestamp(s) AS started, endTimestamp(s) AS ended,
               ST_X(startValue(s)) AS x, ST_Y(startValue(s)) AS y
        FROM habitat_feature h
        JOIN habitat_type ht ON ht.id = h.habitat_type_id
        CROSS JOIN LATERAL unnest(sequences(atGeometry(part.trip, h.geometry))) s
        WHERE h.project_id = fs.project_id AND h.deleted_at IS NULL
          AND ST_Dimension(h.geometry) = 2
          AND eIntersects(part.trip, h.geometry)
    ) stay ON true
    WHERE t.session_id = %s
    ORDER BY part.number, stay.started, stay.feature_id
"""


def rebuild_derived_events(session_id):
    """Replace the session's live derived events with those of its current trajectory.

    Nothing is written when they are the same, or when the session's visit is locked. A session
    with no trajectory (deleted, or under two usable positions) ends with none. Recorded events
    are never touched.
    """
    with transaction.atomic():
        # The row lock keeps two rebuilds of one follow from both adding the same events. NO KEY:
        # an event push holds the visit and then needs a key lock on the session for its foreign
        # key, which a full row lock here would deadlock with.
        session = (
            FocalFollowSession.objects.select_for_update(no_key=True).filter(pk=session_id).first()
        )
        if session is None:
            return
        if session.survey_visit_id is not None:
            visit = SurveyVisit.objects.select_for_update().get(pk=session.survey_visit_id)
            if visit.status == VisitStatus.LOCKED:
                logger.info(
                    "focal follow %s: derived events left as they are, the visit is locked",
                    session_id,
                )
                return

        new = _stops(session_id) + _habitat_changes(session_id)
        live = list(TrajectoryEvent.objects.alive().filter(session=session, derived=True))
        if Counter(map(_key, new)) == Counter(map(_key, live)):
            return
        for event in live:
            event._change_reason = REASON
            event._history_user = None
            event.soft_delete()
        for event in new:
            save_with_reason(event, None, REASON)


def _key(event):
    return (event.event_type, event.occurred_at, event.ended_at, event.notes)


def _event(session_id, event_type, occurred_at, x, y, ended_at=None, notes=""):
    return TrajectoryEvent(
        session_id=session_id,
        event_type=event_type,
        occurred_at=occurred_at,
        ended_at=ended_at,
        geometry=Point(x, y, srid=4326),
        derived=True,
        notes=notes,
    )


def _stops(session_id):
    with connection.cursor() as db:
        db.execute(STOPS_SQL, [STOP_MAX_DIST_M, STOP_MIN_DURATION_S, session_id])
        return [
            _event(session_id, EventType.RESTING, started, x, y, ended_at=ended)
            for started, ended, x, y in db.fetchall()
        ]


def _habitat_changes(session_id):
    """Walk the stays in time order. Entering a polygon is an event unless the follow is already
    in that habitat type, whatever other types overlap it. A type is left once the follow is seen
    outside all of its polygons; a GPS gap alone does not leave it. Starting inside a polygon is
    not an entry."""
    with connection.cursor() as db:
        db.execute(STAYS_SQL, [session_id])
        rows = db.fetchall()
    events = []
    trip_start = rows[0][1] if rows else None
    held = set()  # types the follow was in when the previous stretch ended
    for _, part in groupby(rows, key=lambda row: row[0]):
        part = list(part)
        _, part_start, part_end, *_ = part[0]
        inside_until = dict.fromkeys(held, part_start)  # per habitat type
        stay_types = set()
        for *_, type_id, type_name, feature_id, started, ended, x, y in part:
            if type_id is None:
                continue
            stay_types.add(type_id)
            entered = type_id not in inside_until or started - inside_until[type_id] > ROUNDING
            if entered and started - trip_start > ROUNDING:
                notes = f"Entered {type_name} (habitat feature {feature_id})"
                events.append(
                    _event(session_id, EventType.HABITAT_CHANGE, started, x, y, notes=notes)
                )
            inside_until[type_id] = max(inside_until.get(type_id, ended), ended)
        held = {type_id for type_id in stay_types if part_end - inside_until[type_id] <= ROUNDING}
    return events
