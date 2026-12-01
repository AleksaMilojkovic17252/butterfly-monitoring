"""pygeoapi's OGC API - EDR collections (T083): `weather-grid`, read for a visit's weather (T084)
and as the auto-fill's fallback (T085), `weather-stations`, which the auto-fill reads, and
`weather-forecast`, real ECMWF data read for the walk forecast (T117).

Containers reach pygeoapi at `settings.PYGEOAPI_INTERNAL_URL`, past nginx, so without a credential.
What the `xarray-edr` provider needs from a caller is in D-126 and D-127: times in UTC ending in
`Z`, an interval and not a single instant for `position`, and a caller that checks the grid's own
extent, because a point outside it gets the nearest cell's values.
"""

from datetime import UTC

import requests
from django.conf import settings

TIMEOUT = 10
COLLECTION = "weather-grid"
# SensorThingsEDR over FROST: every station's values, by Thing id.
STATIONS = "weather-stations"
# The ECMWF forecast of `fetch_weather_forecast`, on the same provider as the grid.
FORECAST = "weather-forecast"
PARAMETERS = ("tas", "hurs", "wind_speed", "rsds")
# What each grid collection answers with while pygeoapi serves the placeholder file it starts with,
# which has no weather variables (D-127 point 8).
NO_FILE = {
    COLLECTION: "the grid is not exported: run `sensor-sim export-grid` (docs/setup/edr.md)",
    FORECAST: "the forecast is not fetched: run `manage.py fetch_weather_forecast` "
    "(docs/setup/weather-forecast.md)",
}


class EdrError(Exception):
    """pygeoapi could not be reached, refused a request or answered something unexpected."""

    def __init__(self, message, *, status=None):
        super().__init__(message)
        # The HTTP status pygeoapi answered with, when it refused a request.
        self.status = status


class EdrUnreachable(EdrError):
    """No answer at all: a refused connection or a timeout. Trying the next visit is pointless."""


def timestamp(moment):
    """An aware datetime as the provider takes it: UTC with `Z` (an offset answers 500)."""
    return moment.astimezone(UTC).strftime("%Y-%m-%dT%H:%M:%SZ")


def _get(path, params, timeout, *, collection=COLLECTION):
    """The response of a GET on a collection; a 204 (no values) is returned like a 200."""
    url = f"{settings.PYGEOAPI_INTERNAL_URL.rstrip('/')}/collections/{collection}{path}"
    try:
        response = requests.get(url, params={**params, "f": "json"}, timeout=timeout)
    except (requests.ConnectionError, requests.Timeout) as error:
        raise EdrUnreachable(f"pygeoapi at {url} cannot be reached: {error}") from error
    except requests.RequestException as error:
        raise EdrError(f"the request to {url} failed: {error}") from error
    if response.status_code not in (200, 204):
        raise EdrError(
            f"pygeoapi answered {response.status_code} for {response.url}: {response.text[:300]}",
            status=response.status_code,
        )
    return response


def _json(response):
    try:
        return response.json()
    except ValueError as error:
        raise EdrError(f"{response.url} did not answer with JSON: {error}") from error


def collection(timeout=TIMEOUT, *, name=COLLECTION):
    """A collection's description, which holds its configured temporal extent and, for
    `weather-stations`, its parameters."""
    return _json(_get("", {}, timeout, collection=name))


def station_locations(thing_id, parameter_ids, start, end, timeout=TIMEOUT):
    """`(url, body)` of the parameters at one station's `locations` (its FROST Thing id) from
    `start` to `end`, both included. `body` is a CoverageJSON collection with one coverage per
    Datastream, or None when the station has no values there (204).
    """
    response = _get(
        f"/locations/{thing_id}",
        {
            "datetime": f"{timestamp(start)}/{timestamp(end)}",
            "parameter-name": ",".join(parameter_ids),
        },
        timeout,
        collection=STATIONS,
    )
    body = None if response.status_code == 204 else _json(response)
    return response.url, body


def grid_axes(moment, timeout=TIMEOUT, *, collection=COLLECTION):
    """`(x, y)`, a grid collection's axes as `{start, stop, num}` of cell centres; y runs north to
    south.

    No metadata gives the grid's extent (D-127 point 6), so it is read from a `cube` over the whole
    world at one time step: `moment`, a time the grid holds. Read on every call, as pygeoapi reads
    its file on every request, so an export over another area counts at once.
    """
    try:
        response = _get(
            "/cube",
            {"bbox": "-180,-90,180,90", "datetime": timestamp(moment), "parameter-name": "tas"},
            timeout,
            collection=collection,
        )
    except EdrError as error:
        if "Invalid parameter-name" not in str(error):
            raise
        raise EdrError(NO_FILE[collection]) from error
    if response.status_code == 204:
        if collection == FORECAST:
            raise EdrError(
                f"the forecast file has no values at {timestamp(moment)}, the first step its "
                ".json file names: fetch the forecast again (docs/setup/weather-forecast.md)"
            )
        raise EdrError(
            f"the grid has no values at {timestamp(moment)}, the start of the configured "
            "range: export that range or change the range in the pygeoapi config "
            "(docs/setup/edr.md)"
        )
    try:
        axes = _json(response)["domain"]["axes"]
        return tuple(
            {key: axes[name][key] for key in ("start", "stop", "num")} for name in ("x", "y")
        )
    except (KeyError, TypeError) as error:
        raise EdrError(f"unexpected CoverageJSON from {response.url}: {error!r}") from error


def position(
    lon, lat, start, end, timeout=TIMEOUT, *, collection=COLLECTION, parameters=PARAMETERS
):
    """`(url, body)` of the parameters at the grid cell nearest `(lon, lat)`, for the time steps
    from `start` to `end`, both included. `body` is the CoverageJSON, or None when the grid has no
    values there (204).
    """
    response = _get(
        "/position",
        {
            "coords": f"POINT({lon} {lat})",
            "datetime": f"{timestamp(start)}/{timestamp(end)}",
            "parameter-name": ",".join(parameters),
        },
        timeout,
        collection=collection,
    )
    body = None if response.status_code == 204 else _json(response)
    return response.url, body
