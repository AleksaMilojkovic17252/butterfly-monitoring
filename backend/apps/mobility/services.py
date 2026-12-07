"""Focal-follow rules and scopes (T089, D-133). Sync push and the admin call these.

A session is built on the instance first and then saved by `save_session`, as for observations;
events the same with `save_event`. Positions only come in batches (`push_points`). A session of
a locked visit refuses every change to itself, its positions and its events (T042).
"""

import json
from functools import partial

from django.core.exceptions import ValidationError as DjangoValidationError
from django.db import connection, transaction
from django.shortcuts import get_object_or_404
from rest_framework import exceptions, serializers

from apps.accounts.services import is_admin
from apps.core.history import save_with_reason
from apps.mobility import trajectories
from apps.mobility.models import FocalFollowPoint, FocalFollowSession, TrajectoryEvent
from apps.mobility.serializers import (
    FocalFollowPointSyncSerializer,
    FocalFollowSessionSyncSerializer,
    TrajectoryEventSyncSerializer,
)
from apps.observations.models import ObservationSource
from apps.observations.services import observations_for
from apps.projects.services import ensure_project_open, is_member
from apps.resources.services import plant_resources_for
from apps.surveys.models import SurveyVisit, VisitStatus
from apps.surveys.services import visits_for
from apps.surveys.state import ensure_unlocked
from apps.sync.handlers import (
    current_client_time,
    current_push_reason,
    insert_batch,
    soft_delete_pushed,
)

# Pull (sync registry). Per project, shared with every member, deleted rows included (D-133).


def pull_sessions(user, project):
    return FocalFollowSession.objects.filter(project=project)


def pull_points(user, project):
    """Unlike track points (D-060), positions are pulled: T094 draws other members' follows."""
    return FocalFollowPoint.objects.filter(session__project=project)


def pull_events(user, project):
    return TrajectoryEvent.objects.filter(session__project=project)


# Sessions


def build_new_session(user, session_id, data):
    """An unsaved session from a create payload. `recorded_by` is the caller."""
    serializer = FocalFollowSessionSyncSerializer(data=data)
    serializer.is_valid(raise_exception=True)
    session = FocalFollowSession(
        id=session_id, created_by=user, recorded_by=user, **serializer.validated_data
    )
    _check_member(user, session.project)
    if session.project.deleted_at is not None:
        raise exceptions.ValidationError({"project": ["This project was deleted."]})
    ensure_project_open(session.project, current_client_time())  # T099, D-104
    _check_visit(user, session)
    _check_observation(user, session)
    return session


def apply_session_changes(user, session, data):
    """Apply an update payload to `session` (unsaved). Only the keys in `data` change."""
    _lock_visit(session)
    _check_member(user, session.project)
    serializer = FocalFollowSessionSyncSerializer(session, data=data, partial=True)
    serializer.is_valid(raise_exception=True)
    changes = dict(serializer.validated_data)

    for field_name in ("project", "survey_visit"):
        if field_name in changes:
            new_value = changes.pop(field_name)
            if getattr(new_value, "pk", None) != getattr(session, f"{field_name}_id"):
                raise exceptions.ValidationError({field_name: ["Cannot be changed."]})
    # Checked only when one really changes: the observation's taxon may have been corrected
    # since, and that must not refuse a later change such as the end time.
    old_ids = (session.observation_id, session.taxon_id)
    for field_name, value in changes.items():
        setattr(session, field_name, value)
    if (session.observation_id, session.taxon_id) != old_ids:
        _check_observation(user, session)
    return session


def save_session(session, user, history_reason):
    _validate_constraints(session)
    save_with_reason(session, user, history_reason)
    # The trigger wrote a new server_version; the instance still holds the old one (D-029).
    session.refresh_from_db(fields=["server_version"])
    return session


# Push (sync registry). The framework has checked ownership and the base version.


def push_create(user, session_id, data):
    return save_session(build_new_session(user, session_id, data), user, current_push_reason())


def push_update(user, session, data):
    apply_session_changes(user, session, data)
    return save_session(session, user, current_push_reason())


def push_delete(user, session):
    """Soft delete of the session only; its positions and recorded events stay as they are
    (D-133). The rebuild after commit removes its derived events (T091)."""
    _lock_visit(session)
    _check_member(user, session.project)
    soft_delete_pushed(session, user)
    # Removes the trajectory of the deleted session (T088).
    transaction.on_commit(partial(trajectories.rebuild_session_after_commit, session.pk))


def project_of(session):
    return session.project


def guard_session(user, session):
    """Push guard: a change to a session of a locked visit is rejected even when its base version
    is stale (T042)."""
    _lock_visit(session)


# Positions


