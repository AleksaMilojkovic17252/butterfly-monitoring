"""Focal follows (T089, D-133): one butterfly followed for a few minutes, with its positions and
events. The tables live in `public`.

The two `*Trajectory` models (T088, D-134) are server-derived MobilityDB tables: created by
`RunSQL` in migration 0003, unmanaged here, and rebuilt only by their SQL functions
(`trajectories.py`). Django has no field for `tgeompoint`, so `trip` and `trip_gaps` are not on
the models; read them with raw SQL."""

from django.conf import settings
from django.contrib.gis.db import models
from simple_history.models import HistoricalRecords

from apps.core.models import SyncableModel


class PositionMethod(models.TextChoices):
    OBSERVER_GPS = "observer_gps", "Observer GPS"
    MANUAL_ESTIMATE = "manual_estimate", "Manual estimate"
    MIXED = "mixed", "Mixed"


class PointMethod(models.TextChoices):
    OBSERVER_GPS = "observer_gps", "Observer GPS"
    MANUAL_ESTIMATE = "manual_estimate", "Manual estimate"


class EventType(models.TextChoices):
    LANDING = "landing", "Landing"
    FEEDING = "feeding", "Feeding"
    RESTING = "resting", "Resting"
    TERRITORIAL = "territorial", "Territorial"
    OVIPOSITION = "oviposition", "Oviposition"
    ROAD_CROSSING = "road_crossing", "Road crossing"
    HABITAT_CHANGE = "habitat_change", "Habitat change"
    LOST_SIGHT = "lost_sight", "Lost sight"
    OTHER = "other", "Other"


class FocalFollowSession(SyncableModel):
    """One individual followed for a few minutes. It belongs to the butterfly observation made
    when the follow started (same taxon, source `focal_follow`) and, optionally, to the visit
    during which it happened; a locked visit locks it too (T042). `recorded_by` is the server's.
    """

    project = models.ForeignKey(
        "projects.Project",
        on_delete=models.PROTECT,
        related_name="focal_follows",
        help_text="Project the focal follow belongs to",
    )
    survey_visit = models.ForeignKey(
        "surveys.SurveyVisit",
        on_delete=models.PROTECT,
        null=True,
        blank=True,
        related_name="focal_follows",
        help_text="Visit during which it happened; empty when off a visit",
    )
    observation = models.OneToOneField(
        "observations.ButterflyObservation",
        on_delete=models.PROTECT,
        related_name="focal_follow",
        help_text="Butterfly observation made when the follow started",
    )
    taxon = models.ForeignKey(
        "catalogues.Taxon",
        on_delete=models.PROTECT,
        help_text="Taxon of the followed individual, as on its observation",
    )
    individual_label = models.CharField(
        max_length=50, blank=True, help_text="Label the observer gave the individual"
    )
    started_at = models.DateTimeField(help_text="When the follow started (UTC, ISO 8601)")
    ended_at = models.DateTimeField(
        null=True, blank=True, help_text="When the follow ended (UTC, ISO 8601)"
    )
    position_method = models.CharField(
        max_length=20,
        choices=PositionMethod.choices,
        help_text="How positions were taken: observer_gps, manual_estimate or mixed",
    )
    recorded_by = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        on_delete=models.PROTECT,
        related_name="+",
        help_text="User who followed the individual",
    )
    lost_sight = models.BooleanField(
        default=False, help_text="The follow ended because the individual was lost from sight"
    )
    notes = models.TextField(blank=True, help_text="Free-text notes on the follow")
    history = HistoricalRecords(table_name="historical_focal_follow_session")

    class Meta:
        db_table = "focal_follow_session"
        constraints = [
            models.CheckConstraint(
                condition=models.Q(position_method__in=PositionMethod.values),
                name="ff_method_valid",
            ),
            models.CheckConstraint(
                condition=models.Q(ended_at__isnull=True)
                | models.Q(ended_at__gte=models.F("started_at")),
                name="ff_times_ok",
            ),
        ]

    def __str__(self):
        return f"{self.taxon.scientific_name} @ {self.started_at:%Y-%m-%d %H:%M}"


