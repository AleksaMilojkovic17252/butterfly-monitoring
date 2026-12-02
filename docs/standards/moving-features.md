# OGC API – Moving Features: study note (T086)

This note describes OGC API – Moving Features (MF) Part 1, its JSON encoding MF-JSON, how MobilityDB
1.3 maps onto both, and which implementations exist. It fixes the facts that T087–T094 and T095 build
on, and it is the basis of the Moving Features chapter in thesis Part 2. Nothing in E14 is built yet;
what this note says about T087–T095 is a plan. Facts were checked on 2026-12-02. "From the standard"
means read in the published OGC HTML. **"From the 1.3.0 SQL"** means the extension script
`mobilitydb--1.3.0.sql` copied out of this project's database image without starting it. **"From
the source"** means the MEOS/MobilityDB C code at tag `v1.3.0` on GitHub. **"In the earlier study"**
means the developer's own OGC study of November 2026 (repository `gis-standards-research`, paper
chapter 7, §11), which ran a read-only MF Part 1 service on the same MobilityDB 1.3.0 image. No
MobilityDB function has been run in this project yet; T087 does that on the butterfly data. The
sources are listed in §11. The working notes, with section and line numbers, are in
`tmp/t086/notes.md` (not committed).

## 1. Purpose and scope

The development plan (§9.3) uses Moving Features for one thing only: an **experimental focal follow**,
where one observer follows one butterfly for a few minutes and records where it goes and what it does
(landing, feeding, resting, territorial behaviour, oviposition, crossing a road, entering another
habitat, losing sight of it). The plan also asks for the method to be stated plainly: the track is the
observer's position or a hand-estimated position of the butterfly, and phone GPS may be too coarse for
small movements (§9.3, §21 "GPS preciznost"). Moving Features is a demonstration module. The core app
does not depend on it (§5.3).

| In scope | Out of scope |
|---|---|
| MF-JSON (OGC 19-045r3), Trajectory and Prism forms | The XML Core (14-083r2) and Simple CSV (14-084r2) encodings, except as background |
| OGC API – MF Part 1 (22-003r3): resources, parameters, conformance | Writes through the API (POST/PUT/DELETE): app writes go through `sync/push` (D-050), and the OGC services stay read-only (D-010) |
| MobilityDB/MEOS 1.3 types and their MF-JSON input and output | MobilityDB storage design and the PostGIS comparison (T087, T088, T096) |
| Server implementations: pygeoapi core, the AIST servers, others found, and the earlier study's own service (§7.1) | Rotations, 3D bases (`base`, `orientations`), moving polygons, point clouds |
| GPS accuracy and how a focal follow is recorded (T089, T090) | Harmonic radar, drones or tags: one observer with a phone only |

## 2. Moving Features in brief

The OGC Moving Features family implements ISO 19141:2008 (*Schema for moving features*). A **moving
feature** is "a geographic feature whose location changes over time containing zero or more thematic
attributes" (19-045r3 §1). Its movement is a **temporal geometry**, a "one parameter set of
geometries in which the parameter is time", whose value at one instant is a **leaf** (ISO 19141, via
22-003r3 §4.12). A point's temporal geometry is a **trajectory**. Other geometries' temporal
geometries are **prisms**.

| Document | Number | Version | Type | Dates |
|---|---|---|---|---|
| OGC API – Moving Features – Part 1: Core | **22-003r3** | **1.0** | Implementation Standard (approved) | approved 2024-06-10, published 2024-10-24, announced 2024-12-12 |
| OGC Moving Features Encoding Extension – JSON (MF-JSON) | **19-045r3** | **1.0** | Implementation Standard, encoding (approved) | approved 2020-02-22, published 2020-06-02 |
| OGC Moving Features Access | 16-120r3 | 1.0 | IS | 2017 |
| OGC Moving Features Encoding Part I: XML Core | 14-083r2 (and 18-075, v1.0.2) | 1.0 | IS | — |
| OGC Moving Features Encoding Extension: Simple CSV | 14-084r2 | 1.0 | IS | — |

**The thesis cites OGC API – MF Part 1: Core 1.0 (OGC 22-003r3)** and **MF-JSON 1.0 (OGC 19-045r3)**.
Editors of 22-003r3: Taehoon Kim, Kyoung-Sook Kim (AIST), Mahmoud Sakr (ULB), Martin Desruisseaux
(Geomatys). Esteban Zimányi (ULB, MobilityDB) is among the submitters. The identifier is
`http://www.opengis.net/doc/IS/ogcapi-movingfeatures-1/1.0`. No corrigendum or later revision was
found. The ogcapi.ogc.org overview lists Part 1 only, and the announcement says only that more is
"planned for future parts". The GitHub source of 22-003 (`opengeospatial/ogcapi-movingfeatures`,
pushed 2026-09-21) now carries placeholder dates and a draft number, so cite the published HTML and
not the repository. The `opengeospatial/mf-json` README still calls MF-JSON a draft "not an OGC
Standard". That is stale: the 19-045r3 cover page says approved Implementation Standard.

The API exists to give "access to representations of Moving Features that conform to the OGC Moving
Features JSON Encoding Standard" and "functionality comparable to that of the OGC Moving Features
Access Standard" (22-003r3 §1). It extends **OGC API – Common** and **OGC API – Features** (§6.3), so
`/collections/{id}/items` is a Features items endpoint and a moving feature is a GeoJSON `Feature`
with extra members.

## 3. The MF-JSON encoding (19-045r3)

Section numbers in this section are 19-045r3's. MF-JSON has two requirements classes:

| Class | URI (`http://www.opengis.net/spec/movingfeatures/json/1.0/…`) | What it is |
|---|---|---|
| Trajectory | `req/trajectory`, `conf/trajectory` | Plain GeoJSON: a `Feature` whose `geometry` is a `LineString`, and `properties.datetimes` with one instant per position (§7.1) |
| Prism | `req/prism`, `conf/prism` | GeoJSON plus **foreign members**: `temporalGeometry`, `temporalProperties`, `time`, `crs`, `trs` (§7.2) |

When a document has both, Prism wins (Req 2.3).

**MF-JSON Trajectory** (Req 1.1–1.7) is linear movement only, in WGS 84 degrees. `coordinates` and
`properties.datetimes` have the same length, and the instants increase strictly with no duplicates.
An instant is an RFC 3339 string with `Z`, or **milliseconds since 1970-01-01 UTC**. A time-varying
property is a JSON array in `properties`. Its length says how it is read: 1 is constant, N−1 is step
(one value per segment), N is linear. Any GeoJSON client reads a Trajectory document as an ordinary
line. That makes it a useful fallback for QGIS (§8).

