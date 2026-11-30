"""SensorThings environmental snapshots (T081, D-121): the values a sensor station measured during
a visit, read from FROST and stored next to the visit's manual weather.

`fetch_visit_snapshots` does the work for one visit. The visit's completion calls it through
`fetch_after_commit`; the admin action and `manage.py fetch_sta_snapshots` call it directly. It
makes HTTP calls, so nothing calls it inside a transaction that holds locks.
"""

import logging
from bisect import bisect_left
from datetime import datetime
from decimal import ROUND_HALF_UP, Decimal

from django.conf import settings
from django.contrib.gis.db.models.functions import Distance, Length
from django.contrib.gis.measure import D
from django.db import transaction
from django.utils import timezone

from apps.environment import frost
from apps.environment.models import (
    EnvironmentalSnapshot,
    SensorStationLink,
    SnapshotMoment,
    SourceType,
)
from apps.environment.services import is_registered
from apps.surveys.models import SurveyVisit, VisitStatus

logger = logging.getLogger(__name__)

# A finished visit. `locked` counts: these rows are the server's own data about the visit, so
# writing them changes nothing the lock protects (D-121).
FETCHABLE_STATUSES = [
    VisitStatus.COMPLETED,
    VisitStatus.SYNCED,
    VisitStatus.REVIEWED,
    VisitStatus.LOCKED,
]
# How far a station that is not linked to the transect may be from it.
MAX_DISTANCE_M = 5000
# Seconds per request when a completion triggers the fetch: the push's response waits for it.
TRIGGER_TIMEOUT = 5
# Every outcome that wrote rows starts with this.
STORED = "stored"

# Observed property -> (snapshot field, the field's precision).
FIELDS = {
    "air_temperature": ("temperature_c", Decimal("0.1")),
    "relative_humidity": ("relative_humidity_pct", Decimal("0.1")),
    "wind_speed": ("wind_speed_m_s", Decimal("0.01")),
    "solar_radiation": ("solar_radiation_w_m2", Decimal("0.1")),
}


def main_habitat_id(transect):
    """The habitat type with the longest total length over the transect's live sections, or None
    when no section has one. A tie goes to the lowest habitat type id."""
    sections = (
        transect.sections.alive()
        .filter(habitat_type__isnull=False)
        .annotate(length=Length("geometry"))
    )
    lengths = {}
    for section in sections:
        habitat_id = section.habitat_type_id
        lengths[habitat_id] = lengths.get(habitat_id, 0) + section.length.m
    if not lengths:
        return None
    return min(lengths, key=lambda habitat_id: (-lengths[habitat_id], habitat_id))


def _nearest_first(stations, line):
    """The registered ones of `stations`, nearest to `line` first."""
    ordered = stations.annotate(d=Distance("geometry", line)).order_by("d", "code")
    return [station for station in ordered if is_registered(station)]


def choose_station(visit):
    """`(station, how)` for the visit, or `(None, None)`.

    A station linked to the transect, preferring one in the transect's main habitat
    (`linked-habitat`), else the nearest linked one (`linked-nearest`). With none linked, the
    project's nearest station within `MAX_DISTANCE_M` of the transect line (`nearest-5km`).
    Only live, active, registered stations of the visit's project count.
    """
    stations = SensorStationLink.objects.alive().filter(project=visit.project, active=True)
    line = visit.transect.geometry

    linked = _nearest_first(stations.filter(transects=visit.transect), line)
    if linked:
        habitat_id = main_habitat_id(visit.transect)
        for station in linked:
            if habitat_id is not None and station.habitat_type_id == habitat_id:
                return station, "linked-habitat"
        return linked[0], "linked-nearest"

    # `distance_lte`, not `dwithin`, which refuses metres on a geometry in degrees.
    within = stations.filter(geometry__distance_lte=(line, D(m=MAX_DISTANCE_M)))
    close = _nearest_first(within, line)
    if close:
        return close[0], "nearest-5km"
    return None, None


