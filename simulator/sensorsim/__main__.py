"""`simulate` (backfill a period) and `live` (one value per Datastream every 10 minutes).

Configuration from the environment: DJANGO_URL, FROST_URL, SIMULATOR_API_TOKEN (an admin's DRF
token), SIMULATOR_PROJECT, SIMULATOR_SEED (also `--project` and `--seed`), and FROST_SIM_USER and
FROST_SIM_PASSWORD (FROST's create-only user, T115).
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
from zoneinfo import ZoneInfo

import simweather
from sensorsim import api, models
from sensorsim.frost import Frost, FrostError, iso

log = logging.getLogger("sensorsim")


class Simulator:
    def __init__(self, options):
        self.project = options.project
        self.seed = options.seed
        self.season_start = options.season_start
        self.django_url = os.environ.get("DJANGO_URL", "http://django:8000")
        self.authorization = f"Token {os.environ['SIMULATOR_API_TOKEN']}"
        user = f"{os.environ['FROST_SIM_USER']}:{os.environ['FROST_SIM_PASSWORD']}"
        self.frost = Frost(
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

    def backfill(self, first_day, last_day):
        """Post every missing value of the local days `first_day` to `last_day`. False when a
        station had to be left out."""
        data = self.load()
        if not data["stations"]:
            return False
        tz = ZoneInfo(data["project"]["time_zone"])
        start = datetime.combine(first_day, clock_time(), tzinfo=tz).astimezone(UTC)
        end = datetime.combine(last_day + timedelta(days=1), clock_time(), tzinfo=tz).astimezone(
            UTC
        )
        times, stations = self.generate(data, models.floor_to_step(end - timedelta(seconds=1)))
        indexes = [index for index, moment in enumerate(times) if moment >= start]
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

    options = parser.parse_args(argv)
    if not options.project:
        parser.error("give --project or set SIMULATOR_PROJECT")
    try:
        uuid.UUID(options.project)
    except ValueError:
        parser.error("--project must be a project id (UUID)")
    if not os.environ.get("SIMULATOR_API_TOKEN"):
        parser.error("set SIMULATOR_API_TOKEN to an admin's API token")
    if not (os.environ.get("FROST_SIM_USER") and os.environ.get("FROST_SIM_PASSWORD")):
        parser.error("set FROST_SIM_USER and FROST_SIM_PASSWORD (docs/setup/mqtt.md)")
    if options.mode == "simulate":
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
        return 0 if simulator.backfill(options.first, options.last) else 1
    except (api.ApiError, FrostError) as error:
        log.error("%s", error)
        return 1


if __name__ == "__main__":
    sys.exit(main())
