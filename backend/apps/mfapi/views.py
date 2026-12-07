"""A read-only subset of OGC API - Moving Features Part 1 under /api/v1/mf/ (T092, T093, D-131,
D-136, D-138): the collections, their features, and each feature's temporal geometry and temporal
properties. Admins only, with the credentials of /ogc (D-010). Writes go through sync."""

import json
from collections.abc import Callable
from dataclasses import dataclass
from datetime import UTC, datetime
from itertools import groupby
from operator import itemgetter
from types import SimpleNamespace
from uuid import UUID

from django.urls import reverse
from drf_spectacular.types import OpenApiTypes
from drf_spectacular.utils import OpenApiParameter, extend_schema
from rest_framework.authentication import TokenAuthentication
from rest_framework.exceptions import NotFound
from rest_framework.negotiation import DefaultContentNegotiation
from rest_framework.renderers import JSONRenderer
from rest_framework.response import Response
from rest_framework.views import APIView
from rest_framework_simplejwt.authentication import JWTAuthentication

from apps.accounts.authentication import OgcBasicAuthentication
from apps.accounts.permissions import IsAdminGroup
from apps.mfapi import params, queries

JSON = "application/json"
CRS84 = "http://www.opengis.net/def/crs/OGC/1.3/CRS84"

# No Moving Features class: Part 1 makes writes mandatory and this endpoint has none (D-131.2). Not
# `geojson` (the items are served as application/json, without a geometry) and not `oas30` (the
# schema is the whole API's and is not checked against that class).
CONFORMS_TO = [
    "http://www.opengis.net/spec/ogcapi-common-1/1.0/conf/core",
    "http://www.opengis.net/spec/ogcapi-common-2/1.0/conf/collections",
    "http://www.opengis.net/spec/ogcapi-features-1/1.0/conf/core",
]


def _link(request, rel, route, *args, media_type=JSON):
    href = request.build_absolute_uri(reverse(route, args=args))
    return {"href": href, "rel": rel, "type": media_type}


def _self_link(request):
    return {"href": request.build_absolute_uri(), "rel": "self", "type": JSON}


def _page_link(request, rel, limit, offset):
    query = request.query_params.copy()
    query["limit"], query["offset"] = str(limit), str(offset)
    href = f"{request.build_absolute_uri(request.path)}?{query.urlencode()}"
    return {"href": href, "rel": rel, "type": JSON}


def _rfc3339(value):
    """UTC with `Z`; MobilityDB's and PostgreSQL's `+00` is not RFC 3339 (D-131.6)."""
    return value.astimezone(UTC).isoformat().replace("+00:00", "Z")


def _collection_or_404(collection_id):
    if collection := queries.COLLECTIONS.get(collection_id):
        return collection
    raise NotFound("Unknown collection.")


def _feature_or_404(collection_id, feature_id):
    """The collection and the row of the feature."""
    collection = _collection_or_404(collection_id)
    try:
        uuid = UUID(feature_id)
    except ValueError:
        row = None
    else:
        row = queries.get_feature(collection, uuid)
    if row is None:
        raise NotFound("Unknown feature.")
    return collection, row


def _paging_links(request, limit, offset, returned, matched):
    links = [_self_link(request)]
    if offset + returned < matched:
        links.append(_page_link(request, "next", limit, offset + limit))
    if offset > 0:
        links.append(_page_link(request, "prev", limit, max(offset - limit, 0)))
    return links


def _describe(request, collection):
    body = {
        "id": collection.id,
        "title": collection.title,
        "description": collection.description,
        "itemType": "movingfeature",
        "crs": [CRS84],
        "links": [
            _link(request, "self", "mf-collection", collection.id),
            _link(request, "items", "mf-items", collection.id),
        ],
    }
    if extent := queries.collection_extent(collection):
        body["extent"] = {
            "spatial": {
                "bbox": [[extent["xmin"], extent["ymin"], extent["xmax"], extent["ymax"]]],
                "crs": CRS84,
            },
            "temporal": {
                "interval": [[_rfc3339(extent["first_instant"]), _rfc3339(extent["last_instant"])]]
            },
        }
    if collection.update_frequency_ms is not None:
        body["updateFrequency"] = collection.update_frequency_ms
    return body