**MF-JSON Prism** is what OGC API – MF serves. Its objects:

```jsonc
// MovingFeature (§7.2.4): a GeoJSON Feature
{ "type": "Feature",                 // MANDATORY
  "temporalGeometry": { … },         // MANDATORY in MF-JSON (optional in the API, §4.4)
  "temporalProperties": [ … ],       // optional, may be null
  "crs": { … }, "trs": { … },        // default CRS84 and ISO 8601
  "time": ["2026-06-12T09:14:03Z", "2026-06-12T09:17:41Z"],  // LifeSpan, optional
  "bbox": [19.71, 45.15, 19.72, 45.16],                     // flat 2·n numbers, optional
  "geometry": { … }, "properties": { … }, "id": "…" }       // plain GeoJSON, optional

// TemporalPrimitiveGeometry (§7.2.1.1), here a MovingPoint
{ "type": "MovingPoint",             // or MovingLineString, MovingPolygon, MovingPointCloud
  "datetimes": ["2026-06-12T09:14:03Z", "2026-06-12T09:14:08Z", "2026-06-12T09:14:13Z"],
  "coordinates": [[19.7151, 45.1552], [19.7152, 45.1553], [19.7154, 45.1553]],
  "interpolation": "Linear" }        // default Linear when absent

// TemporalProperties (§7.2.2) = array of ParametricValues: one datetimes array, any number of named properties
[ { "datetimes": ["2026-06-12T09:14:03Z", "2026-06-12T09:15:20Z"],
    "behaviour":  { "type": "Text",    "values": ["flying", "feeding"], "interpolation": "Step" },
    "accuracy_m": { "type": "Measure", "values": [6.0, 11.5], "form": "MTR", "interpolation": "Discrete" } } ]
```

- **TemporalGeometry** has `type` (mandatory), and `crs`/`trs` taken from the enclosing object when
  absent. `MovingGeometryCollection` (§7.2.1.2) holds an array `prisms` of primitive temporal
  geometries. Its leaf at time t is the union of their leaves.
- **TemporalPrimitiveGeometry:** `datetimes` and `coordinates` have equal length, at least one
  element and no nulls (Req 2.6, 2.7). Instants increase strictly. `base` (a 3D model URL) and
  `orientations` (scales and Euler angles per instant) are for rigid 3D bodies and are out of scope
  here.
- **ParametricValues:** each named property has `type`, `values` and optionally `interpolation`,
  `form` and `description`. **Value types are only `Measure` (numbers), `Text` (strings) and `Image`
  (Base64 or URL)**. There is no Boolean or integer type: a boolean must be written as `Text` or
  `Measure`. `form` is a three-character **UN/CEFACT Rec 20 code** (`MTR` metre, `MTS` m/s, `CEL`
  °C, `KMH`) or a unit URI, and is allowed for `Measure` only. A property with no `interpolation` is
  **`Discrete`**, unlike geometry, where the default is `Linear`.
- **CRS** (§7.2.3) uses the GeoJSON 2008 style: `{"type": "Name", "properties": {"name": …}}` or
  `{"type": "Link", "properties": {"href": …, "type": "Proj4" | "OGCWKT" | …}}`. The defaults are
  `urn:ogc:def:crs:OGC:1.3:CRS84` (longitude, latitude) and the TRS `urn:ogc:data:time:iso8601`. A
  null value means the default. The text recommends EPSG names "such as `EPSG::4326`". A CRS "shall
  not change coordinate ordering", so x is longitude even under an EPSG:4326 name.
- **LifeSpan** `time` is two RFC 3339 strings, and **BoundingBox** `bbox` is a flat array of 2·n
  numbers. Both always use the default CRS and TRS, whatever `crs`/`trs` say.
- **MovingFeatureCollection** (§7.2.5) is a GeoJSON `FeatureCollection` with `crs`, `trs`, `bbox`,
  `time` and `label`. A collection-level `crs`/`trs` overrides the features' own.

**Where 19-045r3 and its official JSON Schema disagree.** T093's schema check must know about these.
The schema is `https://schemas.opengis.net/movingfeatures/1.0/MF-JSON_Prism.schema.json` (draft-07),
with a sibling `MF-JSON_Trajectory.schema.json`. 22-003r3's response schemas `$ref` it. This answers
T093's "VERIFY the schema location".

| Point | Text | JSON Schema |
|---|---|---|
| Cubic motion curve | `"Cubic"` | enum has `"Cube"`: a valid `"Cubic"` fails the schema |
| Minimum instants of a temporal geometry | at least one (Req 2.6) | `coordinates` `minItems: 2`: a one-instant MovingPoint fails |
| Datetime as epoch milliseconds | allowed | `datetimes` items are `string` only |
| Features in a collection | "more than 1" (Req 2.40) | `minItems: 1` (the text is an editorial slip) |
| Trajectory `coordinates` | "more than two positions" (Req 1.3) | GeoJSON's two or more |

**Practical rule for this project:** send RFC 3339 strings ending in `Z`, at least two instants, and
`Linear`/`Step`/`Discrete` only. Then the text and the schema agree.

## 4. OGC API – MF Part 1 resources (22-003r3)

Section numbers in this section are 22-003r3's.

### 4.1 Conformance

| Class | URI (`http://www.opengis.net/spec/ogcapi-movingfeatures-1/1.0/conf/…`) | Builds on |
|---|---|---|
| MovingFeatures Collection Catalog | `mf-collection` | Common-1 core, Common-2 collections, **Features-1 core, Features-4 create-replace-delete** |
| MovingFeatures | `movingfeatures` | Common-1/2 core, Features-1 core, **Features-4 create-replace-delete**, MF-JSON `req/trajectory` and `req/prism` |
| Common Requirements | `common` | Features-1 core, Common-1/2 core (the `limit`, `bbox`, `datetime` parameters) |

§2 says "to be considered compliant with the Standard, an implementation shall support all the
conformance classes listed in Table 2". JSON, GeoJSON, HTML and OpenAPI 3.0 are inherited unchanged
from Common and Features (Table 4). Annex A is the abstract test suite. **No executable test suite was
found**: TEAM Engine and the `opengeospatial` GitHub organisation have no MF test suite. So T095
cannot run an official MF conformance test the way T070 ran the Features one (§9).

