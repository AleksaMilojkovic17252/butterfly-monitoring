# OGC API – Environmental Data Retrieval: study note (T082)

This note describes OGC API – Environmental Data Retrieval (EDR) and what pygeoapi 0.24.0 can serve
with it. It fixes the facts that T083–T085, T117 and T095 build on, and it is the basis of the EDR
chapter in thesis Part 2. T083 has since built the `weather-stations` and `weather-grid` collections
([D-127](../DECISIONS.md)); what this note says about T084, T085, T117 and T095 is still a plan. The
station and grid values are **simulated** ([D-018](../DECISIONS.md)); only T117's forecast and
T095's check against another server use real data ([D-125](../DECISIONS.md) point 4). Facts were
checked on 2026-12-01. "From the source" means read in the pygeoapi code, "checked in memory" means
the installed pygeoapi code was run on a made-up configuration and synthetic data, and **"over
HTTP"** means T083 sent the request to this project's server. §6 compares pygeoapi with the 1.2
requirements one by one, on the source and the in-memory runs only. The sources are listed in §11;
the working notes with line numbers are in `tmp/t082/notes.md` (not committed).

## 1. Purpose and scope

The development plan asks how temperature, wind, cloud and sunshine affect butterfly activity and
detectability (§4, question 2). The [SensorThings note](sensorthings.md) covers how station values
are stored and managed. EDR answers a narrower question for a client: **what were the values at this
place and time?** The development plan (§9.4) treats EDR as a supplementary source: what the observer
writes down and what local sensors measure come first.

| In scope | Out of scope |
|---|---|
| EDR Part 1: query types, parameters, encodings | EDR Part 2 (Publish-Subscribe); T115 already pushes live values over SensorThings MQTT |
| pygeoapi's two EDR providers (T083) | A custom corridor provider; F54 stays removed (D-125 point 7) |
| Weather for a visit (T084), auto-fill (T085) | OGC API – Maps and Tiles |
| A real forecast for walk planning (T117), a check against FMI's server (T095) | Writes: all `/ogc/` collections are read-only |

## 2. EDR in brief

Section numbers in brackets in §2–§4 are the standard's.

The current version is **EDR 1.2** (OGC 19-086r9, approved 2026-04-30, published 2026-09-08). It
replaces 1.1 (19-086r6). Among the changes are repeating intervals and lists in `datetime`, `limit`
on data queries (1.1 had it for `items` only) and an OpenAPI 3.1 class. A separate Part 2
(OGC 23-057r1, 2024) adds Publish-Subscribe.

EDR builds on OGC API – Common. Data is grouped in **collections**, each with a spatial, temporal and
vertical extent and a list of `parameter_names`. A client samples a collection with a **query type**
(§6.2):

```
/collections                                         list of collections
/collections/{collectionId}                          extent, parameter names, data_queries
/collections/{collectionId}/{queryType}              data
/collections/{collectionId}/instances                versions of the data
/collections/{collectionId}/instances/{instanceId}
/collections/{collectionId}/instances/{instanceId}/{queryType}
```

A data query supports GET, POST or both.

| Conformance (§2) | Classes |
|---|---|
| Mandatory | Core, Collections |
| Optional | Queries; encodings: HTML, JSON, GeoJSON, EDR GeoJSON, CoverageJSON; OpenAPI (general, 3.0, 3.1) |

An implementation must offer at least one of `position`, `radius`, `area`, `cube`, `trajectory`,
`corridor`, `items` or `locations` (§8.2). None is individually required, although `position` is
"highly recommended".

**Common parameters** (§8.2 and Annex A):

| Parameter | Meaning |
|---|---|
| `coords` | Query geometry as Well-Known Text (WKT) |
| `datetime` | RFC 3339 instant or interval, open ends with `..`; 1.2 also allows lists and repeating intervals |
| `parameter-name` | Comma-separated names from the collection's `parameter_names` |
| `z` | Vertical level or range |
| `crs` | Coordinate reference system; the standard recommends supporting CRS84 (§9.6) |
| `f` | Output format |
| `limit` | Page size; ignored where paging is not supported |

A successful request with no data should answer **204** with no body (§9.2).

## 3. Query types

Example URLs are relative to `/ogc/collections/` and use the collections `weather-stations` and
`weather-grid` (T083) and the planned `weather-forecast` (T117). Spaces must be percent-encoded when
sent. Ids, coordinates and times are examples.

