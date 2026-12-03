from django import forms
from django.contrib import admin
from django.contrib.gis.forms.widgets import OSMWidget
from django.db.models import Count, Q
from django.template.loader import render_to_string
from django.utils.translation import gettext_lazy as _

from apps.core.admin import HistoryAdmin, SyncableAdmin
from apps.mobility import services
from apps.mobility.models import FocalFollowSession, TrajectoryEvent


class TrajectoryEventInline(admin.TabularInline):
    """The session's events, read-only: they are recorded on the phone or computed (T091)."""

    model = TrajectoryEvent
    fields = ["occurred_at", "ended_at", "event_type", "plant_resource", "derived", "notes"]
    readonly_fields = fields
    extra = 0
    can_delete = False

    def get_queryset(self, request):
        return (
            super()
            .get_queryset(request)
            .filter(deleted_at__isnull=True)
            .select_related("plant_resource__plant_taxon")
            .order_by("occurred_at")
        )

    def has_add_permission(self, request, obj=None):
        return False

    def has_change_permission(self, request, obj=None):
        return False

    def has_delete_permission(self, request, obj=None):
        return False


@admin.register(FocalFollowSession)
class FocalFollowSessionAdmin(HistoryAdmin, SyncableAdmin):
    """Focal follows are recorded on the phone (T089). An admin may correct only the label, the
    lost-sight tick and the notes; a session of a locked visit opens read-only (T042). The page
    ends with a map of the positions and events, then the events."""

    fixed_fields = [
        "id",
        "project",
        "survey_visit",
        "observation",
        "taxon",
        "started_at",
        "ended_at",
        "position_method",
        "recorded_by",
        "deleted_at",
    ]
    list_display = [
        "started_at",
        "taxon",
        "recorded_by",
        "project",
        "survey_visit",
        "position_method",
        "point_count",
        "lost_sight",
    ]
    list_filter = ["project", "position_method"]
    search_fields = ["taxon__scientific_name", "individual_label", "notes"]
    ordering = ["-started_at"]
    list_select_related = ["taxon", "recorded_by", "project", "survey_visit__transect"]
    inlines = [TrajectoryEventInline]

    def get_queryset(self, request):
        return (
            super()
            .get_queryset(request)
            .annotate(point_count=Count("points", filter=Q(points__deleted_at__isnull=True)))
        )

    def get_fields(self, request, obj=None):
        return [field.name for field in FocalFollowSession._meta.fields] + ["session_map"]

    def get_readonly_fields(self, request, obj=None):
        return [*super().get_readonly_fields(request, obj), *self.fixed_fields, "session_map"]

    def save_model(self, request, obj, form, change):
        services.admin_save_session(obj, request.user, self.get_change_reason(request))

    def has_add_permission(self, request):
        return False

    def has_change_permission(self, request, obj=None):
        if obj is not None and services.is_locked(obj):
            return False
        return super().has_change_permission(request, obj)

    def get_actions(self, request):
        # No soft delete or restore from the admin: only the phone deletes a follow, and the
        # bulk actions would skip the visit lock.
        actions = super().get_actions(request)
        for name in ("soft_delete_selected", "restore_selected"):
            actions.pop(name, None)
        return actions

    @property
    def media(self):
        # OpenLayers as Django's own map widget loads it, so the version stays Django's.
        map_media = forms.Media(
            css={"all": ["mobility/session_map.css"]}, js=["mobility/session_map.js"]
        )
        return super().media + OSMWidget().media + map_media

    @admin.display(description=_("Points"), ordering="point_count")
    def point_count(self, session):
        return session.point_count

    @admin.display(description=_("Map"))
    def session_map(self, session):
        shapes, point_count = services.session_geojson(session)
        return render_to_string(
            "admin/mobility/focalfollowsession/session_map.html",
            {"shapes": shapes, "point_count": point_count, "map_id": f"session-{session.pk}"},
        )
