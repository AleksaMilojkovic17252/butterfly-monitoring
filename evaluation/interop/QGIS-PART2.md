# QGIS checks for T095: SensorThings, EDR and Moving Features

What to do in QGIS, what to look at, and what to send back. About an hour (the EDR plugin needs three small patches first, B0). Results go into
[part2-results.md](part2-results.md) (Claude fills it in from your notes); screenshots go into `evaluation/interop/qgis/`
under the names given below.

For each check, write down: **pass / fail / partly**, and one line about what you saw. A failure is a result too:
write down the error message or what was missing.

## 0. Before you start

1. The stack is up (`$DC ps`: db, django, frost, pygeoapi and nginx healthy).
2. The data is there:
   - the May–August sensor backfill in FROST (`docs/setup/sensor-simulator.md`);
   - the exported grid `data/edr/weather_grid.nc` (`docs/setup/edr.md`);
   - optional, for B3: a forecast fetched in the last day (`docs/setup/weather-forecast.md`). The current file is
     for the **Niš** project (43.0–43.75 °N, 21.5–22.25 °E), so look there, not near Novi Sad.
3. QGIS has the **API Header** authentication config with `Authorization` = `Token <key>` that you made for T069
   (`docs/setup/ogc-access.md` § QGIS). Below it is called *the token config*.
4. Add an OpenStreetMap basemap (Browser → XYZ Tiles → OpenStreetMap) so you can see where things are.
5. Write down QGIS → Help → About: QGIS version, Qt and GDAL (it was 4.2.3 in T070; if it is the same, just say so).

> The token belongs to an admin, and `/sta` is **not** read-only for admins: nginx gives FROST its admin user. QGIS's
> SensorThings layers are read-only, so nothing below writes. Do not try to edit a SensorThings layer.

## A. SensorThings API: QGIS's built-in SensorThings provider

QGIS has had a SensorThings provider since 3.36; 3.38 added *expansions* (related entities in the same layer,
each row of the Expansions table expanding the row above it).

**The layer starts from Locations.** In SensorThings only a few entity types carry a geometry: Locations (and
HistoricalLocations, FeaturesOfInterest). A Thing has none; its position is its Location. So with entity type
Things, QGIS offers only *No Geometry*, and the expansions it offers from Things are HistoricalLocations,
Datastreams and MultiDatastreams. Start from **Locations** and expand to Things → Datastreams → Observations.
(Cross-checked with the QGIS guide of the earlier standards sandbox, `gis-standards-research/docs/qgis-guide.md`
§2, QGIS 4.2.3.) Our Locations are named after the station code: `S01`, `S02`, `S03`, `N01`, `N02`.

### A1. Connect

1. **Ctrl+L** (Data Source Manager) → tab **SensorThings** → **New**:
   - Name: `butterfly-sta`
   - URL: `http://localhost:8080/sta/v1.1`
   - Authentication: the token config
   - **OK**.
2. There is **no Connect button** in this tab. Press the two circular-arrow buttons next to **Entity type** and
   **Geometry type**: if both lists fill without an error, the connection and the token work.

Check: the lists fill and nothing asks for a password. Screenshot of the dialog: `07-sta-connection.png`.

### A2. The stations as points (Locations)

1. Entity type **Locations**, geometry type **Point**. Page size and feature limit as they are. No expansions,
   no filter. **Add**.
2. Zoom to the layer. You should see **5** points: two in Niš (N01, N02), three near Novi Sad (S01, S02, S03; S03
   is further north-west than the others).

Check: 5 points in the right places. Screenshot: `07-sta-locations.png` (map).

### A3. Locations with their Things, and a filter

1. Entity type **Locations**, geometry **Point**.
2. **Expansions**: row 1, entity **Things** (no limit, order or filter).
3. **Filter** (box at the bottom of the dialog): `startswith(name,'S0')`
4. **Add**, open the attribute table.

Check: 3 points (the Novi Sad stations), and the table has the Thing's columns next to the Location's, with the
Thing names readable (`S01 — Dry slope station (simulated)`; the dash shows correctly). Screenshot:
`07-sta-things-table.png`. (If the filter box is missing, add without it and write that down.)

