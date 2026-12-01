"""pygeoapi's OGC API - EDR collection `weather-grid` (T083), read for a visit's weather (T084).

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
PARAMETERS = ("tas", "hurs", "wind_speed", "rsds")


class EdrError(Exception):
    """pygeoapi could not be reached, refused a request or answered something unexpected."""


class EdrUnreachable(EdrError):
    """No answer at all: a refused connection or a timeout. Trying the next visit is pointless."""


def timestamp(moment):
    """An aware datetime as the provider takes it: UTC with `Z` (an offset answers 500)."""
    return moment.astimezone(UTC).strftime("%Y-%m-%dT%H:%M:%SZ")


def _get(path, params, timeout):
    """The response of a GET on the collection; a 204 (no values) is returned like a 200."""
    url = f"{settings.PYGEOAPI_INTERNAL_URL.rstrip('/')}/collections/{COLLECTION}{path}"
    try:
        response = requests.get(url, params={**params, "f": "json"}, timeout=timeout)
    except (requests.ConnectionError, requests.Timeout) as error:
        raise EdrUnreachable(f"pygeoapi at {url} cannot be reached: {error}") from error
    except requests.RequestException as error:
        raise EdrError(f"the request to {url} failed: {error}") from error
    if response.status_code not in (200, 204):
        raise EdrError(
            f"pygeoapi answered {response.status_code} for {response.url}: {response.text[:300]}"
        )
    return response


def _json(response):
    try:
        return response.json()
    except ValueError as error:
        raise EdrError(f"{response.url} did not answer with JSON: {error}") from error


def collection(timeout=TIMEOUT):
    """The collection's description, which holds its configured temporal extent."""
    return _json(_get("", {}, timeout))


def grid_axes(moment, timeout=TIMEOUT):
    """`(x, y)`, the grid's axes as `{start, stop, num}` of cell centres; y runs north to south.

    No metadata gives the grid's extent (D-127 point 6), so it is read from a `cube` over the whole
    world at one time step: `moment`, a time the grid holds. Read on every call, as pygeoapi reads
    its file on every request, so an export over another area counts at once.
    """
    try:
        response = _get(
            "/cube",
            {"bbox": "-180,-90,180,90", "datetime": timestamp(moment), "parameter-name": "tas"},
            timeout,
        )
    except EdrError as error:
        # The placeholder file pygeoapi starts with has no weather variables (D-127 point 8).
        if "Invalid parameter-name" not in str(error):
            raise
        raise EdrError(
            "the grid is not exported: run `sensor-sim export-grid` (docs/setup/edr.md)"
        ) from error
    if response.status_code == 204:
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


def position(lon, lat, start, end, timeout=TIMEOUT):
    """`(url, body)` of the four parameters at the grid cell nearest `(lon, lat)`, for the hourly
    steps from `start` to `end`, both included. `body` is the CoverageJSON, or None when the grid
    has no values there (204).
    """
    response = _get(
        "/position",
        {
            "coords": f"POINT({lon} {lat})",
            "datetime": f"{timestamp(start)}/{timestamp(end)}",
            "parameter-name": ",".join(PARAMETERS),
        },
        timeout,
    )
    body = None if response.status_code == 204 else _json(response)
    return response.url, body
