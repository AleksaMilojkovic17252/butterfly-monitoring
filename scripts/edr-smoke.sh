#!/usr/bin/env bash
# Smoke test of the OGC API - EDR collections weather-stations, weather-grid (T083) and weather-forecast
# (T117). Reads only.
#
#   OGC_AUTH='Token <key>' scripts/edr-smoke.sh [base-url]        default http://localhost:8080/ogc
#
# OGC_AUTH is the whole Authorization header value of an admin (T069): 'Token <key>' (docs/setup/ogc-access.md),
# 'Bearer <jwt>' or 'Basic <base64>'.
#
# Prints PASS or FAIL per check and exits 1 if any failed. Expects stations registered in FROST with their
# values backfilled for May to August 2026 (docs/setup/sensor-simulator.md) and weather-grid exported for that
# range (docs/setup/edr.md), and a weather forecast fetched in the last day (docs/setup/weather-forecast.md).
set -uo pipefail

: "${OGC_AUTH:?set OGC_AUTH, for example OGC_AUTH='Token <key>'}"
# Every curl call below sends the credential; `command curl` does not.
curl() { command curl -H "Authorization: $OGC_AUTH" "$@"; }

base=${1:-http://localhost:8080/ogc}
stations=$base/collections/weather-stations
grid=$base/collections/weather-grid
forecast=$base/collections/weather-forecast
# One hour inside the backfilled and exported range, and the whole season.
start=2026-07-15T08:00:00Z
end=2026-07-15T09:00:00Z
window=$start/$end
season=2026-05-01T00:00:00Z/2026-08-31T23:59:59Z
# FROST's defaultTop (compose.yaml): the most values of one Datastream in one weather-stations answer.
limit=10000
failed=0

pass() { echo "PASS  $1"; }
fail() { echo "FAIL  $1"; failed=1; }
stop() { fail "$1"; echo "Some checks failed."; exit 1; }

# expect <label> <jq test> <url> [curl args]: GET as JSON and run the jq test on the body.
expect() {
  local label=$1 test=$2 url=$3 body
  shift 3
  if ! body=$(curl -fsS -G "$url" --data-urlencode f=json "$@"); then
    fail "$label (request failed)"
    return
  fi
  if jq -e "$test" <<<"$body" >/dev/null; then
    pass "$label"
  else
    fail "$label"
  fi
}

# coverage <label> <jq test> <url> [curl args]: the answer must be a 200 with a CoverageJSON content type
# and body that passes the jq test. The body is left in $body.
coverage() {
  local label=$1 test=$2 url=$3 response meta
  shift 3
  response=$(curl -sS -G -w '\n%{http_code} %{content_type}' "$url" --data-urlencode f=json "$@")
  meta=${response##*$'\n'}
  body=${response%$'\n'*}
  case $meta in
    "200 application/vnd.cov+json"*) ;;
    *) fail "$label: $meta $(head -c 200 <<<"$body")"; return ;;
  esac
  if jq -e "(.type == \"Coverage\" or .type == \"CoverageCollection\") and ($test)" <<<"$body" >/dev/null; then
    pass "$label"
  else
    fail "$label: unexpected body"
  fi
}

code=$(curl -s -o /dev/null -w '%{http_code}' "$base?f=json")
case $code in
  200) ;;
  401 | 403) echo "$base refused OGC_AUTH ($code): it must be an admin's token, JWT or Basic header"; exit 1 ;;
  *) echo "$base is not reachable ($code)"; exit 1 ;;
esac

echo "== weather-stations"
expect "items, locations, cube and area are offered" \
  '.data_queries | has("items") and has("locations") and has("cube") and has("area")' \
  "$stations"

# A station with values in the window: its Thing id and point. `locations` lists one feature per Datastream.
station=$(curl -fsS -G "$stations/locations" --data-urlencode f=json --data-urlencode "datetime=$window" |
  jq -c '.features[0] // empty')
