"""The weather right now at a transect, for the app's auto-fill (T085, D-129): read through
OGC API - EDR and turned into the visit's own fields. Nothing is stored.

The transect's station (`choose_station`, T081) is asked for the last 30 minutes through the
`weather-stations` collection, which is SensorThings through EDR. A transect with no station gets
the `weather-grid` collection at its midpoint, when the time is inside the grid. Every value is
simulated.

The two conversions to the visit's fields are here: wind speed to Beaufort, and solar radiation to
an estimate of the cloud cover.
"""

import math
from datetime import UTC, datetime, timedelta

from apps.environment import edr, edr_snapshots, frost, sta_snapshots

# The values of this long before the asked time count. Short enough for FROST's limit (D-127).
WINDOW = timedelta(minutes=30)
# Below this elevation of the sun, in degrees, the cloud cover is not estimated (D-129).
MIN_SUN_ELEVATION_DEG = 10

# The observed properties the visit's fields need. It has no humidity field, so none is asked for.
PROPERTIES = ("air_temperature", "wind_speed", "solar_radiation")

NO_STATION = "No station near this transect"
NO_VALUES = "No values in the last 30 minutes"


def _round_half_up(value):
    """`value`, not negative, to the nearest integer with .5 going up, as Dart's `round()` does.
    Python's `round()` goes to the even neighbour."""
    return math.floor(value + 0.5)


def beaufort_from_ms(speed):
    """The Beaufort force of a wind speed in m/s, at most 12: B = round((v / 0.836)^(2/3)). The
    same formula as the phone's `beaufortFromMs` (D-124 point 5)."""
    return min(_round_half_up((max(speed, 0) / 0.836) ** (2 / 3)), 12)


def sin_solar_elevation(moment, lat, lon):
    """Sine of the sun's elevation at an aware datetime (NOAA solar calculator equations, without
    refraction). The sensor simulator's `sensorsim.models.sin_solar_elevation` for one instant."""
    unix = moment.timestamp()
    century = (unix / 86400 + 2440587.5 - 2451545) / 36525
    mean_long = math.radians((280.46646 + century * (36000.76983 + century * 0.0003032)) % 360)
    anomaly = math.radians(357.52911 + century * (35999.05029 - 0.0001537 * century))
    eccentricity = 0.016708634 - century * (0.000042037 + 0.0000001267 * century)
    centre = (
        math.sin(anomaly) * (1.914602 - century * (0.004817 + 0.000014 * century))
        + math.sin(2 * anomaly) * (0.019993 - 0.000101 * century)
        + math.sin(3 * anomaly) * 0.000289
    )
    omega = math.radians(125.04 - 1934.136 * century)
    apparent_long = mean_long + math.radians(centre - 0.00569 - 0.00478 * math.sin(omega))
    seconds = 21.448 - century * (46.815 + century * (0.00059 - century * 0.001813))
    obliquity = math.radians(23 + (26 + seconds / 60) / 60 + 0.00256 * math.cos(omega))
    declination = math.asin(math.sin(obliquity) * math.sin(apparent_long))
    y = math.tan(obliquity / 2) ** 2
    # Equation of time, minutes.
    equation = 4 * math.degrees(
        y * math.sin(2 * mean_long)
        - 2 * eccentricity * math.sin(anomaly)
        + 4 * eccentricity * y * math.sin(anomaly) * math.cos(2 * mean_long)
        - 0.5 * y**2 * math.sin(4 * mean_long)
        - 1.25 * eccentricity**2 * math.sin(2 * anomaly)
    )
    solar_minutes = ((unix % 86400) / 60 + equation + 4 * lon) % 1440
    hour_angle = math.radians(solar_minutes / 4 - 180)
    latitude = math.radians(lat)
    return math.sin(latitude) * math.sin(declination) + math.cos(latitude) * math.cos(
        declination
    ) * math.cos(hour_angle)


def clear_sky(moment, lat, lon):
    """The Haurwitz global irradiance under a clear sky, W/m²; 0 with the sun below the horizon."""
    sine = sin_solar_elevation(moment, lat, lon)
    return 1098 * sine * math.exp(-0.057 / sine) if sine > 0 else 0.0


def cloud_estimate(radiation, lat, lon, at):
    """The cloud cover in %, in steps of 10, estimated from measured solar radiation, or None.

    `radiation` is `[(time, W/m²)]`. The inverse of the simulator's Kasten-Czeplak factor
    G = G_clear · (1 − 0.75 c^3.4) (D-120 point 4), with the mean of the measured values and the
    mean clear-sky value at the same times. None without values, or with the sun lower than
    `MIN_SUN_ELEVATION_DEG` at `at`.
    """
    if not radiation:
        return None
    if sin_solar_elevation(at, lat, lon) < math.sin(math.radians(MIN_SUN_ELEVATION_DEG)):
        return None
    measured = sum(float(value) for _, value in radiation) / len(radiation)
    clear = sum(clear_sky(time, lat, lon) for time, _ in radiation) / len(radiation)
    if clear <= 0:  # a window that was dark although the sun is up at `at`
        return None
    # c^3.4, kept in [0, 1]: more radiation than a clear sky gives is a clear sky, and less than
    # a full cover lets through is a full cover.
    power = min(max((1 - measured / clear) / 0.75, 0.0), 1.0)
    cover = power ** (1 / 3.4)
    return _round_half_up(cover * 10) * 10


