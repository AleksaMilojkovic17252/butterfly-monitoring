"""The walk forecast for the phone (T117, D-130): hourly values at a transect's midpoint, read from
pygeoapi's `weather-forecast` collection, which serves the file `forecast.fetch` writes.

These are real ECMWF model values, unlike the rest of the project's weather. Nothing is stored, and
no visit gets them (D-125). What the file and the answer share is here too: the description file
beside the NetCDF, the step length, the horizon and the attribution.
"""

import json
from bisect import bisect_right
from datetime import datetime, timedelta
from decimal import ROUND_UP, Decimal
from pathlib import Path

from django.conf import settings

from apps.environment import edr, edr_snapshots, sta_snapshots, weather_now

# Between two of the file's time steps.
STEP = timedelta(hours=3)
# How far ahead the file and the answer reach.
HORIZON = timedelta(hours=48)

SOURCE = "ECMWF open data (IFS), real model data, not simulated"
# The wording ECMWF's licence asks for, with the year of the run (D-130).
ATTRIBUTION = (
    "This service is based on data and products of the European Centre for Medium-Range Weather "
    "Forecasts (ECMWF). © {year} ECMWF, CC BY 4.0. Modified: cut to the project area and "
    "converted. ECMWF does not accept any liability for errors or omissions in the data."
)

PARAMETERS = ("tas", "wind_speed", "clt", "pr")

NO_FORECAST = "No forecast for this project"
NO_HOURS = "The forecast has no values for the next 48 hours"


def sidecar_path():
    """The `.json` file beside the forecast file: which project and run it holds."""
    return Path(settings.WEATHER_FORECAST_PATH).with_suffix(".json")


def _read_sidecar():
    """`(project id, run time, fetched at, first step)` of the forecast file, or None before the
    first fetch."""
    try:
        text = sidecar_path().read_text()
    except FileNotFoundError:
        return None
    except OSError as error:
        raise edr.EdrError(f"{sidecar_path()} cannot be read: {error}") from error
    try:
        data = json.loads(text)
        return (
            data["project_id"],
            datetime.fromisoformat(data["run_time"]),
            datetime.fromisoformat(data["fetched_at"]),
            datetime.fromisoformat(data["steps"][0]),
        )
    except (ValueError, KeyError, IndexError, TypeError) as error:
        raise edr.EdrError(f"unexpected content in {sidecar_path()}: {error!r}") from error


def _round_up_mm(amount):
    """A precipitation amount (Decimal, mm) to 0.01, rounded up, so that more than 0.1 mm is never
    sent as 0.1, which counts as dry (W06). To four places first, which takes off the file's
    float32 noise."""
    return float(amount.quantize(Decimal("0.0001")).quantize(Decimal("0.01"), ROUND_UP))


def _hours(series, lat, lon, now):
    """The values of every whole hour from the current one to `now` + 48 h that lies inside the
    forecast's steps. `series` is `{parameter: [(time, value)]}` as the grid's.

    Temperature, wind and cloud cover are linear between the two steps around the hour.
    Precipitation is a step's amount at the step's end, so an hour gets its share of the step it
    starts in: the first one that ends after it.
    """
    if not all(series.values()):
        return []
    ends = [time for time, _ in series["pr"]]
    hour = edr_snapshots._floor_hour(now)
    hours = []
    while hour <= now + HORIZON:
        after = bisect_right(ends, hour)  # the first step later than the hour
        if 0 < after < len(ends):
            length = Decimal((ends[after] - ends[after - 1]).total_seconds()) / 3600
            temperature, wind, cloud = (
                float(sta_snapshots._interpolate(series[parameter], hour)[0])
                for parameter in ("tas", "wind_speed", "clt")
            )
            hours.append(
                {
                    "time": hour,
                    "temperature_c": round(temperature, 1),
                    "wind_ms": round(wind, 1),
                    # From the value itself, not from the rounded figure (D-129).
                    "wind_beaufort": weather_now.beaufort_from_ms(wind),
                    "cloud_cover_pct": weather_now._round_half_up(min(max(cloud, 0), 100)),
                    "precipitation_mm": _round_up_mm(series["pr"][after][1] / length),
                    "daylight": weather_now.sin_solar_elevation(hour, lat, lon) > 0,
                }
            )
        hour += timedelta(hours=1)
    return hours


def for_transect(transect, now, timeout=sta_snapshots.TRIGGER_TIMEOUT):
    """The answer of the walk-forecast endpoint for a transect at the aware datetime `now`. When
    there are no hours, `reason` says why. Raises `edr.EdrError`.
    """
    # Halfway along the line, as for the grid values of a visit (D-128).
    midpoint = transect.geometry.interpolate_normalized(0.5)
    lon, lat = midpoint.x, midpoint.y
    answer = {
        "run_time": None,
        "fetched_at": None,
        "point": {"lon": lon, "lat": lat},
        "cell": None,
        "source": SOURCE,
        "attribution": ATTRIBUTION.format(year=now.year),
        "real_data": True,
        "query_url": None,
        "reason": None,
        "hours": [],
    }
    description = _read_sidecar()
    # The file holds one project: the last one fetched.
    if description is None or description[0] != str(transect.project_id):
        return {**answer, "reason": NO_FORECAST}
    _, run_time, fetched_at, first_step = description
    answer["run_time"] = run_time
    answer["fetched_at"] = fetched_at
    answer["attribution"] = ATTRIBUTION.format(year=run_time.year)

    # A point outside the grid would get the nearest cell's values (D-126).
    axes = edr.grid_axes(first_step, timeout, collection=edr.FORECAST)
    if not edr_snapshots._inside_grid(lon, lat, axes):
        return {**answer, "reason": NO_FORECAST}

    # One step on either side, so every hour has a step before and after it.
    start = edr_snapshots._floor_hour(now) - STEP
    end = edr_snapshots._floor_hour(now) + HORIZON + STEP
    url, body = edr.position(
        lon, lat, start, end, timeout, collection=edr.FORECAST, parameters=PARAMETERS
    )
    answer["query_url"] = url
    if body is not None:
        series, cell = edr_snapshots._parse(body, parameters=PARAMETERS, collection=edr.FORECAST)
        answer["cell"] = {"lon": cell[0], "lat": cell[1]}
        answer["hours"] = _hours(series, lat, lon, now)
    if not answer["hours"]:
        answer["reason"] = NO_HOURS
    return answer