**Writes are mandatory.** Requirement 2 reads "The server SHALL support the HTTP POST operation at the
resource endpoint ({root}/collections)". PUT and DELETE on a collection (Req 7, 8), POST on `items`,
`tgsequence`, `tproperties` and `tproperties/{name}` (Req 15, 26, 37, 42), and DELETE on a feature, a
temporal geometry, a property and a value (Req 20, 30, 43, 48) are SHALL requirements too, and both
main classes depend on the draft Features Part 4 (create-replace-delete). **A read-only server cannot
conform to either main class.** This project allows no OGC writes (CLAUDE.md; T092 "Read-only").
Like the EDR decision (D-126 point 9), **the project claims no MF conformance class.** Its `conformance`
lists only the OGC API – Common and Features classes it actually meets (the developer's decision,
2026-12-02), and its documentation describes the read-only MF subset (§10). This replaces T093's "declared honestly (partial where
applicable)": the standard defines no partial class to declare.

### 4.2 Resources

| Path (`{root}/collections/…`) | Methods | Returns |
|---|---|---|
| `/collections` | GET, POST | Collections (Common), each with `itemType: "movingfeature"` |
| `{collectionId}` | GET, PUT, DELETE | Collection metadata: `id`, `links`, `itemType` (all three required), `title`, `description`, `extent`, `crs`, and **`updateFrequency`** (the sampling interval, in milliseconds) |
| `{collectionId}/items` | GET, POST | A `FeatureCollection` of moving features with `links`, `timeStamp`, `numberMatched`, `numberReturned` |
| `…/items/{mFeatureId}` | GET, DELETE | One moving feature: **static data only**, with no `temporalGeometry`/`temporalProperties` (§8.4.3.1) |
| `…/{mFeatureId}/tgsequence` | GET, POST | `{"type": "TemporalGeometrySequence", "geometrySequence": [TemporalPrimitiveGeometry…], links, timeStamp, numberMatched, numberReturned}` |
| `…/tgsequence/{tGeometryId}` | DELETE only | (no GET) |
| `…/tgsequence/{tGeometryId}/{queryType}` | GET | `distance`, `velocity` or `acceleration`: a time-to-value curve "as a form of the TemporalProperty", with `type` `"TReal"` (Req 33) |
| `…/{mFeatureId}/tproperties` | GET, POST | `{"temporalProperties": [{name, type, form}…]}`. With `subTemporalValue`, the MF-JSON ParametricValues themselves |
| `…/tproperties/{tPropertyName}` | GET, POST, DELETE | One property: its value sequences (`datetimes`, `values`, `interpolation`) |
| `…/tproperties/{tPropertyName}/{tValueId}` | DELETE only | (no GET) |

Mandatory members, which differ from MF-JSON's:

- **Moving feature** (Table 8): only **`id` and `type`** are mandatory. `temporalGeometry` and
  `temporalProperties` are optional, so `items` can list features without their tracks (§8.4.1).
- **TemporalPrimitiveGeometry** (Table 9): `id`, `type`, `datetimes`, `coordinates` **and
  `interpolation`** are mandatory. MF-JSON has no `id` and lets `interpolation` default.
