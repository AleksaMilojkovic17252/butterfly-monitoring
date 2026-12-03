from rest_framework import serializers

from apps.core.serializers import UTCDateTimeField, WritableGeoJSONField
from apps.mobility.models import FocalFollowPoint, FocalFollowSession, TrajectoryEvent

_NOT_SYNCED = ["created_by", "updated_by"]


class FocalFollowSessionSyncSerializer(serializers.ModelSerializer):
    """A focal follow as pulled to the phone and pushed from it (T089). `recorded_by` is output
    only: the server sets it to the user who created the follow."""

    created_at = UTCDateTimeField(required=False)
    started_at = UTCDateTimeField()
    ended_at = UTCDateTimeField(required=False, allow_null=True)

    class Meta:
        model = FocalFollowSession
        exclude = _NOT_SYNCED
        read_only_fields = ["deleted_at", "recorded_by"]


class FocalFollowPointSyncSerializer(serializers.ModelSerializer):
    """A position as the phone pushes it in a `create_batch` row, and as it is pulled.

    The session is the mutation's `entity_id`, so `focal_follow_session` is output only (the pull
    needs it, D-133).
    """

    id = serializers.UUIDField()
    focal_follow_session = serializers.UUIDField(source="session_id", read_only=True)
    created_at = UTCDateTimeField(required=False)
    recorded_at = UTCDateTimeField()
    geometry = WritableGeoJSONField("Point")

    class Meta:
        model = FocalFollowPoint
        exclude = ["session", *_NOT_SYNCED]
        read_only_fields = ["deleted_at"]


class TrajectoryEventSyncSerializer(serializers.ModelSerializer):
    """An event as pulled to the phone and pushed from it. The wire name of `session` is
    `focal_follow_session` (D-133). `derived` is output only (T091 sets it)."""

    focal_follow_session = serializers.PrimaryKeyRelatedField(
        source="session", queryset=FocalFollowSession.objects.all()
    )
    created_at = UTCDateTimeField(required=False)
    occurred_at = UTCDateTimeField()
    ended_at = UTCDateTimeField(required=False, allow_null=True)
    geometry = WritableGeoJSONField("Point", required=False, allow_null=True)

    class Meta:
        model = TrajectoryEvent
        exclude = ["session", *_NOT_SYNCED]
        read_only_fields = ["deleted_at", "derived"]
