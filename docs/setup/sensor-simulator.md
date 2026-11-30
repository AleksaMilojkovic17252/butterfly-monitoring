# Sensor data simulator (T079): run and demo

`simulator/sensorsim` makes a value every 10 minutes of air temperature, relative humidity, wind speed and
global solar radiation for each station, and posts it to FROST (SensorThings). The daily weather is
`simweather`'s, so with the same seed and season start the sensors agree with the weather written on the
simulated visits ([simulation.md](simulation.md)). A statistical toy, not a microclimate model.
Formulas and design: D-120.

```
Django  GET /api/v1/stations (admin token) ──► sensor-sim ──► FROST (CreateObservations / POST, FROST user with create)
                                                                  │
                                         plot_week.py ◄── nginx /sta/ (admin token)
```

All commands are fish, run from the repository root. The ids are those of the developer's demo project
(`Demo – Fruška Gora 2026`, stations S01–S03); the simulator's log prints them for any other.

## One-time setup

Needed on a new machine, or after the database volume was made anew.

1. Fill `.env` (see `.env.example`):

   ```
   SIMULATOR_API_TOKEN=<an admin's API token>
   SIMULATOR_PROJECT=2e3a7d63-d3d5-4535-975d-b829ac1294f2
   SIMULATOR_SEED=42
   FROST_ADMIN_USER=frost-admin
   FROST_ADMIN_PASSWORD=<openssl rand -hex 24>
   FROST_SIM_USER=frost-sim
   FROST_SIM_PASSWORD=<openssl rand -hex 24>
   ```

   The FROST users are those FROST asks for since T115 ([mqtt.md](mqtt.md)); the simulator writes with
   `FROST_SIM_USER`.
   The token: Django admin → **Authtoken → Tokens → Add token** ([ogc-access.md](ogc-access.md)).
   The seed must be the one given to `simulate_season`.
2. Start the stack:

   ```fish
   set DC docker compose --project-directory . -f infrastructure/compose.yaml -f infrastructure/compose.dev.yaml
   $DC up -d --build
   ```

   The service `frost-users` writes FROST's users; the stack does not finish starting without them.

3. In Django admin, **Environment → Sensor station links**: create the stations, select them and run
   **Register in FROST**, then **Check FROST status**.
4. Backfill the season (under a minute per station):

   ```fish
   $DC run --rm --build sensor-sim simulate --from 2026-05-01 --to 2026-08-31
   ```

5. For the plots, create `evaluation/.venv` once ([evaluation/interop/README.md](../../evaluation/interop/README.md)).

The backfilled values stay in the database volume, so a demo does not need these steps again.

## Demo (about 10 minutes)

Live mode posts only at 10-minute marks (:00, :10, :20 …), so **start it first** and show the rest while
waiting.

### 0. Start, and start live mode

```fish
cd ~/Repos/butterfly-monitoring
set DC docker compose --project-directory . -f infrastructure/compose.yaml -f infrastructure/compose.dev.yaml
set P 2e3a7d63-d3d5-4535-975d-b829ac1294f2
read -s -P 'Admin token: ' token
$DC up -d
$DC --profile live up -d --build sensor-sim
$DC logs --tail 10 sensor-sim
```

Expect: the project, one line per station with its Datastream ids, and `Next tick at …`.

### 1. Stations in Django admin

`http://localhost:8080/admin/environment/sensorstationlink/`: the stations on the map, their habitat, and
the action **Check FROST status**.

### 2. The station list the simulator reads (admins only)

```fish
curl -sS -H "Authorization: Token $token" "http://localhost:8080/api/v1/stations?project=$P" | python3 -m json.tool
curl -sS -w '  HTTP %{http_code}\n' "http://localhost:8080/api/v1/stations?project=$P"                     # 401: no credential
curl -sS -w '  HTTP %{http_code}\n' -H "Authorization: Token $token" "http://localhost:8080/api/v1/stations?project=abc"   # 400
```

### 3. Backfill is idempotent

```fish
$DC run --rm sensor-sim simulate --from 2026-05-01 --to 2026-08-31
```

Expect per Datastream `0 posted, 17712 skipped`, and `Done: 0 posted, 212544 skipped.` (three stations × four
Datastreams × 123 days × 144).

### 4. What is in FROST