def _feature(request, collection, row):
    """The static part of a moving feature: no temporalGeometry or temporalProperties (D-131.7).
    No `geometry` member either: OGC's movingFeature.yaml does not allow null there (D-140)."""
    box = [row.pop(name) for name in ("xmin", "ymin", "xmax", "ymax")]
    time = [_rfc3339(row.pop(name)) for name in ("first_instant", "last_instant")]
    feature_id = str(row.pop("id"))
    properties = {
        name: _rfc3339(value) if isinstance(value, datetime) else value
        for name, value in row.items()
    }
    return {
        "type": "Feature",
        "id": feature_id,
        "properties": properties,
        "bbox": box,
        "time": time,
        "links": [
            _link(request, "self", "mf-item", collection.id, feature_id),
            _link(request, "collection", "mf-collection", collection.id),
            _link(request, "tgsequence", "mf-tgsequence", collection.id, feature_id),
            _link(request, "tproperties", "mf-tproperties", collection.id, feature_id),
        ],
    }


def _moving_point(feature_id, number, mfjson):
    """An MF-JSON MovingPoint of the API from MobilityDB's `asMFJSON` (D-131.6). Its times follow
    the session's time zone and are written again; `lower_inc` and `upper_inc` are left out, and
    `crs`, so that the defaults hold (CRS84, ISO 8601)."""
    sequence = json.loads(mfjson)
    return {
        "id": f"{feature_id}-{number}",
        "type": "MovingPoint",
        "datetimes": [_rfc3339(datetime.fromisoformat(t)) for t in sequence["datetimes"]],
        "coordinates": sequence["coordinates"],
        "interpolation": "Linear",
    }


def _leaf_point(feature_id, positions):
    return {
        "id": f"{feature_id}-leaf",
        "type": "MovingPoint",
        "datetimes": [_rfc3339(p["moment"]) for p in positions],
        "coordinates": [[round(p["x"], 7), round(p["y"], 7)] for p in positions],
        "interpolation": "Discrete",
    }


# Temporal properties. A value sequence is (the end of its id, [(time, value), ...]).


def _merge_steps(instants):
    """Without the instants of a step series that repeat the value; the last time stays."""
    merged = instants[:1]
    for moment, value in instants[1:]:
        if value != merged[-1][1]:
            merged.append((moment, value))
    if merged[-1][0] != instants[-1][0]:
        merged.append((instants[-1][0], merged[-1][1]))
    return merged


def _behaviour_steps(events, first, last):
    """What the individual was doing, as a step series from the first position to the last, longer
    where events lie outside them. The value is the type of the event that began latest, until the
    next one begins. When it has an `ended_at` and is over, an earlier event with an `ended_at`
    that is still running shows again, and otherwise the value is `none`."""

    def doing(moment):
        begun = [e for e in events if e["occurred_at"] <= moment]
        if not begun:
            return "none"
        latest = begun[-1]
        if latest["ended_at"] is None or latest["ended_at"] > moment:
            return latest["event_type"]
        running = [e for e in begun if e["ended_at"] is not None and e["ended_at"] > moment]
        return running[-1]["event_type"] if running else "none"

    times = {first, last}
    times.update(e["occurred_at"] for e in events)
    times.update(e["ended_at"] for e in events if e["ended_at"] is not None)
    return _merge_steps([(moment, doing(moment)) for moment in sorted(times)])


def _cut(instants, interpolation, start, end):
    """The part of a value sequence from `start` to `end` (`subTemporalValue`). Discrete: the
    instants inside. Step: also the value held at each cut, never beyond the sequence's own ends,
    and nothing when only one moment is left (as `atTime` does for the speed)."""
    if interpolation == "Discrete":
        return [(moment, value) for moment, value in instants if start <= moment <= end]
    low, high = max(start, instants[0][0]), min(end, instants[-1][0])
    if low >= high:
        return []

    def held(at):
        return next(value for moment, value in reversed(instants) if moment <= at)

    inside = [(moment, value) for moment, value in instants if low < moment < high]
    return [(low, held(low)), *inside, (high, held(high))]


