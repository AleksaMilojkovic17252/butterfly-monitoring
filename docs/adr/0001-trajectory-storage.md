# ADR 0001 · Trajectory storage and how Moving Features are served

**Status:** accepted, 2026-12-02 (T087, decision entry D-132). Open to the developer's review of the diff.
**Builds on:** D-016, D-017, D-131. **Affects:** T088, T089, T090, T091, T092, T093, T096.

## Context

Phase 2 publishes the walked routes (`survey_track_point` of every visit) and the focal-follow tracks as OGC API – Moving Features.
Three questions had to be answered with evidence, not with the plan's expectations:

1. Does MobilityDB 1.3.0 in the project's image build trajectories from the simulated track points, and does it beat plain
   PostGIS on the queries the app and the API need?
2. Which type is stored, and how are metres worked out?
3. How is the MF API served? (D-131 had already decided on its own read-only DRF app; this ADR records it.)

The work was done on a scratch copy of the dev database (`butterfly_mdb_t087`, a `pg_dump` restored into a new database, image
`mobilitydb/mobilitydb:17-3.5-1.3`, **MobilityDB 1.3.0**, PostgreSQL 17.5, PostGIS 3.5.2, GEOS 3.9.0). The dev database `butterfly`
was not touched: it still lists only `plpgsql` and `postgis`. The benchmark project is "T101 plain check" (29 visits, 5,789 points,
all `simulated`); the whole scratch copy gives 235 trips from 40,415 points (7 projects, some with phone data). The files are in
[evaluation/mobilitydb/](../../evaluation/mobilitydb/README.md).

## Decision

**1. Store MobilityDB `tgeompoint`, SRID 4326, linear interpolation**, for `visit_route_trajectory` and `focal_follow_trajectory`
(T088, T089). No blocker was found, so the fallback (plain PostGIS, with the MF-JSON built in Python) is not needed.
Built with `tgeompointSeq(array_agg(tgeompoint(geometry, recorded_at) ORDER BY recorded_at, sequence_number))`, after removing
duplicate timestamps (see Consequences). A second column, or the same value built with `tgeompointSeqSetGaps`, splits the track
where two fixes are more than `project_protocol.gps_gap_s` apart (T088 chooses; 17 of 235 visits split).

**2. Serving option B:** an own read-only MF API in DRF, `backend/apps/mfapi/`, under `/api/v1/mf/` (D-131 points 2–4). Option A,
the AIST fork as a second pygeoapi service, is rejected: its facts (pygeoapi 0.19.dev0, last commit 2024-12-14, own five tables,
exposes writes) are in D-131 point 4, and T087's criterion to run it was dropped with the developer's agreement. The spike adds a
second reason from the data: MobilityDB's own `asMFJSON` is not plain MF-JSON (below), so any server needs a reshaping step, and a
DRF service can do it next to the authentication and the project permissions the app already has.

**3. Metric strategy:** keep the stored value in 4326 and **cast to `tgeogpoint` where metres are needed** (`length`, `speed`,
`stops`, `cumulativeLength`). Clip and intersect (`atGeometry`, `eIntersects`) on the 4326 `tgeompoint`, because `atGeometry` has no
`tgeogpoint` form. `transform(trip, 32634)` (UTM 34N) stays a fallback.

**4. Stops (for T091):** use `stops(trip::tgeogpoint, maxdist, minduration)`, a distance rule, with `maxdist` at or above the phone's
accuracy (15 m as a start) and `minduration` of 30 to 60 s. Not a speed threshold.

## Evidence

### Environment (T088's first criterion)

- `SHOW shared_preload_libraries` is empty and `max_locks_per_transaction` is 64. `CREATE EXTENSION mobilitydb CASCADE` worked in
  this default configuration, run by the superuser. So the extension, the constructors and every query below needed **no** `command:`
  arguments. A value of 128 locks was not tried (nothing needed more than 64).
- Not tested: whether `django_app` (not a superuser) may create the extension.

### Constructors that work in 1.3.0 (from `pg_proc`)

```
tgeompoint(geometry, timestamptz)                                   -- an instant
tgeompointseq(tgeompoint[], text DEFAULT 'linear', lower_inc bool DEFAULT true, upper_inc bool DEFAULT true)
tgeompointseqsetgaps(tgeompoint[], maxt interval DEFAULT NULL, maxdist float8 DEFAULT NULL, text DEFAULT 'linear')
```

T088's planned DDL is correct as written. A bare string literal for the time can be ambiguous between `timestamptz` and `tstzset`:
cast it; a column needs no cast. The SRID comes from the points: `SRID(trip)` is 4326 for all 235 trips.

### Duplicate timestamps stop the build

```
ERROR:  Timestamps for temporal value must be increasing: 2026-10-29 12:28:19.467+01, 2026-10-29 12:28:19.467+01
```

The message names the first bad pair, not the visit, and one bad visit aborts the whole statement. The real data has them: 11
(visit, time) groups with 16 extra points in 4 visits, all phone data, every group with the same position (a repeated fix). The
simulated projects have none. `build.sql` removes them with `DISTINCT ON (visit, recorded_at)` ordered by `sequence_number`,
inside the subquery that also applies the deletion and accuracy filters. PostGIS' `ST_MakeLine` does not need this (not tested here).

