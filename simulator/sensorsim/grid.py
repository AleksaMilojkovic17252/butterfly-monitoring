"""A weather grid over a project's stations (T083, D-127): their simulated series interpolated by
inverse-distance weighting and written as CF NetCDF for pygeoapi's `xarray-edr` provider.

Pure like `models`, apart from writing the file. pygeoapi reads it with an older xarray (2024.2.0)
and netCDF4 (1.6.5), so the file stays plain NETCDF4 with zlib.
"""

import math
import os

import numpy as np
import xarray as xr

METRES_PER_DEGREE = 111_320
# Time steps per chunk of the file: one day of hourly steps.
CHUNK_STEPS = 24
COMMENT = (
    "Doubly synthetic: inverse-distance interpolation (power 2) between simulated stations. "
    "Not a measurement or a weather model."
)

# The model's property: the file's variable and its CF attributes.
VARIABLES = {
    "air_temperature": ("tas", "degC", "air_temperature", "Air temperature"),
    "relative_humidity": ("hurs", "%", "relative_humidity", "Relative humidity"),
    "wind_speed": ("wind_speed", "m s-1", "wind_speed", "Wind speed"),
    "solar_radiation": (
        "rsds",
        "W m-2",
        "surface_downwelling_shortwave_flux_in_air",
        "Global solar radiation",
    ),
}


def _axis(low, high, step):
    """Cell centres `step` apart, centred on `low` to `high`, whose cells cover it; at least two."""
    count = max(math.ceil((high - low) / step), 2)
    first = (low + high - (count - 1) * step) / 2
    return first + step * np.arange(count)


def grid_axes(stations, resolution_m, margin_m=1000):
    """`(lons, lats)` of a grid over the stations' bounding box plus the margin. Longitude ascends;
    latitude descends, or pygeoapi's `cube` answers come out mirrored (D-126)."""
    lons = [station["lon"] for station in stations]
    lats = [station["lat"] for station in stations]
    # Metres in one degree of longitude, at the middle of the area.
    lon_metres = METRES_PER_DEGREE * math.cos(math.radians((min(lats) + max(lats)) / 2))
    lon = _axis(
        min(lons) - margin_m / lon_metres,
        max(lons) + margin_m / lon_metres,
        resolution_m / lon_metres,
    )
    lat = _axis(
        min(lats) - margin_m / METRES_PER_DEGREE,
        max(lats) + margin_m / METRES_PER_DEGREE,
        resolution_m / METRES_PER_DEGREE,
    )
    return lon, lat[::-1]


def interpolate_to_grid(station_lons, station_lats, values, grid_lons, grid_lats, power=2):
    """`values` (time, station) interpolated to (time, lat, lon) by inverse-distance weighting.
    Distances are on a flat plane, which is enough over a project's area."""
    lon, lat = np.meshgrid(grid_lons, grid_lats)
    scale = math.cos(math.radians(float(np.mean(grid_lats))))
    # Metres from every cell to every station: (lat, lon, station).
    east = (lon[..., None] - np.asarray(station_lons)) * scale * METRES_PER_DEGREE
    north = (lat[..., None] - np.asarray(station_lats)) * METRES_PER_DEGREE
    # At least 1 m, so a cell on a station takes its value instead of dividing by zero.
    weights = np.maximum(np.hypot(east, north), 1.0) ** -power
    weights /= weights.sum(axis=-1, keepdims=True)
    return np.einsum("ts,yxs->tyx", values, weights).astype(np.float32)


def write(path, times_utc, lons, lats, fields, *, title, source, history, comment=COMMENT):
    """Write `fields` (`{model property: (time, lat, lon) array}`) as a NetCDF file. The file
    appears under `path` only when complete, so pygeoapi never reads half of one."""
    data = {}
    encoding = {}
    for key, values in fields.items():
        name, units, standard_name, long_name = VARIABLES[key]
        attributes = {"units": units, "standard_name": standard_name, "long_name": long_name}
        data[name] = (("time", "lat", "lon"), values, attributes)
        encoding[name] = {
            "dtype": "float32",
            "zlib": True,
            "complevel": 4,
            "chunksizes": (min(CHUNK_STEPS, len(times_utc)), len(lats), len(lons)),
        }
    # NetCDF times carry no zone: these are UTC.
    times = np.array([moment.replace(tzinfo=None) for moment in times_utc], "datetime64[ns]")
    dataset = xr.Dataset(
        data,
        coords={
            "time": ("time", times, {"standard_name": "time", "axis": "T"}),
            "lat": (
                "lat",
                lats,
                {"units": "degrees_north", "standard_name": "latitude", "axis": "Y"},
            ),
            "lon": (
                "lon",
                lons,
                {"units": "degrees_east", "standard_name": "longitude", "axis": "X"},
            ),
        },
        attrs={
            "Conventions": "CF-1.8",
            "title": title,
            "source": source,
            "history": history,
            "comment": comment,
        },
    )
    encoding["time"] = {"units": "hours since 1970-01-01 00:00:00", "calendar": "standard"}
    # CF allows no fill value on a coordinate.
    encoding["lat"] = {"_FillValue": None}
    encoding["lon"] = {"_FillValue": None}
    partial = f"{path}.tmp"
    try:
        dataset.to_netcdf(partial, format="NETCDF4", engine="netcdf4", encoding=encoding)
        os.replace(partial, path)
    finally:
        if os.path.exists(partial):
            os.remove(partial)
