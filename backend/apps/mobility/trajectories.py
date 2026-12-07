"""Rebuilds the MobilityDB trajectory of a visit's route or of a focal follow (T088, D-134), and
with a follow's trajectory its derived events (T091, D-137).

The work is the SQL functions of migration 0003; a rebuild of a deleted parent, or of one with
fewer than two usable positions, leaves no row. The `*_after_commit` functions are the `on_commit`
callbacks of the pushes; `manage.py rebuild_trajectories` calls the others and repairs whatever a
failed callback or a changed protocol left behind.

A leaf module (Django and `derived_events`, never a `services` module), so `surveys.services` can
import it.
"""

import logging

from django.db import connection

from apps.mobility import derived_events

logger = logging.getLogger(__name__)

RETRY = "Run `manage.py rebuild_trajectories %s %s`."


def rebuild_visit(visit_id):
    """Build `visit_route_trajectory` again for one visit from `survey_track_point`."""
    with connection.cursor() as db:
        db.execute("SELECT rebuild_visit_route_trajectory(%s)", [visit_id])


def rebuild_session(session_id):
    """Build `focal_follow_trajectory` again for one session from `focal_follow_point`, then the
    session's derived events from it."""
    with connection.cursor() as db:
        db.execute("SELECT rebuild_focal_follow_trajectory(%s)", [session_id])
    derived_events.rebuild_derived_events(session_id)


# The callbacks never raise: the push is committed, so an exception here must not turn it into a
# 500. `on_commit(robust=True)` cannot do it with a `partial`
# (see environment.sta_snapshots.fetch_after_commit).


def rebuild_visit_after_commit(visit_id):
    try:
        rebuild_visit(visit_id)
    except Exception:
        logger.exception(
            "visit %s: trajectory not rebuilt. " + RETRY, visit_id, "--visit", visit_id
        )


def rebuild_session_after_commit(session_id):
    try:
        rebuild_session(session_id)
    except Exception:
        logger.exception(
            "focal follow %s: trajectory or derived events not rebuilt. " + RETRY,
            session_id,
            "--session",
            session_id,
        )
