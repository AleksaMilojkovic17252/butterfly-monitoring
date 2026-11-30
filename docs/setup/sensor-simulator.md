# Sensor data simulator (T079): run and demo

`simulator/sensorsim` makes a value every 10 minutes of air temperature, relative humidity, wind speed and
global solar radiation for each station, and posts it to FROST (SensorThings). The daily weather is
`simweather`'s, so with the same seed and season start the sensors agree with the weather written on the
simulated visits ([simulation.md](simulation.md)). A statistical toy, not a microclimate model.
Formulas and design: D-120.

```
Django  GET /api/v1/stations (admin token) ──► sensor-sim ──► FROST (CreateObservations / POST)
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
   ```

   The token: Django admin → **Authtoken → Tokens → Add token** ([ogc-access.md](ogc-access.md)).
   The seed must be the one given to `simulate_season`.
2. Start the stack:

   ```fish
   set DC docker compose --project-directory . -f infrastructure/compose.yaml -f infrastructure/compose.dev.yaml
   $DC up -d --build
   ```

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

## Showing the data

How to show what is in FROST on the laptop. The phone app and Django admin do not show sensor values yet.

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
- Live mode also runs outside May to August: the seasonal curve of `simweather` simply continues.
- Deleted, inactive, unregistered and non-simulated stations are not read.
- The code is copied into the image: after changing it, use `--build`.

## Problems

| Message or symptom | Fix |
|---|---|
| `set SIMULATOR_API_TOKEN …` or `give --project …` | Fill `.env`, then run the command again (live: `up -d` recreates the container) |
| `Django answered 401` or `403` | The token is wrong, or its user is not in the admin group |
| `No registered station` | Run **Register in FROST** in Django admin |
| `Station S0x left out: … not this station's` or a 404 | FROST was made anew or the entity deleted: **Register in FROST** again |
| Nothing new in the live log | Wait for the next 10-minute mark |
| Different values at step 5 | The seed, a station's point or habitat, or the project's transects changed since the backfill |

**Making one Datastream's values again** (deletes that Datastream and all its values; its id changes):

```fish
$DC exec -T frost curl -sS -X DELETE 'http://localhost:8080/FROST-Server/v1.1/Datastreams(10)'
# Django admin: Register in FROST for the station, then run the backfill again.
```
