"""Plot one week of every station, read back from FROST (T079): a sanity check of the simulator.

Run from the repository root in evaluation/.venv (evaluation/interop/README.md), with the stack up
and the week backfilled. OGC_AUTH is an admin credential, as for scripts/ogc-smoke.sh:

    OGC_AUTH='Token <key>' evaluation/.venv/bin/python simulator/plot_week.py --project <uuid>

Writes evaluation/simulator/<station code>-week.png.
"""

import argparse
import os
import re
import sys
from datetime import UTC, date, datetime, time, timedelta
from pathlib import Path
from zoneinfo import ZoneInfo

import matplotlib

matplotlib.use("Agg")

import matplotlib.dates as mdates  # noqa: E402
import matplotlib.pyplot as plt  # noqa: E402

from sensorsim import api  # noqa: E402
from sensorsim.frost import Frost, FrostError  # noqa: E402

OUTPUT = Path(__file__).resolve().parents[1] / "evaluation" / "simulator"
PANELS = {
    "air_temperature": "Air temperature, °C",
    "relative_humidity": "Relative humidity, %",
    "wind_speed": "Wind speed, m/s",
    "solar_radiation": "Global solar radiation, W/m²",
}
# One series per panel, so one colour and no legend.
SURFACE, INK, MUTED, GRID, AXIS, LINE = (
    "#fcfcfb",
    "#0b0b0b",
    "#898781",
    "#e1e0d9",
    "#c3c2b7",
    "#2a78d6",
)


def read_week(frost, station, first, last):
    """`{property: (times, results)}` of one station, from FROST."""
    week = {}
    for name in PANELS:
        datastream = station["datastream_ids"][name]
        rows = list(frost.observations(datastream, first, last, "phenomenonTime,result"))
        if not rows:
            raise FrostError(
                f"Datastream {datastream} ({station['code']} {name}) has no value in that week: "
                "backfill it first."
            )
        week[name] = (
            [datetime.fromisoformat(row["phenomenonTime"]) for row in rows],
            [row["result"] for row in rows],
        )
    return week


def draw(station, week, tz, first_day, path):
    figure, axes = plt.subplots(
        len(PANELS), 1, sharex=True, figsize=(11, 9), facecolor=SURFACE, layout="constrained"
    )
    for axis, (name, title) in zip(axes, PANELS.items(), strict=True):
        times, results = week[name]
        axis.plot(times, results, color=LINE, linewidth=1.3, solid_joinstyle="round")
        axis.set_title(f"{title}  ({len(results)} values)", loc="left", fontsize=10, color=INK)
        axis.set_facecolor(SURFACE)
        axis.grid(True, color=GRID, linewidth=0.8)
        axis.tick_params(colors=MUTED, labelsize=9, length=0)
        for side, spine in axis.spines.items():
            spine.set_visible(side == "bottom")
            spine.set_color(AXIS)
        if name != "air_temperature":
            axis.set_ylim(bottom=0)
    axes[-1].xaxis.set_major_locator(mdates.DayLocator(tz=tz))
    axes[-1].xaxis.set_major_formatter(mdates.DateFormatter("%a %d %b", tz=tz))
    last_day = first_day + timedelta(days=6)
    habitat = station["habitat_type"] or "no habitat type"
    figure.suptitle(
        f"{station['code']} {station['name']} (simulated, {habitat})"
        f"\n{first_day} to {last_day}, 10-minute values read from FROST, time axis in {tz.key}",
        x=0.01,
        ha="left",
        fontsize=11,
        color=INK,
    )
    figure.savefig(path, dpi=130)
    plt.close(figure)


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("--project", default=os.environ.get("SIMULATOR_PROJECT"), metavar="<uuid>")
    parser.add_argument(
        "--from",
        dest="first",
        type=date.fromisoformat,
        default=date(2026, 7, 6),
        help="first day of the week (default 2026-07-06)",
    )
    parser.add_argument("--base-url", default="http://localhost:8080", help="nginx")
    options = parser.parse_args()
    authorization = os.environ.get("OGC_AUTH")
    if not options.project:
        parser.error("give --project")
    if not authorization:
        parser.error("set OGC_AUTH to an admin credential, e.g. 'Token <key>'")

    base = options.base_url.rstrip("/")
    try:
        data = api.stations(base, authorization, options.project)
        frost = Frost(f"{base}/sta/v1.1", authorization)
        tz = ZoneInfo(data["project"]["time_zone"])
        first = datetime.combine(options.first, time(), tzinfo=tz).astimezone(UTC)
        end = datetime.combine(options.first + timedelta(days=7), time(), tzinfo=tz)
        last = end.astimezone(UTC) - timedelta(seconds=1)
        OUTPUT.mkdir(parents=True, exist_ok=True)
        for station in data["stations"]:
            path = OUTPUT / f"{re.sub(r'[^A-Za-z0-9_-]', '_', station['code'])}-week.png"
            draw(station, read_week(frost, station, first, last), tz, options.first, path)
            print(f"wrote {path}")
    except (api.ApiError, FrostError) as error:
        sys.exit(str(error))
    if not data["stations"]:
        sys.exit("The project has no registered station.")


if __name__ == "__main__":
    main()
