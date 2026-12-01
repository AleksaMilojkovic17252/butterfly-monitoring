"""EDR environmental snapshots (T084, D-128): the values of the `weather-grid` collection at a
transect's midpoint over a visit, stored next to the visit's manual and station values.

Shaped like `sta_snapshots` (T081, D-121): `fetch_visit_snapshots` does the work for one visit, the
visit's completion calls it through `fetch_after_commit`, and `manage.py fetch_edr_snapshots` calls
it directly. It makes HTTP calls, so nothing calls it inside a transaction that holds locks.
"""

import logging
from datetime import UTC, datetime, timedelta
from decimal import Decimal

from django.db import transaction
from django.utils import timezone

from apps.environment import edr, sta_snapshots
from apps.environment.models import EnvironmentalSnapshot, SnapshotMoment, SourceType
from apps.surveys.models import SurveyVisit

logger = logging.getLogger(__name__)

# Grid parameter -> the observed property whose snapshot field and precision it takes.
OBSERVED_PROPERTY = {
    "tas": "air_temperature",
    "hurs": "relative_humidity",
    "wind_speed": "wind_speed",
    "rsds": "solar_radiation",
}


def _floor_hour(moment):
    return moment.astimezone(UTC).replace(minute=0, second=0, microsecond=0)


def _ceil_hour(moment):
    floor = _floor_hour(moment)
    return floor if floor == moment else floor + timedelta(hours=1)


def _temporal_extent(collection):
    """`(begin, end)` of the collection's configured temporal extent."""
    try:
        begin, end = collection["extent"]["temporal"]["interval"][0]
        return datetime.fromisoformat(begin), datetime.fromisoformat(end)
    except (KeyError, IndexError, TypeError, ValueError) as error:
        raise edr.EdrError(f"{edr.COLLECTION} has no usable temporal extent: {error!r}") from error


def _inside_grid(lon, lat, axes):
    """Whether the point is on a cell of the grid: at most half a step beyond the outer centres."""
    for value, axis in zip((lon, lat), axes, strict=True):
        low, high = sorted((axis["start"], axis["stop"]))
        # The provider loads no grid with fewer than two cells along an axis (D-126 point 7d).
        half = (high - low) / (axis["num"] - 1) / 2
        if not low - half <= value <= high + half:
            return False
    return True


def _parse(body, *, parameters=edr.PARAMETERS, collection=edr.COLLECTION):
    """`({parameter: [(time, value)]}, (x, y))` of a `position` answer: the series oldest first, and
    the centre of the cell the values come from. The response's times are UTC without `Z`."""
    try:
        axes = body["domain"]["axes"]
        times = [datetime.fromisoformat(time).replace(tzinfo=UTC) for time in axes["t"]["values"]]
        series = {
            parameter: sorted(
                (time, Decimal(str(value)))
                for time, value in zip(times, body["ranges"][parameter]["values"], strict=True)
                if value is not None
            )
            for parameter in parameters
        }
        cell = (axes["x"]["values"][0], axes["y"]["values"][0])
    except (KeyError, IndexError, TypeError, ValueError, ArithmeticError) as error:
        raise edr.EdrError(f"unexpected CoverageJSON from {collection}: {error!r}") from error
    return series, cell


def _time_weighted_mean(series, start, end):
    """The mean over `[start, end]` of the line through the series' points; None without points."""
    if not series:
        return None
    times = [start, *(time for time, _ in series if start < time < end), end]
    values = [sta_snapshots._interpolate(series, time)[0] for time in times]
    if end <= start:
        return values[0]
    area = sum(
        (values[i] + values[i + 1]) / 2 * Decimal((times[i + 1] - times[i]).total_seconds())
        for i in range(len(times) - 1)
    )
    return area / Decimal((end - start).total_seconds())


def _fields(values):
    """`{grid parameter: value or None}` as the snapshot's fields, rounded as the station's are."""
    return sta_snapshots._field_values(
        {OBSERVED_PROPERTY[parameter]: value for parameter, value in values.items()}
    )


def _skipped(visit_id, why):
    logger.warning("visit %s: grid values not fetched: %s", visit_id, why)
    return f"skipped: {why}"