### The constructor drops instants

`numInstants(trip)` equals the point count in 186 visits and is lower in 49 (5,483 of 40,415 points). Two small experiments show why:
five identical positions give 3 instants, and five collinear instants at constant speed give 2. A linear sequence keeps only the
instants that carry information. It happens in the phone data (standing still, straight stretches) and not in the benchmark project
(jittered simulated points keep every instant). An MF-JSON track can therefore have fewer coordinates than the phone sent.

### `asMFJSON(trip, options, flags, maxdecimaldigits)` (one visit of 248 instants; samples in `tmp/t087/`, not committed)

| options | extra members | `crs` |
|---|---|---|
| 0, 2 | none | short `{"type":"Name","properties":{"name":"EPSG:4326"}}` |
| 1, 3, 7 | `bbox` `[[xmin,ymin],[xmax,ymax]]` and a `period` object | short |
| 4 | none | long `urn:ogc:def:crs:EPSG::4326` |
| 5 | bbox, period | long |
| 6 | none | short (2 wins over 4) |

Quirks seen, which confirm D-131 point 6: the datetimes are in the **session** time zone with a numeric suffix (`...13:23:00+02` in a
Belgrade session, `...11:23:00+00` after `SET timezone = 'UTC'`), never `Z`; `lower_inc` and `upper_inc` members; a nested `bbox`
next to a separate `period`; a `crs` member always written. A sequence set (`trip_gaps`) is **one** object with `type`, `crs`,
`interpolation` and a `sequences` array of `{coordinates, datetimes, lower_inc, upper_inc}`; a plain sequence has `coordinates` and
`datetimes` at the top level. Always serialising the gap-split value gives one shape.

### Metres (29 visits; reference `ST_Length(line::geography)`)

| way | mean / max relative difference |
|---|---|
| `length(trip::tgeogpoint)` | 0.0000 % / 0.0000 % (identical) |
| `length(transform(trip, 32634))` | 0.0298 % / 0.0300 % (shorter in all 29, 0.68 m on average) |
| stored `distance_walked_m` | 0.0011 % / 0.0030 % (rounded to 0.1 m) |

`speed` and `stops` accept a `tgeogpoint`. `atGeometry` has these forms only: `tgeompoint, geometry`, `tgeompoint, geometry, floatspan`
and the forms for other temporal types (`tnpoint`, `tpose`, `tcbuffer`, `tgeometry`). UTM 34N (scale factor 0.9996 on 21° E) gives
lengths about 0.03 % short at 19.8° E.

### Six queries, both ways (`results.csv`, 29 visits, median of 10 runs after a warm-up, one machine)

SQL length is the non-blank, non-comment lines and the characters with whitespace collapsed, of the files as written.

| # | query | MobilityDB lines / chars / ms | PostGIS lines / chars / ms | agreement |
|---|---|---|---|---|
| 1 | length (m) | 5 / 220 / 4.2 | 11 / 527 / 13.0 | 29 rows, max difference 0.0 m |
| 2 | speed profile | 10 / 373 / 13.3 | 16 / 743 / 14.7 | 5,760 rows, max 1.0e-9 m/s |
| 3 | time in each polygon | 13 / 569 / 162 | 39 / 1,262 / 4,363 | 190 pairs, 189 within 0.01 s |
| 4 | stops | 8 / 344 / 14.9 | 31 / 1,156 / 20.0 | different questions, see below |
| 5 | position at the midpoint | 8 / 497 / 2.6 | 24 / 1,094 / 14.6 | 29 rows, same `t`, max 8e-10 m |
| 6 | MF-JSON | 6 / 217 / 2.4 | 19 / 907 / 19.3 | 29 rows, same counts, see below |

MobilityDB reads the trips that `build.sql` made once (the build time was not measured); the PostGIS files read the points again on
every run. MobilityDB is shorter on every query (about a third to a quarter of the lines on 3 to 6) and faster on every query, by
1.1 times on query 2 and 27 times on query 3. These are one project on one machine.

- **Query 3 (habitat polygons).** Only 4 `habitat_feature` polygons of the benchmark project cross its routes (3 more features are
  lines, which have no inside), under the plan's limit of 10. The polygons are therefore the project's **25 transect sections
  buffered by 10 m** (`ST_Buffer(geometry::geography, 10)::geometry`; a section is a line and has no inside), a stand-in that carries
  the section's `habitat_type`. For the 190 (visit, section) pairs the two sides agree within 0.01 s in 189 pairs.
  - `ST_Intersection` in this image's GEOS 3.9.0 returned a zero-length line for a 5 s segment that `ST_Covers` says lies entirely
    inside the polygon, losing the segment. The PostGIS file counts a covered segment as whole (`CASE WHEN ST_Covers ...`); without
    that, three pairs were 5.0 s short. `atGeometry` was right.
  - The last pair differs by 0.32 s of 169 s. The cause is a difference inside MobilityDB: clipping only the 10 s around the fix
    that lies 0.43 m outside the polygon gives 9.6413 s, identical to PostGIS, but clipping the whole trip gives about 0.32 s more
    for the same 10 s. It is not a distance tolerance (on a clean square `atGeometry` was exact at every offset from 0.08 to 3.9 m).
    The cause was not found.
  - `eIntersects` as the pair filter took 159 to 165 ms and `atGeometry(...) IS NOT NULL` 197 ms, with the same 190 rows.
