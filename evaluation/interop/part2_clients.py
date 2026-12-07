"""Client code for the Part 2 interoperability evaluation (T095): SensorThings, EDR, Moving
Features.

Used by `part2-clients.ipynb` and `timing.py`. Plain `requests`, no OGC client library. The same
EDR functions run against this project's pygeoapi and against FMI's EDR server; nothing in them
knows which.

The admin credential is read from a header file (`Authorization: Token <key>`, chmod 600; see
docs/setup/ogc-access.md) and is only sent to this project's server, never to FMI.
"""

import json
import os
import time
from pathlib import Path

import pandas as pd
import requests
import yaml
from jsonschema import Draft7Validator
from jsonschema.exceptions import best_match
from referencing import Registry, Resource
from referencing.jsonschema import DRAFT7

HERE = Path(__file__).resolve().parent
SCHEMAS = HERE / "mf-schemas"
COVJSON = "application/vnd.cov+json"


def load_headers(path="~/.ogc-header"):
    """The `Authorization` header from the header file, as a dict for `requests`."""
    with open(os.path.expanduser(path)) as f:
        name, value = f.read().strip().split(":", 1)
    return {name.strip(): value.strip()}


def get(url, params=None, headers=None, accept="application/json", timeout=60):
    """GET with a timer. Returns (response, milliseconds); does not raise on an HTTP error."""
    h = {"Accept": accept, **(headers or {})}
    start = time.perf_counter()
    r = requests.get(url, params=params, headers=h, timeout=timeout)
    return r, (time.perf_counter() - start) * 1000


# SensorThings API ---------------------------------------------------------------------------------


def sta_list(base, path, params=None, headers=None, max_pages=50):
    """All entities of a SensorThings list, following `@iot.nextLink`. Returns (rows, pages)."""
    url, rows, pages = f"{base}/{path}", [], 0
    while url and pages < max_pages:
        r, _ = get(url, params=params, headers=headers)
        r.raise_for_status()
        body = r.json()
        rows.extend(body["value"])
        pages += 1
        url, params = body.get("@iot.nextLink"), None  # the next link carries the query
    return rows, pages


# EDR ----------------------------------------------------------------------------------------------


def edr_collection(base, collection, headers=None):
    """Collection metadata: the queries it offers and its parameter names."""
    r, _ = get(f"{base}/collections/{collection}", params={"f": "json"}, headers=headers)
    r.raise_for_status()
    meta = r.json()
    return {
        "queries": sorted((meta.get("data_queries") or {}).keys()),
        "parameters": sorted((meta.get("parameter_names") or {}).keys()),
        "temporal": (meta.get("extent") or {}).get("temporal", {}).get("interval"),
        "license": [link["href"] for link in meta.get("links", []) if link.get("rel") == "license"],
    }


def edr_query(base, collection, query, headers=None, **params):
    """An EDR data query (`position`, `area`, `cube`, `locations/<id>`, `items`, ...).

    No `f` parameter: pygeoapi wants `f=json` and FMI `f=CoverageJSON`, each refusing the other's
    with 400, so the format is asked for with the `Accept` header, which both honour. Keyword names
    use `_` for `-` (`parameter_name=` is sent as `parameter-name=`).
    Returns (response, milliseconds).
    """
    params = {k.replace("_", "-"): v for k, v in params.items()}
    return get(f"{base}/collections/{collection}/{query}", params, headers, accept=COVJSON)


def _axis_values(axis):
    if "values" in axis:
        return axis["values"]
    num = axis["num"]  # a regular axis: start, stop, num
    if num == 1:
        return [axis["start"]]
    step = (axis["stop"] - axis["start"]) / (num - 1)
    return [axis["start"] + i * step for i in range(num)]


