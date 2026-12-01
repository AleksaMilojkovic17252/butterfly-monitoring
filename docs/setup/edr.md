# EDR collections (T083): export the grid, query, demo

pygeoapi serves two OGC API – EDR collections, both behind `/ogc/` for admins ([ogc-access.md](ogc-access.md))
and both **simulated**. Design and checks: D-127; how the providers behave:
[../standards/edr.md](../standards/edr.md) §5. A third collection, `weather-forecast`, holds **real** ECMWF forecast
data (T117): [weather-forecast.md](weather-forecast.md).

| Collection | Data | Queries | `parameter-name` |
|---|---|---|---|
| `weather-stations` | FROST, read on every request: all stations of all projects, 10-minute values, live ones too | `locations/{thing_id}`, `area`, `cube`, `items` | The ObservedProperty id (`1` temperature, `2` humidity, `3` wind, `4` solar radiation on the demo server) |
| `weather-grid` | `data/edr/weather_grid.nc`: one project, hourly, interpolated from its simulated stations (doubly synthetic) | `position`, `cube` | `tas` (°C), `hurs` (%), `wind_speed` (m/s), `rsds` (W/m²) |

```
sensor-sim  export-grid ──► data/edr/weather_grid.nc ──► pygeoapi  weather-grid
                                         FROST ◄──────── pygeoapi  weather-stations
```

All commands are fish, run from the repository root.

## Export the grid

Needs the setup of [sensor-simulator.md](sensor-simulator.md) (`SIMULATOR_API_TOKEN` and `SIMULATOR_PROJECT` in
`.env`, stations registered). No FROST user is needed.

```fish
set DC docker compose --project-directory . -f infrastructure/compose.yaml -f infrastructure/compose.dev.yaml
$DC up -d --build
$DC run --rm --build -u (id -u) sensor-sim export-grid --resolution 250m --from 2026-05-01 --to 2026-08-31 --out /data/weather_grid.nc
```

The demo project gives 54 × 56 cells, 2952 hourly steps and 67.5 MB, in a few seconds.

- The values come from the simulator's model, not from FROST. With the same seed and season start they are the
  values the backfill posted (`--seed`, `--season-start` as for `simulate`). After moving a station or changing
  its habitat type, export again.
- The area is the box around the project's stations plus 1 km. With one station every cell gets its values.
- `--from` and `--to` are local days in the project's time zone, both included.
- **pygeoapi needs no restart**: it opens the file on every request.
- **The time range is not read from the file.** The log ends with the exported UTC range. When it differs from
  `extents.temporal` of `weather-grid` in `pygeoapi/config/pygeoapi-config.yml` (May to August 2026:
  `2026-04-30T22:00:00Z` to `2026-08-31T21:00:00Z`), change it there and run `$DC restart pygeoapi`.
- `-u (id -u)` is needed: the image's own user cannot write to `data/edr/`.
- The file is not in git or in the backups: export it again.

**Before the first export** pygeoapi would not start without the file, so its container copies
`pygeoapi/data/weather_grid_placeholder.nc` there. It holds no weather, only a variable called `placeholder`
(2 × 2 cells, two hours on 2026-05-01): asking for `tas` or another weather variable answers 400
`Invalid parameter-name`. The copy also happens when the file is deleted and pygeoapi is restarted.

## Queries

In a browser, logged in with an admin's email and password. Times are UTC and end in `Z`. The Thing id (`7` is
S01 on the demo server) is in the `items` list and changes when a station is registered anew.

```
http://localhost:8080/ogc/collections/weather-stations/items?f=json
http://localhost:8080/ogc/collections/weather-stations/locations/7?datetime=2026-07-15T08:00:00Z/2026-07-15T09:00:00Z&parameter-name=1,3&f=json
http://localhost:8080/ogc/collections/weather-stations/area?coords=POLYGON((19.83%2045.15,19.85%2045.15,19.85%2045.16,19.83%2045.16,19.83%2045.15))&datetime=2026-07-15T08:00:00Z/2026-07-15T09:00:00Z&f=json
http://localhost:8080/ogc/collections/weather-stations/cube?bbox=19.83,45.15,19.85,45.16&datetime=2026-07-15T08:00:00Z/2026-07-15T09:00:00Z&f=json
http://localhost:8080/ogc/collections/weather-grid/position?coords=POINT(19.836%2045.15348)&datetime=2026-07-15T08:00:00Z/2026-07-15T09:00:00Z&f=json
http://localhost:8080/ogc/collections/weather-grid/cube?bbox=19.83,45.15,19.85,45.16&datetime=2026-07-15T08:00:00Z/2026-07-15T09:00:00Z&f=json
```

