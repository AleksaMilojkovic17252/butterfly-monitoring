"""The query parameters of the Moving Features endpoint (T092, D-136), read as OGC API - Features
Part 1 Core 1.0.1 section 7 asks, because `conformance` claims that class. A bad value is a 400 with
the API's usual error body."""

import math
import re

from django.utils.dateparse import parse_datetime
from rest_framework.exceptions import ValidationError

LIMIT_DEFAULT = 10
LIMIT_MAX = 10_000
_OFFSET_MAX = 2**63 - 1  # PostgreSQL's bigint

ITEMS_PARAMETERS = ("limit", "offset", "bbox", "datetime")

# RFC 3339 date-time (section 5.6). parse_datetime alone also takes other ISO 8601 forms.
_DATE_TIME = re.compile(
    r"\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(\.\d+)?(Z|[+-]\d{2}:\d{2})", re.ASCII | re.IGNORECASE
)


def _invalid(name, message):
    return ValidationError({name: [message]})


def refuse_unknown(query, allowed):
    """Core requires 400 for a parameter the API definition does not name."""
    if unknown := sorted(set(query) - set(allowed)):
        raise ValidationError({name: ["Unknown query parameter."] for name in unknown})


def _integer(query, name, default, minimum):
    raw = query.get(name)
    if raw is None:
        return default
    try:
        value = int(raw)
    except ValueError:
        raise _invalid(name, "Not an integer.") from None
    if value < minimum:
        raise _invalid(name, f"Must be at least {minimum}.")
    return value


def limit(query):
    # Above the maximum is not an error: the maximum is used instead.
    return min(_integer(query, "limit", LIMIT_DEFAULT, 1), LIMIT_MAX)


def offset(query):
    return min(_integer(query, "offset", 0, 0), _OFFSET_MAX)


def bbox(query):
    """None, or the boxes (west, south, east, north) in CRS84 a feature may touch: two when the
    given one crosses the antimeridian (west > east). Six numbers add heights, which are checked and
    then ignored: the trajectories are 2D."""
    raw = query.get("bbox")
    if raw is None:
        return None
    try:
        numbers = [float(part) for part in raw.split(",")]
    except ValueError:
        raise _invalid("bbox", "Not a list of numbers.") from None
    if len(numbers) not in (4, 6) or not all(map(math.isfinite, numbers)):
        raise _invalid("bbox", "Give 4 or 6 comma-separated numbers.")
    if len(numbers) == 6:
        west, south, bottom, east, north, top = numbers
        if bottom > top:
            raise _invalid("bbox", "The lower height is above the upper one.")
    else:
        west, south, east, north = numbers
    if not (-180 <= west <= 180 and -180 <= east <= 180 and -90 <= south <= north <= 90):
        raise _invalid("bbox", "Not a CRS84 box: west, south, east, north in degrees.")
    if west > east:
        return [(west, south, 180, north), (-180, south, east, north)]
    return [(west, south, east, north)]


def _instant(text):
    value = None
    if _DATE_TIME.fullmatch(text):
        try:
            value = parse_datetime(text.upper())
        except ValueError:  # e.g. month 13
            pass
    if value is None:
        # An unencoded "+" in an offset arrives as a space and ends up here.
        raise _invalid("datetime", "Not an RFC 3339 date-time with Z or an offset.")
    return value


def time_window(query):
    """None, or (start, end) of `datetime`; an open end is None, an instant is (t, t)."""
    raw = query.get("datetime")
    if raw is None:
        return None
    parts = raw.split("/")
    if len(parts) == 1:
        instant = _instant(raw)
        return instant, instant
    if len(parts) != 2:
        raise _invalid("datetime", "Give an instant or one interval, start/end.")
    start, end = (None if part in ("", "..") else _instant(part) for part in parts)
    if start is None and end is None:
        raise _invalid("datetime", "At least one end of the interval must be given.")
    if start is not None and end is not None and start > end:
        raise _invalid("datetime", "The interval ends before it starts.")
    return start, end