def _in_window(sequences, interpolation, window, clip):
    """`datetime` keeps the sequences that overlap it, and with `clip` cuts them to it."""
    if window is None:
        return sequences
    start, end = window
    if clip:
        cut = [(tail, _cut(values, interpolation, start, end)) for tail, values in sequences]
        return [(tail, values) for tail, values in cut if values]
    return [
        (tail, values)
        for tail, values in sequences
        if (end is None or values[0][0] <= end) and (start is None or values[-1][0] >= start)
    ]


def _speed(collection, row, window, clip):
    rows = queries.speeds(collection, row["id"], window, clip)
    sequences = (
        (f"speed-{n}", [(r["moment"], round(r["value"], 3)) for r in group])
        for n, group in groupby(rows, itemgetter("n"))
    )
    return [(tail, values) for tail, values in sequences if len(values) >= 2]


def _behaviour(collection, row, window, clip):
    events = queries.behaviour_events(row["id"])
    steps = _behaviour_steps(events, row["first_instant"], row["last_instant"])
    return _in_window([("behaviour", steps)], "Step", window, clip)


def _accuracy(collection, row, window, clip):
    sequences = []
    for n, group in groupby(queries.follow_points(row["id"]), itemgetter("n")):
        # A tapped position has no accuracy.
        values = [
            (r["recorded_at"], float(r["accuracy_m"])) for r in group if r["accuracy_m"] is not None
        ]
        if values:
            sequences.append((f"accuracy_m-{n}", values))
    return _in_window(sequences, "Discrete", window, clip)


def _method(collection, row, window, clip):
    sequences = [
        (f"method-{n}", _merge_steps([(r["recorded_at"], r["method"]) for r in group]))
        for n, group in groupby(queries.follow_points(row["id"]), itemgetter("n"))
    ]
    return _in_window(sequences, "Step", window, clip)


@dataclass(frozen=True)
class TemporalProperty:
    name: str
    type: str  # OGC API - MF's name of the value type
    interpolation: str
    description: str
    sequences: Callable  # (collection, feature row, window, clip) -> value sequences
    form: str | None = None  # UN/CEFACT code of the unit


SPEED = TemporalProperty(
    "speed",
    "TReal",
    "Step",
    "Ground speed in m/s from the raw positions; their error (a phone's is often 5 to 15 m) makes "
    "it noisy. Where position_method is observer_gps it is the observer's speed.",
    _speed,
    form="MTS",
)
BEHAVIOUR = TemporalProperty(
    "behaviour",
    "TText",
    "Step",
    "The latest recorded or derived event, held until the next one; `none` once an event with an "
    "end is over and no other is running, and before the first. Habitat changes are not in it.",
    _behaviour,
)
ACCURACY = TemporalProperty(
    "accuracy_m",
    "TReal",
    "Discrete",
    "Horizontal accuracy of each position in metres, where the phone gave one.",
    _accuracy,
    form="MTR",
)
METHOD = TemporalProperty(
    "method",
    "TText",
    "Step",
    "How the positions were taken: observer_gps or manual_estimate.",
    _method,
)

PROPERTIES = {
    queries.FOCAL_FOLLOWS.id: {p.name: p for p in (SPEED, BEHAVIOUR, ACCURACY, METHOD)},
    queries.OBSERVER_ROUTES.id: {SPEED.name: SPEED},
}


def _property_header(prop):
    header = {"name": prop.name, "type": prop.type, "description": prop.description}
    if prop.form:
        header["form"] = prop.form
    return header


def _numbers(count):
    return {"type": "array", "items": {"type": "number"}, "minItems": count, "maxItems": count}


def _schema(operation_id, description, parameters=None):
    return extend_schema(
        operation_id=operation_id,
        description=f"{description} Admins only.",
        parameters=parameters,
        responses=OpenApiTypes.OBJECT,
        tags=["mf"],
    )


class _NoFormatParameter(DefaultContentNegotiation):
    """Without DRF's `?format=`: it answers 404 before authentication, and it is not declared, so
    it must get the 400 of any unknown parameter."""

    settings = SimpleNamespace(URL_FORMAT_OVERRIDE=None)