class FocalFollowPoint(SyncableModel):
    """One position of a followed individual. Append-only: pushed in batches, never changed, no
    history. Unlike track points (D-060) they are pulled back for the whole project (D-133).

    Two points of a session may carry the same `recorded_at`; both are kept, and T088's
    trajectory rebuild chooses one (D-132.6).
    """

    session = models.ForeignKey(
        FocalFollowSession,
        on_delete=models.CASCADE,
        related_name="points",
        help_text="Focal follow the position belongs to",
    )
    recorded_at = models.DateTimeField(help_text="When the position was taken (UTC, ISO 8601)")
    geometry = models.PointField(srid=4326, help_text="The position, WGS 84")
    accuracy_m = models.DecimalField(
        max_digits=6,
        decimal_places=1,
        null=True,
        blank=True,
        help_text="Horizontal accuracy of the position, metres",
    )
    method = models.CharField(
        max_length=20,
        choices=PointMethod.choices,
        help_text="How the position was taken: observer_gps or manual_estimate",
    )
    sequence_number = models.PositiveIntegerField(help_text="Order of the position in its follow")

    class Meta:
        db_table = "focal_follow_point"
        indexes = [models.Index(fields=["session", "recorded_at"])]
        constraints = [
            models.UniqueConstraint(
                fields=["session", "sequence_number"], name="ff_point_seq_unique"
            ),
            models.CheckConstraint(
                condition=models.Q(method__in=PointMethod.values), name="ff_point_method_valid"
            ),
        ]

    def __str__(self):
        return f"Point {self.sequence_number} @ {self.recorded_at:%Y-%m-%d %H:%M:%S}"


class TrajectoryEvent(SyncableModel):
    """Something the followed individual did, at a time and optionally a place. `derived` is the
    server's: true only for events computed from the trajectory (T091)."""

    session = models.ForeignKey(
        FocalFollowSession,
        on_delete=models.CASCADE,
        related_name="events",
        help_text="Focal follow the event belongs to",
    )
    event_type = models.CharField(
        max_length=20,
        choices=EventType.choices,
        help_text="What happened, e.g. landing, feeding, lost_sight",
    )
    occurred_at = models.DateTimeField(help_text="When it happened or began (UTC, ISO 8601)")
    ended_at = models.DateTimeField(
        null=True, blank=True, help_text="When it ended, for events with a duration (UTC)"
    )
    geometry = models.PointField(
        srid=4326, null=True, blank=True, help_text="Where it happened, WGS 84"
    )
    plant_resource = models.ForeignKey(
        "resources.PlantResourceObservation",
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
        help_text="Plant record of the plant involved",
    )
    derived = models.BooleanField(
        default=False, help_text="True when the server computed it, false when it was recorded"
    )
    notes = models.TextField(blank=True, help_text="Free-text notes on the event")
    history = HistoricalRecords(table_name="historical_trajectory_event")

    class Meta:
        db_table = "trajectory_event"
        indexes = [models.Index(fields=["session", "occurred_at"])]
        constraints = [
            models.CheckConstraint(
                condition=models.Q(event_type__in=EventType.values), name="traj_event_type_valid"
            ),
            models.CheckConstraint(
                condition=models.Q(ended_at__isnull=True)
                | models.Q(ended_at__gte=models.F("occurred_at")),
                name="traj_event_times_ok",
            ),
        ]

    def __str__(self):
        return f"{self.get_event_type_display()} @ {self.occurred_at:%Y-%m-%d %H:%M:%S}"


class FocalFollowTrajectory(models.Model):
    """The positions of one focal follow as a moving point. No row for a deleted session or one
    with fewer than two usable positions. `trip` and `trip_gaps` are read with raw SQL."""

    session = models.OneToOneField(
        "mobility.FocalFollowSession",
        on_delete=models.DO_NOTHING,  # the table's own foreign key cascades
        primary_key=True,
        db_column="session_id",
        help_text="Focal follow the trajectory was built from",
    )
    point_count = models.IntegerField(
        help_text="Positions used, after the accuracy filter and repeated times"
    )
    built_at = models.DateTimeField(help_text="When the trajectory was built (UTC)")

    class Meta:
        managed = False
        db_table = "focal_follow_trajectory"


class VisitRouteTrajectory(models.Model):
    """The walked route of one visit (`survey_track_point`) as a moving point. No row for a deleted
    visit or one with fewer than two usable fixes. `trip` and `trip_gaps` are read with raw SQL."""

    survey_visit = models.OneToOneField(
        "surveys.SurveyVisit",
        on_delete=models.DO_NOTHING,  # the table's own foreign key cascades
        primary_key=True,
        db_column="survey_visit_id",
        help_text="Visit the trajectory was built from",
    )
    point_count = models.IntegerField(
        help_text="Fixes used, after the accuracy filter and repeated times"
    )
    built_at = models.DateTimeField(help_text="When the trajectory was built (UTC)")

    class Meta:
        managed = False
        db_table = "visit_route_trajectory"