[ -n "$station" ] || stop "no station has values in $window: backfill FROST first"
thing=$(jq -r .id <<<"$station")
read -r lon lat < <(jq -r '.geometry.coordinates | "\(.[0]) \(.[1])"' <<<"$station")
# A box of about 100 m around it.
read -r west south east north < <(jq -rn "\"\($lon - 0.001) \($lat - 0.001) \($lon + 0.001) \($lat + 0.001)\"")
polygon="POLYGON(($west $south,$east $south,$east $north,$west $north,$west $south))"
# A parameter is asked for by its id and answered under its name, with + for spaces (D-126).
read -r parameter key < <(curl -fsS -G "$stations" --data-urlencode f=json |
  jq -r '.parameter_names | to_entries | sort_by(.key)[0] | "\(.key) \(.value.name | gsub(" "; "+"))"')
echo "      station: Thing $thing at $lon $lat; parameter $parameter ($key)"

in_window="[.coverages[].domain.axes.t.values[]] | length > 0 and all(. >= \"$start\" and . <= \"$end\")"
coverage "locations/$thing with datetime and parameter-name: one coverage, that parameter, in the window" \
  "(.coverages | length == 1) and .coverages[0].id == \"$thing\" and (.coverages[0].ranges | keys == [\"$key\"])
   and ($in_window)" \
  "$stations/locations/$thing" --data-urlencode "datetime=$window" --data-urlencode "parameter-name=$parameter"
coverage "area around the station: its four parameters, in the window" \
  "([.coverages[] | select(.id == \"$thing\")] | length == 4) and ($in_window)" \
  "$stations/area" --data-urlencode "coords=$polygon" --data-urlencode "datetime=$window"
coverage "cube around the station: its four parameters, in the window" \
  "([.coverages[] | select(.id == \"$thing\")] | length == 4) and ($in_window)" \
  "$stations/cube" --data-urlencode "bbox=$west,$south,$east,$north" --data-urlencode "datetime=$window"
expect "items: the station is a point feature" \
  ".features | any(.id == \"$thing\" and .geometry.type == \"Point\")" \
  "$stations/items" --data-urlencode limit=1000
expect "items with datetime: the station has values in the window" \
  ".features | any(.id == \"$thing\")" \
  "$stations/items" --data-urlencode limit=1000 --data-urlencode "datetime=$window"
expect "items with a window before any value: none" \
  '.features | length == 0' \
  "$stations/items" --data-urlencode "datetime=2000-01-01T00:00:00Z/2000-12-31T23:59:59Z"

