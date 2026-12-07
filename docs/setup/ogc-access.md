# Reaching the OGC API (pygeoapi) as an admin

`/ogc` is closed to everyone but admins (T069, D-080). nginx asks Django about every request
(`auth_request` to `/api/v1/auth/verify`); Django answers 204 for an active user in the `admin` group
and nginx lets the request through. Researchers get 403, missing or bad credentials get 401 with
`WWW-Authenticate: Basic realm="ogc"`.

`/sta`, the SensorThings API (FROST-Server, T077, D-118), is closed the same way and takes the same
credentials. Unlike `/ogc` it is **not read-only**: an admin can create, change and delete SensorThings
entities through it. FROST has users of its own (T115, D-123, [mqtt.md](mqtt.md)): once Django accepts
your credential, nginx sends FROST its admin user (`FROST_ADMIN_USER`) in its place. Containers on the
Compose network can read FROST without credentials at `http://frost:8080/FROST-Server/v1.1`, but cannot
write: that needs a FROST user.

Three ways to send credentials, all in the `Authorization` header:

| Header | Use it for |
|---|---|
| `Token <key>` | Desktop tools and scripts. **Prefer this.** Long-lived, revocable, one per admin. |
| `Bearer <jwt>` | The 15-minute access token from `POST /api/v1/auth/login`. Fine for a quick `curl`, useless in QGIS. |
| `Basic <base64 of email:password>` | Fallback for tools without a custom header. The password travels with every request. |