| Query | Returns | Key parameters | Example | Served by |
|---|---|---|---|---|
| `position` | Data at a point or points | `coords` POINT or MULTIPOINT | `weather-grid/position?coords=POINT(20.46 44.81)&datetime=2026-07-15T09:00:00Z/2026-07-15T10:00:00Z` | xarray-edr |
| `radius` | Data within a distance of a point | `coords`, `within`, `within-units` (both required) | `weather-grid/radius?coords=POINT(20.46 44.81)&within=2&within-units=km` | **nothing** |
| `area` | Data inside a polygon | `coords` POLYGON or MULTIPOLYGON | `weather-stations/area?coords=POLYGON((20.4 44.7,20.6 44.7,20.6 44.9,20.4 44.9,20.4 44.7))&datetime=…` | SensorThingsEDR |
| `cube` | Data inside a box, optionally between levels | `bbox` (required), `z` | `weather-grid/cube?bbox=20.4,44.7,20.6,44.9&datetime=…` | both |
| `trajectory` | Data along a path | `coords` LINESTRING, with optional height (Z) and time (M, Unix seconds) | `weather-grid/trajectory?coords=LINESTRING(20.46 44.81,20.47 44.82)` | **nothing** |
| `corridor` | Data along and around a path | as `trajectory`, plus `corridor-width`, `width-units`, `corridor-height`, `height-units` (required) | `weather-grid/corridor?coords=LINESTRING(…)&corridor-width=100&width-units=m&…` | **nothing** |
| `items` | The collection's features, as in OGC API – Features | `bbox`, `datetime`, `limit`; `/items/{itemId}` | `weather-stations/items` | SensorThingsEDR with a feature provider |
| `locations` | Without an id: the named places. With an id: their data | location id in the path, `datetime`, `parameter-name` | `weather-stations/locations/1?datetime=…&parameter-name=1,3` | SensorThingsEDR |
| `instances` | Versions of a collection (for example forecast runs), each with its own queries | `/instances/{instanceId}/{queryType}` | `weather-forecast/instances` | **nothing** |

## 4. Response formats

The standard mandates **no** encoding (§9.7). It recommends CoverageJSON for coverage data, GeoJSON
where the result can be features, and HTML for browsing.

| Format | Good for | In the standard | From pygeoapi 0.24.0 EDR |
|---|---|---|---|
| CoverageJSON (`application/vnd.cov+json`) | Gridded data and time series with parameters and units in one document | Optional class, recommended | **Default** for data (not the station list); `f=json` |
| GeoJSON (`application/geo+json`) | Places and features; any GIS reads it | Optional classes (plain and EDR GeoJSON), recommended | Only the `locations` list and `items`. No `f=geojson` for data queries |
| CSV | Spreadsheets, R, notebooks | No class; only an example value of `f` | `f=csv` when the collection has the CSV formatter; point data only |
| HTML | Browsing | Optional class, recommended | `f=html` |
| NetCDF | Large grids | Only an example value of `f` | Not emitted by an EDR query |

**CoverageJSON** is an OGC Community Standard (21-069r2, version 1.0). A *Coverage* has a **domain**
(the axes and their reference systems, with a type such as `Grid` or `PointSeries`), **parameters**
(what is measured, and the unit) and **ranges** (the values as flat n-dimensional arrays). A
*CoverageCollection* holds several coverages. This is the shape that the SensorThingsEDR source
builds for one station and one property (values are illustrative):

```json
{
  "type": "CoverageCollection",
  "domainType": "PointSeries",
  "parameters": {
    "Air+temperature": {
      "type": "Parameter",
      "description": {"en": "…Datastream description…"},
      "observedProperty": {"id": "Air temperature", "label": {"en": "Air temperature"}},
      "unit": {"label": {"en": "degree Celsius"}, "symbol": "°C"}
    }
  },
  "coverages": [{
    "type": "Coverage",
    "id": "1",
    "domain": {
      "type": "Domain",
      "domainType": "PointSeries",
      "axes": {
        "x": {"values": [20.46]},
        "y": {"values": [44.81]},
        "t": {"values": ["2026-07-15T09:00:00Z", "2026-07-15T09:10:00Z"]}
      },
      "referencing": [
        {"coordinates": ["x", "y"], "system": {"type": "GeographicCRS",
          "id": "http://www.opengis.net/def/crs/OGC/1.3/CRS84"}},
        {"coordinates": ["t"], "system": {"type": "TemporalRS", "calendar": "Gregorian"}}
      ]
    },
    "ranges": {
      "Air+temperature": {"type": "NdArray", "dataType": "float", "axisNames": ["t"],
        "shape": [2], "values": [27.4, 27.6]}
    }
  }]
}
```

**CSV** comes from pygeoapi's formatter, which converts GeoJSON features and point coverages. For a
coverage it writes the columns `parameter, datetime, value, unit, x, y`, with no station id; a grid
response gives only the header line (checked in memory). It is added to a collection automatically
only if the collection's default (first) provider is a feature or record provider; otherwise the
collection needs `formatters: [{name: CSV}]`.

**Clients.** Python and R clients can read the JSON directly. For desktop GIS, a QGIS plugin
"Environmental Data Retrieval" exists (published under the Met Office's GitHub, version 1.1.0 of
2026-01-06, for QGIS 3.99–4.99), and its README lists CoverageJSON, NetCDF4 and GRIB2 as supported
formats. It was **not installed or tried**, and whether QGIS reads CoverageJSON without it was not
checked. Both stay open for T095.

