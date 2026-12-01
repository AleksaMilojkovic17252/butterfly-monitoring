"""`manage.py fetch_weather_forecast`: the newest ECMWF forecast for one project's area, written for
pygeoapi's `weather-forecast` collection (T117, D-130). Run by hand or from a host timer. See
docs/setup/weather-forecast.md.
"""

import uuid

from django.core.management.base import BaseCommand, CommandError

from apps.environment import forecast
from apps.projects.models import Project


class Command(BaseCommand):
    help = "Download the latest ECMWF forecast for a project's area (T117)."

    def add_arguments(self, parser):
        parser.add_argument("--project", type=uuid.UUID, required=True, help="The project's id")

    def handle(self, *args, **options):
        project = Project.objects.alive().filter(pk=options["project"]).first()
        if project is None:
            raise CommandError(f"There is no project {options['project']}.")
        try:
            summary = forecast.fetch(project)
        except forecast.ForecastError as error:
            raise CommandError(f"{error}. The previous forecast, if any, is unchanged.") from error
        steps = summary["steps"]
        lats, lons = summary["grid"]
        west, south, east, north = summary["bbox"]
        self.stdout.write(
            f"IFS run {summary['run']}\n"
            f"steps: {len(steps)}, {steps[0]} to {steps[-1]} h\n"
            f"grid: {lats} x {lons} cells (latitude x longitude)\n"
            f"bbox: {west},{south},{east},{north}\n"
            f"downloaded: {summary['downloaded_bytes'] / 1e6:.1f} MB of GRIB fields\n"
            f"written for project {project.pk} ({project.name})"
        )
