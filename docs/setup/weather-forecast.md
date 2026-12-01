# Weather forecast (T117): fetch, schedule, query, demo

The one **real** dataset in the project: the ECMWF open-data IFS forecast around one project. Everything else about
weather here is simulated. Design and checks: D-130.

```
data.ecmwf.int ──► fetch_weather_forecast ──► data/edr/weather_forecast.nc ──► pygeoapi  weather-forecast
                   (in the django container)  data/edr/weather_forecast.json            │
                                                                                        ▼
                                                     phone ◄── GET /api/v1/projects/{id}/walk-forecast
```

All commands are fish, run from the repository root.

## The data

| What | |
|---|---|
| Model | ECMWF IFS, open data at **0.25°** (one cell is about 28 km by 20 km at 45° N) |
| Fields | 2 m temperature, 10 m wind (u and v, as one speed), total cloud cover, total precipitation |
| Area | The project's study area, else its transects, plus one cell on every side |
| Time | 3-hour steps from the one at or before the fetch to at least 48 h after it |
| Download | About **50 MB** per fetch (only the byte ranges of the five fields, from global files) |
| Licence | CC BY 4.0, with ECMWF's terms of use |

Attribution, written into the file, sent by the endpoint and named in the collection's description. **The app does
not show it** (D-130):

> This service is based on data and products of the European Centre for Medium-Range Weather Forecasts (ECMWF).
> © 2026 ECMWF, CC BY 4.0. Modified: cut to the project area and converted. ECMWF does not accept any liability
> for errors or omissions in the data.

