"""The ECMWF open-data forecast for one project's area (T117, D-130): download, decode, write.

The newest IFS run at 0.25° is read from data.ecmwf.int. Each forecast step is one global GRIB file
of all parameters with an `.index` beside it, so only the byte ranges of the five fields needed are
downloaded. The area around the project is cut out and written as CF NetCDF for pygeoapi's
`weather-forecast` collection, with a `.json` file beside it saying what it holds (`walk_forecast`
reads that one). This is real model data, unlike every other weather value in the project.

Only `manage.py fetch_weather_forecast` imports this module: numpy and xarray stay out of the web
server.
"""

import fcntl
import json
import math
import os
import tempfile
from contextlib import contextmanager
from datetime import timedelta
from pathlib import Path

import numpy as np
import requests
import xarray as xr
from django.conf import settings
from django.contrib.gis.db.models import Extent
from django.utils import timezone

from apps.environment import edr, walk_forecast
from apps.transects.models import Transect

# Degrees between the grid's points.
RESOLUTION = 0.25
# Hours between a run's steps. Every run has them 3 hours apart up to 144 h (D-130).
STEP_HOURS = int(walk_forecast.STEP.total_seconds() // 3600)
# Seconds per request to ECMWF.
TIMEOUT = 30
# 2 m temperature, 10 m wind (u and v), total cloud cover and total precipitation.
PARAMETERS = ("2t", "10u", "10v", "tcc", "tp")
# Time steps per chunk of the file, as in the simulator's grid.
CHUNK_STEPS = 24


class ForecastError(Exception):
    """The forecast could not be downloaded or read. The previous file stays as it was."""


def bounding_box(project):
    """`(west, south, east, north)` to cut out: the extent of the project's study area, else of its
    live transects, widened by one grid cell and snapped outward to the grid."""
    if project.area:
        extent = project.area.extent
    else:
        transects = Transect.objects.alive().filter(project=project)
        extent = transects.aggregate(extent=Extent("geometry"))["extent"]
    if extent is None:
        raise ForecastError("the project has no study area and no transects")
    west, south, east, north = extent
    return (
        (math.floor(west / RESOLUTION) - 1) * RESOLUTION,
        (math.floor(south / RESOLUTION) - 1) * RESOLUTION,
        (math.ceil(east / RESOLUTION) + 1) * RESOLUTION,
        (math.ceil(north / RESOLUTION) + 1) * RESOLUTION,
    )


def _runs(now):
    """The run times of today and yesterday that have started, newest first."""
    today = now.replace(hour=0, minute=0, second=0, microsecond=0)
    runs = [
        today - timedelta(days=days) + timedelta(hours=hour)
        for days in (0, 1)
        for hour in (18, 12, 6, 0)
    ]
    return [run for run in runs if run <= now]


def _steps(run, now):
    """The run's steps, in hours after it, that cover `now` to 48 hours later: from the step at or
    before `now` to the one at or after the end."""
    first = math.floor((now - run) / walk_forecast.STEP) * STEP_HOURS
    last = math.ceil((now + walk_forecast.HORIZON - run) / walk_forecast.STEP) * STEP_HOURS
    return list(range(first, last + 1, STEP_HOURS))


def _url(run, step):
    """The address of a step's files, without `.grib2` or `.index`."""
    base = settings.ECMWF_OPEN_DATA_URL.rstrip("/")
    return f"{base}/{run:%Y%m%d}/{run:%H}z/ifs/0p25/oper/{run:%Y%m%d%H}0000-{step}h-oper-fc"


def _index(session, url):
    """The entries of a step's `.index` (one JSON object per line and GRIB field), or None when the
    step is not published yet (404)."""
    try:
        response = session.get(f"{url}.index", timeout=TIMEOUT)
    except requests.RequestException as error:
        raise ForecastError(f"the request to {url}.index failed: {error}") from error
    if response.status_code == 404:
        return None
    if response.status_code != 200:
        raise ForecastError(f"{url}.index answered {response.status_code}")
    try:
        return [json.loads(line) for line in response.text.splitlines() if line]
    except ValueError as error:
        raise ForecastError(f"{url}.index is not JSON lines: {error}") from error


def _newest_run(session, now):
    """`(run, steps)` of the newest run whose last needed step is published."""
    for run in _runs(now):
        steps = _steps(run, now)
        if _index(session, _url(run, steps[-1])) is not None:
            return run, steps
    raise ForecastError("no run of today or yesterday has the steps needed")


def _byte_range(session, url, offset, length):
    """`length` bytes of a file from `offset`. A server that ignored the range would send the whole
    global file, so the body is read only after a 206."""
    headers = {"Range": f"bytes={offset}-{offset + length - 1}"}
    try:
        with session.get(url, headers=headers, timeout=TIMEOUT, stream=True) as response:
            if response.status_code != 206:
                raise ForecastError(f"{url} answered {response.status_code} for a byte range")
            content = response.content
    except requests.RequestException as error:
        raise ForecastError(f"the request to {url} failed: {error}") from error
    if len(content) != length:
        raise ForecastError(f"{url} sent {len(content)} bytes instead of {length}")
    return content


def _download(session, run, steps, target):
    """Append the five fields of each step to the open binary file `target`: GRIB messages can
    simply be put one after another."""
    for step in steps:
        url = _url(run, step)
        index = _index(session, url)
        if index is None:
            raise ForecastError(f"step {step} h of the {run:%H} UTC run is not published")
        # Surface fields only: some parameters exist on soil or pressure levels too.
        fields = {entry.get("param"): entry for entry in index if entry.get("levtype") == "sfc"}
        for name in PARAMETERS:
            try:
                offset, length = fields[name]["_offset"], fields[name]["_length"]
            except KeyError as error:
                raise ForecastError(f"{url}.index has no field {name}") from error
            target.write(_byte_range(session, f"{url}.grib2", offset, length))


def _read(path, name, box):
    """One parameter of the GRIB file over the box, as a `(step, latitude, longitude)` DataArray
    with its steps in order, latitude descending and longitude from -180 to 180."""
    west, south, east, north = box
    with xr.open_dataset(
        path,
        engine="cfgrib",
        # No index file beside the GRIB: it is read once.
        backend_kwargs={"filter_by_keys": {"shortName": name}, "indexpath": ""},
    ) as dataset:
        (variable,) = dataset.data_vars  # cfgrib's own name, e.g. `t2m` for `2t`
        field = dataset[variable]
        longitude = ((field["longitude"] + 180) % 360 - 180).round(4)
        field = field.assign_coords(longitude=longitude, latitude=field["latitude"].round(4))
        field = field.sortby("longitude").sortby("latitude", ascending=False)
        # Latitude descending, or pygeoapi's `cube` answers come out mirrored (D-126).
        field = field.sel(latitude=slice(north, south), longitude=slice(west, east))
        return field.sortby("step").load()


def _decode(path, run, steps, downloaded, box):
    """The file's contents as a Dataset: the four variables on the steps `steps`. `downloaded` may
    start one step earlier, which only the precipitation needs."""
    fields = {name: _read(path, name, box) for name in PARAMETERS}
    west, south, east, north = box
    shape = (
        len(downloaded),
        round((north - south) / RESOLUTION) + 1,
        round((east - west) / RESOLUTION) + 1,
    )
    # GRIB times are UTC; numpy's carry no zone.
    expected = np.array(
        [(run + timedelta(hours=step)).replace(tzinfo=None) for step in downloaded],
        "datetime64[ns]",
    )
    for name, field in fields.items():
        if field.shape != shape or not np.array_equal(field["valid_time"].values, expected):
            raise ForecastError(f"{name} does not have the expected steps and grid: {field.shape}")

    values = {name: field.values.astype(np.float64) for name, field in fields.items()}
    # Without the extra step before the first one.
    kept = {name: array[-len(steps) :] for name, array in values.items()}

    # `tp` is in metres since the start of the run: a step's amount is the difference to the step
    # before. Before step 0 there is nothing.
    total = values["tp"] * 1000
    if steps[0] == 0:
        total = np.concatenate([np.zeros_like(total[:1]), total])
    amount = np.maximum(np.diff(total, axis=0), 0)  # packing can make a difference barely negative

    variables = {
        "tas": (
            kept["2t"] - 273.15,
            {
                "units": "degC",
                "standard_name": "air_temperature",
                "long_name": "Air temperature at 2 m",
            },
        ),
        "wind_speed": (
            np.hypot(kept["10u"], kept["10v"]),
            {"units": "m s-1", "standard_name": "wind_speed", "long_name": "Wind speed at 10 m"},
        ),
        "clt": (
            np.clip(kept["tcc"] * 100, 0, 100),  # GRIB gives 0 to 1
            {
                "units": "%",
                "standard_name": "cloud_area_fraction",
                "long_name": "Total cloud cover",
            },
        ),
        "pr": (
            amount,
            {
                "units": "mm",
                "standard_name": "precipitation_amount",
                "long_name": "Precipitation",
                "cell_methods": "time: sum",
                "comment": f"Amount in the {STEP_HOURS}-hour step ending at `time`",
            },
        ),
    }
    for name, (array, _) in variables.items():
        # pygeoapi answers 500 for a missing value (D-127 point 8).
        if not np.isfinite(array).all():
            raise ForecastError(f"{name} has missing values")

    first = fields["2t"]
    return xr.Dataset(
        {
            name: (("time", "lat", "lon"), array.astype(np.float32), attributes)
            for name, (array, attributes) in variables.items()
        },
        coords={
            "time": ("time", expected[-len(steps) :], {"standard_name": "time", "axis": "T"}),
            "lat": (
                "lat",
                first["latitude"].values,
                {"units": "degrees_north", "standard_name": "latitude", "axis": "Y"},
            ),
            "lon": (
                "lon",
                first["longitude"].values,
                {"units": "degrees_east", "standard_name": "longitude", "axis": "X"},
            ),
        },
    )


@contextmanager
def _one_at_a_time():
    """Hold a lock on the data directory for a whole fetch. A timer and a run by hand at the same
    time would write the same temporary files, and one's NetCDF could end up beside the other's
    `.json` file."""
    directory = Path(settings.WEATHER_FORECAST_PATH).parent
    try:
        handle = os.open(directory, os.O_RDONLY)
    except OSError as error:
        raise ForecastError(f"{directory} cannot be opened: {error}") from error
    try:
        try:
            fcntl.flock(handle, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except OSError as error:
            raise ForecastError(f"another fetch is running ({error})") from error
        yield
    finally:
        os.close(handle)  # which releases the lock


def _write(dataset, description):
    """Write the NetCDF file and the `.json` file beside it. Both are complete under a temporary
    name before either replaces the old one, so pygeoapi never reads half a file, and a failure
    while writing leaves the old pair. The two renames are not one step: a command killed between
    them leaves the new NetCDF beside the old `.json` file until the next fetch."""
    path = Path(settings.WEATHER_FORECAST_PATH)
    sidecar = walk_forecast.sidecar_path()
    partial, partial_sidecar = Path(f"{path}.tmp"), Path(f"{sidecar}.tmp")
    _, lats, lons = dataset["tas"].shape
    encoding = {
        name: {
            "dtype": "float32",
            "zlib": True,
            "complevel": 4,
            "chunksizes": (min(CHUNK_STEPS, dataset.sizes["time"]), lats, lons),
        }
        for name in dataset.data_vars
    }
    encoding["time"] = {"units": "hours since 1970-01-01 00:00:00", "calendar": "standard"}
    # CF allows no fill value on a coordinate.
    encoding["lat"] = {"_FillValue": None}
    encoding["lon"] = {"_FillValue": None}
    try:
        dataset.to_netcdf(partial, format="NETCDF4", engine="netcdf4", encoding=encoding)
        partial_sidecar.write_text(json.dumps(description, indent=2) + "\n")
        os.replace(partial, path)
        os.replace(partial_sidecar, sidecar)
    except (OSError, RuntimeError) as error:  # netCDF4 raises RuntimeError, e.g. on a full disk
        raise ForecastError(f"{path} cannot be written: {error}") from error
    finally:
        partial.unlink(missing_ok=True)
        partial_sidecar.unlink(missing_ok=True)


def fetch(project):
    """Download the newest run for the project's area and replace the forecast file.

    Returns a summary for the log: `run`, `steps` (hours), `grid` (latitudes, longitudes), `bbox`
    and `downloaded_bytes`. Raises `ForecastError`; after any failure the previous files stay.
    """
    now = timezone.now()
    box = bounding_box(project)
    with (
        _one_at_a_time(),
        requests.Session() as session,
        tempfile.TemporaryDirectory() as directory,
    ):
        run, steps = _newest_run(session, now)
        # One step earlier too, for the first step's precipitation.
        downloaded = steps if steps[0] == 0 else [steps[0] - STEP_HOURS, *steps]
        grib = Path(directory) / "forecast.grib2"
        try:
            with grib.open("wb") as target:
                _download(session, run, downloaded, target)
            size = grib.stat().st_size
        except OSError as error:
            raise ForecastError(f"the download cannot be saved: {error}") from error
        try:
            dataset = _decode(grib, run, steps, downloaded, box)
        except ForecastError:
            raise
        except Exception as error:  # cfgrib, ecCodes and xarray raise many kinds
            raise ForecastError(f"the GRIB fields cannot be read: {error!r}") from error

        run_time, fetched_at = edr.timestamp(run), edr.timestamp(now)
        dataset.attrs = {
            "Conventions": "CF-1.8",
            "title": "ECMWF open data forecast (IFS, 0.25 degrees) for one project's area",
            "institution": "ECMWF",
            "source": walk_forecast.SOURCE,
            "forecast_reference_time": run_time,
            "license": "CC-BY-4.0",
            "attribution": walk_forecast.ATTRIBUTION.format(year=run.year),
            "references": "https://www.ecmwf.int/en/forecasts/datasets/open-data "
            "https://creativecommons.org/licenses/by/4.0/",
            "history": f"{fetched_at} fetch_weather_forecast: IFS run {run_time}, steps "
            f"{steps[0]} to {steps[-1]} h; temperature in degC, wind speed from u and v, cloud "
            "cover in %, precipitation per step",
        }
        _write(
            dataset,
            {
                "project_id": str(project.pk),
                "run_time": run_time,
                "bbox": list(box),
                "steps": [edr.timestamp(run + timedelta(hours=step)) for step in steps],
                "fetched_at": fetched_at,
                "source": walk_forecast.SOURCE,
            },
        )
    _, lats, lons = dataset["tas"].shape
    return {
        "run": run_time,
        "steps": steps,
        "grid": (lats, lons),
        "bbox": box,
        "downloaded_bytes": size,
    }
