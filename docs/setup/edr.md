# EDR collections (T083): export the grid, query, demo

pygeoapi serves two OGC API – EDR collections, both behind `/ogc/` for admins ([ogc-access.md](ogc-access.md))
and both **simulated**. Design and checks: D-127; how the providers behave:
[../standards/edr.md](../standards/edr.md) §5.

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
