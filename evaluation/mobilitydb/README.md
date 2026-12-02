# MobilityDB against PostGIS (T087)

Six trajectory queries, each written twice: with MobilityDB (`NN-name.mdb.sql`, reading the trips in `t087_visit_trip`) and with plain
PostGIS (`NN-name.pg.sql`, reading the ordered points of `survey_track_point`). `run.sh` times them and measures the SQL length.
The decisions and the numbers are in [docs/adr/0001-trajectory-storage.md](../../docs/adr/0001-trajectory-storage.md). T096 (Phase 2)
reuses this folder with the real tables of T088.

| File | What |
|---|---|
| `build.sql` | builds `t087_visit_trip` (one `tgeompoint` per visit, plain and split at GPS gaps) from `survey_track_point` |
| `queries/NN-name.{mdb,pg}.sql` | the six queries: length, speed profile, time in each habitat polygon, stops, position at time t, MF-JSON |
| `run.sh` | 1 warm-up and 10 timed runs of each file (`EXPLAIN (ANALYZE, TIMING OFF, SUMMARY ON)`), SQL length, `results.csv` |

Each query file is one statement with a `-- tables:` header (`run.sh` insists on it) and the psql variable `:'project'`. Test a file
without `run.sh` through psql, not DBeaver (DBeaver does not know `:'project'`).

## Run it

**It never runs on the dev database `butterfly`**: `run.sh` refuses it, and nothing here enables MobilityDB there. `createdb`, `dropdb`
and `CREATE EXTENSION` have no such guard: type the scratch name carefully. Fish syntax, from the repo root; the stack must be up.

```fish
set DC docker compose --project-directory . -f infrastructure/compose.yaml -f infrastructure/compose.dev.yaml
set DB butterfly_mdb_t087

# 1. A scratch database from a backup: steps 1-3 of evaluation/benchmarks/spatial/README.md (T102), with this name.
#    The backup holds simulated projects (the "T101 plain check" project has only simulated points, 29 visits). If you need
#    a fresh one, step 4 of that README (clone_project.py, simulate_season --direct) makes it.
scripts/backup.sh tmp/t087/backup
set B tmp/t087/backup/butterfly-<timestamp>        # type the folder name; do not use `ls` here (it may be aliased)
$DC exec -T db sh -c 'createdb -U "$POSTGRES_USER" -O django_app "$1"' sh $DB
cat $B/butterfly.dump | $DC exec -T db sh -c 'pg_restore -U "$POSTGRES_USER" -d "$1" --exit-on-error' sh $DB

# 2. The extension, in the scratch database only, as the superuser (django_app is not a superuser; whether it may create the
#    extension was not tested). It works in the image's default configuration: no shared_preload_libraries, 64 locks.
$DC exec -T db sh -c 'psql -U "$POSTGRES_USER" -d "$1" -c "CREATE EXTENSION mobilitydb CASCADE" -c "select mobilitydb_full_version()"' sh $DB

# 3. The trips. Run as django_app so that the table is theirs (run.sh connects as django_app); from DBeaver as the superuser
#    run `ALTER TABLE t087_visit_trip OWNER TO django_app` afterwards.
cat evaluation/mobilitydb/build.sql | $DC exec -T db psql -U django_app -d $DB -X -v ON_ERROR_STOP=1
$DC exec -T db psql -U django_app -d $DB -c 'VACUUM ANALYZE'

# 4. Run one file by hand (psql fills :'project'), or all of them
set P 0efd5952-bd3b-461c-a854-452234efe7b2          # the project to measure
cat evaluation/mobilitydb/queries/01-length.mdb.sql | $DC exec -T db psql -U django_app -d $DB -X -v "project=$P"
evaluation/mobilitydb/run.sh $DB $P tmp/t087/run1     # about a minute; writes tmp/t087/run1/results.csv

# 5. Clean up (check the name first: this drops a database)
$DC exec -T db sh -c 'dropdb -U "$POSTGRES_USER" "$1"' sh $DB
```

`results.csv` has one row per query file: `query,side,lines,chars,median_ms,min_ms,max_ms`. *lines* and *chars* count the SQL without
comment and blank lines, with whitespace collapsed. Times are the median of 10 runs after a warm-up, on one machine; MobilityDB reads
the trips that `build.sql` made once, the PostGIS files read the points again on every run.

## Things to know

- `build.sql` removes duplicate timestamps (`DISTINCT ON (visit, recorded_at)`, the lowest `sequence_number`), because `tgeompointSeq`
  fails on them: `Timestamps for temporal value must be increasing`. The PostGIS files do not need that.
- The gap split uses `project_protocol.gps_gap_s` (the rule of the `gps_gap` flag), not three times the GPS interval.
- Query 03 uses the project's transect sections buffered by 10 m as habitat polygons (see the header of the files).
- The simulator writes `database/seeds/transects.gpx` when it runs; `git restore` it if it shows as changed.