Django and other containers use `http://pygeoapi:5000/ogc/…`, without a credential.

## Smoke test

Needs the backfill of May to August ([sensor-simulator.md](sensor-simulator.md)) and the export above.

```fish
read -s -P 'Admin token: ' token
env OGC_AUTH="Token $token" scripts/edr-smoke.sh
env OGC_AUTH="Token $token" scripts/ogc-smoke.sh
```

It runs every query type of both collections (200 with CoverageJSON; `items` is GeoJSON), asks for the whole
season to show the limit below, and expects 401 without the credential.

## Limits

| What | Behaviour |
|---|---|
| `weather-stations`, long range | At most **10 000** values per Datastream and answer (about 69 days), the **oldest** first, cut without a notice. May to August is 17 712: ask in two parts |
| `weather-stations/locations` (no id) | One feature per Datastream with a value in the window, so a station appears four times. Use `items` for the stations |
| `weather-stations` answers | Parameters are keyed by name, `Air+temperature`, not by id |
| No values in the window | 204 with no body |
| `weather-grid/position` | `datetime` must be an interval (`a/b`) or a date: a single instant finds nothing. Without it the answer is the whole season. A point outside the grid gets the nearest cell's values |
| `weather-grid` extent | The advertised area is all of Europe (as every collection); the grid is much smaller |
| `weather-grid/cube` | Send `datetime`: without it the answer is the whole season on every cell in the box (3 × 4 cells: 4.9 MB; the whole demo grid would be about 36 million values, not tried). A box outside the grid answers 500 |
| `weather-grid`, times | A time with an offset (`+02:00`) answers 500; a window wholly outside the configured range 400 |

## EDR snapshots for visits (T084)

For each finished visit Django asks `weather-grid` for the weather halfway along the transect and stores three
`edr` environmental snapshots next to the `manual` and `sensorthings` ones. Design and limits: D-128. The values are
**simulated** (`is_simulated`), like the grid.

| Row | Values (temperature, humidity, wind speed, solar radiation) |
|---|---|
| `start`, `end` | Linear between the hourly grid values around the visit's start or end |
| `visit_mean` | Time-weighted mean of that line over the visit |

`source_uri` is the query (internal address, from the whole hour before the visit to the whole hour after it);
`raw_payload_json` holds it with the midpoint, the grid cell, the CoverageJSON answer and, on `start` and `end`, the
hourly neighbours used. No station is named.

**When:** after a visit's completion is committed (push, REST, `simulate_season`), beside the station values (T081).
A failure is only logged (`grid values not fetched` in `$DC logs django`). A visit outside the grid's time range or
a transect outside the grid gets no rows, with the same kind of line; so does every visit of another project.

Django reaches pygeoapi at `PYGEOAPI_INTERNAL_URL` (default `http://pygeoapi:5000/ogc`, set only to change it).

### Backfill

```fish
set P <uuid of the project the grid was exported for>
$DC exec -u (id -u) -e HOME=/tmp django python manage.py fetch_edr_snapshots --missing --project $P
$DC exec -u (id -u) -e HOME=/tmp django python manage.py fetch_edr_snapshots --visit <uuid>   # again, replaces
```

`--missing` takes the finished visits without `edr` rows. Those the grid cannot serve never get any, so every run
lists them again. `--visit` may be repeated; `--timeout` is the seconds per request (default 10). Exit 1 when pygeoapi
does not answer (the command stops) or any visit failed.

**After exporting the grid again** `--missing` skips visits that have rows: name them with `--visit`. Django needs
no restart, also after an export over another area. A refetch replaces the rows only when it stores values: a visit
that is skipped, or finds no values, keeps its old ones.

Rows of one visit:

```fish
echo "SELECT moment, temperature_c, relative_humidity_pct, wind_speed_m_s, solar_radiation_w_m2, is_simulated, source_uri
FROM environmental_snapshot WHERE source_type = 'edr' AND survey_visit_id = '<visit uuid>' ORDER BY phenomenon_time_start, moment" |
    $DC exec -T db sh -c 'psql -x -U "$POSTGRES_USER" -d "$POSTGRES_DB"'
```