### A4. Observations through expansions (station + Datastream + values in one layer)

This is the one that matters most for the thesis: can a desktop GIS get sensor *values*, not only stations?

1. Entity type **Locations**, geometry **Point**, filter `name eq 'S01'`.
2. **Expansions**, one row each, in this order:
   - row 1: **Things**
   - row 2: **Datastreams**
   - row 3: **Observations**, Limit `1000`, Order By `phenomenonTime`, Sort Order ascending, Filter
     `phenomenonTime ge 2026-07-15T00:00:00Z and phenomenonTime le 2026-07-15T23:59:59Z`
3. **Add**, open the attribute table.

Expect: one row per observation, all at S01's point: 4 Datastreams × 144 ten-minute values = **576 rows**, with
columns for the Thing, the Datastream (name, unit) and the Observation (`phenomenonTime`, `result`).

Check: the row count, and that the *Air temperature* values at 08:00–09:00 UTC are
**31.2, 31.0, 31.7, 31.8, 32.0, 32.4, 32.9** (read through the API; they must match). Screenshot:
`07-sta-observations-table.png`. If the time column shows 10:00 for 08:00 UTC, QGIS is showing local time (CEST):
write down which.

Optional: Layer Properties → Temporal on this layer, single field `phenomenonTime`, and step through with the
Temporal Controller. Screenshot `07-sta-temporal.png` if it works.

### A5. The latest value of every station (optional, 2 minutes)