A personal token opens **only** `/ogc`, `/sta`, the Moving Features endpoint `/api/v1/mf/`
([below](#moving-features-t092-t093)) and `GET /api/v1/stations` (the sensor simulator, T079,
[sensor-simulator.md](sensor-simulator.md)). It is not accepted by the sync, any other REST path or
`/mqtt`.

## Create and revoke a token

In Django admin (`/admin/`), as an admin: **Authtoken → Tokens → Add token**, pick the user, save, copy the key.
One token per user. To revoke, delete the token there; to replace it, delete and add again.

From the shell, for the same thing:

```fish
set DC docker compose --project-directory . -f infrastructure/compose.yaml -f infrastructure/compose.dev.yaml
$DC exec django python manage.py drf_create_token <email>
```

(`drf_create_token` prints the existing key if the user already has one.) A token is a password: do not
paste it into a repository, a notebook you share or a screenshot.

**Limit:** nginx caches a successful answer for up to 60 seconds. A revoked token, a deactivated user, a
user removed from the `admin` group or a changed password still works for up to 60 s afterwards. The
same goes for a JWT that has just expired.

## curl

```fish
curl -H "Authorization: Token $KEY" "http://localhost:8080/ogc/collections?f=json"
curl -u admin@example.org "http://localhost:8080/ogc?f=json"        # Basic, asks for the password
curl -H "Authorization: Token $KEY" "http://localhost:8080/sta/v1.1/"   # SensorThings: the entity sets
```

A browser asks for a login (Basic) when you open `http://localhost:8080/ogc/` and remembers it until you
close it.

## QGIS

QGIS 4.2.3 here. Settings → Options → Authentication → **+**, type **API Header**, one header
`Authorization` = `Token <key>`. Then Layer → Add Layer → Add WFS / OGC API – Features Layer → New, URL
`http://localhost:8080/ogc`, and choose that authentication configuration. If your QGIS has no API Header type,
use **Basic** with the admin's email and password.

Checked in QGIS 4.2.3 (T069): the API Header configuration connects and lists the collections. With a wrong or revoked token, QGIS answers nginx's Basic challenge by asking for a username and password; an admin's email and password then work.

### Focal follows in time (T094)

The collection `focal-follow-points` has one point per recorded position of a focal follow, with its time
(`recorded_at`), `session_id`, `method`, `accuracy_m`, species and label. The positions are raw: also those too
inaccurate for the trajectory (D-134.4).

1. Through the same OGC API – Features connection, add `focal-follow-points`. Add the OpenStreetMap layer
   (Browser → XYZ Tiles) below it.
2. To show one follow: right-click the layer → **Filter…** → `"session_id" = '<uuid>'` (the attribute table lists
   the ids). Then **Zoom to Layer**. Optionally style it by `method` (Properties → Symbology → Categorized), or
   hide inaccurate fixes with `"accuracy_m" IS NULL OR "accuracy_m" <= 50` (twice the protocol's warning value,
   25 m by default).
3. Layer Properties → **Temporal** → tick **Dynamic Temporal Control**, configuration **Single field with
   date/time**, field `recorded_at`. Tick **Accumulate features over time** to leave the path behind.
4. View → Panels → **Temporal Controller** → **Animated temporal navigation** (the play icon). Press the refresh
   button to take the full range from the layer, set the step to a few **seconds** (for example 5), then play.

Without a filter the range spans every follow, so most frames are empty.

Screenshots for the thesis go in `evaluation/interop/qgis/`, as `06-focal-follow-*.png`.

## Python

```python
import requests

headers = {"Authorization": "Token <key>"}
r = requests.get(
    "http://localhost:8080/ogc/collections/transects/items",
    params={"f": "json", "limit": 100},
    headers=headers,
    timeout=30,
)
r.raise_for_status()
features = r.json()["features"]
```

Run against the stack: 200 and the features come back.

## R and GDAL

GDAL 3.13.3 reads the header from a **file**, not from `GDAL_HTTP_HEADERS` (that variable is ignored by the
OAPIF driver here: the request went out with no `Authorization` header and got a 401). Keep the file out of
the repository and readable by you only:

```fish
printf 'Authorization: Token %s\n' $KEY > ~/.ogc-header; chmod 600 ~/.ogc-header
env GDAL_HTTP_HEADER_FILE=$HOME/.ogc-header ogrinfo OAPIF:http://localhost:8080/ogc
```

This lists `transects`, `transect-sections`, `butterfly-observations`, `plant-resources` and `habitat-features`. The driver's own `USERPWD` open
option also works for Basic: `ogrinfo -oo USERPWD=email:password OAPIF:http://localhost:8080/ogc`.

R with `sf` uses the same GDAL, so set the variable before reading. **Not run:** R is not installed on this machine.

```r
Sys.setenv(GDAL_HTTP_HEADER_FILE = path.expand("~/.ogc-header"))
transects <- sf::st_read("OAPIF:http://localhost:8080/ogc", layer = "transects")
```

With `httr2` (also not run):

```r
library(httr2)
resp <- request("http://localhost:8080/ogc/collections/transects/items") |>
  req_url_query(f = "json", limit = 100) |>
  req_headers(Authorization = paste("Token", Sys.getenv("OGC_KEY"))) |>
  req_perform()
features <- resp_body_json(resp)$features
```

## Sensor stations (T080)

The stations are two collections: `sensor-stations` (from the database: code, name, habitat type, whether
simulated and active) and `sta-datastreams` (pygeoapi reading FROST: one feature per measured property of a
station, at the station point, with its newest Observation).

## Moving Features (T092, T093)

Django serves a read-only subset of OGC API – Moving Features Part 1 at `/api/v1/mf/` (D-131, D-136, D-138),
for admins, with the same three kinds of credential. It claims **no Moving Features conformance
class**; `conformance` lists OGC API – Common and Features Part 1 Core. Start at the landing page.

| Path under `/api/v1/mf/` | Answer |
|---|---|
| (empty) | Landing page |
| `conformance` | The classes met |
| `collections` | `focal-follows` and `observer-routes` |
| `collections/{collectionId}` | Extent in space and time; `updateFrequency` (ms) for `observer-routes` |
| `collections/{collectionId}/items` | Moving features without their tracks: `id`, `bbox`, `time`, properties |
| `collections/{collectionId}/items/{mFeatureId}` | One of them |
| `…/items/{mFeatureId}/tgsequence` | Its track as MF-JSON `MovingPoint`s |
| `…/items/{mFeatureId}/tproperties` | Its temporal properties, without values |
| `…/items/{mFeatureId}/tproperties/{name}` | The values of one of them over time |

```fish
set KEY <key>
set MF http://localhost:8080/api/v1/mf
curl -s -H "Authorization: Token $KEY" $MF/ | jq
curl -s -H "Authorization: Token $KEY" $MF/collections | jq
curl -s -H "Authorization: Token $KEY" "$MF/collections/focal-follows/items?limit=2" | jq
curl -s -H "Authorization: Token $KEY" "$MF/collections/observer-routes/items?bbox=19.82,45.15,19.85,45.17&datetime=2026-06-01T00:00:00Z/2026-06-30T23:59:59Z" | jq
```

Items parameters:

- `limit` (default 10; above 10000 is read as 10000) and `offset`; follow the `next` and `prev` links.
- `bbox=west,south,east,north` (CRS84; six numbers are accepted and the heights ignored; west greater than
  east crosses the antimeridian): features whose path touches the box at some time.
- `datetime`: an instant or an interval (`a/b`, `../b`, `a/..`), with `Z` or an offset (write `+` as `%2B`):
  features whose first-to-last position overlaps it, gaps included.
- Neither filter cuts a feature. Any other parameter, on any of these paths, answers 400.

A feature appears only while it has a trajectory: at least two usable positions (D-134). If rows are
missing for older data, run `manage.py rebuild_trajectories` (backend/CLAUDE.md).

### Tracks (`tgsequence`)

One `MovingPoint` (`Linear`, `[longitude, latitude]`, times in UTC) per stretch without a GPS gap, with the
id `<feature id>-<n>`. A stretch of a single position is left out, and the others keep their numbers.

| Parameters | What comes back |
|---|---|
| `datetime=a/b` | The stretches that overlap the window, **whole** |
| `datetime=a/b&subTrajectory=true` | The same stretches **cut** to the window, with interpolated ends. Both `a` and `b` are required |
| `leaf=t1,t2,…` | One `Discrete` `MovingPoint` with the position at each instant. Up to 100, strictly increasing; one outside the track or in a gap is left out. Not with `datetime` or `subTrajectory=true` |
| `limit`, `offset` | Paging over the stretches, as on items |

### Temporal properties (`tproperties`)

| Name | Collections | Type | Values |
|---|---|---|---|
| `speed` | both | `TReal`, m/s (`MTS`), `Step` | From the raw positions, so noisy. For `observer_gps` follows it is the observer's speed |
| `behaviour` | `focal-follows` | `TText`, `Step` | The latest recorded or derived event, or `none`. Habitat changes are not in it |
| `accuracy_m` | `focal-follows` | `TReal`, m (`MTR`), `Discrete` | Accuracy of each position; tapped positions have none |
| `method` | `focal-follows` | `TText`, `Step` | `observer_gps` or `manual_estimate` |

`tproperties/{name}` takes `datetime` (selects value sequences) and `subTemporalValue=true` (cuts them, as
`subTrajectory` does). The listing takes no parameters.

```fish
curl -s -H "Authorization: Token $KEY" "$MF/collections/focal-follows/items?limit=1" | jq '.features[0].links'
set ID (curl -s -H "Authorization: Token $KEY" "$MF/collections/focal-follows/items?limit=1" | jq -r '.features[0].id')
curl -s -H "Authorization: Token $KEY" $MF/collections/focal-follows/items/$ID/tgsequence | jq
curl -s -H "Authorization: Token $KEY" $MF/collections/focal-follows/items/$ID/tproperties | jq
curl -s -H "Authorization: Token $KEY" $MF/collections/focal-follows/items/$ID/tproperties/behaviour | jq
```

## Known limits

- `sta-datastreams` is pygeoapi 0.24.0's SensorThings provider over FROST (D-122). Its `@iot.selfLink` and
  navigation links point at `http://frost:8080`, which only containers reach (use `/sta/` from outside). A
  list has no `numberMatched` (`resulttype=hits` gives the count), an unknown item id and a `datetime` that is
  a date without a time both answer 500, and it fails while FROST is down, which also keeps pygeoapi from
  starting. It lists every Datastream in FROST, also those of stations deleted in Django.
- `datetime=` means something different per collection. On `butterfly-observations`, `plant-resources` and `habitat-features` it filters on `observed_at`. On `transects` and `transect-sections` it filters on the row's creation time (`created_at`), and on `observation-hexgrid` on the newest observation in the cell (`last_observed_at`), on `sensor-stations` on the row's creation time, and on `sta-datastreams` it keeps the Datastreams with a value in the window (the Observation shown is still the newest one). Those five have no static temporal extent (D-113, D-122).
- Up to 60 s of delay after a revocation, a deactivation, a group change or a password change (above).
- Basic auth sends the password with every request. Failed Basic logins are limited to 5 in 15 minutes per
  email, with a counter separate from the app login (the answer is 401 while locked; a token or JWT still works). The counter is per
  process, and production runs two workers, so there the limit can be up to 10.
- Browser-origin JavaScript clients (CORS) are not supported; use a desktop tool, a script or a server-side client.
- nginx keeps the `Authorization` header as the cache key in a tmpfs (`/var/cache/nginx/auth`), so it never reaches the disk.
  The cached answer also holds FROST's admin credential (T115).
- `/api/v1/auth/verify` answers 404 from outside: only nginx may call it. Its answer carries FROST's admin
  credential for `/sta`.