- **Query 4 (stops).** `stops(tgeogpoint, 15, '30 seconds')` is a distance rule (stays within 15 m of where the stretch began); the
  PostGIS file is the ticket's speed rule (below 0.5 m/s, which is 15 m in 30 s, for at least 30 s), found with gaps and islands.
  On the benchmark project MobilityDB found 2 stops and PostGIS none: the simulated walker never stops (`paused_seconds: 0`), and
  one of the two MobilityDB stops lasts 30 s with 29.1 m walked and 7.6 m net displacement, a meander, not a stand. On a **synthetic
  walk** (1 m/s, a fix every 5 s, standing still from 120 to 180 s, uniform jitter on each axis):

  | jitter | `stops(15 m, 30 s)` | PostGIS speed rule |
  |---|---|---|
  | 1 m | 09:01:50–09:03:05 | 09:02:00–09:03:00 (exactly the 60 s) |
  | 3 m | 09:01:50–09:03:05 | none |

  At 3 m of jitter the median speed while standing is 0.86 m/s against 1.12 m/s walking, and only 1 of 12 standing segments is below
  0.5 m/s. Jitter alone makes a standing walker look slow, so the speed rule breaks at phone accuracy and `stops()` does not.
  `stops()` adds the fixes within `maxdist` before and after the stand (75 s found for 60 s).
- **Query 6 (MF-JSON).** The 551 of 5,789 coordinates that differ do so by 1e-6° in the last digit (about 0.1 m), probably the rounding
  of a binary double against a decimal (not checked). Datetimes are equal after changing `+00` to `Z`; the PostGIS version writes the
  `Z` form directly.

### The 1.3.0 image against later versions

CVE-2026-102639 is an out-of-bounds read in the WKB deserialisation of MEOS that lets a database user crash the backend with crafted
WKB (Mend.io and VulnCheck list 1.3.0 as affected and 1.3.1 as the first fixed version on the 1.3 line; severity is given as medium,
high and critical by different sources; see [Mend.io](https://mend.io/vulnerability-database/CVE-2026-102639/) and
[VulnCheck](https://www.vulncheck.com/advisories/mobilitydb-through-out-of-bounds-read-dos-via-wkb-deserialization)). D-131 point 5 names 1.3.2 of 2026-11-12. This session did not confirm that 1.3.2 exists,
and did not check which image tags are published.

## Consequences

- **T088.** The extension needs no preload and no extra locks to run in the default configuration, so `command:` arguments are
  hardening, not a requirement (128 locks untested). The DDL stands. The rebuild function must remove duplicate timestamps
  (`DISTINCT ON`, lowest `sequence_number`) and filter as `walked_distance_m` does, and `numInstants` will be lower than the point
  count. The migration `CREATE EXTENSION IF NOT EXISTS mobilitydb CASCADE` runs as `django_app`, which was **not tested** as the
  creator: if it is refused, create the extension from a superuser (for example a script in `infrastructure/db-init`) instead.
  Backup and restore with MobilityDB data stay T088's criterion.
- **T089.** Equal timestamps within a focal-follow session fail the same way: the same rule applies.
- **T091.** Use `stops()` with `maxdist` at or above the GPS accuracy and 30 to 60 s, cast to `tgeogpoint`.
- **T092, T093.** Reshape every `asMFJSON` response: `Z` datetimes (set the connection to UTC or convert in Python), no
  `lower_inc`/`upper_inc`, a flat `bbox` and `time`, an `id`, one MovingPoint per sequence of a sequence set. Serialise the gap-split
  value to get one shape. Clipping a trip to a polygon or window needs the 4326 `tgeompoint`.
- **T096.** Reuse `evaluation/mobilitydb/` (the queries, `build.sql`, `run.sh`) on the real tables; use the `eIntersects` form of
  query 3 and the `ST_Covers` guard on the PostGIS side.
- **Image (1.3.0 against a fixed version).** The CVE needs a database user who sends crafted WKB. Here only Django connects to the
  database, and the MF API reads stored trips and takes no MobilityDB input from clients, so the exposure on the developer's laptop is
  low. Recommendation: stay on 1.3.0 through T088–T096 locally, and before the backend runs on a public VPS (the later plan) move to a
  fixed version, which means a project Dockerfile building the extension from source and `ALTER EXTENSION mobilitydb UPDATE`, if no
  image with the fix is published. Changing the image tag is the developer's decision; nothing was changed here.
- **Open or untested:** `django_app` as the extension's creator; 128 locks; `ST_MakeLine` with repeated timestamps; the build time
  and the storage size of the trips; the cause of the 0.32 s pair; backup and restore with MobilityDB data (T088).
