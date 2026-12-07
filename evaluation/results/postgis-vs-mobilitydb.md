# PostGIS against MobilityDB (T096)

**This is a write-up, not a new run** (D-141). It brings together two measurements that were made earlier:

- **Part A, butterfly data:** the six trajectory queries of T087 on simulated visit routes of this project.
  Source: [docs/adr/0001-trajectory-storage.md](../../docs/adr/0001-trajectory-storage.md) and
  [evaluation/mobilitydb/](../mobilitydb/README.md).
- **Part B, scale and method:** the benchmark of the earlier study **gis-standards-research**
  (`AleksaMilojkovic17252/gis-standards-research`, commit `366f48e`, 2026-12-03). It runs seven queries on simulated
  trains in Austria, in three storage models, at scale 1× and 10×, with several index set-ups and five generator variants.
  Source: that repository's `benchmark/results/` (CSV files) and `paper/chapters/notes-day5-benchmark-queries.md`.

Both used the same software: MobilityDB 1.3.0, PostgreSQL 17.5, PostGIS 3.5.2 and GEOS 3.9.0 (image
`mobilitydb/mobilitydb:17-3.5-1.3`). **All data in both parts is simulated.** Each part ran on one machine. Part C adds one
storage figure measured on the dev database for this write-up.

## Part A · Butterfly visit routes (T087)

**Setup.** A scratch copy of the dev database, benchmark project "T101 plain check" (29 visits, 5,789 simulated points). Each
query was written twice. The MobilityDB version reads one `tgeompoint` per visit, built once. The PostGIS version reads the ordered
rows of `survey_track_point` on every run. Timings are the median of 10 runs after a warm-up. SQL size counts non-blank,
non-comment lines and the characters, with whitespace collapsed.

| # | Query | MobilityDB lines / chars / ms | PostGIS lines / chars / ms | Speed-up | Agreement |
|---|---|---|---|--:|---|
| 1 | length (m) | 5 / 220 / 4.2 | 11 / 527 / 13.0 | 3.1× | 29 rows, max difference 0.0 m |
| 2 | speed profile | 10 / 373 / 13.3 | 16 / 743 / 14.7 | 1.1× | 5,760 rows, max 1e-9 m/s |
| 3 | time in each polygon | 13 / 569 / 162 | 39 / 1,262 / 4,363 | 27× | 190 pairs, 189 within 0.01 s |
| 4 | stops | 8 / 344 / 14.9 | 31 / 1,156 / 20.0 | 1.3× | different rules, see below |
| 5 | position at time t | 8 / 497 / 2.6 | 24 / 1,094 / 14.6 | 5.6× | 29 rows, max 8e-10 m |
| 6 | MF-JSON output | 6 / 217 / 2.4 | 19 / 907 / 19.3 | 8.0× | 29 rows, coordinates within 1e-6° |
| | **total** | **50 / 2,220** | **140 / 5,689** | | |

On these routes MobilityDB is shorter and faster on every query. Points to note from the ADR:

- **Query 3** used the project's transect sections buffered by 10 m as the habitat polygons, because only 4 real `habitat_feature`
  polygons cross the routes. On the PostGIS side, `ST_Intersection` in GEOS 3.9.0 lost a segment that lay inside a polygon, so
  that file needs an `ST_Covers` guard. One pair differs by 0.32 s out of 169 s; the cause, inside MobilityDB, was not found.
- **Query 4** does not compare like with like. MobilityDB's `stops()` is a distance rule; the PostGIS file uses the ticket's speed
  rule. On a synthetic walk with a 60 s stand, the speed rule found the stand with 1 m of GPS jitter and found nothing with 3 m.
  `stops()` found it both times. This is why T091 uses `stops()` (D-132 point 4).
- **Query 6:** the MF-JSON outputs differ only in the last decimal of some coordinates (about 0.1 m) and in the `+00` / `Z`
  form of the datetimes.

## Part B · Scale, indexes and generator variants (gis-standards-research)

**Setup.** Simulated trains on four Austrian lines. A fix every 1 s ± 0.3 s, 2 % dropouts of 5–30 s, about 3 m of GPS noise.
Scale **1×** is one day (128 trips, 1.1 M points); scale **10×** is ten days (1,280 trips, 11 M points). Three storage models:

- **points:** one row per fix (`postgis_points.positions`).
- **mdb:** one MobilityDB `tgeompoint` per trip.
- **lsm:** one PostGIS `LineStringM` per trip, with time as M, plus a `tstzrange` period column.