Source: [www.ecmwf.int](https://www.ecmwf.int/en/forecasts/datasets/open-data). Licence:
<https://creativecommons.org/licenses/by/4.0/>.

## Setup

The stack must have been built since T117 (the django image holds the GRIB reader and mounts `data/edr/`):

```fish
set DC docker compose --project-directory . -f infrastructure/compose.yaml -f infrastructure/compose.dev.yaml
$DC up -d --build
$DC restart nginx   # pygeoapi was recreated; nginx looks up its address only when it starts
```

## Fetch

```fish
set DC docker compose --project-directory . -f infrastructure/compose.yaml -f infrastructure/compose.dev.yaml; $DC exec -u (id -u) -e HOME=/tmp django python manage.py fetch_weather_forecast --project <uuid>
```

It logs the run, the steps, the grid and the box, and takes well under a minute on a home connection.

- The newest run whose last needed step is published is taken: today's runs newest first, then yesterday's. A run
  appears about 7.5 hours (00 and 12 UTC) or 6.5 hours (06 and 18 UTC) after its time.
- **One project at a time.** The file holds the project fetched last. The others get "No forecast for this
  project".
- **A failed run leaves the previous file** and its `.json`, and exits 1. Both are written under temporary names
  and renamed only when complete (a command killed between the two renames leaves a mismatched pair: fetch again).
- **One fetch at a time:** a second one, for example the timer during a run by hand, stops at once.
- `-u (id -u)` is needed: `data/edr/` belongs to you.
- **pygeoapi needs no restart**: it opens the file on every request.
- The files are not in git or in the backups: fetch again.

**Before the first fetch** pygeoapi serves a copy of `pygeoapi/data/weather_grid_placeholder.nc` as the collection
(no weather in it: `tas` answers 400), as for [`weather-grid`](edr.md).

## Schedule it

No worker runs in the stack: a timer on the laptop calls the command. Every 6 hours, about 8 hours after each run
(about 0.2 GB a day). Once or twice a day is enough for a strip of at least 24 hours, at less data.

### systemd user timer

`~/.config/systemd/user/butterfly-forecast.service` (put your project's id and the repository's path in):

```ini
[Unit]
Description=Fetch the ECMWF forecast for the butterfly walk forecast

[Service]
Type=oneshot
# %h is your home directory, %U your user id.
WorkingDirectory=%h/Repos/butterfly-monitoring
ExecStart=/usr/bin/docker compose --project-directory . -f infrastructure/compose.yaml -f infrastructure/compose.dev.yaml exec -T -u %U -e HOME=/tmp django python manage.py fetch_weather_forecast --project <uuid>
```

`~/.config/systemd/user/butterfly-forecast.timer`:

```ini
[Unit]
Description=Fetch the ECMWF forecast every 6 hours

[Timer]
OnCalendar=*-*-* 02,08,14,20:00:00 UTC
# Run a missed fetch when the laptop is on again.
Persistent=true

[Install]
WantedBy=timers.target
```

```fish
systemctl --user daemon-reload
systemctl --user enable --now butterfly-forecast.timer
systemctl --user list-timers butterfly-forecast.timer   # when it runs next
systemctl --user start butterfly-forecast.service       # once, now
journalctl --user -u butterfly-forecast.service -n 20   # what it did
systemctl --user disable --now butterfly-forecast.timer # stop
```

`-T` is needed without a terminal. A user timer runs only while you are logged in (`loginctl enable-linger` changes
that). With the stack down the run fails and the previous file stays.

### cron instead

`crontab -e`, one line (cron runs it with `sh` and in local time: these hours are for CET):

```cron
0 3,9,15,21 * * * cd $HOME/Repos/butterfly-monitoring && docker compose --project-directory . -f infrastructure/compose.yaml -f infrastructure/compose.dev.yaml exec -T -u $(id -u) -e HOME=/tmp django python manage.py fetch_weather_forecast --project <uuid>
```

## Queries

The collection is behind `/ogc/`, for admins ([ogc-access.md](ogc-access.md)). Parameters: `tas` (°C),
`wind_speed` (m/s), `clt` (%), `pr` (mm in the 3-hour step ending at the time). Times are UTC and end in `Z`;
change them to dates the file holds.

```
http://localhost:8080/ogc/collections/weather-forecast?f=json
http://localhost:8080/ogc/collections/weather-forecast/position?coords=POINT(19.8357%2045.1534)&datetime=2026-12-02T06:00:00Z/2026-12-02T18:00:00Z&f=json
http://localhost:8080/ogc/collections/weather-forecast/cube?bbox=19.5,45.0,20.0,45.25&datetime=2026-12-02T06:00:00Z/2026-12-02T18:00:00Z&f=json
```

The [limits of `weather-grid`](edr.md#limits) hold here too (a single instant finds nothing in `position`, a point
outside the grid gets the nearest cell). A window the file does not hold answers 204.

`scripts/edr-smoke.sh` checks the collection with the other two EDR collections (it needs their data, and a forecast
fetched in the last day):

```fish
read -s -P 'Admin token: ' token
env OGC_AUTH="Token $token" scripts/edr-smoke.sh
```

## The endpoint for the phone

`GET /api/v1/projects/{id}/walk-forecast?transect=<uuid>` with the JWT of a project member (an admin counts as one).
Django asks `weather-forecast/position` at the transect's midpoint and returns one row per whole hour, from the
current one to 48 hours ahead, as far as the file reaches.

```fish
read -P 'Email: ' email
read -s -P 'Password: ' password
set jwt (curl -sS http://localhost:8080/api/v1/auth/login --data-urlencode email=$email --data-urlencode password=$password \
    | python3 -c 'import json,sys; print(json.load(sys.stdin)["access"])')
set P <project uuid>
set T <transect uuid>
curl -sS -H "Authorization: Bearer $jwt" "http://localhost:8080/api/v1/projects/$P/walk-forecast?transect=$T" | python3 -m json.tool
```

| Field of an hour | Value |
|---|---|
| `temperature_c`, `wind_ms`, `cloud_cover_pct` | Linear between the two 3-hour steps around the hour |
| `wind_beaufort` | From the wind speed, as everywhere in the project (D-124) |
| `precipitation_mm` | A third of the step the hour starts in, rounded up to 0.01 mm |
| `daylight` | The sun is above the horizon at the hour |

| Answer | When |
|---|---|
| 200 with hours, `real_data: true` | The file holds the transect's project |
| 200, `reason: No forecast for this project` | Nothing fetched yet, another project fetched last, or the midpoint is outside the grid |
| 200, `reason: The forecast has no values for the next 48 hours` | The file is old: fetch again |
| 404 | Not your project, or not a transect of it |
| 503 `Weather server not answering` | pygeoapi does not answer, or answers 5xx |
| 502 | pygeoapi answers another error, for example the placeholder is served: `$DC logs django` |

## On the phone

The transect detail screen has a **Walk forecast** card: the coming daylight hours, in the study site's time zone,
green or red against the project protocol's weather thresholds. The app maps millimetres per hour to the visit
form's precipitation: up to 0.1 none, up to 0.5 drizzle, up to 2.5 light rain, above that rain.

Check (after building and installing the app):

1. Fetch the forecast for the project on the phone. Open one of its transects and scroll to **Walk forecast**: the
   card fetches and shows green or red daylight hours.
2. Tap a red hour: its values and the thresholds it fails.
3. Cut the connection (airplane mode on Tailscale; over USB also Wi-Fi and mobile data off, or unplug), close the
   app and open the transect again: the cached strip with "Fetched at …".
4. Still offline, open a transect never opened with a connection: only **Get forecast**.

The card asks again by itself when its answer is more than 30 minutes old; the refresh button asks at once. While a
request runs, the button shows a spinner and is off.

## Limits

- **One 0.25° cell, about 28 km, covers the whole study area.** It says nothing about the microclimate of a
  transect.
- **One project at a time:** the last one fetched.
- Green means the **weather** suits the protocol. The season and the daily time window are not checked.
- Between the 3-hour steps the values are interpolated, and a step's rain is spread evenly over it.
- The forecast **never fills a visit's weather** and is no part of the manual against station against grid
  comparison (D-125).
- The strip shows less than 48 hours as the file ages, and none of the hours already begun.

## Troubleshooting

| Message | Do |
|---|---|
| `no run of today or yesterday has the steps needed` | ECMWF has not published, or `ECMWF_OPEN_DATA_URL` is wrong: try again later |
| `the request to … failed` | No connection to data.ecmwf.int; the old file stays |
| `another fetch is running` | Wait for it to end |
| `the GRIB fields cannot be read` | ECMWF may have changed a field; the old file stays |
| `… cannot be written` | Run the command with `-u (id -u)` |
| `the project has no study area and no transects` | Give the project an area or a transect |
| `the forecast is not fetched` (502) | pygeoapi serves the placeholder: fetch |
| `the forecast file has no values at …` (502) | The `.nc` and `.json` files do not match: fetch |
| `/ogc/` or the app gets 502 after `up -d` | `$DC restart nginx` |
