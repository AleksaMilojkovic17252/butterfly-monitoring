"""`manage.py fetch_sta_snapshots`: station values for finished visits that lack them, or again for
named visits (T081, D-121). See docs/setup/sensor-simulator.md.
"""

import uuid

from django.core.management.base import BaseCommand, CommandError
from django.db.models import Exists, OuterRef, Q

from apps.environment import frost, sta_snapshots
from apps.environment.models import EnvironmentalSnapshot, SourceType
from apps.surveys.models import SurveyVisit


class Command(BaseCommand):
    help = "Store SensorThings snapshots of finished visits, read from FROST (T081)."

    def add_arguments(self, parser):
        parser.add_argument(
            "--missing",
            action="store_true",
            help="Every finished visit that has no sensorthings snapshot of its own",
        )
        parser.add_argument(
            "--visit",
            action="append",
            type=uuid.UUID,
            default=[],
            help="This visit, again even when it has rows; may be repeated",
        )
        parser.add_argument("--project", type=uuid.UUID, help="Only visits of this project")
        parser.add_argument(
            "--at-observation",
            action="store_true",
            help="Also one row per observation, whatever STA_AT_OBSERVATION_SNAPSHOTS says",
        )
        parser.add_argument(
            "--timeout",
            type=float,
            default=frost.TIMEOUT,
            help="Seconds per FROST request (default %(default)s)",
        )

    def handle(self, *args, **options):
        visit_ids = options["visit"]
        if not options["missing"] and not visit_ids:
            raise CommandError("Give --missing or --visit <uuid>.")

        selected = Q(pk__in=visit_ids)
        if options["missing"]:
            has_rows = EnvironmentalSnapshot.objects.filter(
                survey_visit=OuterRef("pk"),
                source_type=SourceType.SENSORTHINGS,
                observation__isnull=True,
            )
            selected |= ~Q(Exists(has_rows))
        visits = SurveyVisit.objects.alive().filter(
            selected,
            status__in=sta_snapshots.FETCHABLE_STATUSES,
            started_at__isnull=False,
            ended_at__isnull=False,
        )
        if options["project"]:
            visits = visits.filter(project_id=options["project"])
        visits = list(visits.select_related("transect").order_by("started_at", "id"))

        for visit_id in set(visit_ids) - {visit.pk for visit in visits}:
            self.stderr.write(
                f"{visit_id}: skipped: not found, not finished, without times, or of another "
                "project"
            )

        counts = {"stored": 0, "nothing": 0, "failed": 0}
        for visit in visits:
            label = f"{visit.pk} {visit.transect.code}"
            try:
                outcome = sta_snapshots.fetch_visit_snapshots(
                    visit.pk,
                    timeout=options["timeout"],
                    # None leaves it to the setting.
                    at_observation=True if options["at_observation"] else None,
                )
            except frost.FrostUnreachable as error:
                raise CommandError(
                    f"{label}: {error} Stopped: {counts['stored']} of {len(visits)} visit(s) "
                    "stored."
                ) from error
            except frost.FrostError as error:
                self.stderr.write(f"{label}: failed: {error}")
                counts["failed"] += 1
                continue
            self.stdout.write(f"{label}: {outcome}")
            stored = outcome.startswith(sta_snapshots.STORED)
            counts["stored" if stored else "nothing"] += 1

        self.stdout.write(
            f"{len(visits)} visit(s): {counts['stored']} stored, {counts['nothing']} with nothing "
            f"to store, {counts['failed']} failed."
        )
        if counts["failed"]:  # exit 1, so a script does not read the backfill as complete
            raise CommandError(f"{counts['failed']} visit(s) failed.")