class MfView(APIView):
    # Basic first: DRF takes the 401 challenge from the first class (Basic realm="ogc").
    authentication_classes = [OgcBasicAuthentication, JWTAuthentication, TokenAuthentication]
    permission_classes = [IsAdminGroup]
    renderer_classes = [JSONRenderer]
    content_negotiation_class = _NoFormatParameter
    query_parameters = ()

    def initial(self, request, *args, **kwargs):
        super().initial(request, *args, **kwargs)  # authentication and permission first
        params.refuse_unknown(request.query_params, self.query_parameters)


class LandingView(MfView):
    @_schema("mf_landing", "Landing page of the Moving Features endpoint.")
    def get(self, request):
        return Response(
            {
                "title": "Butterfly monitoring: moving features",
                "description": "A read-only subset of OGC API - Moving Features Part 1 (focal "
                "follows and observer routes). Each feature has tgsequence (with datetime, "
                "subTrajectory and leaf) and tproperties: speed, and for focal follows also "
                "behaviour, accuracy_m and method. No Moving Features conformance class is "
                "claimed.",
                "links": [
                    _link(request, "self", "mf-landing"),
                    _link(request, "conformance", "mf-conformance"),
                    _link(request, "data", "mf-collections"),
                    _link(
                        request,
                        "service-desc",
                        "schema",
                        media_type="application/vnd.oai.openapi",
                    ),
                ],
            }
        )


class ConformanceView(MfView):
    @_schema("mf_conformance", "The conformance classes met: none of Moving Features.")
    def get(self, request):
        return Response({"conformsTo": CONFORMS_TO})


class CollectionListView(MfView):
    @_schema("mf_collections", "The moving-feature collections.")
    def get(self, request):
        return Response(
            {
                "collections": [_describe(request, c) for c in queries.COLLECTIONS.values()],
                "links": [_self_link(request)],
            }
        )


class CollectionView(MfView):
    @_schema("mf_collection", "One collection: focal-follows or observer-routes.")
    def get(self, request, collection_id):
        return Response(_describe(request, _collection_or_404(collection_id)))


_LIMIT = OpenApiParameter(
    "limit",
    {
        "type": "integer",
        "minimum": 1,
        "maximum": params.LIMIT_MAX,
        "default": params.LIMIT_DEFAULT,
    },
    description="A larger value is read as the maximum.",
)
_OFFSET = OpenApiParameter("offset", {"type": "integer", "minimum": 0, "default": 0})
_DATETIME = OpenApiParameter(
    "datetime", str, description="RFC 3339 instant or interval: a/b, ../b, a/.."
)


class ItemListView(MfView):
    query_parameters = params.ITEMS_PARAMETERS

    @_schema(
        "mf_items",
        "The moving features of a collection without their tracks, ordered by start time. `bbox` "
        "keeps features whose path touches the box at some time; `datetime` keeps those whose "
        "first-to-last position overlaps it. Neither cuts a feature.",
        [
            _LIMIT,
            _OFFSET,
            OpenApiParameter(
                "bbox",
                {"oneOf": [_numbers(4), _numbers(6)]},
                style="form",
                explode=False,
                description="west,south,east,north in CRS84, or six numbers with heights "
                "(ignored).",
            ),
            _DATETIME,
        ],
    )
    def get(self, request, collection_id):
        collection = _collection_or_404(collection_id)
        query = request.query_params
        limit, offset = params.limit(query), params.offset(query)
        boxes, window = params.bbox(query), params.time_window(query)

        matched = queries.count_features(collection, boxes, window)
        rows = queries.list_features(collection, limit, offset, boxes, window)
        return Response(
            {
                "type": "FeatureCollection",
                "features": [_feature(request, collection, row) for row in rows],
                "timeStamp": _rfc3339(datetime.now(UTC)),
                "numberMatched": matched,
                "numberReturned": len(rows),
                "links": _paging_links(request, limit, offset, len(rows), matched),
            }
        )


class ItemView(MfView):
    @_schema("mf_item", "One moving feature without its track.")
    def get(self, request, collection_id, feature_id):
        collection, row = _feature_or_404(collection_id, feature_id)
        return Response(_feature(request, collection, row))