- **Temporal property** (Table 11): `name`, `type`, `valueSequence` mandatory; `form`, `description`
  optional. **`type` is one of `TBoolean`, `TText`, `TInteger`, `TReal`, `TImage`**, a second
  vocabulary next to MF-JSON's `Measure`/`Text`/`Image`. This one does have Boolean and integer types
  (and is close to MobilityDB's `tbool`/`tint`/`tfloat`/`ttext`).
- **Temporal primitive value** (Table 12): `id`, `datetimes`, `values`, `interpolation`
  (`Discrete`, `Step`, `Linear` or `Regression`) mandatory.

### 4.3 Query parameters

| Parameter | Where | What it does |
|---|---|---|
| `limit` | items, tgsequence, tproperties | Common: example range 1–10 000, default 10. Nested objects are not counted |
| `bbox` | items, tgsequence | Common: 4 numbers (CRS84) or 6 (CRS84h), or `bbox-crs`. Features without geometry also match |
| `datetime` | items, tgsequence, tproperties, tproperties/{name}, query types | An RFC 3339 instant or interval (`a/b`, `../b`, `a/..`). **Selects** the objects whose temporal geometry or values intersect it, and does not clip them. UTC with `Z` must be supported, offsets optionally |
| `subTrajectory` (boolean) | items (and tgsequence) | `true` with a **bounded** `datetime` interval: returns each trajectory **cut to the interval**, interpolated at the ends, with the same `interpolation`. MF Access's subTrajectory operation (Req 12, 13). Not with `leaf` |
| `leaf` (list of instants) | tgsequence, tproperties/{name}, query types | Strictly increasing RFC 3339 instants, comma-separated. Returns the **interpolated position (or value) at each instant**, with `interpolation: "Discrete"`. MF Access's pointAtTime (Req 23, 24). Not with `subTrajectory` |
| `subTemporalValue` (boolean) | tproperties, tproperties/{name}, query types | Like `subTrajectory`, for temporal property values (Req 34, 35) |

For T093: clipping to a time window is **`subTrajectory=true`** (MobilityDB `atTime(trip, tstzspan)`).
Position at time t is **`leaf=`** (`valueAtTimestamp`, or `atTime` with a timestamp). A plain
`datetime` only filters. T093's "`?datetime=` sub-setting … uses `atTime`" should read
`subTrajectory`.

### 4.4 Gaps and slips in 22-003r3

A server or a client must choose an answer for each of these.

1. The JSON examples write `"crs": {"type": "Name", "properties": "urn:ogc:def:crs:OGC:1.3:CRS84"}`
   (a string), while MF-JSON and the schema require `properties` to be an object with `name`.
   Follow MF-JSON.
2. The `datetime` fragment in Requirement 52 says `required: true`, which contradicts the parameter
   being optional everywhere else. Treat it as optional.
3. One path variable has four names: `{tPropertyId}` (Table 1), `{tPropertyName}` (§6),
   `{tPropertiesName}` (§8). `{quertyType}` is misspelt in two places.
4. Table 11 requires `valueSequence`, but the TemporalProperty GET example returns
   `temporalProperties` with no `valueSequence`.
5. The query types return a TemporalProperty with `type` `"TReal"`, but `form` (the unit of distance,
   speed or acceleration) is not specified.
6. The `datetime` text speaks of "(t_s, t_e + updateFrequency]", a half-open interval that widens each
   geometry by the sampling interval. Annex A does not test it. Ignore it unless T095 finds a client
   that depends on it.

## 5. Temporal geometry types and interpolation

| Temporal geometry (MF-JSON) | Leaf at an instant | Used here |
|---|---|---|
| `MovingPoint` | Point | **yes**: focal follows, observer routes |
| `MovingLineString` | LineString (same number of vertices in every leaf) | no |
| `MovingPolygon` | Polygon | no |
| `MovingPointCloud` | MultiPoint | no |
| `MovingGeometryCollection` | GeometryCollection, the union of its `prisms` | possibly, for a follow with gaps (§6.3) |

| Interpolation | Geometry (motion curve, §7.2.10) | Property (§7.2.2) | Meaning | Min. instants |
|---|---|---|---|---|
| `Discrete` | yes | yes (**default**) | Defined only at the given instants | 1 |
| `Step` | yes | yes | Keeps a value until the next instant, then jumps | 2 |
| `Linear` | yes (**default**) | Measure only | Straight line between consecutive instants (C⁰) | 2 |
| `Quadratic` | yes | — | Piecewise quadratic spline, C¹ except at the ends | 3 |
| `Cubic` | yes | — | Catmull–Rom spline, C¹ | 4 |
| `Regression` | — | Measure only | Simple linear regression over all values | — |
| URL | user parametric curve (`crs`, `trs`, `equations`) | TimeseriesML 1.0 interpolation code | — | — |

`Text` and `Image` properties allow only `Discrete` and `Step`. The motion curve covers translation
only; rotation is `orientations`. Velocity and acceleration are defined as the first and second time
derivatives of the interpolated position (§7.2.10.1), so under `Linear` the velocity is constant on
each segment and jumps at each instant.

## 6. MobilityDB/MEOS 1.3 and MF-JSON

### 6.1 What the project image has

`mobilitydb/mobilitydb:17-3.5-1.3` installs **MobilityDB 1.3.0** (`default_version = '1.3.0'`, from
the image's `mobilitydb.control`). Upstream releases are 1.3.0 (2026-05-01), 1.3.1 (2026-09-29; it fixes
CVE-2026-102639, an out-of-bounds read in WKB input, and builds against PostgreSQL 19) and **1.3.2
(2026-11-12, latest)**. `ALTER EXTENSION mobilitydb UPDATE TO '1.3.2'` upgrades in place. Moving to
1.3.2 means a new image tag, which needs the developer's approval (CLAUDE.md "Do not"). **T087 should
weigh the CVE**: WKB input reaches the database only from the server's own SQL, not from clients.
The master manual on the MobilityDB site is already titled **1.4** (2026-12-01), and its Appendix C
lists renamed and removed 1.3 functions. **Cite the 1.3.0 SQL, not the online manual**: for example,
the 1.4 manual says `asMFJSON` returns `bytea`, while 1.3.0 returns `text`.

Temporal types created by the 1.3.0 script: `tbool`, `tint`, `tfloat`, `ttext`, `tgeompoint`,
`tgeogpoint`, `tgeometry`, `tgeography`, `tnpoint`, `tpose`, `trgeometry` and `tcbuffer` (the last
three experimental). There is no `tbigint` or `tjsonb` in 1.3.0. Each value is an **instant**, a
**sequence** or a **sequence set**, and each sequence has one interpolation: `discrete`, `step` or
`linear`. `tbool`, `tint` and `ttext` cannot be linear.

Functions T087–T093 name, with their 1.3.0 signatures (from the 1.3.0 SQL; these settle the "VERIFY
names" in T087 and T088):

| Need | 1.3.0 function |
|---|---|
| Instant from a point | `tgeompoint(geometry(Point), timestamptz)`; `tgeogpoint(geography(Point), timestamptz)` |
| Sequence from instants | `tgeompointSeq(tgeompoint[], text DEFAULT 'linear', lower_inc bool DEFAULT true, upper_inc bool DEFAULT true)` |
| Sequence set | `tgeompointSeqSet(tgeompoint[])` (an array of sequences); `tgeompointSeqSetGaps(…)` also exists |
| MF-JSON out | `asMFJSON(tgeompoint, options int4 DEFAULT 0, flags int4 DEFAULT 0, maxdecimaldigits int4 DEFAULT 15) → text`; the same for `tgeogpoint`, `tfloat`; for `tbool`, `tint`, `ttext` **without** `maxdecimaldigits` |
| MF-JSON in | `tgeompointFromMFJSON(text)`, `tgeogpointFromMFJSON(text)`, `tfloatFromMFJSON`, `ttextFromMFJSON`, `tboolFromMFJSON`, `tintFromMFJSON` |
| Length, cumulative length, speed | `length(tgeompoint) → float`, `cumulativeLength(tgeompoint) → tfloat`, `speed(tgeompoint) → tfloat`: in the units of the SRID (degrees for 4326), also for `tgeogpoint` (metres, on the spheroid) |
| Reprojection | `transform(tgeompoint, integer)`, `transformPipeline(…)`; casts `tgeompoint ↔ tgeogpoint` |
| Route as a line | `trajectory(tgeompoint, bool DEFAULT false) → geometry` |
| Stops | `stops(tgeompoint, maxdist float DEFAULT 0.0, minduration interval DEFAULT '0 minutes')` |
| Value at t, cut to a window | `valueAtTimestamp(tgeompoint, timestamptz)`; `atTime(tgeompoint, …)` with a `timestamptz`, `tstzset`, `tstzspan` or `tstzspanset` |

T088's build query `tgeompointSeq(array_agg(tgeompoint(geometry, recorded_at) ORDER BY recorded_at))`
uses only names that exist in 1.3.0. A sequence needs **strictly increasing timestamps**, and so does
MF-JSON (Req 1.6, 2.6). Two points with the same `recorded_at` (a GPS fix and a tap in the same
second) would make the constructor fail (VERIFY the error in T087). T088 or T089 must decide which
point wins.

**Metric strategy (T087's last criterion), from the signatures:** `length` and `speed` on a
`tgeompoint` in SRID 4326 give degrees, so either `length(transform(trip, 32634))` (UTM 34N, metres)
or `length(trip::tgeogpoint)` (metres on WGS 84). Both exist in 1.3.0 for length, cumulative length,
speed and stops. `stops`' `maxdist` follows the same units. T087 compares the two on the simulated
data.

### 6.2 What `asMFJSON` writes (from the source)

`asMFJSON` builds the string in MEOS (`meos/src/temporal/type_out.c`, `temporal_as_mfjson`). Read
from the v1.3.0 code, the output of a linear `tgeompoint` sequence in SRID 4326 looks like this:

```json
{"type":"MovingPoint","crs":{"type":"Name","properties":{"name":"EPSG:4326"}},
 "coordinates":[[19.7151,45.1552],[19.7152,45.1553]],
 "datetimes":["2026-06-12T09:14:03+00","2026-06-12T09:14:08+00"],
 "lower_inc":true,"upper_inc":true,"interpolation":"Linear"}
```

(the shape is from the code. The earlier study saw the same on real output: `+00` timestamps, the
`sequences` array, and precision as the fourth argument, `asMFJSON(trip, 0, 0, 6)`. T087 records the
output for a focal follow)

| Element | What MobilityDB does | MF-JSON / OGC API – MF | Consequence |
|---|---|---|---|
| `type` | `MovingPoint` for both `tgeompoint` and `tgeogpoint`. **`MovingFloat`, `MovingText`, `MovingBoolean`, `MovingInteger`** for the alphanumeric types | Geometry: `MovingPoint` ✔. Properties: ParametricValues with `"type": "Measure"`/`"Text"`, not a `Moving…` object | A `tfloat`/`ttext` output **is not a valid temporal property**. T093 rebuilds it: `values`, `datetimes` and `interpolation` move into a ParametricValues object |
| `crs` | Written only when the SRID is not 0. Option 2 (automatic when SRID ≠ 0) writes the short name **`EPSG:4326`**, option 4 the long one (VERIFY its text in T087) | Default CRS84 with lon/lat order. `EPSG::4326` recommended | Coordinates are lon/lat either way. Drop `crs` or write CRS84 to avoid the EPSG:4326 axis-order question |
| `datetimes` | PostgreSQL's own `timestamptz_out` with the space replaced by `T`: **depends on the session's `TimeZone` and `DateStyle`**. In UTC under ISO style this gives `+00` | RFC 3339: `Z` or `±hh:mm`. **`+00` is not RFC 3339**, and `+02` (a Belgrade session in summer) is not either | Run with `SET TimeZone = 'UTC'` and rewrite `+00` as `Z`, or build `datetimes` in SQL with `to_char(… AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"')` |
| `lower_inc`, `upper_inc` | Written for every sequence | Not MF-JSON members | Harmless foreign members (the schema allows extra members). Strip them for a clean output |
| Sequence set | One object with a **`sequences`** array of `{coordinates, datetimes, lower_inc, upper_inc}` and one `interpolation` | No such member. A trajectory with gaps is several TemporalPrimitiveGeometries (`tgsequence`), or one `MovingGeometryCollection` | Split with `sequences(trip)` and serve one MovingPoint per sequence (§6.3) |
| Instant | `"interpolation":"None"` | Not an allowed value. The schema also needs at least 2 instants | Do not serve single-instant tracks, or serve them as `Discrete` |
| `bbox` (option 1) | **Nested** `[[xmin,ymin],[xmax,ymax]]` plus a `"period"` object | Flat `[xmin, ymin, xmax, ymax]` and `time` | Compute `bbox` and `time` separately (`ST_Extent(trajectory(trip))`, `startTimestamp`, `endTimestamp`) |
| No `id` | — | The API's Table 9 requires `id` on each temporal geometry | Add an id (the session UUID, or session UUID plus sequence number) |

**Input** (`temporal_from_mfjson`, `meos/src/temporal/type_in.c`): `type` must be one of MobilityDB's
`Moving…` names. **`interpolation` is required** (MF-JSON's default `Linear` is not assumed).
`crs` is read only as `EPSG:<n>` (`sscanf`), so the default CRS84 URN gives SRID 0 for
`tgeompoint`, while `tgeogpoint` defaults to 4326. `lower_inc`/`upper_inc` are optional. **So
`tgeompointFromMFJSON` cannot read every valid MF-JSON MovingPoint**, but the project only writes
MF-JSON and never reads it (sync carries points, D-050).

PyMEOS (the Python binding) has `as_mfjson()` on temporal objects (libmeos.org quickstart) and is
what the AIST servers use. Its version and API are not checked here; it is a new dependency, so ask
first.

### 6.3 Mapping for the project

| Project data (T088, T089, T091) | MobilityDB | OGC API – MF / MF-JSON |
|---|---|---|
| Collection `focal-follows`, `observer-routes` (T092) | — | `collections/{id}`, `itemType: movingfeature`, `updateFrequency` 5000 for routes (protocol GPS interval) |
| Focal-follow session | row of `focal_follow_session` / `focal_follow_trajectory` | MovingFeature: `id` = session UUID; `properties`: taxon, `individual_label`, **`position_method`**, `lost_sight`, observation id; `time`, `bbox` |
| Track (`trip`, SRID 4326, linear) | `tgeompoint` sequence | `tgsequence`: one MovingPoint, `interpolation` `Linear` |
| A follow with a break, if T089 allows one | `tgeompoint` sequence set | One MovingPoint per sequence in `geometrySequence` |
| Per-point accuracy (`accuracy_m`) | `tfloat`, discrete | property `accuracy_m`: `Measure`/`TReal`, `form` `MTR`, `Discrete` |
| Point method (`observer_gps` or `manual_estimate`, T089) | `ttext`, step | property `position_method`: `Text`/`TText`, `Step` |
| Behaviour (T091 events) | `ttext`, step | property `behaviour`: `Text`/`TText`, `Step` (an instant event such as `landing` as `Discrete`) |
| Speed | `speed(…)`: a `tfloat` that is **step** for a linear track (piecewise-constant derivative; seen in the earlier study) | property `speed` or query type `velocity`: `Measure`/`TReal`, `form` `MTS`, **`Step`** (T093 says linear; the derivative of a linear track is step) |
| Distance | `cumulativeLength(…)`, linear `tfloat` | query type `distance`, `form` `MTR`, `Linear` |
| Position at t | `valueAtTimestamp(trip, t)` | `tgsequence?leaf=t` |
| Part of a follow | `atTime(trip, tstzspan)` | `items?datetime=a/b&subTrajectory=true` |

## 7. Implementations

| Implementation | What it is | State (checked 2026-12-02) |
|---|---|---|
| **pygeoapi core** (`geopython/pygeoapi`) | The project's OGC server (0.24.0, D-113) | **No Moving Features support, and none planned.** Not in the standards matrix of the latest docs (0.25.dev0, 2026-11-26), and no MF module in `pygeoapi/api/`. Issue #1872 "support OGC API - Moving Features" and PR #1871 "Add OGC API - Moving Features support" (by AIST's Taehoon Kim) were **closed as stale on 2025-07-13, unmerged** (milestone 0.21.0). No RFC. Latest release 0.24.0 |
| **AIST MF-API Server** (`aistairc/mf-api`) | A modified copy of pygeoapi with MobilityDB, all Part 1 endpoints including writes and distance/velocity/acceleration (MobilityDB `cumulativeLength` and `speed`). MIT | **Last commit 2024-02-28**, one tag `1.0`, no releases. README: Python 3.9, PostgreSQL 14, MobilityDB 1.0; Dockerfile `FROM mobilitydb/mobilitydb:14-3.2-1`. Image `ghcr.io/taehoonk/mf-api-server:1.2` (personal namespace). Pins `shapely<2.0`, `pydantic==1.10.5`. **Its own schema**: tables `collection`, `mfeature`, `tgeometry` (`tgeompoint`), `tproperties`, `tpropertiesvalue` (`tfloat`/`ttext`), with views using `asmfjson`. The 2024 code sprint could not move it to MobilityDB 1.1 (Shapely < 2 for that pygeoapi against PyMEOS's Shapely ≥ 2) |
| **AIST pygeoapi-mf-api** (`aistairc/pygeoapi-mf-api`) | The same work as a fork of upstream pygeoapi, with PyMEOS. The repository T087 names | **Base pygeoapi 0.19.dev0**, last commit on `master` **2024-12-14**, marked "work-in-progress" in the OGC implementations list. An open PR #6 inside the fork (2026-09-04). Has `docker-compose.yml`, `mf-api.config.yml`, `DockerfileMobiitydb` (not read). Used in the **FOSS4G 2026 workshop** "Managing Dynamic Geospatial Data with OGC API – Moving Features" (2026-08-30, AIST), with MobilityDB/PyMEOS and STINUUM; slides in `opengeospatial/mf-swg/workshop/FOSS4G_2026` |
| **STINUUM** (`aistairc/mf-cesium`) | CesiumJS viewer for MF-JSON and OGC API – MF. MIT | The client listed in the OGC implementations list. v2 (`datloom/moving-features-visualizer`) has no MF-JSON parsing yet |
| **MovingPandas** | Python trajectory library | `read_mf_json` (since 2022; Trajectory form and MovingPoint since the 0.19 line) and `to_mf_json`. A way to check T093's output in a notebook (T095) |
| **MobilityDB/MEOS** | Database and C library | Claims "compliant with the Moving Features standards" (README; ULB is in the MF SWG). MF-JSON in and out with the gaps in §6.2 |
| Others in the SWG list | Brussels Mobility Twin API (MF-JSON) | Not checked |
| OGC product registry, TEAM Engine | — | The registry page answered 404; no MF test suite exists (§4.1) |

Both AIST servers are pygeoapi derivatives, 0.19 or older, untouched for about two years, built on
MobilityDB 1.0 and PostgreSQL 14 against this project's 1.3 and 17. They **create their own five
tables** instead of reading an existing schema, and they **expose POST/PUT/DELETE**. The E14 risk note
expected a fork in a FOSS4G workshop; that holds, but "roadmap only" for pygeoapi does not.

**Decision of the developer (2026-12-02): the project writes its own MF API.** No existing server is
used: pygeoapi core has none, and the earlier study already tried the AIST server and dropped it for
the reasons above (§7.1). This is T092/T093 **option B**. T087's criterion to clone and run
`aistairc/pygeoapi-mf-api` is covered by the earlier study and this note, and is dropped with the
developer's agreement when T087 starts (D-131 point 4).

### 7.1 The earlier study's own service

The earlier study (`gis-standards-research`, paper chapter 7.1) wrote a read-only OGC API – MF Part 1
service in **FastAPI with psycopg, about 350 lines**, over `tgeompoint` trips (simulated trains) in
MobilityDB 1.3.0. It served the landing page, `conformance`, `collections`, `collections/{id}`,
`items` (`limit`, `offset`, `bbox`, `datetime`), `items/{id}`, `tgsequence` (`datetime`, `leaf`) and
`tgsequence/{id}/velocity`. It did not implement writes, `distance`, `acceleration`, other temporal
properties or `subTrajectory`. Its findings, and what this project does with them:

| Earlier study | For this project |
|---|---|
| MobilityDB does almost all the work: one SQL expression per request, `asMFJSON(transform(atTime(trip, span), 4326), 0, 0, 6)` | Same approach: SQL builds the geometry, the API only reshapes it (§6.2) |
| `+00` rewritten to `Z`; precision is the 4th argument | Same; in the reshaping step |
| A `sequences` array merged into **one** MovingPoint | **Split instead**: one MovingPoint per sequence, so a gap in a follow is not drawn as a straight line (§6.2) |
| `datetime` on `tgsequence` clipped the trip with `atTime` | The standard's parameter for clipping is `subTrajectory=true` (§4.3); `datetime` alone selects |
| `bbox` = the path ever touches the box (`eIntersects`), `datetime` = lifespan overlaps: the standard leaves this open | Keep the same reading and state it in the API description; different servers may answer differently |
| `conformance` listed the three MF classes, and the paper called it "partial conformance" | **Differs** (the developer's decision, 2026-12-02): Part 1 has no partial class and its writes are SHALL (§4.1), so `conformance` lists **only the OGC API – Common and Features classes actually met**, and the MF subset is described in the API documentation |
| A whole trip as MF-JSON: 364 KB raw, 36 KB after Douglas–Peucker at 10 m; the viewer used the simplified collection | A focal follow is minutes long and small. A visit route (`observer-routes`, T092) at 5 s for an hour is about 720 instants; no simplified collection is needed at first |
| **Speed from raw positions**: GPS noise of about 3 m at 0.4–1.3 s sampling gave spikes above 280 km/h on trains | The same effect is much larger for a butterfly follow: 5–15 m error against movements of a few metres (§8). Serve speed from a smoothed or simplified track, or not at all for `observer_gps` |
| FastAPI service next to pygeoapi behind nginx | **DRF** (the developer's decision, 2026-12-02): a Django app in `backend/apps/mfapi/` (`apps.mfapi`, label `mfapi`), served by the existing `django` container under `/api/v1/mf/`. It reuses the JWT and admin-token authentication (D-010, T069) and adds no service or dependency |

## 8. GPS accuracy and how a focal follow is recorded

**Accuracy of the phone.** Android's `Location.getAccuracy()` is "the estimated horizontal accuracy
radius in meters of this location at the 68th percentile confidence level": a 68 % radius, not 95 %
(Android reference). Merry & Bettinger (2019) measured an iPhone 6 at 7–13 m average horizontal error
in a city, and called phones less reliable under forest canopy. The E14 risk note's 5–15 m is the
right range. T037 already stores this value per track point.

**Relative error matters more than absolute error here.** A follow's step lengths, speeds and turns
depend on the error between **consecutive** fixes, which is usually much smaller than the absolute
error, because most of the error drifts slowly. Breed & Severns (2015) found this with consumer GPS
units on checkerspot butterflies. Reim et al. (2018) tracked *Lycaena tityrus* flights with an
**Android smartphone** carried by an observer. Test tracks of known length matched with r = 0.995,
and the hard part was "following individual butterflies for long enough", not the device.
Fernández et al. (2016) recorded *Plebejus argus* routine movements with GPS tracking and related
tortuosity and speed to habitat quality, the kind of question behind research questions Q4 and Q6
(where behaviours happen, which places are corridors).

**What the phone records is not the butterfly.** The observer walks behind at a distance, so as not
to disturb it, and the GPS track is the **observer's** path. It is offset from the butterfly by that
distance, smoothed by walking, and full of jitter while the observer stands still during a rest.
Consequences:

1. **Short flights between landings** (a few metres) are of the same order as the GPS error.
   Tortuosity and speed from observer GPS alone describe the observer more than the butterfly.
2. **Stops** (`stops()`, T091) will see GPS jitter as movement and a slow walker as a stop. The
   distance threshold must be above the reported accuracy (VERIFY on simulated data in T087/T091).
3. **Hand-estimated positions** (the observer taps the butterfly's landing point on the map, T090)
   are closer to the butterfly, but they are sparse and their error is the map's and the observer's
   judgment, with no `accuracy_m` from the phone.

**How T089 and T090 already record it.** `FocalFollowSession.position_method` is `observer_gps`,
`manual_estimate` or `mixed`. Each `FocalFollowPoint` has its own `method` and an optional
`accuracy_m`. Events (`TrajectoryEvent`) have their own time and optional point. That is what the
development plan asks for. This note adds three points for the MF output:

- Publish `position_method` as a static property of every moving feature, and per-point `method` and
  `accuracy_m` as temporal properties (§6.3), so a client can tell the observer's track from
  estimates. MF-JSON has no member for positional accuracy, so a temporal property is the only
  standard place.
- **Interpolation is a claim about the movement.** `Linear` between two GPS fixes 5 s apart, while
  walking, is a fair claim about the observer. `Linear` between two tapped landing points says the
  butterfly flew straight, which is wrong for most butterfly flights. MobilityDB needs a continuous
  sequence for `length` and `speed`. Keep the stored `trip` linear (T088), but state the claim in the
  collection's description and the thesis. T087 can decide whether `manual_estimate` points are
  served as `Discrete` (honest, but no velocity) or `Linear` (labelled).
- Speeds from a follow are **indicative**. The thesis should report them next to the median
  `accuracy_m` of the follow, and not compare them across habitats without that number.

## 9. What this means for T087–T095

| Ticket | From this note |
|---|---|
| **T087** | Function names in §6.1 are settled for 1.3.0. Still VERIFY by running: the `asMFJSON` text for a focal follow (`crs` with option 4), the duplicate-timestamp error, `tgeogpoint` against `transform(…, 32634)`. Weigh 1.3.0 against 1.3.2 (CVE). **The ADR records option B: own MF API in DRF, `backend/apps/mfapi/` (the developer's decisions)**; running the AIST fork is dropped (§7) |
| **T088** | The constructor query exists. Points with equal timestamps must be resolved before `tgeompointSeq` |
| **T089, T090** | The model already separates `observer_gps` and `manual_estimate`. Keep `accuracy_m` per point. A tap and a GPS fix in the same second need a rule |
| **T091** | `stops()` thresholds above the GPS accuracy. Behaviour as a step `ttext` |
| **T092** | Option B only: DRF app `backend/apps/mfapi/`. Read-only, so `conformance` lists **only the Common and Features classes met, no MF class** (§4.1, §7.1). Collections need `itemType: "movingfeature"`. `items/{id}` returns static data only |
| **T093** | Rebuild MobilityDB's output into MF-JSON (§6.2: `Z` timestamps, `id`, no `sequences`, ParametricValues for properties, flat `bbox`). `subTrajectory` and `leaf`, not plain `datetime`, for clipping and position at t. Schema: `MF-JSON_Prism.schema.json`, but avoid `Cubic` and single-instant tracks. Speed is `Step`, not `Linear` |
| **T094** | Clients: STINUUM (MF-JSON), MovingPandas, or MF-JSON Trajectory (plain GeoJSON LineString) for QGIS |
| **T095** | No executable test suite: test against Annex A by hand and with the JSON Schema, and read the output with STINUUM and MovingPandas |

## 10. Limitations and fallbacks

- **No conformance claim.** Part 1 makes writes mandatory (§4.1), and this project allows no OGC
  writes. The endpoint is a documented read-only subset. The thesis states this, as for EDR (D-126).
- **No server to adopt.** pygeoapi core has no MF support (§7). The AIST servers are about two
  years old and pinned to old stacks. The project writes its own read-only MF API over `asMFJSON`
  (the developer's decision, §7), as the earlier study did in about 350 lines. The second fallback (PostGIS `LineStringM`, MF-JSON built in Python) remains
  if MobilityDB is blocked: MF-JSON is simple enough to build without MEOS (§3).
- **MobilityDB's MF-JSON is not plain MF-JSON** (§6.2). Every response goes through a reshaping
  step, and the JSON Schema check in T093 catches what the reshaping misses.
- **Two type vocabularies.** MF-JSON (`Measure`, `Text`, `Image`) inside `temporalProperties`, and the
  API's (`TReal`, `TText`, `TBoolean`, `TInteger`, `TImage`) in the property listings and query
  types. A server writes both, each in its place.
- **Tracks are the observer's** (§8). Moving Features carries the data and its method label. It does
  not make phone GPS precise enough for small movements; the development plan calls this a
  demonstration module.
- **Facts read but not run here.** MobilityDB output is read from the source and from the earlier
  study's runs, not yet from butterfly data. pygeoapi-mf-api's
  configuration files and the FOSS4G slides were not read. Brussels Mobility Twin, MovingPandas'
  exact versions, and the OGC product registry were not checked.

## 11. References

| Reference | Version | Accessed |
|---|---|---|
| OGC 22-003r3, *OGC API – Moving Features – Part 1: Core*, T. Kim, K.-S. Kim, M. Sakr, M. Desruisseaux (eds.). https://docs.ogc.org/is/22-003r3/22-003r3.html | 1.0, approved 2024-06-10, published 2024-10-24 | 2026-12-02 |
| OGC announcement, *OGC API – Moving Features – Part 1 approved*. https://www.ogc.org/announcement/ogc-api-moving-features-part-1-approved/ | 2024-12-12 | 2026-12-02 |
| OGC API – Moving Features overview. https://ogcapi.ogc.org/movingfeatures/ ; OpenAPI bundle https://schemas.opengis.net/ogcapi/movingfeatures/part1/1.0/openapi/ogcapi-movingfeatures-1.bundled.json | — | 2026-12-02 |
| OGC 19-045r3, *OGC Moving Features Encoding Extension – JSON*, K.-S. Kim, N. Ishimaru (eds.). https://docs.ogc.org/is/19-045r3/19-045r3.html | 1.0, approved 2020-02-22, published 2020-06-02 | 2026-12-02 |
| MF-JSON JSON Schemas. https://schemas.opengis.net/movingfeatures/1.0/ (`MF-JSON_Prism.schema.json`, `MF-JSON_Trajectory.schema.json`) | 1.0 | 2026-12-02 |
| OGC Moving Features standards list (16-120r3, 14-083r2, 18-075, 14-084r2). https://www.ogc.org/publications/standard/movingfeatures/ | — | 2026-12-02 |
| ISO 19141:2008, *Geographic information – Schema for moving features* (cited through 19-045r3 and 22-003r3, not read) | 2008 | — |
| OGC MF SWG repositories: https://github.com/opengeospatial/mf-swg (resources, FOSS4G 2026 workshop, 2024 code sprint notes), https://github.com/opengeospatial/ogcapi-movingfeatures (`implementations.adoc`) | — | 2026-12-02 |
| MobilityDB 1.3.0 extension script `mobilitydb--1.3.0.sql` and `mobilitydb.control`, in `mobilitydb/mobilitydb:17-3.5-1.3` | 1.3.0 | 2026-12-02 |
| MobilityDB source at tag v1.3.0: `meos/src/temporal/type_out.c`, `meos/src/temporal/type_in.c`, `meos/src/temporal/postgres_types.c`, `mobilitydb/src/temporal/type_out.c`. https://github.com/MobilityDB/MobilityDB | v1.3.0 | 2026-12-02 |
| MobilityDB releases (1.3.0 2026-05-01, 1.3.1 2026-09-29, 1.3.2 2026-11-12). https://github.com/MobilityDB/MobilityDB/releases ; manual (1.4, master) https://mobilitydb.github.io/MobilityDB/master/ | — | 2026-12-02 |
| MEOS and PyMEOS. https://libmeos.org/ , https://github.com/MobilityDB/PyMEOS | — | 2026-12-02 |
| pygeoapi docs (0.25.dev0), releases, issue #1872, PR #1871. https://docs.pygeoapi.io/en/latest/introduction.html , https://github.com/geopython/pygeoapi | 0.24.0 latest release | 2026-12-02 |
| AIST MF-API Server. https://github.com/aistairc/mf-api | tag 1.0, last commit 2024-02-28 | 2026-12-02 |
| AIST pygeoapi-mf-api. https://github.com/aistairc/pygeoapi-mf-api | 0.19.dev0, last commit 2024-12-14 | 2026-12-02 |
| STINUUM. https://github.com/aistairc/mf-cesium | — | 2026-12-02 |
| MovingPandas, *OGC MovingFeatures functionality* tutorial. https://movingpandas.github.io/movingpandas-website/1-tutorials/12-ogc-moving-features.html | — | 2026-12-02 |
| Android `Location.getAccuracy()`. https://developer.android.com/reference/android/location/Location#getAccuracy() | API level 1 | 2026-12-02 |
| Merry, K., Bettinger, P. (2019). Smartphone GPS accuracy study in an urban environment. *PLOS ONE* 14(7): e0219890. https://doi.org/10.1371/journal.pone.0219890 | — | 2026-12-02 (abstract) |
| Reim, E., et al. (2018). Movement patterns differ between sexes and depend on weather conditions in the butterfly *Lycaena tityrus*. *Journal of Insect Behavior*. https://doi.org/10.1007/s10905-018-9679-8 | — | 2026-12-02 (abstract) |
| Fernández, P., et al. (2016). Fine scale movements of the butterfly *Plebejus argus* in a heterogeneous natural landscape as revealed by GPS tracking. *Journal of Insect Behavior* 29(1): 80–98. https://doi.org/10.1007/s10905-016-9543-7 | — | 2026-12-02 (abstract) |
| Breed, G. A., Severns, P. M. (2015). Low relative error in consumer-grade GPS units make them ideal for measuring small-scale animal movement patterns. *PeerJ* 3: e1205. https://doi.org/10.7717/peerj.1205 | — | 2026-12-02 (abstract) |
| Earlier study by the developer: repository `gis-standards-research` (`services/mf-api/app/main.py`, `docs/api-examples.md` §4, `paper/draft/07-moving-features.md`, `paper/chapters/notes-day4-trains-mf.md`) | November 2026 | 2026-12-02 |
| Project: [TICKET_DETAILS.md](../TICKET_DETAILS.md) E14, T086–T095; [DECISIONS.md](../DECISIONS.md) D-010, D-016, D-017, D-050, D-113, D-126, D-131; [edr.md](edr.md); development plan §4, §5.3, §9.3, §21 | — | — |