### Export and comparison

The admin export's `environmental_snapshots` ([geopackage.md](geopackage.md) shows the login) holds the `edr` rows
with the others. The thesis comparison of manual, SensorThings and EDR temperature and wind per visit is a CSV and a
notebook in `evaluation/edr/` (`evaluation/.venv`: [../../evaluation/interop/README.md](../../evaluation/interop/README.md)):

```fish
$DC exec -T db sh -c 'psql -X -q -v ON_ERROR_STOP=1 -v project="$1" -U "$POSTGRES_USER" -d "$POSTGRES_DB"' sh $P \
    < evaluation/edr/manual_sta_edr.sql > evaluation/edr/manual-sta-edr.csv
evaluation/.venv/bin/jupyter nbconvert --to notebook --execute --inplace evaluation/edr/manual-sta-edr.ipynb
```

### Troubleshooting

| Message | Do |
|---|---|
| `pygeoapi at … cannot be reached` | `$DC ps`, start pygeoapi, then `fetch_edr_snapshots --missing` |
| `the grid is not exported` | [Export the grid](#export-the-grid), then the backfill |
| `the grid has no values at …, the start of the configured range` | Make `extents.temporal` of `weather-grid` match the export (above) |
| `outside the weather grid's time range` | The visit is not in the exported season. Expected for live or later visits |
| `the transect midpoint is outside the weather grid` | The grid covers one project. For that project, export again, then the backfill |
| `no grid values in the window` | The file holds less than the configured range: export again or change the config |
| `pygeoapi answered 500` | `$DC logs pygeoapi` |

## Auto-fill (T085)

The start-visit and finish forms have an **Auto-fill weather** button while the phone has a network. It asks Django
for the weather at the transect now, and Django asks EDR: the last 30 minutes of the transect's station
(`weather-stations`, chosen as for the station snapshots), or, with no station, `weather-grid` at the transect's
midpoint when the grid covers that time and place. Temperature, wind (Beaufort) and cloud cover are filled;
precipitation never. All values are **simulated**, and cloud cover is an **estimate** from solar radiation, empty
while the sun is below 10° (on 1 December at 45° N, outside about 08:20–14:40 local). Design and checks: D-129.

For a station with values *now*, run the simulator's live mode ([sensor-simulator.md](sensor-simulator.md)):

```fish
$DC --profile live up -d --build sensor-sim   # a value per Datastream every 10 min
$DC --profile live stop sensor-sim            # ends it
```

`GET /api/v1/weather/current?transect=<uuid>&time=<iso>` takes the JWT of a member of the transect's project (an
admin counts as one); `time` is optional and defaults to now, and an offset's `+` must be encoded (`--data-urlencode`
does it).

```fish
read -P 'Email: ' email
read -s -P 'Password: ' password
set jwt (curl -sS http://localhost:8080/api/v1/auth/login --data-urlencode email=$email --data-urlencode password=$password \
    | python3 -c 'import json,sys; print(json.load(sys.stdin)["access"])')
set T <transect uuid>
set url http://localhost:8080/api/v1/weather/current
curl -sS -G $url -H "Authorization: Bearer $jwt" --data-urlencode transect=$T | python3 -m json.tool
curl -sS -G $url -H "Authorization: Bearer $jwt" --data-urlencode transect=$T \
    --data-urlencode time=2026-07-15T08:30:00Z | python3 -m json.tool
```

| Answer | When |
|---|---|
| Values, `source: weather-stations` | A station for the transect with values in the window |
| Values, `source: weather-grid` | No station; `time` and the transect midpoint inside the grid |
| 200, `reason: No station near this transect` | No station, and the grid does not cover the time or the place |
| 200, `reason: No values in the last 30 minutes` | The station or the grid has nothing: is live mode on? |
| 400 | `transect` missing, or `time` not a time or outside the years 1900 to 2100 |
| 404 | Not a transect of your projects |
| 503 `Weather server not answering` | pygeoapi or FROST does not answer, or pygeoapi answers 5xx |
| 502 | pygeoapi answers another error, for example the grid is not exported: `$DC logs django` |

What the visit keeps is `weather_source_start` and `weather_source_end`: `edr_autofill`, or `edr_autofill_edited`
after a hand change; empty means typed by hand.