def push_points(user, session_id, rows):
    """`create_batch` handler: store a batch of positions of one session.

    One bad row rejects the whole batch. A point id the server already has is skipped, so a
    resent batch changes nothing; a new point with a taken `sequence_number` is a bad row. Points
    with the same `recorded_at` are all kept (D-133).
    """
    session = get_object_or_404(
        FocalFollowSession.objects.alive().select_for_update(), pk=session_id
    )
    _check_owner(user, session, "You can only add points to your own focal follows.")
    _lock_visit(session)
    ensure_project_open(session.project, current_client_time())

    serializer = FocalFollowPointSyncSerializer(data=rows, many=True)
    if not serializer.is_valid():
        # Name the row in each field, e.g. "rows[3].method", as for track points (D-060).
        raise exceptions.ValidationError(
            {
                f"rows[{index}].{field}": messages
                for index, row_errors in serializer.errors.items()
                for field, messages in row_errors.items()
            }
        )
    points = [
        FocalFollowPoint(session=session, created_by=user, updated_by=user, **values)
        for values in serializer.validated_data
    ]
    insert_batch(FocalFollowPoint, _new_points(session, points))
    transaction.on_commit(partial(trajectories.rebuild_session_after_commit, session.pk))  # T088


def _new_points(session, points):
    """The points of a batch that are not stored yet. `insert_batch` skips every unique conflict,
    so a taken sequence number is refused here: it would drop the position behind an `applied`.
    The caller holds the session's row lock, so no other batch can take a number meanwhile."""
    seen_ids = set(
        FocalFollowPoint.objects.filter(pk__in=[point.id for point in points]).values_list(
            "pk", flat=True
        )
    )
    taken = set(
        FocalFollowPoint.objects.filter(session=session).values_list("sequence_number", flat=True)
    )
    new_points, errors = [], {}
    for index, point in enumerate(points):
        if point.id in seen_ids:
            continue
        if point.sequence_number in taken:
            errors[f"rows[{index}].sequence_number"] = [
                "This number is already used in the focal follow."
            ]
        seen_ids.add(point.id)
        taken.add(point.sequence_number)
        new_points.append(point)
    if errors:
        raise exceptions.ValidationError(errors)
    return new_points


# Events


def build_new_event(user, event_id, data):
    """An unsaved event from a create payload. `derived` stays false: a client cannot set it."""
    serializer = TrajectoryEventSyncSerializer(data=data)
    serializer.is_valid(raise_exception=True)
    event = TrajectoryEvent(id=event_id, created_by=user, **serializer.validated_data)
    session = event.session
    if session.deleted_at is not None:
        raise exceptions.ValidationError(
            {"focal_follow_session": ["This focal follow was deleted."]}
        )
    _check_owner(user, session, "You can only add events to your own focal follows.")
    _lock_visit(session)
    ensure_project_open(session.project, current_client_time())
    _check_plant_resource(user, event)
    return event


def apply_event_changes(user, event, data):
    """Apply an update payload to `event` (unsaved). Only the keys in `data` change."""
    _lock_visit(event.session)
    _check_member(user, event.session.project)
    serializer = TrajectoryEventSyncSerializer(event, data=data, partial=True)
    serializer.is_valid(raise_exception=True)
    changes = dict(serializer.validated_data)

    if "session" in changes and changes.pop("session").pk != event.session_id:
        raise exceptions.ValidationError({"focal_follow_session": ["Cannot be changed."]})
    old_plant_id = event.plant_resource_id
    for field_name, value in changes.items():
        setattr(event, field_name, value)
    # Only a link that changed is checked, as for observations (D-086).
    if event.plant_resource_id != old_plant_id:
        _check_plant_resource(user, event)
    return event


def save_event(event, user, history_reason):
    _validate_constraints(event)
    save_with_reason(event, user, history_reason)
    event.refresh_from_db(fields=["server_version"])
    return event


def push_create_event(user, event_id, data):
    return save_event(build_new_event(user, event_id, data), user, current_push_reason())


def push_update_event(user, event, data):
    _ensure_recorded(event)
    apply_event_changes(user, event, data)
    return save_event(event, user, current_push_reason())


def push_delete_event(user, event):
    _ensure_recorded(event)
    _lock_visit(event.session)
    _check_member(user, event.session.project)
    soft_delete_pushed(event, user)


def project_of_event(event):
    return event.session.project


def guard_event(user, event):
    """Push guard: an event is locked through its session's visit (T042), and a derived one never
    changes, so a stale change to it is refused too and not turned into a conflict."""
    _lock_visit(event.session)
    _ensure_recorded(event)


def _ensure_recorded(event):
    """A derived event is the server's (T091): the next rebuild would undo a change to it."""
    if event.derived:
        raise exceptions.ValidationError(
            {"derived": ["Derived events are computed by the server and cannot be changed."]}
        )