Timings are the median of **5** warm runs after one discarded warm-up, with a 300 s statement timeout. PostgreSQL was tuned:
`shared_buffers` 10 GB, `work_mem` 64 MB, JIT on, 4 parallel workers. Each model was run with each index set-up; the table
below uses each model's best one. **points:** GiST on geom, BRIN on t and a B-tree on (trip_id, t). **mdb:** GiST on the trip.
**lsm:** GiST on geom and on period.

### Query times, median ms, best indexes

| Query | points 1× → 10× | mdb 1× → 10× | lsm 1× → 10× | Fastest |
|---|--:|--:|--:|---|
| Q1 position of every train at t | 1.8 → 1.9 | 46.1 → 10.6 | 5.0 → 4.9 | points |
| Q2 trains in a 10 km box during an hour | 21.9 → 22.7 | 8.8 → 6.0 | 2.5 → 2.3 | lsm |
| Q3 length, max and mean speed per trip | 1,037 → 9,551 | 287 → 2,848 | 1,365 → 12,426 | mdb |
| Q4 closest approach of two trains | 65.6 → 67.8 | 8.6 → 8.5 | 850 → 839 | mdb |
| Q5 time within 10 km of each station | 1,612 → 15,580 | 1,479 → 14,627 | 1,702 → 18,492 | mdb |
| Q6 trains passing a station, with time | 4.0 → 6.8 | 95.8 → 72.2 | 20.7 → 20.7 | points |
| Q7 temperature at nearest station at t | 2.3 → 2.6 | 60.3 → 25.3 | 18.4 → 17.9 | points |

The fastest model is the same at 1× and 10× for all seven queries. The selective queries (Q1, Q2, Q4, Q6 and Q7) take
about the same time at both scales, because they are index lookups. The full-scan queries (Q3 and Q5) take 9–11 times as long at
10×. MobilityDB gets faster at 10× on Q1, Q6 and Q7: with 128 rows the planner skips the GiST index and unpacks every trip,
with 1,280 rows it uses the index.

### SQL size, lines

| | Q1 | Q2 | Q3 | Q4 | Q5 | Q6 | Q7 | Total |
|---|--:|--:|--:|--:|--:|--:|--:|--:|
| points | 17 | 4 | 11 | 14 | 8 | 6 | 27 | 87 |
| mdb | 3 | 5 | 3 | 3 | 4 | 7 | 8 | 33 |
| lsm | 3 | 6 | 14 | 3 | 13 | 6 | 15 | 60 |

### Correctness

The answers are the same in all three models, except where the points model and LineStringM approximate:

- **Q4 closest approach:** the points model only checks at A's fixes. It gives 3.6 m against the exact 3.05 m at 1×, and 15.7 m
  against 2.46 m at 10× (a different pair of trains). mdb's `nearestApproachDistance` and PostGIS' `ST_DistanceCPA` agree to 0.1 m.
- **Q5 time inside a circle:** points and lsm count whole steps between fixes, so they are 0.3 % over (528,077 s against
  526,601 s). mdb finds the exact entry and exit instants.

### Storage, table plus indexes

| | points | mdb | lsm |
|---|--:|--:|--:|
| 1× table / indexes | 106.8 MB / 81.8 MB | 22.0 MB / 0.04 MB | 16.6 MB / 0.03 MB |
| 10× table / indexes | 1,068 MB / 824 MB | 220 MB / 0.3 MB | 165 MB / 0.2 MB |
| ratio at 1× | 8.5 | 1 | 0.75 |
| index build at 10× | 21.6 s | < 0.1 s | < 0.1 s |

### Indexes on the points model (1×)

- Without the B-tree on (trip_id, t), Q4 hits the 300 s timeout at both scales.
- BRIN on t makes Q1 and Q7 about 20 times faster (42 → 2.3 ms, 71 → 2.9 ms).
- GiST on geom makes Q6 about 70 times faster (271 → 3.9 ms).

### Generator variants (1×, best indexes)

Five variants, each changing one thing: no noise, 10 m noise, a fix every 5 s, trains bunched in pairs, chained trips.

- **Storage ratios** stayed within ±20 % of the baseline in every variant. Without noise, MobilityDB drops 13 % of the instants
  (straight runs at constant speed), so that variant is 19.5 MB against 22.1 MB.
- **The fastest model changed in 3 of 35 cases**, all where two models were within the run-to-run variation seen afterwards.
  The variation is up to about 25 % for lsm Q5 between sessions, and up to about 50 % for timings under 10 ms.
- **What held in every variant:** mdb fastest on Q3 and Q4 and fastest or tied on Q5. mdb slowest on Q1, Q6 and Q7. points
  fastest on Q6 and Q7.
- The points model's Q4 error grows with the sampling interval: 20.3 m against the exact 3.3 m with a fix every 5 s.