```fish
# Values per Datastream: 17712 from the backfill, plus one per live tick so far
for id in 10 11 12 13 5 6 7 8 14 15 16 17
    echo "Datastream $id: "($DC exec -T frost curl -sS -g "http://localhost:8080/FROST-Server/v1.1/Datastreams($id)/Observations?\$count=true&\$top=0")
end

# Marked as simulated
$DC exec -T frost curl -sS -g 'http://localhost:8080/FROST-Server/v1.1/Datastreams?$select=name,properties&$top=3'
$DC exec -T frost curl -sS -g 'http://localhost:8080/FROST-Server/v1.1/Sensors?$select=name,description'
```

The same through the public path, in a browser: [Showing the data](#showing-the-data).

S01 is Datastreams 10–13, S02 5–8, S03 14–17, each in the order temperature, humidity, wind, solar.

### 5. Same seed, same values

Reads every backfilled value from FROST and compares it with what the seed generates now. Reads only.

```fish
printf '%s\n' \
    'from datetime import datetime' \
    'from sensorsim.__main__ import Simulator, parse' \
    's = Simulator(parse(["simulate", "--from", "2026-05-01", "--to", "2026-08-31"]))' \
    'times, stations = s.generate(s.load(), datetime.fromisoformat("2026-08-31T21:50:00+00:00"))' \
    'for station, series in stations:' \
    '    for name, values in series.items():' \
    '        ds = station["datastream_ids"][name]' \
    '        stored = [r["result"] for r in s.frost.observations(ds, times[0], times[-1], "result")]' \
    '        print(station["code"], name, len(stored), "identical" if stored == values.tolist() else "DIFFERENT")' \
    | $DC run --rm -T --entrypoint python sensor-sim -
```

Expect twelve lines of `17712 identical`.

### 6. Plots

One week per station, read back from FROST:

```fish
env OGC_AUTH="Token $token" evaluation/.venv/bin/python simulator/plot_week.py --project $P --from 2026-07-06
xdg-open evaluation/simulator/S01-week.png
```

Point out: the temperature peaks about 15:00 and the dry slope (S01) is warmer than the forest edge (S03);
humidity moves against temperature; wind is stronger in the afternoon and on windy days; solar radiation is
0 at night and low on cloudy days. The PNGs are committed, so another `--from` overwrites them.

### 7. The live value, then stop

After the next 10-minute mark:

```fish
$DC logs --since 10m sensor-sim        # "S01 …Z: posted air_temperature …"
$DC exec -T frost curl -sS -g 'http://localhost:8080/FROST-Server/v1.1/Datastreams(10)/Observations?$orderby=phenomenonTime%20desc&$top=1'
$DC --profile live stop sensor-sim
```

Times are UTC. Stop it at the end: otherwise it starts again with the stack and keeps adding values.

## Station snapshots for visits (T081)

When a visit is completed, Django reads the values a station measured between the visit's start and end from
FROST and stores them as `sensorthings` environmental snapshots, next to the manual weather. Design: D-121.

| Rows per visit | Values |
|---|---|
| `visit_mean` | Mean of each property over the visit |
| `start`, `end` | Per property, the value in the visit's window nearest the start (the end) |
| `at_observation`, one per observation (off by default) | Linear interpolation at `observed_at` |

Every row names the station, is marked simulated, and keeps the four query URLs (`source_uri`, one per line)
and what FROST answered (`raw_payload_json`).

**Which station.** Only live, active, registered stations of the visit's project count.

1. A station linked to the visit's transect. With several, one whose habitat type equals the transect's main
   habitat (the longest total section length), else the nearest linked one. A linked station wins however far
   away it is.
2. With none linked, the nearest station within 5 km of the transect line.
3. Otherwise no rows, and a warning in the log.

**When.** Right after the change that completes the visit (push, REST, `simulate_season`) is committed. Each
FROST request may take 5 s, and the first one that gets no answer ends the fetch, so the change always
succeeds; a push that completes several visits waits for each of them. A failure is a warning in
`$DC logs django` and the visit waits for the command or the admin action. Nothing retries by itself.

**A fresh season** needs this order, because a visit completed before its sensor values exist gets no rows:

```fish
set DC docker compose --project-directory . -f infrastructure/compose.yaml -f infrastructure/compose.dev.yaml
set P <project uuid>
$DC exec -u (id -u) -e HOME=/tmp django python manage.py simulate_season --project $P --seed 42
$DC run --rm --build sensor-sim simulate --from 2026-05-01 --to 2026-08-31
$DC exec -u (id -u) -e HOME=/tmp django python manage.py fetch_sta_snapshots --missing --project $P
```

**The command** (`--missing`, `--visit`, or both):

| Option | Meaning |
|---|---|
| `--missing` | Every finished visit with no `sensorthings` snapshot of its own |
| `--visit <uuid>` | This visit, again even when it has rows (the values are replaced); may be repeated |
| `--project <uuid>` | Only visits of this project |
| `--at-observation` | Also the per-observation rows, whatever the setting says |
| `--timeout <s>` | Per FROST request, default 10 |

It stops with exit code 1 when FROST does not answer. When FROST refuses a visit's request, or a station's
Datastream is not its own, it goes on with the others and ends with exit code 1. Finished visits are completed,
synced, reviewed or locked, with a start and an end time.

**In the admin:** select visits → **Fetch station weather (SensorThings)**. A message per visit says what
happened; for a whole season use the command. The rows are on the visit's page, and in the
`environmental_snapshots` export (project page → export), with `station_link_id`.

**Per-observation rows** on every completion: set `STA_AT_OBSERVATION_SNAPSHOTS=true` in `.env` and run
`$DC up -d`. Only the observations the server has when the visit is fetched get one, and `--missing` does not
look for these rows: use `--visit <uuid> --at-observation`.

**Known limits.** Only values inside the visit's window are read, so `start` can be up to 10 minutes after the
start although an earlier value was closer, and a visit shorter than 10 minutes may get no values. Rows are
not removed when a visit's times, its station or an observation change: a new fetch replaces the visit's rows
and those of the observations still in the window.

### Manual against station values

```fish
$DC exec -T db sh -c 'psql -X -q -v ON_ERROR_STOP=1 -v project=2e3a7d63-d3d5-4535-975d-b829ac1294f2 -U "$POSTGRES_USER" -d "$POSTGRES_DB"' \
    < evaluation/sta/manual_vs_station.sql > evaluation/sta/manual-vs-station.csv
```

One line per visit that has station values: manual start and end temperature and wind, the station's start, end
and mean, the differences (station minus manual) and the station code. On the demo project (2026-11-30: 29
simulated visits, 13 May to 25 August, start and end taken together, 58 pairs):

| Station minus manual | Mean | Mean absolute | Largest |
|---|---|---|---|
| Temperature, °C | +0.07 | 0.97 | −2.9 |
| Wind speed, m/s | +0.89 | 1.81 | +8.6 |

Both sides are simulated from the same daily weather, so this shows the two models, not a real sensor's
accuracy. The temperature difference per station follows the simulator's habitat offset: S01 (dry grassland)
+1.41 °C, S02 (mesic grassland) −0.07 °C, S03 (forest edge) −1.03 °C. Manual wind is a Beaufort midpoint, and
the simulated station wind jumps from one value to the next.

### Demo

Needs the one-time setup and the backfill above.

1. Admin → **Survey visits**, select a few synced visits of May to August, run **Fetch station weather
   (SensorThings)**. Open one: manual and sensorthings rows side by side.
2. `$DC exec -u (id -u) -e HOME=/tmp django python manage.py fetch_sta_snapshots --visit <uuid> --at-observation`
   on a visit with observations, then reload its page.
3. Stop FROST (`$DC stop frost`), run the action again: an error says FROST cannot be reached. Start it again
   (`$DC start frost`).
4. Completing a visit: on the phone, finish a visit and sync. It gets rows only when its window has sensor
   values, so run live mode during the walk, or backfill up to today first.
5. The comparison query above.

## Showing the data

How to show what is in FROST on the laptop. The phone app does not show sensor values yet; Django admin shows
only those stored with a visit (see above).

### In a browser

Open a link and log in with an admin's **email and password**. Needs the stack up; live mode only for new
values. Firefox formats the JSON readably. Times are UTC.

**Latest value of every sensor at every station** (best for a demo; reload after a tick):

```
http://localhost:8080/sta/v1.1/Things?$select=name&$expand=Datastreams($select=name,unitOfMeasurement;$expand=Observations($select=phenomenonTime,result;$orderby=phenomenonTime%20desc;$top=1))
```

**The newest 20 temperatures of S01, as CSV** (for a spreadsheet; if the browser shows text, save the page):

```
http://localhost:8080/sta/v1.1/Datastreams(10)/Observations?$select=phenomenonTime,result&$orderby=phenomenonTime%20desc&$top=20&$resultFormat=CSV
```

**One day of S01 temperatures** (144 values):

```
http://localhost:8080/sta/v1.1/Datastreams(10)/Observations?$select=phenomenonTime,result&$filter=phenomenonTime%20ge%202026-07-06T00:00:00Z%20and%20phenomenonTime%20lt%202026-07-07T00:00:00Z&$orderby=phenomenonTime&$top=200
```

For another station or sensor, change the number in `Datastreams(…)`:

| Station | Temperature, °C | Humidity, % | Wind, m/s | Solar, W/m² |
|---|---|---|---|---|
| S01 dry slope | 10 | 11 | 12 | 13 |
| S02 mesic meadow | 5 | 6 | 7 | 8 |
| S03 forest edge | 14 | 15 | 16 | 17 |

The ids change when a station is registered anew; the first link shows what there is.

### As charts

`evaluation/simulator/<code>-week.png` shows one week of the four sensors of a station: the easiest thing to
put on a slide or in the thesis. A chart does not update by itself: run [step 6](#6-plots) again, with another
`--from` for another week. A week needs values, so use May to August after the backfill above.

### Not tried yet, or later

- **QGIS** has its own SensorThings connection, which could show the stations on a map with their values. Not
  tried with this server (T095). The admin credential is set up as in [ogc-access.md](ogc-access.md).
- **The phone app:** T080 puts the stations and their latest values on the map, T115 updates them live.

## Options

| Option | Default | Meaning |
|---|---|---|
| `--project` | `SIMULATOR_PROJECT` | Project whose stations get values |
| `--seed` | `SIMULATOR_SEED`, else 42 | Must equal `simulate_season --seed` |
| `--season-start` | 2026-05-01 | Must equal `simulate_season --start`; `--from` cannot be earlier |
| `--from`, `--to` | required (`simulate`) | Local days, both included |

`plot_week.py` takes `--project`, `--from` (first day of the week, default 2026-07-06) and `--base-url`.

## What to know

- A value is skipped when its Datastream already has that time, whatever the value. Another seed therefore
  changes nothing at times already filled. Run one backfill at a time.
- Temperature, humidity and wind step at local midnight, where the daily weather changes, and wind jumps from
  one value to the next.
- Live mode logs a `POST sent <UTC time>: Datastream <id>, phenomenonTime …` line for every value it posts;
  the latency measurement of T115 starts there. A time already filled (a backfill up to today fills today's
  remaining hours too) is skipped and logs none.
- Live mode also runs outside May to August: the seasonal curve of `simweather` simply continues.
- Deleted, inactive, unregistered and non-simulated stations are not read.
- The code is copied into the image: after changing it, use `--build`.

## Problems

| Message or symptom | Fix |
|---|---|
| `set SIMULATOR_API_TOKEN …` or `give --project …` | Fill `.env`, then run the command again (live: `up -d` recreates the container) |
| `Django answered 401` or `403` | The token is wrong, or its user is not in the admin group |
| `set FROST_SIM_USER and FROST_SIM_PASSWORD …` | Fill `.env`, then run the command again (live: `up -d` recreates the container) |
| `FROST answered 401` or `403` | `up -d`, so FROST has the users of `.env`; wait a minute after a password change |
| `No registered station` | Run **Register in FROST** in Django admin |
| `Station S0x left out: … not this station's` or a 404 | FROST was made anew or the entity deleted: **Register in FROST** again |
| Nothing new in the live log | Wait for the next 10-minute mark |
| Different values at step 5 | The seed, a station's point or habitat, or the project's transects changed since the backfill |
| `no station linked or within 5 km` | Link a registered, active station to the transect |
| `has no values in the window` | Backfill the visit's dates, then `fetch_sta_snapshots --missing` |
| `station values not fetched: … cannot be reached` | Start FROST, then `fetch_sta_snapshots --missing` |
| `Datastream … in FROST is not station …'s …` | **Register in FROST** for the station, backfill, then `fetch_sta_snapshots --missing` |

**Making one Datastream's values again** (deletes that Datastream and all its values; its id changes).
curl asks for `FROST_ADMIN_PASSWORD`; use your `FROST_ADMIN_USER` if it is not `frost-admin`:

```fish
$DC exec frost curl -sS -u frost-admin -X DELETE 'http://localhost:8080/FROST-Server/v1.1/Datastreams(10)'
# Django admin: Register in FROST for the station, then run the backfill again.
```