def _station_parameters(description):
    """`{observed property: (id, name in the answer)}` from the `weather-stations` description,
    whose `parameter_names` maps the ObservedProperty ids to their names. A parameter is asked for
    by id and answered under its name with `+` for spaces (D-126 point 6c)."""
    try:
        ids = {item["name"]: key for key, item in description["parameter_names"].items()}
        parameters = {}
        for key in PROPERTIES:
            name = frost.OBSERVED_PROPERTIES[key]["name"]
            parameters[key] = (ids[name], name.replace(" ", "+"))
        return parameters
    except (KeyError, TypeError, AttributeError) as error:
        raise edr.EdrError(f"{edr.STATIONS} lacks a parameter: {error!r}") from error


def _station_series(body, parameters):
    """`{observed property: [(time, value)]}` of a `locations` answer: one coverage per
    Datastream, each with its own times and one range."""
    series = {key: [] for key in parameters}
    keys = {name: key for key, (_, name) in parameters.items()}
    try:
        for coverage in body["coverages"]:
            times = coverage["domain"]["axes"]["t"]["values"]
            for name, values in coverage["ranges"].items():
                if name in keys:
                    series[keys[name]] += [
                        (datetime.fromisoformat(time), float(value))
                        for time, value in zip(times, values["values"], strict=True)
                        if value is not None
                    ]
    except (KeyError, TypeError, ValueError, AttributeError) as error:
        raise edr.EdrError(f"unexpected CoverageJSON from {edr.STATIONS}: {error!r}") from error
    return series


def _from_station(station, at, timeout):
    """`(query url, temperature, wind m/s, cloud %)` from the station's values of the window; each
    of the three is the mean over the window, or None."""
    parameters = _station_parameters(edr.collection(timeout, name=edr.STATIONS))
    url, body = edr.station_locations(
        station.sensorthings_thing_id,
        [parameter_id for parameter_id, _ in parameters.values()],
        at - WINDOW,
        at,
        timeout,
    )
    if body is None:
        return url, None, None, None
    series = _station_series(body, parameters)
    point = station.geometry
    return (
        url,
        sta_snapshots._mean(series["air_temperature"]),
        sta_snapshots._mean(series["wind_speed"]),
        cloud_estimate(series["solar_radiation"], point.y, point.x, at),
    )


def _from_grid(transect, at, timeout):
    """`(query url, temperature, wind m/s, cloud %)` from the weather grid at the transect's
    midpoint at `at`, or None when the grid does not cover that time and place.

    The grid is hourly, so the 30 minutes before `at` often hold no step: the query is widened to
    the whole hours around them, and temperature and wind are interpolated to `at` (D-129).
    """
    midpoint = transect.geometry.interpolate_normalized(0.5)
    lon, lat = midpoint.x, midpoint.y
    begin, end = edr_snapshots._temporal_extent(edr.collection(timeout))
    if not begin <= at <= end:
        return None
    if not edr_snapshots._inside_grid(lon, lat, edr.grid_axes(begin, timeout)):
        return None
    url, body = edr.position(
        lon,
        lat,
        edr_snapshots._floor_hour(at - WINDOW),
        edr_snapshots._ceil_hour(at),
        timeout,
    )
    if body is None:
        return url, None, None, None
    series, _ = edr_snapshots._parse(body)
    temperature, _ = sta_snapshots._interpolate(series["tas"], at)
    wind, _ = sta_snapshots._interpolate(series["wind_speed"], at)
    # Radiation is not interpolated: the clear sky follows a curve between two hours, so a value on
    # the straight line between them reads as the wrong cloud cover (by up to 30 points, D-129).
    # The estimate takes the hourly values on either side of `at`, each against its own clear sky.
    _, around = sta_snapshots._interpolate(series["rsds"], at)
    return (
        url,
        None if temperature is None else float(temperature),
        None if wind is None else float(wind),
        cloud_estimate(around, lat, lon, at),
    )


def current_weather(transect, at, timeout=sta_snapshots.TRIGGER_TIMEOUT):
    """The answer of `GET /api/v1/weather/current` for a walk of `transect` at the aware datetime
    `at`. Any value may be None; when all are, `reason` says why. Raises `edr.EdrError`.
    """
    # Whole seconds, as the queries send them.
    at = at.astimezone(UTC).replace(microsecond=0)
    station, how = sta_snapshots.choose_station(transect)
    answer = {
        "temperature_c": None,
        "wind_ms": None,
        "wind_beaufort": None,
        "cloud_cover_pct_estimate": None,
        "source": None,
        "station": None,
        "selection": how,
        "window": {"start": at - WINDOW, "end": at},
        "query_url": None,
        "simulated": True,
        "reason": None,
    }
    if station is not None:
        answer["source"] = edr.STATIONS
        answer["station"] = {"id": station.pk, "code": station.code, "name": station.name}
        url, temperature, wind, cloud = _from_station(station, at, timeout)
    else:
        found = _from_grid(transect, at, timeout)
        if found is None:
            return {**answer, "reason": NO_STATION}
        answer["source"] = edr.COLLECTION
        url, temperature, wind, cloud = found

    answer["query_url"] = url
    if temperature is not None:
        answer["temperature_c"] = round(temperature, 1)
    if wind is not None:
        answer["wind_ms"] = round(wind, 1)
        # From the mean itself, not from the rounded figure.
        answer["wind_beaufort"] = beaufort_from_ms(wind)
    answer["cloud_cover_pct_estimate"] = cloud
    if temperature is None and wind is None and cloud is None:
        answer["reason"] = NO_VALUES
    return answer