def fetch_visit_snapshots(visit_id, *, timeout=edr.TIMEOUT):
    """Query the weather grid at the midpoint of the visit's transect and store one `visit_mean`,
    `start` and `end` row.

    The grid is hourly and a visit is often shorter than an hour, so the query asks from the whole
    hour before the visit to the whole hour after it. `start` and `end` are linear between the
    hourly values around the visit's own times, and `visit_mean` is the time-weighted mean of that
    line over the visit.

    A second run replaces the values of the same rows. Returns the outcome as a sentence part,
    starting with `sta_snapshots.STORED` when rows were written. Raises `edr.EdrError`.
    """
    visit = SurveyVisit.objects.alive().select_related("transect").filter(pk=visit_id).first()
    if visit is None:
        return _skipped(visit_id, "the visit is deleted or does not exist")
    if visit.status not in sta_snapshots.FETCHABLE_STATUSES:
        return _skipped(visit_id, f"the visit is {visit.status}, not finished")
    if visit.started_at is None or visit.ended_at is None:
        return _skipped(visit_id, "the visit has no start or end time")

    # Halfway along the line. Degrees are close enough for a transect of about a kilometre.
    midpoint = visit.transect.geometry.interpolate_normalized(0.5)
    lon, lat = midpoint.x, midpoint.y
    first_hour, last_hour = _floor_hour(visit.started_at), _ceil_hour(visit.ended_at)

    begin, end = _temporal_extent(edr.collection(timeout))
    if first_hour < begin or last_hour > end:
        return _skipped(
            visit_id,
            f"outside the weather grid's time range ({edr.timestamp(begin)} to "
            f"{edr.timestamp(end)})",
        )
    # The grid covers one project, so visits of other projects end here.
    if not _inside_grid(lon, lat, edr.grid_axes(begin, timeout)):
        return _skipped(visit_id, "the transect midpoint is outside the weather grid")

    url, body = edr.position(lon, lat, first_hour, last_hour, timeout)
    series, cell = _parse(body) if body is not None else ({}, None)
    if not any(series.values()):
        logger.warning("visit %s: no grid values in the window", visit.pk)
        return "no grid values in the window"

    # (moment, start of the phenomenon time, its end, {parameter: value}, payload extra)
    rows = [
        (
            SnapshotMoment.VISIT_MEAN,
            visit.started_at,
            visit.ended_at,
            {
                parameter: _time_weighted_mean(points, visit.started_at, visit.ended_at)
                for parameter, points in series.items()
            },
            {},
        )
    ]
    for moment, time in (
        (SnapshotMoment.START, visit.started_at),
        (SnapshotMoment.END, visit.ended_at),
    ):
        at = {
            parameter: sta_snapshots._interpolate(points, time)
            for parameter, points in series.items()
        }
        neighbours = {
            parameter: [
                {"time": when.isoformat(), "value": float(value)} for when, value in used_values
            ]
            for parameter, (_, used_values) in at.items()
        }
        rows.append(
            (
                moment,
                time,
                None,
                {parameter: value for parameter, (value, _) in at.items()},
                {"neighbours": neighbours},
            )
        )

    query = {
        "url": url,
        "midpoint": {"lon": lon, "lat": lat},
        "cell": {"x": cell[0], "y": cell[1]},
        "response": body,
    }
    with transaction.atomic():
        for moment, time_start, time_end, values, extra in rows:
            EnvironmentalSnapshot.objects.update_or_create(
                survey_visit=visit,
                source_type=SourceType.EDR,
                moment=moment,
                observation=None,
                defaults={
                    **_fields(values),
                    "station_link": None,
                    # Set explicitly: the model's default is False (D-117).
                    "is_simulated": True,
                    "source_uri": url,
                    "phenomenon_time_start": time_start,
                    "phenomenon_time_end": time_end,
                    "raw_payload_json": {**query, **extra},
                    "retrieved_at": timezone.now(),
                },
            )

    outcome = f"{sta_snapshots.STORED} start, end and visit_mean from the weather grid"
    empty = [parameter for parameter, points in series.items() if not points]
    if empty:
        outcome += f"; no values for {', '.join(empty)}"
    return outcome


def fetch_after_commit(visit_id):
    """The `on_commit` callback of a visit's completion (`surveys.services.save_visit`). It never
    raises, for the reasons `sta_snapshots.fetch_after_commit` gives: the visit is already saved, so
    a failure is logged and left for the backfill.
    """
    retry = "Run `manage.py fetch_edr_snapshots --missing`."
    try:
        fetch_visit_snapshots(visit_id, timeout=sta_snapshots.TRIGGER_TIMEOUT)
    except edr.EdrError as error:
        logger.warning("visit %s: grid values not fetched: %s %s", visit_id, error, retry)
    except Exception:  # a bug, a bad PYGEOAPI_INTERNAL_URL, a database error: with its traceback
        logger.exception("visit %s: grid values not fetched. %s", visit_id, retry)