## Part C · Storage on this project's data (dev database, 2026-12-07)

Measured for this write-up with `pg_column_size` and `pg_table_size`, read-only, on the dev database `butterfly`:

| | rows | trajectory data | whole table / indexes |
|---|--:|--:|--:|
| `survey_track_point` (geometry + `recorded_at`) | 54,016 points | 2.00 MB | 29.2 MB / 36.7 MB |
| `visit_route_trajectory.trip` (`tgeompoint`) | 237 trips, 34,957 instants | 0.90 MB | 2.4 MB / 0.19 MB |

The trajectory column is 2.2 times smaller than the point geometries and times it is built from. Some of the difference is the
filtered points (deleted rows, poor accuracy and duplicate timestamps are left out) and the instants the constructor drops. The
whole-table sizes cannot be compared: the point table has many more columns, and the trajectory table stores each route twice
(`trip` and `trip_gaps`).

## Discussion

**Writing the queries.** Both studies agree. MobilityDB's SQL is about a third the length of the ordered-points SQL: 50 lines
against 140 here, and 33 against 87 for the trains. Its functions name the concepts directly: length, speed, stops, value at a
time, time inside an area, closest approach. PostGIS has no notion of speed or of time inside an area, so those are built by hand
from window functions. LineStringM sits in between. It has real trajectory functions (`ST_LocateAlong`, `ST_DistanceCPA`,
`ST_InterpolatePoint`) but nothing for speed.

**Speed depends on the type of question, and the size of a trip decides how much.** On whole-trajectory questions (length,
speed, time in an area, closest approach), MobilityDB wins in both studies. On snapshot questions (where is everything at time t,
who passed a point), the trains study found MobilityDB slowest. It must unpack a whole trip to answer for one instant: about 9,000
instants and 170 KB per train trip. The points model, by contrast, reads two indexed rows. On butterfly routes, MobilityDB won the
snapshot query too (query 5, 2.6 ms against 14.6 ms). A visit route is short: on average about 150 instants and under 4 KB. So the
unpacking costs little, and it is the points side that pays for interpolating in SQL. This crossover is the main way the train
results do not carry over directly. With routes of this size it does not arise.

**Scale.** The trains study shows the rankings stay the same from 1× to 10×, and that index lookups stay flat while full scans
grow linearly. The butterfly data is far smaller than the trains: a season at scale 10 has about 61,000 points in the benchmark
project (T102), against 11 M train points. Nothing in Part B suggests the butterfly results would change at scale 10. Part A was
not rerun at scale 10.

**Correctness.** The exact methods (MobilityDB, and LineStringM where it has a function) beat the points model whenever the answer
falls between two fixes: closest approach, the moment a polygon or circle is crossed. The error of the points model grows with
the sampling interval. Phone fixes come every few seconds, against the trains' 1 s, so the error would be larger here than for
the trains. The stops result in Part A is the butterfly-specific case: at phone accuracy, a speed rule cannot find stops at all.

**Storage.** MobilityDB stores a trajectory several times smaller than one row per fix: 8.5 times for the trains, with their
indexes, and 2.2 times for the trajectory columns here. Its GiST index is tiny, because it has one entry per trip. LineStringM is
another quarter smaller than MobilityDB. The project keeps both forms: the points are the synced source of truth, and the
trajectory is derived from them (T088). So the saving is in what the queries read, not in what is stored.

**Verdict for the project.** The comparison supports D-132: store MobilityDB trajectories and query them. Keep the points for
sync and for the few questions an indexed row answers directly.

## What was not done, and threats to validity

- **No new run on this project's data at scale 1 and 10.** Part A is one project (29 visits); Part B's scale and index results come
  from train data. The developer decided this (2026-12-07, D-141).
- **No `EXPLAIN (ANALYZE, BUFFERS)` plan nodes** were recorded, in either study. The trains study names the cases where the index
  is or is not used (MobilityDB at 1× against 10×, the points-model index variants) from the timings and the configs.
- **Run counts differ:** Part A takes the median of 10 runs, Part B of 5. Part B measured the variation between sessions afterwards
  (see above). Differences under about 25 %, or of a few ms on fast queries, should not be read as real.
- **Different machines and settings:** Part A ran on the project's default PostgreSQL configuration, Part B on a tuned one.
  Times are not comparable between the parts, only within each.
- **Focal follows (T091) are not measured.** They are shorter than visit routes (5 trajectories, 481 points in the dev database)
  and use the same type and functions.
- **Warm cache only.** Cold runs were dropped in the trains study: a container restart does not empty the host's file cache.
- **Simulated data** in both parts. Real phone tracks have repeated timestamps and standing still, which change the instant count
  (ADR 0001).