The same as A4 without the filters, and in row 3 (**Observations**) Limit `1`, Order By `phenomenonTime`, Sort
Order **descending**, no filter. Expect 5 stations × 4 Datastreams = 20 rows, each with its newest value (what
the app's station popup shows).

## B. EDR: the *Environmental Data Retrieval* plugin (Met Office, 1.1.0)

QGIS has no EDR client of its own and cannot open CoverageJSON; this third-party plugin (`edr_plugin`, for QGIS
3.99–4.99) is the only one. **Version 1.1.0 does not work with pygeoapi 0.24.0 unmodified**: the earlier standards
sandbox found three bugs in the plugin and fixed them by hand (`gis-standards-research/docs/qgis-edr-plugin-fixes.md`,
QGIS 4.2.3). Our collections hit all three, so apply them (B0) before B1.

### B0. Install and patch

1. **Plugins → Manage and Install Plugins** → search *Environmental Data Retrieval* → **Install**. Write down the
   version.
2. Close QGIS and edit three files under `~/.local/share/QGIS/QGIS4/profiles/default/python/plugins/edr_plugin/`
   (keep a copy of each first: `cp file.py file.py.orig`). Line numbers are for 1.1.0; search for the code.
   - **Fix 1**, `gui/__init__.py` (about line 437): selecting a collection fails with *argument 1 has unexpected
     type 'dict'*, because pygeoapi's parameter labels are language maps (`{"en": "Air temperature"}`). After the
     line `observed_property_label = observed_property["label"]`, at the indentation of the following
     `parameter_description = …` line (outside the `else:`), add:
     ```python
     if isinstance(observed_property_label, dict):
         observed_property_label = observed_property_label.get("en", next(iter(observed_property_label.values())))
     ```
   - **Fix 2**, `coveragejson/coverage.py` (about line 334): a result with a time axis fails with *type object
     'Type' has no attribute 'DateTime'* (a Qt 6 name). Replace `QMetaType.Type.DateTime` with
     `QMetaType.Type.QDateTime` (every occurrence).
   - **Fix 3**, `coveragejson/coverage_json_reader.py` (about line 53): station results fail with *Missing
     `referencing` element in coverage collection*, because pygeoapi puts `referencing` in each coverage's
     `domain`. Just before that `raise ValueError(...)`, inside `if "referencing" not in self.coverage_json:`, add:
     ```python
     for coverage in self.coverage_json.get("coverages", []):
         if "referencing" in coverage.get("domain", {}):
             return coverage["domain"]["referencing"]
     ```
3. Start QGIS again. To undo: copy the `.orig` files back, or reinstall the plugin.

For the results: also try one step **before** patching (B1's collection choice) and note the error you get, so
the thesis can say which bugs our server triggers.

### How the dialog works (all of B)

- **EDR Server connection**: type `http://localhost:8080/ogc` as *Server URL* → **Add**; credentials: the token
  config; leave *Use POST request method* unticked.
- **Collection** lists every collection by title, Features ones too. Only three are EDR: *Weather at the
  stations (EDR)* (`weather-stations`), *Weather grid (EDR)* (`weather-grid`), *Weather forecast (EDR, real
  ECMWF data)* (`weather-forecast`). The others leave *Data query* empty. *Instance* stays empty.
- Then from top to bottom: **Data query** → **Set spatial extent** (click it and draw on the map: a point for
  `position`, a rectangle for `cube`, a polygon for `area`) → **Output CRS** / **Output format** (CRS84 and
  CoverageJSON if offered; *Output format* stays empty because pygeoapi lists no `output_formats`, the same gap
  as CITE finding 2, and queries still work) → **Parameters** → **Temporal extent** (it defaults to now or the
  collection's range; always a real interval, since a single instant returns 204 from pygeoapi 0.24.0) →
  **Download directory** (scroll down; pick e.g. `~/edr-downloads`) → **Run query**.

### B1. weather-grid: position and cube near Novi Sad

1. Collection **Weather grid (EDR)**, parameter **Air temperature** (`tas`), temporal extent **2026-07-15 08:00**
   to **2026-07-15 10:00** (UTC).
2. **Position** at S01 (about 19.836, 45.153). Expect a point layer: one point per hour (3) stacked at the same
   spot, with a `tas` and a `time` column. Check: the 08:00 value is about **31.19 °C**.
3. **Cube** with a rectangle around the Novi Sad stations (about 19.70–19.85 °E, 45.15–45.26 °N). Expect a group
   of rasters, one per hour (3), each with its hour ±30 min set as its temporal range.
4. **Temporal Controller**: the plugin sets its step wrong (it passes 3600 meaning seconds, QGIS reads it in the
   project's step unit; seen as a 20 s step). Set **Step 1 hours**, then step with ▶|.
5. **Time zone (seen 2026-12-07):** the plugin reads pygeoapi's times, which have no `Z`, as *local* time
   (08:00 → 08:00 CEST = 06:00 UTC), while the Temporal Controller's frames are UTC. In July the rasters are 2 h
   early: the "08:00" frame draws the *10:00* raster, and 09:00 and 10:00 draw nothing. Workaround, in
   **Plugins → Python Console**, sets each raster's range from its name, in UTC:

   ```python
   from qgis.core import QgsProject, QgsDateTimeRange
   from qgis.PyQt.QtCore import QDateTime, Qt
   for lyr in QgsProject.instance().mapLayers().values():
       if "_t_2026" not in lyr.name():
           continue
       t = QDateTime.fromString(lyr.name().split("_t_")[1][:19] + "Z", Qt.DateFormat.ISODate)
       lyr.temporalProperties().setFixedTemporalRange(QgsDateTimeRange(t.addSecs(-1800), t.addSecs(1800)))
   iface.mapCanvas().refresh()
   ```

   After it each frame (08:00, 09:00, 10:00 UTC) draws its own raster.
6. Identify (i) a cell near S01 on the 08:00 frame: about 31.2 °C.

Checks: both load; the value; the frames step 08:00 → 10:00 after the workaround. For `position`, note the
`time` column: is 08:00 shown as 08:00 local (the same 2 h shift)?
Screenshots: `08-edr-grid-position.png`, `08-edr-grid-cube.png`.

### B2. weather-stations: locations and area

1. Collection **Weather at the stations (EDR)**. The temporal extent fields are greyed out: the collection has no
   temporal extent in its metadata (kept that way on purpose, D-140.10), so the plugin sends no `datetime`.
   Parameters are shown by name (Air temperature, Relative humidity, Wind speed, Global solar radiation; on the
   server they are ids `1`–`4`).
2. **Locations**: pick **7** (S01), Air temperature. The list shows FROST Thing ids, not names, and each station
   probably appears four times (once per Datastream). Without `datetime` pygeoapi answers with the **oldest 10000
   values** per Datastream, cut without a notice (FROST's limit): **2026-04-30 22:00 to 2026-07-09 08:30 UTC**
   (checked over HTTP, 0.3 s). Expect a point layer of 10000 points stacked at S01. Check: the first values are
   **13.2, 13.5, 13.1, 13.0, 13.0 °C** (from 2026-04-30 22:00 UTC, every 10 min), and the last time is
   2026-07-09 08:30 (the times may show 2 h later or earlier, as in B1).
3. **Area**: a polygon around the Novi Sad stations S01 and S02 (about 19.82–19.87 °E, 45.14–45.17 °N), Air
   temperature. Expect points for 2 stations, each with its 10000 values; note how long it takes to load.

Screenshot: `08-edr-stations.png`.

### B3. weather-forecast (optional, needs a fresh forecast)

Collection **Weather forecast (EDR, real ECMWF data)**, **Position** at a point in Niš (for example 21.90, 43.32),
temporal extent the next 24 h. The current file covers only Niš (43.0–43.75 °N, 21.5–22.25 °E); a cube outside it
fails (pygeoapi answers 500, part2-results.md finding 4).

Expect one point **at the nearest cell centre, not where you clicked**: the forecast is ECMWF's 0.25° grid (4 × 4
cells, centres 21.5–22.25 °E, 43.0–43.75 °N), and pygeoapi places the answer at the cell it took. A click in the
town centre (21.94, 43.33) comes back at **22.0, 43.25**, about 10 km south-east (seen 2026-12-07), with 18 steps
every 3 h. The times show the same zone bug as B1: 15:00 UTC appears as 15:00 CET (1 h off in winter).

**Cube**: to get rasters the box must hold two cell centres on each axis, for example
21.7–22.05 °E, 43.2–43.55 °N (2 × 2 cells per step). A small box in the town (seen: 21.90–21.94 °E, 43.31–43.33 °N)
lies between centres and pygeoapi answers **500** (finding 4), even though it is inside the file's area. A box with
exactly one centre (seen: 21.77–22.02 °E, 43.24–43.38 °N) comes back as a `PointSeries`, so the plugin draws a point;
a raster needs two centres on each axis (west of 21.75, east of 22.0, south of 43.25, north of 43.5). With two on
one axis and one on the other (seen 2026-12-08: 21.61–22.17 °E, 43.12–43.49 °N, a 1 × 2 `Grid`) the plugin fails with
"list index out of range": it takes the cell size from the first two values of each axis.

### B4. The same plugin against FMI (optional, 5 minutes, nice for the thesis)

Shows the client side is not tied to pygeoapi.

1. Add server `https://opendata.fmi.fi/edr`, **no** authentication.
2. Collection **ecmwf**, **Position** at **19.8357, 45.1534** (the Dry slope transect midpoint), parameter
   `temperature`, the next 24 h.

Check: a point layer with about 8 points (3-hourly). Note whether it needed the patches (FMI's labels are
language maps too). Screenshot `08-edr-fmi.png`.

## C. Moving Features

QGIS has no OGC API – Moving Features client, and STINUUM cannot send our `Authorization` header (D-139.10). The
QGIS evidence for Moving Features is what you already did in T094: `focal-follow-points` through OGC API – Features,
animated with the Temporal Controller (`06-focal-follow-1.png`). Nothing new to do here, unless you want a second
screenshot of a different follow (`06-focal-follow-2.png`).

The MF API itself is checked by the custom viewer (T094) and by the notebook (schema validation).

## What to send back

Copy this and fill it in (a short note per line is enough):

```
QGIS version / Qt / GDAL:
EDR plugin version:

A1 connect (lists fill after the refresh buttons):
A2 Locations (5 points):
A3 Locations + Things, filter (3 points, names):
A4 Observations expansion (row count, the 7 values, time shown as UTC or local):
A4 temporal (optional):
A5 latest values (optional, row count):
B0 error before patching (which message, on which step):
B0 patches applied (all three? any other change needed?):
B1 grid position (3 points, value at 08:00, time shown):
B1 grid cube (rasters, value at S01, time shift in the Temporal Controller):
B2 stations locations (ids listed, 7 values):
B2 stations area (2 stations):
B3 forecast (optional):
B4 FMI (optional, needed patches?):
Screenshots saved:
```
