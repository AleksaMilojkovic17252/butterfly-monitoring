# OGC interoperability results, Part 2: SensorThings, EDR, Moving Features (T095)

**Date:** 2026-12-07 (CITE, FMI, notebook, timing and QGIS). How to repeat: [README.md](README.md#part-2-sensorthings-edr-moving-features-t095).
Part 1 (OGC API – Features): [results.md](results.md).

**Status:** CITE, the FMI query, the notebook (run by the developer through nginx with the admin token, 13:52 UTC)
and `timing.py` are done; the QGIS checks ([QGIS-PART2.md](QGIS-PART2.md)) were run by the developer the same afternoon,
screenshots in `qgis/07-*.png` and `qgis/08-*.png`.

| Item | Version / value |
|---|---|
| SensorThings server | FROST-Server 2.8.2 (`fraunhoferiosb/frost-server:2.8.2`), STA 1.1, behind nginx `/sta/` (D-118, D-123) |
| EDR server | pygeoapi 0.24.0, providers `SensorThingsEDR` and `xarray-edr` (D-127, D-130), behind nginx `/ogc/` |
| Moving Features server | Django, own read-only subset of OGC API – MF Part 1 at `/api/v1/mf/` (D-136, D-138); claims no MF conformance class |
| Outside EDR server | FMI open data, `https://opendata.fmi.fi/edr`, collection `ecmwf` |
| CITE suites | `ogccite/ets-sta10:1.5-teamengine-6.0.0-RC2` (STA **1.0**), `ogccite/ets-ogcapi-edr10:1.3-teamengine-6.0.0-RC2` |
| Python | `requests` 2.34.2, `pandas` 3.1.1, `jsonschema` 4.26.0, Python 3.14 (`evaluation/requirements.txt`) |
| QGIS | 4.4.0 (Qt 6.12.1), built-in SensorThings provider; EDR plugin *Environmental Data Retrieval* (Met Office) 1.1.0 with the three hand patches |
| Data | simulated season (T071) and sensor backfill May–August 2026 (T079): 5 stations, 20 Datastreams, 296 096 Observations |

## Results

| Standard | Client | Operation | Result | Time | Notes |
|---|---|---|---|---|---|
| STA | OGC CITE `ets-sta10` 1.5 | Conformance level 1 (Sensing Core, read) | **6 passed, 0 failed** (16 skipped) | 7 s run | Against `frost-cite` at `/v1.0`. Levels 2–3 skipped on purpose (`ics=1`): they write, and level 3 ends by deleting everything. The suite is for STA 1.0; FROST also serves 1.1, which no suite tests. [report](cite-sta/report.html) |
| STA | QGIS SensorThings provider | Connect, Locations, Locations → Things with a filter, Locations → Things → Datastreams → Observations | **pass** | | QGIS-PART2.md A1–A5, all as expected. A1 the lists fill after the refresh buttons; A2 5 Location points; A3 Locations + Things with `startswith(name,'S0')`: 3 points with the Thing names; A4 S01 → Things → Datastreams → Observations, 15 July: **576 rows**, times shown in UTC, temporal stepping works; A5 latest value per Datastream works. The layer must start from Locations: a Thing has no geometry, so from Things QGIS offers only *No Geometry*. Each expansion is a chained row, so a layer repeats the Location per Observation. `qgis/07-sta-*.png` |
| STA | Python `requests` | Service root, Things + `$expand`, Datastreams, one day of Observations (`$filter`, `$orderby`, `$select`, `$top`, `$count`) | **pass** | 13 ms (Observations) | 8 entity sets, 15 conformance classes (8 STA 1.1 requirement classes, 7 FROST extensions), 5 Things, 4 Datastreams of S01, 144 values with `@iot.count` 144 |
| EDR | OGC CITE `ets-ogcapi-edr10` 1.3 | Core, Collections, JSON | **37 passed, 3 failed, 4 skipped** (44) | 5 s run | Against `pygeoapi-cite`, `noofcollections=20`. All three failures are explained below (findings 2 and 3); none is about an answer's data. [report](cite-edr/report.html) |
| EDR | Python `requests` + CoverageJSON reader | `locations`, `area`, `cube`, `items` (weather-stations); `position`, `cube` (weather-grid, weather-forecast) | **pass**, 8 of 8 | 20–53 ms | `locations/7` one day: 576 values (4 × 144); `area`, `cube` one hour: 56 (2 stations × 4 × 7); grid `position` one day: 96; grid `cube`: 12; forecast `position`: 72; forecast `cube`: 288; `items`: 5 features. One reader for both CoverageJSON shapes pygeoapi sends (a CoverageCollection with shared parameters; a Coverage with a regular grid axis) |
| EDR | Python | `locations` equals SensorThings for the same Datastream | **pass** | | S01 air temperature, 15 July: 144 times, largest difference 0.0 |
| EDR | Python | `cube` with a box outside the grid | **500** | 24 ms | 204 or 404 expected; finding 4 |
| EDR | **same functions, FMI** | `position` at the Dry slope transect midpoint, next 24 h | **pass** | 187 ms | Below (values from Claude's run at 13:41 UTC; the developer's run at 13:52 asked for the same window and got 200, 8 times × 5 parameters). No API key. Nothing changed in the client code between the two servers |
| EDR | QGIS EDR plugin | `position`, `cube` on weather-grid; `locations`, `area` on weather-stations; FMI | **pass, with workarounds** | | QGIS-PART2.md B0–B4. **B0** the three hand patches (language-map labels, a Qt 6 type name, `referencing` per coverage; from the earlier standards sandbox) were already on this machine, so the unpatched error was not seen again here. **B1** grid `position` at S01, 08:00–10:00: 3 points, **31.194** at 08:00 (32.89, 34.09 after); grid `cube`: 3 rasters, one per hour, 32.75 at a cell near S01 on the 10:00 frame; the times show as 08:00 **CEST** for 08:00 UTC, and the rasters only stepped right after the console workaround (finding 10). **B2** weather-stations `locations/7` and `area`: without a temporal extent the time fields are greyed out (D-140.10), so 10 000 values per Datastream (the oldest, from 2026-04-30 22:00 UTC), first values 13.2, 13.5, 13.1, 13.0, 13.0 as over HTTP. **B3** forecast `position` in Niš: the point comes back at the nearest 0.25° cell centre (22.0, 43.25), not the click; `cube` needs two cell centres per axis: none gives 500 (finding 4), one gives a point; 21.7–22.05 °E, 43.2–43.55 °N gives 2 × 2 rasters × 18 steps; times 1 h off (CET). **B4** FMI `ecmwf` `position` near S01 loaded with the same patched plugin, nothing else needed. `qgis/08-*.png` |
| MF | custom viewer (React + Leaflet, T094) | Items, `tgsequence`, time slider, play | pass | | `focal-follows` and `observer-routes` (evaluation/mf-viewer/README.md, Results) |
| MF | QGIS (OGC API – Features + Temporal Controller) | `focal-follow-points` animated | pass | | T094, `qgis/06-focal-follow-1.png`. QGIS has no MF API client |
| MF | STINUUM | | not run | | Cannot send an `Authorization` header (D-139.10) |
| MF | Python + `jsonschema` | `collections`, `items`, `items/{id}`, `tgsequence`, `tproperties`, `tproperties/speed` against OGC's schemas, both collections | **valid**, 11 of 11 (2 with the schema defect only) | 19–43 ms | 0 errors on every answer; the two `tproperties/speed` answers fail only OGC's `values` defect (finding 6). `items` valid after finding 9's fix. The first focal follow's track was 1 MovingPoint of 2 positions, a small sample |
| all | `timing.py` | p50/p95 of 15 typical requests | **done**, all 200 | | Table below |

### FMI `position` (2026-12-07)

```
GET https://opendata.fmi.fi/edr/collections/ecmwf/position
    ?coords=POINT(19.83570 45.15338)
    &datetime=2026-12-07T13:00:00Z/2026-12-08T13:00:00Z
    &parameter-name=temperature,humidity,windums,windvms,precipitation1h
Accept: application/vnd.cov+json
→ 200 application/vnd.cov+json, 202 ms, a Coverage, domainType PointSeries
```

The point is the midpoint of the transect *Dry slope* (Novi Sad project), taken from this project's `transects`
collection. Parameter names from `/collections/ecmwf` (`parameter_names`): `groundtemperature`, `humidity`,
`mostunstablecape`, `precipitation1h`, `pressure`, `temperature`, `waterequivalentofsnow`, `windums`, `windvms`. No
cloud cover, as the ticket expected. Wind comes as u and v parts; the speed is worked out from them.

| Time (UTC) | temperature | humidity | windums | windvms | wind speed | precipitation1h |
|---|--:|--:|--:|--:|--:|--:|
| 2026-12-07 15:00 | −0.63 | 81.45 | 1.43 | −0.13 | 1.44 | 0.0 |
| 2026-12-07 18:00 | −1.70 | 83.67 | 1.81 | −0.15 | 1.82 | 0.0 |
| 2026-12-07 21:00 | −2.07 | 82.54 | 1.61 | 0.36 | 1.65 | 0.0 |
| 2026-12-08 00:00 | −3.19 | 85.10 | 1.81 | 0.17 | 1.82 | 0.0 |
| 2026-12-08 03:00 | −3.68 | 85.80 | 1.60 | 0.61 | 1.72 | 0.0 |
| 2026-12-08 06:00 | −3.86 | 87.15 | 1.80 | 0.73 | 1.94 | 0.0 |
| 2026-12-08 09:00 | 0.64 | 62.21 | 2.32 | 0.31 | 2.34 | 0.0 |
| 2026-12-08 12:00 | 3.18 | 51.38 | 1.96 | 0.64 | 2.07 | 0.0 |

Units are not in the answer (no `unit` on FMI's parameters); read as °C, %, m/s and mm. Steps are 3-hourly, so the
first value is 2 h after the window starts.

Data: Finnish Meteorological Institute open data, licensed under Creative Commons Attribution 4.0 International
(CC BY 4.0), <https://en.ilmatieteenlaitos.fi/open-data-licence> (the collection's `license` link). The forecast
model is ECMWF's.

### Response times (p50/p95)

2026-12-07 13:52 UTC, the developer's run: 20 runs after 2 warm-up runs, through nginx with the token (so with
nginx's cached auth check), on the developer's laptop with the dev stack (runserver, DEBUG). Raw rows:
`part2-timing.csv`. Every request answered 200.

| Standard | Request | Runs | p50 ms | p95 ms | Bytes |
|---|---|--:|--:|--:|--:|
| STA | Things with Locations | 20 | 5.3 | 6.9 | 4317 |
| STA | one Datastream, one day of Observations | 20 | 9.3 | 10.1 | 8075 |
| STA | latest value per Datastream of a station | 20 | 27.2 | 32.1 | 4992 |
| EDR | weather-stations locations/{id}, one day, 4 parameters | 20 | 42.4 | 50.3 | 56303 |
| EDR | weather-stations area, one hour | 20 | 52.7 | 59.3 | 20630 |
| EDR | weather-stations items | 20 | 18.4 | 25.3 | 51180 |
| EDR | weather-grid position, one day | 20 | 30.2 | 35.0 | 8762 |
| EDR | weather-grid cube, one hour | 20 | 31.5 | 43.4 | 48252 |
| EDR | weather-forecast position, whole forecast | 20 | 21.1 | 24.0 | 7288 |
| EDR | FMI ecmwf position, next 24 h (Internet) | 20 | 191.3 | 197.4 | 2221 |
| MF | focal-follows items, limit 10 | 20 | 28.4 | 31.8 | 7565 |
| MF | observer-routes items, bbox and a month | 20 | 36.1 | 41.9 | 11833 |
| MF | one follow's tgsequence | 20 | 26.0 | 31.3 | 530 |
| MF | one follow's tproperties/speed | 20 | 28.4 | 33.0 | 640 |
| OAPIF | butterfly-observations items, limit 100 (Part 1 baseline) | 20 | 38.3 | 47.4 | 160028 |

Reading: FROST answers directly in 5–27 ms. The same station day through EDR (`SensorThingsEDR`, which asks FROST
per Datastream and builds CoverageJSON) takes 42 ms, about 4–5 times the single-Datastream STA request for four
times the values. The grid queries read the NetCDF file on every request (D-127.7) and stay near 30 ms. The MF API
(Django + MobilityDB) is 26–36 ms, in line with Part 1's Features baseline (38 ms for 100 observations). FMI over
the Internet is about 190 ms, most of it network. All p95 values are within 1.4 × p50.

### Pre-check (Claude, 2026-12-07)

Before handing over, the notebook's SensorThings and EDR cells were run against FROST and pygeoapi through a
temporary proxy on the Compose network, without nginx and without a credential. The developer's run through nginx
gave the same results; only that run is reported above.

## Findings

1. **The format parameter differs between servers.** pygeoapi takes `f=json` for CoverageJSON and refuses
   `f=CoverageJSON` (400); FMI takes `f=CoverageJSON` and refuses `f=json` (400). Both honour
   `Accept: application/vnd.cov+json` with no `f`, which the client sends. EDR 1.0 leaves the `f` values to the server.
2. **pygeoapi leaves out `output_formats` in `data_queries`, and the EDR suite crashes on it.**
   `validateAreaQueryUsingParameters` and `validatePositionQueryUsingParameters` fail with a Java
   `NullPointerException` ("outputFormatList is null"), not with a conformance message. The link `variables` of
   pygeoapi 0.24.0 hold only `query_type`.
3. **The EDR suite checks every collection, Features ones too.** `validateCollectionMetadata_Links` fails on
   `transects` ("Missing links for data or collection encodings"): it has `items` links, not EDR `data` links.
   The suite's remaining skips: `corridor` and `trajectory` (not offered), GeoJSON and EDR-GeoJSON (not
   implemented).
4. **A `cube` that holds no cell centre answers 500**, outside the grid file or inside it. pygeoapi 0.24.0's
   `xarray-edr` raises an `IndexError` on the empty selection (`xarray_edr.py`, `cube`) instead of answering 204 or
   404. Seen on `weather-grid` and `weather-forecast`; the latter's file covers only the project it was fetched for
   (now Niš), so a box near Novi Sad fails there. Inside the file too (QGIS, 2026-12-07): a 3 × 3 km box in Niš
   (21.90–21.94 °E, 43.31–43.33 °N) lies between the 0.25° forecast's cell centres and answers 500; a box holding
   one centre answers 200. The QGIS EDR plugin then needs two centres on **each** axis: one centre comes back as a
   `PointSeries` (drawn as a point), and a 1 × 2 `Grid` (2026-12-08, 43.12–43.49 °N, just short of the 43.5 row) fails
   to load with "list index out of range", because `RasterTemplate` takes the cell size from `y[1] − y[0]`.
5. **FROST's service root has relative URLs** (`/v1.0/Datastreams`), because `serviceRootUrl` is empty so that
   internal and nginx clients each get their own links (D-118). The STA suite refuses that ("not compliant to
   SensorThings API"), so it tests `frost-cite`, a second FROST with an absolute `serviceRootUrl` on the same
   database. The entity links (`@iot.selfLink`, `@iot.nextLink`) were already absolute.
6. **OGC's `temporalPrimitiveValue.yaml` has `values` as one scalar**, while OGC 22-003r3's examples and the
   MF-JSON Prism schema use an array, as this server does. A `tproperties/{name}` answer that follows the examples
   fails that schema at `valueSequence/<n>/values`; the notebook counts those errors apart.
7. **OGC's MF schemas need format checking.** `interpolation` and `form` are `oneOf` a fixed string and a
   `format: uri` string; without checking formats both branches match and every answer fails. The check uses
   `jsonschema`'s format checker with `rfc3986-validator`.
   The YAML schemas are OpenAPI 3.0, so their `nullable: true` is turned into "or null" before validating.
8. **The STA suite tests 1.0 only, and its higher levels write.** No CITE suite for STA 1.1 was found on Docker
   Hub. Level 2 (create, update, delete) and level 3 (filtering, which first creates its own entities and has a
   step deleting all of them) were not run against the project's data.
9. **`"geometry": null` in our moving features fails OGC's `movingFeature.yaml`.** The schema points `geometry` at
   OGC API – Features' `geometryGeoJSON.yaml`, which has no null (Features' own `featureGeoJSON.yaml` allows it;
   GeoJSON does too). `geometry` is not required there, so a feature *without* the member is valid; ours sends it
   as null (`mfapi/views.py`, `_feature`, D-131.7). **Fixed in T095** (the developer's decision): the member is
   left out. Checked on 6 features of the dev data (3 per collection) built by `_feature`: all valid against
   `movingFeature.yaml`, and the page against `movingFeatures.yaml`.
10. **The EDR plugin puts pygeoapi's grid times 2 h off in QGIS, and sets the wrong time step** (seen 2026-12-07,
    QGIS 4.4, plugin 1.1.0 patched). pygeoapi writes grid times without a zone (`2026-07-15T08:00:00.000000000`,
    D-126); the plugin parses them with `QDateTime.fromString(..., ISODate)`, which makes them local (CEST), and
    gives each `cube` raster that hour ±30 min. The Temporal Controller's frames are UTC, so in July the 08:00 UTC
    frame drew the raster labelled 10:00 and the 09:00 and 10:00 frames drew nothing. The rasters were right
    (three hours, shape [3, 12, 15], no gaps). Setting the ranges again as UTC from the layer names (Python console,
    QGIS-PART2.md B1) fixed it. Separately, the plugin passes the step as 3600 (seconds) to
    `QgsProjectTimeSettings.setTimeStep`, which counts in the project's step unit; it had to be set to 1 hour by
    hand. Either a `Z` in pygeoapi's times or a UTC parse in the plugin would remove the shift.