def _series(pages):
    """`[(time, value)]` of the numeric results in the response pages, oldest first."""
    series = []
    for page in pages:
        for row in page["value"]:
            result = row.get("result")
            if isinstance(result, bool) or not isinstance(result, int | float):
                continue
            # An interval `start/end` counts at its start.
            time = datetime.fromisoformat(row["phenomenonTime"].split("/")[0])
            series.append((time, Decimal(str(result))))
    return sorted(series)


def _mean(series):
    return sum(value for _, value in series) / len(series) if series else None


def _nearest(series, moment):
    """The `(time, value)` closest to `moment`, the earlier one of two equally close."""
    return min(series, key=lambda point: abs(point[0] - moment), default=(None, None))


def _interpolate(series, moment):
    """`(value, neighbours)` at `moment`: linear between the values on either side of it, and the
    nearest value before the first or after the last."""
    if not series:
        return None, []
    index = bisect_left(series, moment, key=lambda point: point[0])
    if index == len(series):
        return series[-1][1], [series[-1]]
    after_time, after = series[index]
    if index == 0 or after_time == moment:
        return after, [series[index]]
    before_time, before = series[index - 1]
    share = Decimal((moment - before_time).total_seconds()) / Decimal(
        (after_time - before_time).total_seconds()
    )
    return before + (after - before) * share, [series[index - 1], series[index]]


def _field_values(values):
    """`{observed property: value or None}` as the snapshot's fields, rounded to their precision."""
    fields = {}
    for key, (name, precision) in FIELDS.items():
        value = values[key]
        fields[name] = None if value is None else value.quantize(precision, rounding=ROUND_HALF_UP)
    return fields


def _iso(moment):
    return None if moment is None else moment.isoformat()


def _skipped(visit_id, why):
    logger.warning("visit %s: station values not fetched: %s", visit_id, why)
    return f"skipped: {why}"


