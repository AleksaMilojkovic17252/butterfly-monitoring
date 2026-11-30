"""The four series of a station. Pure: no network and no clock.

A value depends only on the seed, the station (its id, point and habitat), the project's weather
point and the season start. Every series is generated from the season start, and each random
generator is used for one array only, so a longer run begins with exactly the values of a shorter
one: backfill and live mode agree.
"""

import hashlib
import math
from datetime import UTC, datetime, time, timedelta

import numpy as np

STEP = timedelta(minutes=10)

# Added to the air temperature, °C, by habitat type code; any other habitat, or none, adds 0.
HABITAT_OFFSET_C = {
    "dry-grassland": 1.5,
    "ruderal": 1.0,
    "mesic-grassland": 0.0,
    "shrubland": -0.5,
    "wet-meadow": -0.5,
    "forest-edge": -1.0,
}

# The keys of a station's `datastream_ids`, with the decimals a value is rounded to.
PROPERTIES = {
    "air_temperature": 1,
    "relative_humidity": 1,
    "wind_speed": 2,
    "solar_radiation": 1,
}


def floor_to_step(moment):
    """The 10-minute boundary (UTC) at or before `moment`."""
    seconds = int(STEP.total_seconds())
    return datetime.fromtimestamp(int(moment.timestamp() // seconds) * seconds, UTC)


def grid(season_start, last, tz):
    """Every 10-minute UTC instant from local midnight of `season_start` up to `last`, included."""
    midnight = datetime.combine(season_start, time(), tzinfo=tz).astimezone(UTC)
    first = floor_to_step(midnight)
    if first < midnight:
        first += STEP
    count = int((last - first) // STEP) + 1
    return [first + index * STEP for index in range(max(count, 0))]


def _rng(seed, station_id, name):
    # SHA-256, never hash(), which differs between processes (D-109).
    digest = hashlib.sha256(f"{seed}:{station_id}:{name}".encode()).digest()
    return np.random.default_rng(int.from_bytes(digest, "big"))


def _ar1(rng, count, persistence, sd):
    """AR(1) noise with standard deviation `sd`."""
    shocks = rng.standard_normal(count)
    noise = np.empty(count)
    scale = sd * math.sqrt(1 - persistence**2)
    previous = sd * shocks[0]
    for index in range(count):
        if index:
            previous = persistence * previous + scale * shocks[index]
        noise[index] = previous
    return noise


def temperature(rng, hours, t_mean, t_max, habitat_type):
    """Air temperature, °C: simweather's diurnal sine (mean at 09:00, peak at 15:00), the habitat
    offset and AR(1) noise."""
    diurnal = t_mean + (t_max - t_mean) * np.sin(2 * np.pi * (hours - 9) / 24)
    return diurnal + HABITAT_OFFSET_C.get(habitat_type, 0.0) + _ar1(rng, len(hours), 0.9, 0.5)


def relative_humidity(rng, temperature_c, t_mean, raining):
    """%: lower the warmer it is than the day's mean, higher on a rain day, clamped to 20-100."""
    humidity = 65 - 3.5 * (temperature_c - t_mean) + 15 * raining
    return np.clip(humidity + _ar1(rng, len(t_mean), 0.9, 3.0), 20, 100)


def wind_speed(rng, hours, beaufort):
    """m/s: Weibull (k = 2) around the daily Beaufort force, stronger in the afternoon (D-117)."""
    mean = 0.836 * beaufort**1.5
    # 0.84 at night, 1.34 at 15:00; about 1 over a day.
    afternoon = 0.84 + 0.5 * np.maximum(0, np.cos(2 * np.pi * (hours - 15) / 24))
    scale = mean * afternoon / math.gamma(1.5)
    return scale * rng.weibull(2.0, len(hours))


def sin_solar_elevation(times, lat, lon):
    """Sine of the sun's elevation at each UTC instant (NOAA solar calculator equations, without
    refraction)."""
    unix = np.array([moment.timestamp() for moment in times])
    century = (unix / 86400 + 2440587.5 - 2451545) / 36525
    mean_long = np.radians((280.46646 + century * (36000.76983 + century * 0.0003032)) % 360)
    anomaly = np.radians(357.52911 + century * (35999.05029 - 0.0001537 * century))
    eccentricity = 0.016708634 - century * (0.000042037 + 0.0000001267 * century)
    centre = (
        np.sin(anomaly) * (1.914602 - century * (0.004817 + 0.000014 * century))
        + np.sin(2 * anomaly) * (0.019993 - 0.000101 * century)
        + np.sin(3 * anomaly) * 0.000289
    )
    omega = np.radians(125.04 - 1934.136 * century)
    apparent_long = mean_long + np.radians(centre - 0.00569 - 0.00478 * np.sin(omega))
    seconds = 21.448 - century * (46.815 + century * (0.00059 - century * 0.001813))
    obliquity = np.radians(23 + (26 + seconds / 60) / 60 + 0.00256 * np.cos(omega))
    declination = np.arcsin(np.sin(obliquity) * np.sin(apparent_long))
    y = np.tan(obliquity / 2) ** 2
    # Equation of time, minutes.
    equation = 4 * np.degrees(
        y * np.sin(2 * mean_long)
        - 2 * eccentricity * np.sin(anomaly)
        + 4 * eccentricity * y * np.sin(anomaly) * np.cos(2 * mean_long)
        - 0.5 * y**2 * np.sin(4 * mean_long)
        - 1.25 * eccentricity**2 * np.sin(2 * anomaly)
    )
    solar_minutes = ((unix % 86400) / 60 + equation + 4 * lon) % 1440
    hour_angle = np.radians(solar_minutes / 4 - 180)
    latitude = math.radians(lat)
    return math.sin(latitude) * np.sin(declination) + math.cos(latitude) * np.cos(
        declination
    ) * np.cos(hour_angle)


def solar_radiation(times, lat, lon, cloud_pct):
    """W/m²: Haurwitz clear-sky global irradiance times the Kasten-Czeplak cloud factor, 0 while
    the sun is below the horizon."""
    sine = sin_solar_elevation(times, lat, lon)
    up = sine > 0
    clear = np.zeros(len(times))
    clear[up] = 1098 * sine[up] * np.exp(-0.057 / sine[up])
    return clear * (1 - 0.75 * (cloud_pct / 100) ** 3.4)


def station_series(seed, station, weather, times, tz):
    """`{property: array}` for `times` (from `grid`). `station` is a row of `/api/v1/stations`;
    `weather` maps a local date to its `simweather.DailyWeather`."""
    local = [moment.astimezone(tz) for moment in times]
    hours = np.array([moment.hour + moment.minute / 60 for moment in local])
    days = [weather[moment.date()] for moment in local]
    t_mean = np.array([day.t_mean_c for day in days])
    t_max = np.array([day.t_max_c for day in days])
    cloud = np.array([day.cloud_pct for day in days], dtype=float)
    beaufort = np.array([day.wind_beaufort for day in days], dtype=float)
    raining = np.array([day.precipitation != "none" for day in days], dtype=float)

    def rng(name):
        return _rng(seed, station["id"], name)

    air = temperature(rng("air_temperature"), hours, t_mean, t_max, station["habitat_type"])
    series = {
        "air_temperature": air,
        "relative_humidity": relative_humidity(rng("relative_humidity"), air, t_mean, raining),
        "wind_speed": wind_speed(rng("wind_speed"), hours, beaufort),
        "solar_radiation": solar_radiation(times, station["lat"], station["lon"], cloud),
    }
    return {name: np.round(values, PROPERTIES[name]) for name, values in series.items()}