## 5. pygeoapi providers

pygeoapi 0.24.0 registers two EDR providers in `plugin.py`, and no other class implements the EDR
base class. A provider offers exactly the query methods its own class defines, and the documentation's
support table agrees.

| Provider | Data source | Query types | Output | Main limits |
|---|---|---|---|---|
| `SensorThingsEDR` | A SensorThings 1.1 server (FROST) | `items`, `locations`, `cube`, `area` | CoverageJSON (GeoJSON for the location list), HTML, CSV | `defaultTop` values per Datastream (10 000 here); no `position` |
| `xarray-edr` | A NetCDF or Zarr file (also several files, or S3) | `position`, `cube` | CoverageJSON, HTML, CSV for point results | Gridded data only; no `area` |

Neither offers `radius`, `trajectory`, `corridor` or `instances`. Asking for an unsupported data query
answers 400; the `instances` routes behave differently (§5.3).

### 5.1 SensorThingsEDR

How the bridge works is described in the [SensorThings note, §6](sensorthings.md#6-pygeoapi-as-a-bridge).
What matters for a client:

- **Location id** is the FROST Thing id. The provider puts it into one filter, so the standard's
  comma-separated list of ids should not be expected to work (from the source, not tried).
- **`parameter-name`** is the ObservedProperty's `@iot.id`. The provider sends it to FROST as a
  quoted string (`@iot.id eq '1'`), while this FROST's ids are numbers. FROST 2.8.2 accepts it:
  over HTTP, `eq '1'` finds the same ObservedProperty as `eq 1`, and `parameter-name=1,3` returns
  both.
- **Response keys differ from the request.** `parameter_names` of the collection is keyed by id, but a
  data response keys parameters and ranges by the property **name** with spaces turned into `+`:
  `Air+temperature`, `Relative+humidity`, `Wind+speed`, `Global+solar+radiation`. T084 and T085 must
  map them. There is one coverage per Datastream, and its `id` is the Thing id, so ids repeat.
- **`datetime`** filters the nested Observations by `phenomenonTime`. The class also sets
  `time_field` to `resultTime`, but `locations`, `cube` and `area` never read it; only the feature
  query's filter does. The `t` axis shows `resultTime`, else `phenomenonTime`; the simulator sends
  both with the same value ([D-120](../DECISIONS.md)). Over HTTP, `locations` and `area` returned the
  same times and values as FROST for four backfilled windows, both edges included, and for a live
  value ([D-127](../DECISIONS.md) point 3).
- **Range limit.** The provider does not follow `nextLink` in nested Observations (a `TODO` in the
  source). Values are ordered oldest first, so a long window returns the **first** `defaultTop` values
  and nothing says that it was cut. FROST's default is 100 (about 17 hours at 10 minutes); T083 raised
  it to 10 000, FROST's `maxTop` (about 69 days). Over HTTP, a May–August request ends at
  2026-07-09T10:30Z.
- **`locations` without an id** returns one feature per Datastream that has an Observation in the
  window, so a station with four properties appears four times. The body is GeoJSON although the
  `Content-Type` says CoverageJSON.
- **`bbox` on a `locations` query with an id** replaces the filter on the Thing, so the two must not
  be combined.
- **`items`** is served by a second provider on the same collection. The documentation's example is
  `type: feature`, `name: SensorThings`, `data: …/v1.1/Things`, `title_field: name`. `datetime` on
  `items` answers 500 unless that provider has a `time_field` (over HTTP); with
  `Datastreams/Observations/phenomenonTime`, a window between two values matches no station.

### 5.2 xarray-edr

- **`position` needs an interval or a date.** `datetime=start/end` and a plain date (the whole day)
  work; a single timestamp such as `2026-07-15T09:00:00Z` matches nothing and gives 204 (over HTTP).
  `cube` accepts a single timestamp only if it is exactly one of the file's time steps. Without
  `datetime`, both answer the whole file.
- **Nearest cell, with no distance limit.** `position` takes the closest grid cell, even for a point
  far outside the grid (over HTTP: a point in Niš gets a corner cell's values). The caller has to
  check the extent.
- **Only a POINT is meaningful.** A LINESTRING returns every combination of its x and y values, not
  values along the line, and a MULTIPOINT returns the whole grid; both answer 200 with axes labelled
  from the request. A POLYGON ends in 500 (checked in memory).
- **Request times must be UTC with `Z`.** An offset such as `+02:00` ends in 500 (over HTTP).
- **Latitude must be stored north to south.** The `cube` output always declares the `y` axis from
  north to south but writes the values in file order, so a file with ascending latitude comes out
  **mirrored** (checked in memory). T083's export writes latitude descending, and over HTTP a `cube`
  value equals `position` at the same coordinate.
- **No native output.** EDR queries return CoverageJSON (or its HTML and CSV renderings), never
  NetCDF or Zarr.
- **A box that misses the grid** ends in 500 on `cube`, not 204 (over HTTP).
- **Response times** look like `2026-07-15T09:00:00.000000000`, with no `Z`. They are UTC if
  the file is.
- **The file is opened on every request:** a new export was served without restarting pygeoapi
  (over HTTP).
- **Missing values break it.** A query that selects a NaN answers 500: `gen_covjson` replaces it
  with `None` and then calls `np.isnan` on it (over HTTP). T117's file must have no missing values.
- **File requirements:** CF-style `units` on each variable (others are skipped); coordinates found by
  `degrees_east`/`degrees_north` units and the name `time`, or set with `x_field`, `y_field`,
  `time_field`; at least two cells along x and along y; WGS84 unless a CRS is given.
- **`parameter-name`** is the variable name (`tas`, `hurs`, `wind_speed`, `rsds`), unlike on
  `weather-stations`.

### 5.3 Server-wide behaviour

- pygeoapi's EDR module declares only `ogcapi-edr-1/1.0/conf/core` and refers to the 1.0 OpenAPI
  schemas, although 1.2 is current. The project claims no more than that.
- `instances` routes exist, but neither provider implements them: `/instances` ends in 500, and any
  instance id is accepted and ignored (checked in memory on the grid provider; both use the same
  base class).
- `limit` has no effect on either provider's data queries.
- A collection with only an EDR provider takes its temporal extent **only from the configuration**,
  never from the file. If it is set, a `datetime` wholly outside it answers 400 (over HTTP). If it is
  not set, the collection advertises none. T085 reads the grid's time extent, so T083 set it to the
  exported range; it is changed by hand with the export.
- The configured NetCDF file has to exist when pygeoapi starts: the image builds its OpenAPI document
  by loading every EDR provider and by default fails on one that does not load. The collection
  description loads them too. Until the first export, a committed placeholder file stands in
  ([D-127](../DECISIONS.md) point 8).
- **Packages:** the pygeoapi 0.24.0 image **has `xarray` 2024.2.0 and `netCDF4` 1.6.5** (and `zarr`
  2.17.0), so the grid needed no image extension. T083 added `xarray` 2026.9.0 and `netCDF4`
  1.7.5.1.post1 to the simulator image for the export. The pygeoapi image has no `cfgrib` or
  `eccodes`, which does not matter if T117 reads GRIB elsewhere and hands pygeoapi a NetCDF or Zarr
  file, as its criteria say.

## 6. EDR 1.2 against pygeoapi 0.24.0

pygeoapi 0.24.0 declares only EDR **1.0** core, so what follows is the distance to 1.2, not a broken
promise. Which of the gaps also exist against 1.0 was not checked. This is a reading of the
requirements together with a run of pygeoapi's code, **not** a conformance test, and no test suite
was run. It covers what the two providers offer; the detailed rules for `radius`, `trajectory` and
`corridor` are not compared.

- **A.n** is a requirement number in Annex A (normative) of OGC 19-086r9, and **Clause n** is a
  section of that standard.
- **Verdict:** *Meets*; *In part*; *Fails* (a SHALL requirement); *Departs* (a SHOULD, a
  recommendation, the expected status code, or the evident intent of a rule whose wording is
  narrower); *Not offered* (optional in the standard).
- **Basis:** *R* = run in memory (`tmp/t082/edr12_probe.py`), *S* = read from the source. Query runs
  used `xarray-edr` on a synthetic grid; `SensorThingsEDR` ran with its calls to FROST captured
  instead of sent. A **500** seen in a run is either pygeoapi's own 500 or an exception it does not
  catch, which the web server turns into 500.

### 6.1 The main differences

1. **Collection metadata is incomplete:** no `output_formats`, no `height_units` on `cube`, and
   parameter labels and units in a form 1.2 does not allow.
2. **`datetime` is only partly supported:** the grid returns nothing for a single instant and fails on
   time-zone offsets; lists and repeating intervals are not parsed.
3. **Some requests get wrong data instead of an error:** MULTIPOINT and LINESTRING on `position`, and
   a grid file stored south to north (§5.2).
4. **Several client mistakes answer 500** instead of 400 or 204.
5. **Conformance:** the 1.2 core class is not declared.

### 6.2 Server and conformance

| Req. | EDR 1.2 expects | pygeoapi 0.24.0 | Verdict | Basis |
|---|---|---|---|---|
| A.1, A.2 | Landing page links to the API definition, `/conformance` and `/collections` | `service-desc`, `service-doc`, `conformance`, `data` | Meets | R |
| A.3 | `/conformance` lists Common core, Common collections and `ogcapi-edr-1/1.2/conf/core` | Both Common classes; for EDR only `ogcapi-edr-1/1.0/conf/core`, and no queries or encoding class | **Fails** | R |
| A.25 A | Each data query supports GET, POST or both | GET only | Meets | S |
| Clause 2.2 | At least one query type | Two on a grid, four on stations | Meets | S |

### 6.3 Collection metadata

| Req. | EDR 1.2 expects | pygeoapi 0.24.0 | Verdict | Basis |
|---|---|---|---|---|
| A.7–A.10 | `/collections` and `/collections/{id}` with the same content | One function builds both | Meets | S |
| A.11 | `id`, `extent`, `links`, `data_queries`, `parameter_names` | Present | Meets | R |
| A.11 H, A.23 | `crs`, each entry with `crs` and `wkt` | A list of URI strings (and only if the default provider is `edr` or `feature`) | **Fails** (but see §6.7) | R, S |
| A.11 K | `output_formats` | Absent | **Fails** | R |
| A.12–A.14 | Each data query has a `link` with `href`, `rel`, `variables.query_type` | Present | Meets | R |
| A.13 D | `default_output_format` | Absent | Departs | R |
| A.16 B | `cube` variables include `height_units` | Absent | **Fails** | R |
| A.18 B, C | `multiple_locations` is optional; absent means one id per request | Absent, and the provider takes one id | Meets | S |
| A.20, A.22 | `self`, alternate and query links, each with `rel` and `type` | Present | Meets | R |
| A.21 | The extent includes all the data | Whatever the configuration says | Depends on configuration | S |
| A.24 B | Parameter `type` is `Parameter` | Yes | Meets | R |
| A.24 F | `observedProperty` has `id` and a **string** `label` | `label` is an object, `{"en": "…"}` | **Fails** | R |
| A.24 G | If the unit is UCUM, the symbol's `type` is `https://www.opengis.net/def/uom/UCUM/` | `http://…`, and put on every unit, also on `°C` and `degC`, which are not UCUM codes (UCUM writes `Cel`) | **Fails** | R |

The same difference as JSON, for the `cube` query and the temperature variable of a grid. What 1.2
requires or recommends (shortened; built from A.11–A.24, not copied from the standard):

```json
{
  "crs": [{"crs": "http://www.opengis.net/def/crs/OGC/1.3/CRS84", "wkt": "GEOGCS[…]"}],
  "output_formats": ["CoverageJSON"],
  "data_queries": {"cube": {"link": {
    "href": "…/collections/weather-grid/cube", "rel": "data",
    "variables": {"query_type": "cube", "height_units": [],
                  "default_output_format": "CoverageJSON"}}}},
  "parameter_names": {"tas": {
    "type": "Parameter",
    "observedProperty": {"id": "tas", "label": "Air temperature"},
    "unit": {"symbol": {"value": "Cel", "type": "https://www.opengis.net/def/uom/UCUM/"}}}}
}
```

What pygeoapi 0.24.0 returned in memory (same parts, host shortened):

```json
{
  "crs": ["http://www.opengis.net/def/crs/OGC/1.3/CRS84"],
  "data_queries": {"cube": {"link": {
    "href": "…/collections/grid/cube", "rel": "data",
    "variables": {"query_type": "cube"}, "type": "application/vnd.cov+json"}}},
  "parameter_names": {"tas": {
    "id": "tas", "type": "Parameter", "name": "Air temperature",
    "observedProperty": {"id": "tas", "label": {"en": "Air temperature"}},
    "unit": {"symbol": {"value": "degC", "type": "http://www.opengis.net/def/uom/UCUM/"}}}}
}
```

### 6.4 Query types

| Req. | EDR 1.2 expects | pygeoapi 0.24.0 | Verdict | Basis |
|---|---|---|---|---|
| A.26, A.43 A | `position` takes POINT or MULTIPOINT and returns only data representing it | POINT: nearest cell. **MULTIPOINT: 200 with the whole grid**, axes labelled with the request's bounds | **Fails** | R |
| A.43 C | Unsupported geometry gives 400 | LINESTRING: 200, axes labelled with the line's bounds. POLYGON: 500 | Departs | R |
| A.26 E, A.28 D | Missing `coords` or `bbox` gives 400 | 400 | Meets | R |
| A.27, A.44 | `area` takes POLYGON or MULTIPOLYGON, otherwise 400 | `SensorThingsEDR` passes any geometry to FROST | Departs | S |
| A.28 C, A.41 E | A cube `bbox` should have four numbers; six are allowed for, with `z` overriding the vertical ones | Six numbers: 500 | Departs (but see §6.7) | R grid, S stations |
| A.28 E | `cube` without `z` gives 400 | 200 | Departs (but see §6.7) | R |
| A.29–A.31 | `trajectory`, `corridor`, `radius` | 400 "Unsupported query type" | Not offered | R `radius`, S |
| A.32 | `items` | Through a feature provider on the stations | Meets | S |
| A.33 B | `locations` without an id lists the valid ids with their extent | GeoJSON list, but each station once **per property**, and only stations with data | In part | R, S |
| A.77, A.78 A | A list of ids, if the collection supports several locations | One id (and does not advertise more) | Not offered | S |
| A.78 C | A location without data gives 204 | 204 | Meets | S |
| A.34–A.37, Table 19 | `instances` is optional; a resource that does not exist gives 404 | `/instances`: 500. `/instances/{anything}`: **200** describing it. A query under it: 200 | Departs | R |

### 6.5 Query parameters

| Req. | EDR 1.2 expects | pygeoapi 0.24.0 | Verdict | Basis |
|---|---|---|---|---|
| A.47 A | Only data intersecting `datetime` is returned (and test B.53 checks just that) | Grid: an instant that **is** a time step gives 204, so matching data is missing | Departs | R |
| A.47 D | Lists and repeating intervals (new in 1.2) | Not parsed: 400 if a temporal extent is configured. Without one, 500 on the grid; on stations a list goes to FROST as `phenomenonTime eq a,b` and a repeating interval raises | **Fails** | R |
| A.47 E | RFC 3339 times, which allow offsets | Grid: `+02:00` gives 500 | **Fails** | R |
| A.47 F | Open intervals with `..` | Work | Meets | R |
| — | `datetime` wholly outside the data: the standard does not say 204 or 400 | 400 if a temporal extent is configured, otherwise 204 | Open to reading | R |
| A.49 A, B | Only the listed parameters are returned, and names come from the metadata | Only unknown names: 400. One known and one unknown (`tas,nope`) on `position`: **204**, so the known one is missing | Departs | R |
| A.51 A, C | `crs` output is reprojected; unsupported gives 400 | 400. Only CRS84 unless configured; the EDR methods never reproject, yet `Content-Crs` would name the requested system | Meets with the default configuration | R, S |
| A.53 B, D | `f` comes from the advertised formats; others give 400 | `f=nope`: 400. `f=NetCDF`: 200 with CoverageJSON. No list advertised | Departs | R |
| A.55 A | `z` is ignored without a vertical extent | Ignored | Meets | R |
| A.25 L | `limit` is ignored when the format cannot page | Ignored for CoverageJSON | Meets | R |
| A.80 A | No more features than `limit` | The station list returns 2 for `limit=1` | **Fails** | R |
| A.60–A.66, A.75, A.76 | Resolution and custom-dimension parameters (optional) | Not implemented | Not offered | S |

### 6.6 Responses, errors and API definition

| Req. | Expected | pygeoapi 0.24.0 | Verdict | Basis |
|---|---|---|---|---|
| A.88 | CoverageJSON as `application/vnd.cov+json` | Yes | Meets | R |
| CoverageJSON clause 9.5.2 | Times end in `Z` or an offset | Grid times have neither | **Fails** (CoverageJSON) | R |
| CoverageJSON domain and range | Values lie where the axes say | Ascending latitude comes out mirrored | **Wrong data** | R |
| A.83 B, A.84 | GeoJSON as `application/geo+json`, with `links` | Station list: no `links`, sent as `application/vnd.cov+json` | **Fails** (class not declared) | R, S |
| A.90 | Every successful operation also offers HTML | `f=html` works on `position` and `cube` | Meets for those | R |
| Table 19 | Client errors give 400, no data gives 204 | 500 for POLYGON, a time offset, a six-number `bbox`, and a box outside the grid | Departs | R |
| Requirement 7 (Clause 10) | The API definition lists every status code used | EDR operations do not list 204 | **Fails** (class not declared) | S |

### 6.7 Where EDR 1.2 is unclear itself

- Annex A requires `crs` and `output_formats` (A.11) and describes `crs` entries with a `wkt`
  (A.23). Annex C, which is informative, lists both as optional and `crs` as a list of strings.
- A cube without `z` should give 400 (A.28 E), but `z` is ignored where there is no vertical extent
  (A.55 A).
- The cube `bbox` schema allows exactly four numbers (A.40), while A.41 E says four or six.
- A.79 says an operation SHALL support `limit`; A.25 L and Clause 9.8 say it MAY.
- The grammar in A.47 D defines intervals and then writes `datetime = date-time`.
- A.87 speaks of `application/prs.coverage+json`, A.88 of `application/vnd.cov+json`.

### 6.8 What this means for the project

- **Claim:** the project publishes EDR queries through pygeoapi, which declares 1.0 core. It claims
  **no EDR 1.2 conformance**. No setting was found that closes the metadata or `datetime` gaps; they
  are in pygeoapi's code, and no ticket patches it.
- **Callers (T084, T085, T117):** send an interval in UTC with `Z`; send one POINT; send only known
  parameter names; handle 204 before parsing, and treat a 500 as a possible bad request.
- **Collections (T083):** latitude is written north to south and the temporal extent is set. Units in
  the grid file are copied into the metadata as UCUM; T083 kept the CF spellings (`degC`, not the
  UCUM code `Cel`).
- **Other servers (T095):** a client must tolerate a missing `output_formats`, an object as a label
  and `crs` as strings. FMI departs too: its parameters have an `observedProperty` without an `id`
  (A.24 F).

## 7. EDR and SensorThings

| | SensorThings 1.1 (OGC 18-088) | EDR 1.2 (OGC 19-086r9) |
|---|---|---|
| Main job | **Manage** sensors and their observations | **Retrieve** values from a spatio-temporal data set |
| Model | Eight entities, from Thing to FeatureOfInterest | Collections with extents and parameter names; no sensor model |
| Writes | Create, update and delete | None: discovery and query only (POST is another way to send a query) |
| Query style | Resource paths with OData-style `$filter` and `$expand` | Fixed query patterns with `coords`, `bbox`, `datetime` |
| Results | Entities; a time series per Datastream | Coverages (point, series, grid) or features, from measurements or models |
| Formats | JSON (and DataArray) | None mandatory; CoverageJSON, GeoJSON, HTML recommended |
| Push | MQTT extension | Not in Part 1; Part 2 describes Publish-Subscribe |
| Who maintains metadata | Clients create the entities (here Django, T078) | The server publishes it (here pygeoapi's configuration and the files) |

The EDR standard says so itself (Annex F.6): EDR can return coverages and HTML, which SensorThings
cannot, and both may be put on the same data so that users who do not need the full observation model
can use the simpler one.

This project uses both for what each is good at. **SensorThings** registers the stations and takes in
their values (T077–T081, T115). **EDR** is the read path for "values at this place and time": over the
same FROST server through pygeoapi (`weather-stations`, T083, T085), over a gridded file
(`weather-grid`, T083, T084) and over a real forecast (`weather-forecast`, T117).

## 8. Butterfly use cases

1. **Weather at the visit's time and place** (§9.4; research question 2). Two routes. The station
   chosen for the transect, through `locations` (T085's auto-fill, 30-minute window). Or the grid at
   the transect midpoint, through `position` over the visit window (T084, compared with the manual and
   station snapshots).
2. **Seasonal series per site** (§9.4). One site's values from May to August, to set against counts. At
   10 minutes that is 123 days × 144 = **17 712 values per Datastream**. Through the stations one
   answer holds 10 000 of them (T083 raised `defaultTop` to FROST's `maxTop`, and left `maxTop`), so
   the season takes two windowed requests per station. Through the grid, `position` at the station
   point returns 2 952 hourly values in one request, but they are interpolated.
3. **A polygon and a period** (§9.4). `area` over the stations inside the study area. On the grid only
   a box (`cube`) is possible.
4. **Along the transect** (§9.4). Needs `trajectory` or `corridor`. Not available.
5. **When to walk** (T117). The ECMWF forecast for the next 48 hours at the transect midpoint, judged
   against the project's weather thresholds. This is real model data; its 0.25° cell (about 28 km)
   covers the whole study area. ECMWF has published a 0.1° IFS stream as well since 2026-10-20.

**Outside this server** (T095). FMI's EDR server (`https://opendata.fmi.fi/edr`) needs no key. Its
`ecmwf` collection advertised `position`, `radius`, `area`, `cube`, `trajectory`, `corridor`,
`locations` and `instances` (no `items`), CoverageJSON and GeoJSON output, a global extent and about
ten days of forecast. Its parameter names include `temperature`, `humidity`, `windums`, `windvms` and
`precipitation1h`; no cloud cover is listed and no units are given. The server declares EDR 1.2 and
1.0 classes. Only the metadata was read; no data query was run.

## 9. What is possible with the available providers

"Works" means the query was sent over HTTP in T083 (the callers, T084 and T085, are not built).
"Expected" means the source supports it and it has not been tried.

| Use case | EDR query | Provider | Status |
|---|---|---|---|
| Weather at the visit's station, now or over the visit (T085; T084 fallback) | `locations/{thing_id}?datetime=…&parameter-name=…` | SensorThingsEDR | Works; matched FROST for windows up to a day. At most 10 000 values per Datastream (about 69 days) |
| Weather at the transect midpoint at visit time (T084) | `position?coords=POINT(…)&datetime=start/end` | xarray-edr on the simulated grid | Works, only inside the exported range (May–August) and with an interval; the caller checks that the point is inside the grid |
| Stations inside a polygon over a period | `area?coords=POLYGON(…)&datetime=…` | SensorThingsEDR | Works; same 10 000-value cut |
| A box over a period | `cube?bbox=…&datetime=…` | SensorThingsEDR, xarray-edr | Works; stations cut at 10 000 values; a box outside the grid answers 500 |
| A polygon over a period on the grid | `area` | — | Not available; use `cube` on the polygon's bounding box |
| Seasonal series per site, station values | `locations/{thing_id}` with a season-long `datetime` | SensorThingsEDR | Limited: returns the first 10 000 values; May–August takes two requests |
| Seasonal series per site, grid values | `position` over the season | xarray-edr | Works; hourly and interpolated |
| Weather within a radius of a transect | `radius` | — | Not available (neither provider) |
| Weather along the transect | `corridor`, `trajectory` | — | Not available; F54 removed, custom provider rejected (D-125 point 7) |
| Comparing forecast runs | `instances` | — | Not available; T117 keeps only the latest run |
| Walk forecast, next 48 hours (T117) | `position`, `cube` | xarray-edr on the ECMWF file | Expected (real data), with an interval |
| A client not tied to pygeoapi (T095) | `position` | FMI `ecmwf` | Advertised (metadata read 2026-12-01); query not run |

## 10. Limitations and fallbacks

- **Fallbacks (E13).** The first is not needed: `locations` filters by `datetime` (T083), so T085
  does not have to read FROST directly. If the grid collection fails, T084 uses the station
  collection. If T117's GRIB stack cannot be built in time, T117 is dropped. If EDR as a
  whole slips, the SensorThings snapshots (T081) stay and this note is the EDR part of the thesis.
- **Doubly synthetic grid.** The grid is interpolated from simulated stations. It demonstrates
  `position` queries and says nothing about the weather.
- **Grid area.** The advertised spatial extent is all of Europe and `position` answers for any point,
  so T084 and T085 must check that the point is inside the grid ([D-127](../DECISIONS.md) point 6).
- **Real data stays apart.** The forecast and FMI's data never fill a visit's weather or enter the
  comparison (D-125 point 4).
- **Not EDR 1.2 conformant.** pygeoapi declares 1.0 core; the differences are listed in §6.
- **Clients.** CoverageJSON is less widely read by desktop tools than GeoJSON; the QGIS plugin is
  untested here.
- **Access.** `/ogc/` is for admins only (T069), so the phone reaches EDR through Django (T085, T117).
  Inside Compose, pygeoapi answers at `http://pygeoapi:5000/ogc/` ([D-126](../DECISIONS.md)).
- **Empty answers.** A data query that matches no values usually answers 204 with no body, so a client
  must handle that before parsing JSON. Two exceptions: the station list answers 200 with no features
  (from the source), and a grid `cube` box outside the grid answers 500.

## 11. References

| Reference | Version | Accessed |
|---|---|---|
| OGC 19-086r9, *OGC API – Environmental Data Retrieval*, M. Burgoyne et al. (eds.). https://docs.ogc.org/is/19-086r9/19-086r9.html | 1.2, approved 2026-04-30, published 2026-09-08 | 2026-12-01 |
| OGC 19-086r6, the previous version (compared only). https://docs.ogc.org/is/19-086r6/19-086r6.html | 1.1, published 2023-07-27 | 2026-12-01 |
| OGC 23-057r1, *OGC API – EDR – Part 2: Publish-Subscribe Workflow*. https://docs.ogc.org/is/23-057r1/23-057r1.html | 1.0, published 2024-09-23 | 2026-12-01 |
| OGC 21-069r2, *OGC CoverageJSON Community Standard*. https://docs.ogc.org/cs/21-069r2/21-069r2.html | 1.0, published 2023-08-22 | 2026-12-01 |
| OGC 18-088, *OGC SensorThings API Part 1: Sensing* (see [sensorthings.md](sensorthings.md)) | 1.1 | 2026-11-25 |
| pygeoapi, *Publishing data to OGC API – Environmental Data Retrieval*. https://docs.pygeoapi.io/en/0.24.0/publishing/ogcapi-edr.html | 0.24.0 | 2026-12-01 |
| pygeoapi source in the installed image: `plugin.py`, `crs.py`, `openapi.py`, `provider/base_edr.py`, `provider/sensorthings_edr.py`, `provider/sensorthings.py`, `provider/xarray_edr.py`, `provider/xarray_.py`, `api/environmental_data_retrieval.py`, `api/collection.py`, `api/__init__.py`, `formatter/csv_.py` | `geopython/pygeoapi:0.24.0` | 2026-12-01 |
| FMI open data EDR service. https://opendata.fmi.fi/edr (`/collections/ecmwf`, `/conformance`) | live service | 2026-12-01 |
| ECMWF open data (CC-BY-4.0 and ECMWF Terms of Use). https://ecmwf.int/en/forecasts/datasets/open-data | — | 2026-12-01 |
| QGIS plugin *Environmental Data Retrieval*. https://plugins.qgis.org/plugins/edr_plugin/, https://github.com/MetOffice/qgis-plugin-edr | 1.1.0, 2026-01-06 | 2026-12-01 |
| Project: [TICKET_DETAILS.md](../TICKET_DETAILS.md) E13, T082–T085, T117, T095; [DECISIONS.md](../DECISIONS.md) D-018, D-117, D-118, D-120, D-121, D-125, D-126, D-127; [sensorthings.md](sensorthings.md); development plan §4, §9.4 | — | — |
