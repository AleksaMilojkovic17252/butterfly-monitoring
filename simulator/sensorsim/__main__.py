"""`simulate` (backfill), `live` (a value every 10 minutes) and `export-grid` (NetCDF, T083).

Configuration from the environment: DJANGO_URL, FROST_URL, SIMULATOR_API_TOKEN (an admin's DRF
token), SIMULATOR_PROJECT, SIMULATOR_SEED (also `--project` and `--seed`), and FROST_SIM_USER and
FROST_SIM_PASSWORD (FROST's create-only user, T115; not for `export-grid`).
"""

import argparse
import base64
import logging
import os
import signal
import sys
import time
import uuid
from datetime import UTC, date, datetime, timedelta
from datetime import time as clock_time
from functools import cached_property
from zoneinfo import ZoneInfo

import numpy as np
import simweather

from sensorsim import api, grid, models
from sensorsim.frost import Frost, FrostError, iso

log = logging.getLogger("sensorsim")


class Simulator:
    def __init__(self, options):
        self.project = options.project
        self.seed = options.seed
        self.season_start = options.season_start
        self.django_url = os.environ.get("DJANGO_URL", "http://django:8000")
        self.authorization = f"Token {os.environ['SIMULATOR_API_TOKEN']}"

    @cached_property
    def frost(self):
        """Made when first used: `export-grid` needs no FROST user."""
        user = f"{os.environ['FROST_SIM_USER']}:{os.environ['FROST_SIM_PASSWORD']}"
        return Frost(
            os.environ.get("FROST_URL") or "http://frost:8080/FROST-Server/v1.1",
            authorization=f"Basic {base64.b64encode(user.encode()).decode()}",
        )

    def load(self):
        data = api.stations(self.django_url, self.authorization, self.project)
        project = data["project"]
        log.info(
            "Project %s, %s, weather at %.5f N %.5f E, seed %s, season from %s.",
            project["id"],
            project["time_zone"],
            project["weather_lat"],
            project["weather_lon"],
            self.seed,
            self.season_start,
        )
        for station in data["stations"]:
            log.info(
                "Station %s %s (%s), Datastreams %s, FeatureOfInterest %s.",
                station["code"],
                station["name"],
                station["habitat_type"] or "no habitat type",
                ", ".join(f"{k} {v}" for k, v in station["datastream_ids"].items()),
                station["foi_id"],
            )
        if not data["stations"]:
            log.warning("No registered station: use 'Register in FROST' in the Django admin.")
        return data

    def generate(self, data, last):
        """`(times, [(station, series)])` from the season start to `last`."""
        project = data["project"]
        tz = ZoneInfo(project["time_zone"])
        times = models.grid(self.season_start, last, tz)
        # The same inputs as `simulate_season`, so the sensors agree with the visits' weather.
        weather = {
            day.date: day
            for day in simweather.season(
                self.seed,
                self.season_start,
                times[-1].astimezone(tz).date(),
                project["weather_lat"],
                project["weather_lon"],
            )
        }
        return times, [
            (station, models.station_series(self.seed, station, weather, times, tz))
            for station in data["stations"]
        ]

    def period(self, data, first_day, last_day):
        """`(times, stations, indexes)`: `generate` up to the end of the local day `last_day`, and
        the indexes of the times from the start of `first_day`."""
        tz = ZoneInfo(data["project"]["time_zone"])
        start = datetime.combine(first_day, clock_time(), tzinfo=tz).astimezone(UTC)
        end = datetime.combine(last_day + timedelta(days=1), clock_time(), tzinfo=tz).astimezone(
            UTC
        )
        times, stations = self.generate(data, models.floor_to_step(end - timedelta(seconds=1)))
        return times, stations, [index for index, moment in enumerate(times) if moment >= start]

    def backfill(self, first_day, last_day):
        """Post every missing value of the local days `first_day` to `last_day`. False when a
        station had to be left out."""
        data = self.load()
        if not data["stations"]:
            return False
        times, stations, indexes = self.period(data, first_day, last_day)
        first, last = times[indexes[0]], times[indexes[-1]]
        log.info("%s to %s: %d values per Datastream.", iso(first), iso(last), len(indexes))
        complete, posted, skipped = True, 0, 0
        for station, series in stations:
            problem = self.frost.station_problem(station)
            if problem:
                complete = False
                log.error("Station %s left out: %s", station["code"], problem)
                continue
            for name, values in series.items():
                datastream = station["datastream_ids"][name]
                present = self.frost.existing_times(datastream, first, last)
                rows = [
                    (times[index], float(values[index]))
                    for index in indexes
                    if times[index] not in present
                ]
                self.frost.create_observations(datastream, station["foi_id"], rows)
                posted += len(rows)
                skipped += len(indexes) - len(rows)
                log.info(
                    "%s %s (Datastream %s): %d posted, %d skipped, %d in the Datastream now.",
                    station["code"],
                    name,
                    datastream,
                    len(rows),
                    len(indexes) - len(rows),
                    self.frost.count(datastream),
                )
        log.info("Done: %d posted, %d skipped.", posted, skipped)
        return complete

    def export_grid(self, first_day, last_day, resolution_m, path):
        """Write the full hours of the local days `first_day` to `last_day` as a grid over the
        stations (the same values as FROST's, from the model). False without a station."""
        data = self.load()
        if not data["stations"]:
            return False
        times, stations, indexes = self.period(data, first_day, last_day)
        hours = [index for index in indexes if times[index].minute == 0]
        points = [station for station, _ in stations]
        if len(points) == 1:
            log.warning("One station: every cell of the grid gets its values.")
        lons, lats = grid.grid_axes(points, resolution_m)
        fields = {
            name: grid.interpolate_to_grid(
                [station["lon"] for station in points],
                [station["lat"] for station in points],
                np.column_stack([series[name][hours] for _, series in stations]),
                lons,
                lats,
            )
            for name in models.PROPERTIES
        }
        moments = [times[index] for index in hours]
        grid.write(
            path,
            moments,
            lons,
            lats,
            fields,
            title=f"Simulated weather grid, project {self.project}",
            source=f"simulated (sensorsim, seed {self.seed})",
            history=f"{iso(datetime.now(UTC))} sensorsim export-grid, {resolution_m} m, "
            f"season from {self.season_start}, stations "
            f"{', '.join(station['code'] for station in points)}",
        )
        log.info(
            "Wrote %s (%.1f MB): %d x %d cells of %d m, %.5f to %.5f E, %.5f to %.5f N.",
            path,
            os.path.getsize(path) / 1e6,
            len(lons),
            len(lats),
            resolution_m,
            lons[0],
            lons[-1],
            lats[-1],
            lats[0],
        )
        log.info(
            "%d hourly steps, %s to %s. weather-grid's temporal extent in pygeoapi-config.yml "
            "must be this range; restart pygeoapi after changing it.",
            len(moments),
            iso(moments[0]),
            iso(moments[-1]),
        )
        return True

    def tick(self, moment):
        """Post the values of one 10-minute boundary that FROST does not have yet."""
        data = self.load()
        if not data["stations"]:
            return
        if moment.astimezone(ZoneInfo(data["project"]["time_zone"])).date() < self.season_start:
            log.error("%s is before the season start %s.", iso(moment), self.season_start)
            return
        _, stations = self.generate(data, moment)
        for station, series in stations:
            code = station["code"]
            try:
                problem = self.frost.station_problem(station)
                if problem:
                    log.error("Station %s left out: %s", code, problem)
                    continue
                posted, skipped = [], []
                for name, values in series.items():
                    datastream = station["datastream_ids"][name]
                    if self.frost.existing_times(datastream, moment, moment):
                        skipped.append(name)
                        continue
                    value = float(values[-1])
                    sent = datetime.now(UTC)
                    self.frost.create_observation(datastream, station["foi_id"], moment, value)
                    # The start of the phone's latency measurement (T115).
                    log.info(
                        "POST sent %s: Datastream %s, phenomenonTime %s.",
                        sent.isoformat(timespec="milliseconds").replace("+00:00", "Z"),
                        datastream,
                        iso(moment),
                    )
                    posted.append(f"{name} {value}")
                log.info(
                    "%s %s: posted %s; skipped %s.",
                    code,
                    iso(moment),
                    ", ".join(posted) or "nothing",
                    ", ".join(skipped) or "nothing",
                )
            except FrostError as error:
                log.error("Station %s: %s", code, error)

    def live(self):
        """At every 10-minute boundary, post that boundary's values. Never returns."""
        try:
            self.load()  # shows a wrong token or project now, not after ten minutes
        except api.ApiError as error:
            log.error("%s", error)
        while True:
            due = models.floor_to_step(datetime.now(UTC)) + models.STEP
            log.info("Next tick at %s.", iso(due))
            # Short sleeps, so a suspended laptop or a changed clock is noticed soon.
            while (now := datetime.now(UTC)) < due:
                time.sleep(min(30.0, (due - now).total_seconds()))
            try:
                self.tick(models.floor_to_step(datetime.now(UTC)))
            except (api.ApiError, FrostError) as error:
                log.error("%s", error)


