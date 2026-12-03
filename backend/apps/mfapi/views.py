"""A read-only subset of OGC API - Moving Features Part 1 under /api/v1/mf/ (T092, D-131, D-136):
the collections and the static part of their features. Admins only, with the credentials of /ogc
(D-010). Writes go through sync."""

from datetime import UTC, datetime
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
# `geojson` (the items are served as application/json, with a null geometry) and not `oas30` (the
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
    """The static part of a moving feature: no temporalGeometry or temporalProperties (D-131.7)."""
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
        "geometry": None,
        "properties": properties,
        "bbox": box,
        "time": time,
        "links": [
            _link(request, "self", "mf-item", collection.id, feature_id),
            _link(request, "collection", "mf-collection", collection.id),
        ],
    }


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
                "follows and observer routes). No Moving Features conformance class is claimed.",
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


class ItemListView(MfView):
    query_parameters = params.ITEMS_PARAMETERS

    @_schema(
        "mf_items",
        "The moving features of a collection without their tracks, ordered by start time. `bbox` "
        "keeps features whose path touches the box at some time; `datetime` keeps those whose "
        "first-to-last position overlaps it. Neither cuts a feature.",
        [
            OpenApiParameter(
                "limit",
                {
                    "type": "integer",
                    "minimum": 1,
                    "maximum": params.LIMIT_MAX,
                    "default": params.LIMIT_DEFAULT,
                },
                description="A larger value is read as the maximum.",
            ),
            OpenApiParameter("offset", {"type": "integer", "minimum": 0, "default": 0}),
            OpenApiParameter(
                "bbox",
                {"oneOf": [_numbers(4), _numbers(6)]},
                style="form",
                explode=False,
                description="west,south,east,north in CRS84, or six numbers with heights "
                "(ignored).",
            ),
            OpenApiParameter(
                "datetime",
                str,
                description="RFC 3339 instant or interval: a/b, ../b, a/..",
            ),
        ],
    )
    def get(self, request, collection_id):
        collection = _collection_or_404(collection_id)
        query = request.query_params
        limit, offset = params.limit(query), params.offset(query)
        boxes, window = params.bbox(query), params.time_window(query)

        matched = queries.count_features(collection, boxes, window)
        rows = queries.list_features(collection, limit, offset, boxes, window)
        links = [_self_link(request)]
        if offset + len(rows) < matched:
            links.append(_page_link(request, "next", limit, offset + limit))
        if offset > 0:
            links.append(_page_link(request, "prev", limit, max(offset - limit, 0)))
        return Response(
            {
                "type": "FeatureCollection",
                "features": [_feature(request, collection, row) for row in rows],
                "timeStamp": _rfc3339(datetime.now(UTC)),
                "numberMatched": matched,
                "numberReturned": len(rows),
                "links": links,
            }
        )


class ItemView(MfView):
    @_schema("mf_item", "One moving feature without its track.")
    def get(self, request, collection_id, feature_id):
        collection = _collection_or_404(collection_id)
        try:
            row = queries.get_feature(collection, UUID(feature_id))
        except ValueError:  # not a UUID
            row = None
        if row is None:
            raise NotFound("Unknown feature.")
        return Response(_feature(request, collection, row))