# Admin (admin.py)


def is_locked(session):
    """For admin pages: a session of a locked visit opens read-only (T042)."""
    visit = session.survey_visit
    return visit is not None and visit.status == VisitStatus.LOCKED


def admin_save_session(session, admin_user, reason):
    """Save an admin's edit of a session whose visit is not locked. No `ensure_project_open`:
    admin saves skip it (D-104)."""
    _lock_visit(session)
    return save_session(session, admin_user, reason or "admin edit")


def session_geojson(session):
    """What the admin map draws, as `(dict or None, point count)`.

    The dict has `line` (the positions joined in recorded order, None with fewer than two),
    `points` (a MultiPoint of them, or None) and `events` (a FeatureCollection of the events that
    have a place, each with its `label`). None when there is nothing to draw.
    """
    with connection.cursor() as db:
        db.execute(
            """
            SELECT count(*),
                   ST_AsGeoJSON(ST_MakeLine(geometry ORDER BY recorded_at, sequence_number)),
                   ST_AsGeoJSON(ST_Collect(geometry ORDER BY recorded_at, sequence_number))
            FROM focal_follow_point
            WHERE session_id = %s AND deleted_at IS NULL
            """,
            [session.pk],
        )
        point_count, line, points = db.fetchone()
    events = [
        {
            "type": "Feature",
            "geometry": json.loads(event.geometry.geojson),
            "properties": {"label": event.get_event_type_display()},
        }
        for event in session.events.alive().exclude(geometry=None).order_by("occurred_at")
    ]
    if not point_count and not events:
        return None, point_count
    return {
        "line": json.loads(line) if point_count > 1 else None,
        "points": json.loads(points) if point_count else None,
        "events": {"type": "FeatureCollection", "features": events},
    }, point_count


# Checks


def _check_member(user, project):
    if not is_admin(user) and not is_member(user, project.pk):
        raise exceptions.PermissionDenied("You are not a member of this project.")


def _check_owner(user, session, message):
    """Only the session's creator (or an admin) adds positions and events to it, and not in a
    deleted project."""
    if not is_admin(user) and session.created_by_id != user.pk:
        raise exceptions.PermissionDenied(message)
    _check_member(user, session.project)
    if session.project.deleted_at is not None:  # an admin passes the member check
        raise exceptions.ValidationError({"project": ["This project was deleted."]})


def _lock_visit(session):
    """Lock the session's visit for the rest of the transaction and refuse a locked one. A session
    with no visit is never locked."""
    if session.survey_visit_id is None:
        return
    visit = SurveyVisit.objects.select_for_update().get(pk=session.survey_visit_id)
    ensure_unlocked(visit)
    session.survey_visit = visit


def _check_visit(user, session):
    """A new session's visit, when set, is one the user may see, in the project and unlocked."""
    if session.survey_visit_id is None:
        return
    visit = visits_for(user).select_for_update().filter(pk=session.survey_visit_id).first()
    if visit is None:
        raise exceptions.ValidationError({"survey_visit": ["This visit was not found."]})
    if visit.project_id != session.project_id:
        raise exceptions.ValidationError({"survey_visit": ["This visit is not in the project."]})
    ensure_unlocked(visit)


def _check_observation(user, session):
    """The observation must be a live focal-follow record the user may write (their own, or any
    for an admin), in the session's project, with the same taxon and the same visit (or both
    without one)."""
    observation = observations_for(user).filter(pk=session.observation_id).first()
    if observation is None:
        problem = "This observation was not found."
    elif observation.project_id != session.project_id:
        problem = "This observation is not in the project."
    elif observation.source != ObservationSource.FOCAL_FOLLOW:
        problem = "The observation's source must be focal_follow."
    elif observation.taxon_id != session.taxon_id:
        problem = "The observation has a different taxon."
    elif observation.survey_visit_id != session.survey_visit_id:
        problem = "The observation belongs to a different visit."
    else:
        return
    raise exceptions.ValidationError({"observation": [problem]})


def _check_plant_resource(user, event):
    """A plant record that is set must be a live one of the session's project."""
    if event.plant_resource_id is None:
        return
    found = plant_resources_for(user).filter(
        pk=event.plant_resource_id, project_id=event.session.project_id
    )
    if not found.exists():
        raise exceptions.ValidationError({"plant_resource": ["This plant record was not found."]})


def _validate_constraints(record):
    """So a broken CHECK comes back as a validation error and not a database one."""
    try:
        record.validate_constraints()
    except DjangoValidationError as error:
        raise exceptions.ValidationError(serializers.as_serializer_error(error)) from error
