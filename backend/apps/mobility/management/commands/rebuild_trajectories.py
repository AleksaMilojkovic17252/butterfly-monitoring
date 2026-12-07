"""`manage.py rebuild_trajectories`: build the MobilityDB trajectories of visit routes and focal
follows again (T088, D-134), and the follows' derived events (T091, D-137). The pushes do this
themselves; the command is for data from before T088 or T091, for a failed rebuild, after a change
of the protocol's GPS values and after habitat polygons changed.
"""

import uuid

from django.core.management.base import BaseCommand, CommandError
from django.db import transaction

from apps.mobility import trajectories
from apps.mobility.models import (
    FocalFollowSession,
    FocalFollowTrajectory,
    TrajectoryEvent,
    VisitRouteTrajectory,
)
from apps.surveys.models import SurveyVisit


class Command(BaseCommand):
    help = (
        "Rebuild visit route and focal follow trajectories (T088) and the follows' derived events "
        "(T091). No option: all of them."
    )

    def add_arguments(self, parser):
        parser.add_argument("--project", type=uuid.UUID, help="Only this project's")
        parser.add_argument(
            "--visit",
            action="append",
            type=uuid.UUID,
            default=[],
            help="This visit's route; may be repeated",
        )
        parser.add_argument(
            "--session",
            action="append",
            type=uuid.UUID,
            default=[],
            help="This focal follow; may be repeated",
        )

    def handle(self, *args, **options):
        # Deleted visits and sessions are in scope too: rebuilding one removes its row.
        visits = SurveyVisit.objects.all()
        sessions = FocalFollowSession.objects.all()
        if options["project"]:
            visits = visits.filter(project_id=options["project"])
            sessions = sessions.filter(project_id=options["project"])
        if options["visit"] or options["session"]:
            visits = visits.filter(pk__in=options["visit"])
            sessions = sessions.filter(pk__in=options["session"])

        failed = 0
        for label, queryset, named, rebuild, model in (
            ("visit", visits, options["visit"], trajectories.rebuild_visit, VisitRouteTrajectory),
            (
                "focal follow",
                sessions,
                options["session"],
                trajectories.rebuild_session,
                FocalFollowTrajectory,
            ),
        ):
            ids = list(queryset.order_by("started_at", "pk").values_list("pk", flat=True))
            for missing in set(named) - set(ids):
                self.stderr.write(f"{label} {missing}: not found (or of another project)")
                failed += 1
            written = without = 0
            for pk in ids:
                try:
                    with transaction.atomic():  # one bad parent does not stop the rest
                        rebuild(pk)
                except Exception as error:
                    self.stderr.write(f"{label} {pk}: failed: {error}")
                    failed += 1
                    continue
                if model.objects.filter(pk=pk).exists():
                    written += 1
                else:
                    without += 1
            self.stdout.write(
                f"{label}s: {len(ids)} in scope, {written} trajectories written, {without} "
                "without one (deleted, or fewer than two usable positions)"
            )
        derived = TrajectoryEvent.objects.alive().filter(
            derived=True, session_id__in=sessions.values("pk")
        )
        self.stdout.write(f"derived events of those focal follows: {derived.count()}")
        if failed:
            raise CommandError(f"{failed} failed or not found; see above.")