def fetch_visit_snapshots(visit_id, *, timeout=frost.TIMEOUT, at_observation=None):
    """Read the station values of the visit's time window from FROST and store them: one
    `visit_mean`, `start` and `end` row, and with `at_observation` (default:
    `settings.STA_AT_OBSERVATION_SNAPSHOTS`) one row per observation seen in the window.

    A second run replaces the values of the same rows. Returns the outcome as a sentence part,
    starting with `STORED` when rows were written. Raises `frost.FrostError`.
    """
    if at_observation is None:
        at_observation = settings.STA_AT_OBSERVATION_SNAPSHOTS
    visit = (
        SurveyVisit.objects.alive()
        .select_related("project", "transect")
        .filter(pk=visit_id)
        .first()
    )
    if visit is None:
        return _skipped(visit_id, "the visit is deleted or does not exist")
    if visit.status not in FETCHABLE_STATUSES:
        return _skipped(visit_id, f"the visit is {visit.status}, not finished")
    if visit.started_at is None or visit.ended_at is None:
        return _skipped(visit_id, "the visit has no start or end time")

    station, how = choose_station(visit)
    if station is None:
        logger.warning("visit %s: no station linked or within 5 km", visit.pk)
        return "no station linked or within 5 km"

    # All requests before any write: a failure part way leaves the stored rows as they were.
    urls, pages, series = {}, {}, {}
    for key in frost.OBSERVED_PROPERTIES:
        frost.check_datastream(station, key, timeout)
        urls[key], pages[key] = frost.fetch_observations(
            station.sensorthings_datastream_ids[key], visit.started_at, visit.ended_at, timeout
        )
        series[key] = _series(pages[key])
    if not any(series.values()):
        logger.warning(
            "visit %s: station %s: no station values in the window; has the sensor simulator "
            "filled it?",
            visit.pk,
            station.code,
        )
        return (
            f"station {station.code} has no values in the window; has the sensor simulator "
            "filled it?"
        )

    common = {
        "station_link": station,
        # Set explicitly: the model's default is False (D-117).
        "is_simulated": True,
        # One row reads four Datastreams: one query URL per line.
        "source_uri": "\n".join(urls.values()),
    }
    selection = {
        "station_link_id": str(station.pk),
        "station_code": station.code,
        "selection": how,
    }
    sources = {
        key: {"datastream_id": station.sensorthings_datastream_ids[key], "url": urls[key]}
        for key in frost.OBSERVED_PROPERTIES
    }

    # (moment, start of the phenomenon time, its end, {property: value}, {property: payload extra})
    rows = [
        (
            SnapshotMoment.VISIT_MEAN,
            visit.started_at,
            visit.ended_at,
            {key: _mean(points) for key, points in series.items()},
            {key: {} for key in series},
        )
    ]
    for moment, time in (
        (SnapshotMoment.START, visit.started_at),
        (SnapshotMoment.END, visit.ended_at),
    ):
        chosen = {key: _nearest(points, time) for key, points in series.items()}
        rows.append(
            (
                moment,
                time,
                None,
                {key: value for key, (_, value) in chosen.items()},
                {key: {"chosen_time": _iso(when)} for key, (when, _) in chosen.items()},
            )
        )

    observations = []
    if at_observation:
        observations = list(
            visit.observations.alive()
            .filter(observed_at__gte=visit.started_at, observed_at__lte=visit.ended_at)
            .order_by("observed_at")
        )

    with transaction.atomic():
        for moment, time_start, time_end, values, extras in rows:
            payload = {
                **selection,
                "datastreams": {
                    key: {**source, "responses": pages[key], **extras[key]}
                    for key, source in sources.items()
                },
            }
            EnvironmentalSnapshot.objects.update_or_create(
                survey_visit=visit,
                source_type=SourceType.SENSORTHINGS,
                moment=moment,
                observation=None,
                defaults={
                    **common,
                    **_field_values(values),
                    "phenomenon_time_start": time_start,
                    "phenomenon_time_end": time_end,
                    "raw_payload_json": payload,
                    "retrieved_at": timezone.now(),
                },
            )
        for observation in observations:
            at = {
                key: _interpolate(points, observation.observed_at) for key, points in series.items()
            }
            # The neighbouring values only: the full responses are on the visit's rows.
            payload = {
                **selection,
                "datastreams": {
                    key: {
                        **source,
                        "neighbours": [
                            {"phenomenonTime": _iso(when), "result": float(value)}
                            for when, value in at[key][1]
                        ],
                    }
                    for key, source in sources.items()
                },
            }
            EnvironmentalSnapshot.objects.update_or_create(
                observation=observation,
                source_type=SourceType.SENSORTHINGS,
                moment=SnapshotMoment.AT_OBSERVATION,
                defaults={
                    **common,
                    **_field_values({key: value for key, (value, _) in at.items()}),
                    "survey_visit": visit,
                    "phenomenon_time_start": observation.observed_at,
                    "raw_payload_json": payload,
                    "retrieved_at": timezone.now(),
                },
            )

    outcome = f"{STORED} start, end and visit_mean from station {station.code} ({how})"
    if at_observation:
        outcome += f" and {len(observations)} at_observation row(s)"
    empty = [key for key, points in series.items() if not points]
    if empty:
        outcome += f"; no values for {', '.join(empty)}"
    return outcome


def fetch_after_commit(visit_id):
    """The `on_commit` callback of a visit's completion (`surveys.services.save_visit`). It never
    raises: the visit is already saved, so a failure is logged and left for the backfill.

    Every error is caught here. `on_commit(robust=True)` cannot do it: its handler in Django
    5.2.18 reads `func.__qualname__`, which a `partial` lacks, and raises instead.
    """
    retry = "Run `manage.py fetch_sta_snapshots --missing`."
    try:
        fetch_visit_snapshots(visit_id, timeout=TRIGGER_TIMEOUT)
    except frost.FrostError as error:
        logger.warning("visit %s: station values not fetched: %s %s", visit_id, error, retry)
    except Exception:  # a bug, a bad FROST_URL, a database error: logged with its traceback
        logger.exception("visit %s: station values not fetched. %s", visit_id, retry)