def metres(text):
    """`250m` (or `250`) as 250."""
    try:
        value = int(text.removesuffix("m"))
    except ValueError:
        value = 0
    if value <= 0:
        raise argparse.ArgumentTypeError("give whole metres, e.g. 250m")
    return value


def parse(argv):
    common = argparse.ArgumentParser(add_help=False)
    common.add_argument(
        "--project",
        default=os.environ.get("SIMULATOR_PROJECT") or None,
        metavar="<uuid>",
        help="default: SIMULATOR_PROJECT",
    )
    common.add_argument(
        "--seed",
        type=int,
        default=os.environ.get("SIMULATOR_SEED") or "42",
        help="default: SIMULATOR_SEED, else 42; use the seed of simulate_season",
    )
    common.add_argument(
        "--season-start",
        type=date.fromisoformat,
        default=date(2026, 5, 1),
        help="first day of the simulated weather (default 2026-05-01, as simulate_season --start)",
    )
    parser = argparse.ArgumentParser(prog="sensorsim", description=__doc__.split("\n")[0])
    modes = parser.add_subparsers(dest="mode", required=True)
    simulate = modes.add_parser("simulate", parents=[common], help="backfill a period")
    simulate.add_argument("--from", dest="first", type=date.fromisoformat, required=True)
    simulate.add_argument("--to", dest="last", type=date.fromisoformat, required=True)
    modes.add_parser("live", parents=[common], help="post the current values every 10 minutes")
    export = modes.add_parser("export-grid", parents=[common], help="write a NetCDF weather grid")
    export.add_argument("--resolution", type=metres, required=True, metavar="<metres>m")
    export.add_argument("--from", dest="first", type=date.fromisoformat, required=True)
    export.add_argument("--to", dest="last", type=date.fromisoformat, required=True)
    export.add_argument("--out", required=True, help="e.g. /data/weather_grid.nc")

    options = parser.parse_args(argv)
    if not options.project:
        parser.error("give --project or set SIMULATOR_PROJECT")
    try:
        uuid.UUID(options.project)
    except ValueError:
        parser.error("--project must be a project id (UUID)")
    if not os.environ.get("SIMULATOR_API_TOKEN"):
        parser.error("set SIMULATOR_API_TOKEN to an admin's API token")
    posts = options.mode in ("simulate", "live")
    if posts and not (os.environ.get("FROST_SIM_USER") and os.environ.get("FROST_SIM_PASSWORD")):
        parser.error("set FROST_SIM_USER and FROST_SIM_PASSWORD (docs/setup/mqtt.md)")
    if options.mode in ("simulate", "export-grid"):
        if options.first < options.season_start:
            parser.error("--from is before --season-start")
        if options.last < options.first:
            parser.error("--to is before --from")
    return options


def main(argv=None):
    logging.basicConfig(
        level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s", stream=sys.stdout
    )
    # As process 1 of the container, Python would otherwise ignore `docker stop`.
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(0))
    options = parse(argv)
    simulator = Simulator(options)
    if options.mode == "live":
        simulator.live()
    try:
        if options.mode == "export-grid":
            done = simulator.export_grid(
                options.first, options.last, options.resolution, options.out
            )
        else:
            done = simulator.backfill(options.first, options.last)
        return 0 if done else 1
    except (api.ApiError, FrostError, OSError) as error:
        log.error("%s", error)
        return 1


if __name__ == "__main__":
    sys.exit(main())