def coverage_to_frame(doc):
    """A CoverageJSON `Coverage` or `CoverageCollection` as one long table.

    Columns: coverage (its id or index), parameter, t, x, y, value, unit. Handles NdArray ranges
    with any order of axes, axes given as values or as start/stop/num, and parameters declared on
    the collection (pygeoapi's SensorThings provider) or on each coverage.
    """
    if doc.get("type") == "CoverageCollection":
        coverages, shared = doc["coverages"], doc.get("parameters", {})
    else:
        coverages, shared = [doc], {}
    rows = []
    for index, cov in enumerate(coverages):
        axes = {name: _axis_values(a) for name, a in cov["domain"]["axes"].items()}
        declared = {**shared, **cov.get("parameters", {})}
        for name, rng in cov["ranges"].items():
            unit = (declared.get(name, {}).get("unit") or {}).get("symbol")
            if isinstance(unit, dict):
                unit = unit.get("value")
            names = rng.get("axisNames", [])
            shape = rng.get("shape", [])
            for flat, value in enumerate(rng["values"]):
                position, rest = {}, flat
                for axis, size in reversed(list(zip(names, shape, strict=True))):
                    position[axis] = axes[axis][rest % size]
                    rest //= size
                row = {"coverage": cov.get("id", index), "parameter": name, "value": value}
                for axis in ("t", "x", "y"):
                    one = axes.get(axis, [None])
                    row[axis] = position.get(axis, one[0] if len(one) == 1 else None)
                row["unit"] = unit
                rows.append(row)
    frame = pd.DataFrame(rows, columns=["coverage", "parameter", "t", "x", "y", "value", "unit"])
    # pygeoapi's grids give times without a zone (D-126); they are UTC.
    frame["t"] = pd.to_datetime(frame["t"], utc=True, format="ISO8601")
    return frame


# Moving Features ----------------------------------------------------------------------------------
# The OGC schemas are kept in mf-schemas/, laid out as on schemas.opengis.net. A $ref to a file that
# is not there yet is downloaded once and saved, so a later run works offline.

_ROOT = "https://schemas.opengis.net/"
_API = _ROOT + "ogcapi/movingfeatures/part1/1.0/openapi/schemas/"


def _retrieve(uri):
    if not uri.startswith(_ROOT):
        raise ValueError(f"schema outside schemas.opengis.net: {uri}")
    local = SCHEMAS / uri[len(_ROOT) :]
    if not local.exists():
        r = requests.get(uri, timeout=30)
        r.raise_for_status()
        local.parent.mkdir(parents=True, exist_ok=True)
        local.write_bytes(r.content)
    text = local.read_text()
    if local.suffix == ".json":
        contents = json.loads(text)
    else:
        contents = _openapi_nullable(yaml.safe_load(text))
    return Resource.from_contents(contents, default_specification=DRAFT7)


def _openapi_nullable(node):
    """The YAML schemas are OpenAPI 3.0 schemas, where `nullable: true` also allows null. JSON
    Schema does not know the keyword, so it is turned into `anyOf: [<the schema>, {type: null}]`."""
    if isinstance(node, list):
        return [_openapi_nullable(item) for item in node]
    if not isinstance(node, dict):
        return node
    node = {key: _openapi_nullable(value) for key, value in node.items()}
    if node.pop("nullable", False) is True:
        return {"anyOf": [node, {"type": "null"}]}
    return node


_registry = Registry(retrieve=_retrieve)


def mf_validator(schema_file):
    """A JSON Schema validator for one schema of OGC API – Moving Features Part 1, such as
    `temporalGeometrySequence.yaml`. Its MF-JSON parts point at the MF-JSON 1.0 Prism schema.

    Formats are checked: the schemas tell `Linear` or `MTS` from a URI only by `format: uri`,
    inside a `oneOf`, so without the check both branches match and the `oneOf` fails. (`uri` is
    checked by `rfc3986-validator`, in requirements.txt.)"""
    return Draft7Validator(
        {"$ref": _API + schema_file},
        registry=_registry,
        format_checker=Draft7Validator.FORMAT_CHECKER,
    )


# OGC's temporalPrimitiveValue.yaml gives `values` as one number, string or boolean, while the
# standard's examples (OGC 22-003r3) and its MF-JSON Prism schema use an array of them. An answer
# that follows the examples fails there, at `.../valueSequence/<n>/values`.
VALUES_DEFECT = "values: "


def mf_errors(schema_file, doc, limit=10):
    """The schema errors of a document, as short strings (path: message). Empty when it is valid."""
    # best_match goes down into anyOf/oneOf to the error that explains the failure best.
    errors = [best_match([e]) for e in mf_validator(schema_file).iter_errors(doc)]
    errors.sort(key=lambda e: [str(p) for p in e.absolute_path])
    return [f"/{'/'.join(map(str, e.absolute_path))}: {e.message[:200]}" for e in errors[:limit]]


def mf_check(schema_file, doc):
    """(errors, schema-defect errors): the second list holds only the `values` errors above."""
    errors = mf_errors(schema_file, doc, limit=1000)
    defect = [e for e in errors if "/valueSequence/" in e and VALUES_DEFECT in e]
    return [e for e in errors if e not in defect], defect