class TGSequenceView(MfView):
    query_parameters = params.TGSEQUENCE_PARAMETERS

    @_schema(
        "mf_tgsequence",
        "The track of a feature: one MF-JSON MovingPoint per stretch without a GPS gap. A stretch "
        "of one position is left out. `datetime` keeps the stretches that overlap it, whole; with "
        "`subTrajectory=true` they are cut to it. `leaf` gives the positions at the instants "
        "instead.",
        [
            _LIMIT,
            _OFFSET,
            _DATETIME,
            OpenApiParameter(
                "subTrajectory",
                bool,
                description="Cut to `datetime`, which must then be an interval with both ends.",
            ),
            OpenApiParameter(
                "leaf",
                {
                    "type": "array",
                    "items": {"type": "string", "format": "date-time"},
                    "maxItems": params.LEAF_MAX,
                },
                style="form",
                explode=False,
                description="Strictly increasing instants. One outside the track or in a gap is "
                "left out. Not with `datetime` or `subTrajectory=true`.",
            ),
        ],
    )
    def get(self, request, collection_id, feature_id):
        collection, row = _feature_or_404(collection_id, feature_id)
        query = request.query_params
        limit, offset = params.limit(query), params.offset(query)
        window = params.time_window(query)
        clip = params.clips(query, "subTrajectory")
        instants = params.leaf(query)

        if instants is not None:
            positions = queries.positions_at(collection, row["id"], instants)
            found = [positions] if positions else []
            page = [_leaf_point(row["id"], p) for p in found[offset : offset + limit]]
        else:
            found = queries.track_sequences(collection, row["id"], window, clip)
            page = [
                _moving_point(row["id"], s["n"], s["mfjson"])
                for s in found[offset : offset + limit]
            ]
        return Response(
            {
                "type": "TemporalGeometrySequence",
                "geometrySequence": page,
                "timeStamp": _rfc3339(datetime.now(UTC)),
                "numberMatched": len(found),
                "numberReturned": len(page),
                "links": _paging_links(request, limit, offset, len(page), len(found)),
            }
        )


class TPropertiesView(MfView):
    @_schema("mf_tproperties", "The temporal properties of a feature, without their values.")
    def get(self, request, collection_id, feature_id):
        collection, row = _feature_or_404(collection_id, feature_id)
        listed = [
            {
                **_property_header(prop),
                "links": [
                    _link(request, "self", "mf-tproperty", collection.id, str(row["id"]), name)
                ],
            }
            for name, prop in PROPERTIES[collection.id].items()
        ]
        return Response(
            {
                "temporalProperties": listed,
                "timeStamp": _rfc3339(datetime.now(UTC)),
                "numberMatched": len(listed),
                "numberReturned": len(listed),
                "links": [_self_link(request)],
            }
        )


class TPropertyView(MfView):
    query_parameters = params.TPROPERTY_PARAMETERS

    @_schema(
        "mf_tproperty",
        "The values of a temporal property over time: speed, and for focal follows behaviour, "
        "accuracy_m and method. `datetime` keeps the value sequences that overlap it, whole; with "
        "`subTemporalValue=true` they are cut to it.",
        [
            _DATETIME,
            OpenApiParameter(
                "subTemporalValue",
                bool,
                description="Cut to `datetime`, which must then be an interval with both ends.",
            ),
        ],
    )
    def get(self, request, collection_id, feature_id, property_name):
        collection, row = _feature_or_404(collection_id, feature_id)
        prop = PROPERTIES[collection.id].get(property_name)
        if prop is None:
            raise NotFound("Unknown temporal property.")
        window = params.time_window(request.query_params)
        clip = params.clips(request.query_params, "subTemporalValue")
        return Response(
            {
                **_property_header(prop),
                "valueSequence": [
                    {
                        "id": f"{row['id']}-{tail}",
                        "datetimes": [_rfc3339(moment) for moment, _ in values],
                        "values": [value for _, value in values],
                        "interpolation": prop.interpolation,
                    }
                    for tail, values in prop.sequences(collection, row, window, clip)
                ],
                "timeStamp": _rfc3339(datetime.now(UTC)),
                "links": [_self_link(request)],
            }
        )