echo "== weather-stations: a range longer than the limit"
coverage "$season is cut at the oldest $limit values of each parameter, without a notice" \
  "(.coverages | length == 4)
   and all(.coverages[]; (.domain.axes.t.values | length == $limit and .[0] == \"${season%/*}\"))" \
  "$stations/locations/$thing" --data-urlencode "datetime=$season"
jq -r '.coverages[]? | (.ranges | keys[0]) as $key | .domain.axes.t.values
  | "      \($key): \(length) values, \(.[0]) to \(.[-1])"' <<<"$body"

echo "== weather-grid"
expect "position and cube are offered" \
  '.data_queries | has("position") and has("cube")' \
  "$grid"
# The configured temporal extent; pygeoapi writes +00:00, the provider wants Z.
begin=$(curl -fsS -G "$grid" --data-urlencode f=json | jq -r '.extent.temporal.interval[0][0] | sub("\\+00:00$"; "Z")')
# The grid's own extent is in no metadata: a cube over the whole world at the first time step holds it.
world=$(curl -fsS -G "$grid/cube" --data-urlencode f=json --data-urlencode bbox=-180,-90,180,90 \
  --data-urlencode "datetime=$begin" --data-urlencode parameter-name=tas) || world=
# No data at that time is a 204 with no body, which curl counts as success.
[ -n "$world" ] ||
  stop "no grid at $begin: run export-grid, and check that the temporal extent in the config matches it"
read -r lon lat < <(jq -r '.domain.axes | "\((.x.start + .x.stop) / 2) \((.y.start + .y.stop) / 2)"' <<<"$world")
jq -r '.domain.axes | "      grid: \(.x.num) x \(.y.num) cells, x \(.x.start) to \(.x.stop), y \(.y.start) to \(.y.stop)"' \
  <<<"$world"
read -r west south east north < <(jq -rn "\"\($lon - 0.01) \($lat - 0.01) \($lon + 0.01) \($lat + 0.01)\"")

all_four='.ranges | has("tas") and has("hurs") and has("wind_speed") and has("rsds")'
coverage "position inside the grid: four parameters, two hourly steps" \
  "($all_four) and (.domain.axes.t.values | length == 2)" \
  "$grid/position" --data-urlencode "coords=POINT($lon $lat)" --data-urlencode "datetime=$window"
coverage "cube inside the grid: four parameters on several cells" \
  "($all_four) and .domain.axes.x.num > 1 and .domain.axes.y.num > 1 and (.domain.axes.t.values | length == 2)" \
  "$grid/cube" --data-urlencode "bbox=$west,$south,$east,$north" --data-urlencode "datetime=$window"

echo "== weather-forecast"
expect "title and description say real ECMWF forecast data, with the licence" \
  '(.title | test("real ECMWF")) and (.description | test("Real ECMWF forecast data")) and (.description | test("CC BY 4.0"))' \
  "$forecast"
expect "position and cube are offered" \
  '.data_queries | has("position") and has("cube")' \
  "$forecast"
# The forecast rolls: its steps are every 3 hours (UTC) around now. The next two of them:
epoch=$(( ($(date +%s) / 10800 + 1) * 10800 ))
first=$(date -u -d "@$epoch" +%Y-%m-%dT%H:%M:%SZ)
second=$(date -u -d "@$((epoch + 10800))" +%Y-%m-%dT%H:%M:%SZ)
steps=$first/$second
world=$(curl -fsS -G "$forecast/cube" --data-urlencode f=json --data-urlencode bbox=-180,-90,180,90 \
  --data-urlencode "datetime=$first" --data-urlencode parameter-name=tas) || world=
if [ -z "$world" ]; then
  fail "no forecast at $first: run fetch_weather_forecast (docs/setup/weather-forecast.md)"
else
  read -r flon flat < <(jq -r '.domain.axes | "\((.x.start + .x.stop) / 2) \((.y.start + .y.stop) / 2)"' <<<"$world")
  jq -r '.domain.axes | "      grid: \(.x.num) x \(.y.num) cells, x \(.x.start) to \(.x.stop), y \(.y.start) to \(.y.stop)"' \
    <<<"$world"
  read -r west south east north < <(jq -rn "\"\($flon - 0.3) \($flat - 0.3) \($flon + 0.3) \($flat + 0.3)\"")
  all_four='.ranges | has("tas") and has("wind_speed") and has("clt") and has("pr")'
  coverage "position inside the grid: four parameters, two 3-hour steps" \
    "($all_four) and (.domain.axes.t.values | length == 2)" \
    "$forecast/position" --data-urlencode "coords=POINT($flon $flat)" --data-urlencode "datetime=$steps"
  coverage "cube inside the grid: four parameters on several cells" \
    "($all_four) and .domain.axes.x.num > 1 and .domain.axes.y.num > 1 and (.domain.axes.t.values | length == 2)" \
    "$forecast/cube" --data-urlencode "bbox=$west,$south,$east,$north" --data-urlencode "datetime=$steps"
fi

echo "== Access (T069)"
for url in "$stations/locations?f=json&datetime=$window" \
  "$grid/position?f=json&coords=POINT($lon%20$lat)&datetime=$window" \
  "$forecast/position?f=json&coords=POINT($lon%20$lat)&datetime=$steps"; do
  name=${url#"$base"/collections/}
  code=$(command curl -s -o /dev/null -w '%{http_code}' "$url")
  if [ "$code" = 401 ]; then
    pass "without a credential: 401 for ${name%%\?*}"
  else
    fail "without a credential: $code for ${name%%\?*}"
  fi
done

[ "$failed" -eq 0 ] && echo "All checks passed." || { echo "Some checks failed."; exit 1; }
