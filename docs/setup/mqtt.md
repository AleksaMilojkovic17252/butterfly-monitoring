# Live station values over MQTT (T115): the server

FROST publishes every new SensorThings Observation over MQTT. nginx serves FROST's MQTT **WebSocket** at
`/mqtt` to project members, so the phone can follow a station's values while the researcher is deciding
whether to walk. Design and checks: D-123.

```
sensor-sim ──POST (FROST user: create)──► FROST ──MQTT over WebSocket :9876──► nginx /mqtt ──► phone
                                            ▲                                      │
Django, nginx /sta/ ──(FROST admin user)────┘            auth_request ──► django /api/v1/auth/mqtt-verify
```

## Who may do what

| Who | How it reaches FROST | May |
|---|---|---|
| A container on the Compose network (Django, pygeoapi) | HTTP, or MQTT on 1883, without a login | read; subscribe to allowed topics |
| Django (registration, snapshots, latest values) | HTTP as `FROST_ADMIN_USER` | everything |
| An admin from outside | nginx `/sta/`, which sends `FROST_ADMIN_USER` in place of the admin's credential | everything over HTTP |
| The sensor simulator | HTTP as `FROST_SIM_USER` | create (and read, like anyone) |
| A project member's phone | nginx `/mqtt`, as an anonymous MQTT client | subscribe to allowed topics |

Port 1883 is not published, and from outside only nginx (`:8080`) is reachable.

FROST has no setting that turns off creating Observations by MQTT publish. Only the `create` role controls
it, so an anonymous publish creates nothing, while a publish with the simulator's login would.

## Setup

1. Add to `.env` (see `.env.example`):

   ```
   FROST_ADMIN_USER=frost-admin
   FROST_ADMIN_PASSWORD=<openssl rand -hex 24>
   FROST_SIM_USER=frost-sim
   FROST_SIM_PASSWORD=<openssl rand -hex 24>
   ```

   User names have at most 25 characters and no colon; passwords at most 128.
2. Start the stack:

   ```fish
   set DC docker compose --project-directory . -f infrastructure/compose.yaml -f infrastructure/compose.dev.yaml
   $DC up -d --build
   $DC logs frost-users
   ```

   The service `frost-users` (`infrastructure/frost/users.sh`) writes the two users and ends; the log shows
   them with their roles. It deletes every other FROST user.

FROST creates its user tables with the users `admin`, `read` and `write`, each with its name as password.
So `frost-users` runs on every `up`, and **nginx, and with it `/mqtt`, does not start until it has
succeeded**. With a variable missing or still `change-me`, `up` fails with
`service "frost-users" didn't complete successfully`.

After changing a name or password, run `$DC up -d`: it writes the users and gives Django and the simulator
the same values. FROST remembers a checked login for up to 60 seconds. If you make the `frost` database anew
while the stack runs, run `$DC up -d` or `scripts/frost-users.fish` at once: nginx is already serving.

## `/mqtt`

| | |
|---|---|
| Address | `ws://localhost:8080/mqtt` (laptop, `adb reverse`), `wss://<laptop>.<tailnet>.ts.net/mqtt` (Tailscale) |
| WebSocket subprotocol | `mqtt` |
| Credential | `Authorization: Bearer <access token>`, the app's JWT. A client that cannot set headers on a WebSocket: `?access_token=<token>` |
| MQTT login | none: nginx removes the `Authorization` header, and the client sends no username |
| MQTT client id | required: FROST refuses an empty one (CONNACK 2) |
| Answers | 101; 401 without a valid token (also for a personal token, Basic or an inactive user); 403 for a user with no project |

The token is checked when the WebSocket opens (the answer is cached for up to 60 s), not while it stays
open. nginx closes a connection after an hour without data from FROST; an MQTT keep-alive shorter than
that keeps it open.

**Topics.** `auth_mqtt_topicAllowList` allows only `v1.1/Datastreams(<id>)/Observations`, with or without
a query, for example `v1.1/Datastreams(10)/Observations?$select=phenomenonTime,result`. Anything else,
wildcards included, is refused in the SUBACK (128). A subscriber gets each new or changed Observation
and no history. With `$select` the message is `{"phenomenonTime":"…","result":5.7}`.

The phone gets the Datastream ids with the station rows of the sync pull
(`sensorthings_datastream_ids`, the keys of `frost.OBSERVED_PROPERTIES`; `{}` for a station that is not
registered).

**Check whose values arrive.** The ids are the stored ones, and FROST's ids start again when its database is
made anew (D-119): until a station is registered again, its stored id can be another station's, or another
property's. A subscriber therefore asks for the owner with each value:

```
v1.1/Datastreams(<id>)/Observations?$select=phenomenonTime,result&$expand=Datastream($select=properties;$expand=ObservedProperty($select=definition))
```

and uses the value only when `Datastream.properties.station_link_id` is the station row's id and
`Datastream.ObservedProperty.definition` is that property's (`frost.OBSERVED_PROPERTIES`):

```json
{"phenomenonTime":"…","result":8,"Datastream":{"properties":{"station_link_id":"2b02898e-…","simulated":true,"interval":"PT10M"},
 "ObservedProperty":{"definition":"https://vocab.nerc.ac.uk/standard_name/air_temperature/"}}}
```

## Test

Fish, from the repository root, with the stack up and values in FROST
([sensor-simulator.md](sensor-simulator.md)). `10` is S01's temperature Datastream and `1` its
FeatureOfInterest in the demo project; the simulator's log prints the ids.

### The handshake

```fish
read -P 'Email: ' email
read -s -P 'Password: ' password
set jwt (curl -sS http://localhost:8080/api/v1/auth/login --data-urlencode email=$email --data-urlencode password=$password \
    | python3 -c 'import json,sys; print(json.load(sys.stdin)["access"])')
set ws -i --max-time 3 -H 'Connection: Upgrade' -H 'Upgrade: websocket' -H 'Sec-WebSocket-Version: 13' \
    -H 'Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==' -H 'Sec-WebSocket-Protocol: mqtt'
curl $ws -H "Authorization: Bearer $jwt" http://localhost:8080/mqtt   # 101, then curl times out: expected
curl $ws http://localhost:8080/mqtt                                   # 401
```

For the 403, log in as an active user who is in no project (an admin counts as a member of all).

### Subscribe, and publish without effect

The MQTT client is a throwaway container, not part of the stack. The first command pulls the image.

```fish
set MQ docker run --rm --init --network butterfly_default eclipse-mosquitto:2.1.4-alpine
$MQ mosquitto_sub -h frost -i demo-sub -v -t 'v1.1/Datastreams(10)/Observations?$select=phenomenonTime,result'
```

In a second terminal, post one test value as an admin through `/sta/`:

```fish
read -s -P 'Admin token: ' token
set new '{"phenomenonTime":"2000-01-01T00:00:00Z","resultTime":"2000-01-01T00:00:00Z","result":1,"FeatureOfInterest":{"@iot.id":1}}'
curl -g -i -H "Authorization: Token $token" -H 'Content-Type: application/json' -d $new \
    'http://localhost:8080/sta/v1.1/Datastreams(10)/Observations'
```

The subscriber prints it. Delete it with the address in the answer's `Location` header:

```fish
curl -g -X DELETE -H "Authorization: Token $token" 'http://localhost:8080/sta/v1.1/Observations(<id>)'
```

Publishing creates nothing: the count is the same before and after. The publisher gets no acknowledgement,
so `timeout` ends it (exit code 137).

```fish
set count 'http://localhost:8080/sta/v1.1/Datastreams(10)/Observations?$count=true&$top=0'
curl -g -H "Authorization: Token $token" $count
$MQ timeout -s KILL 6 mosquitto_pub -h frost -i demo-pub -q 1 -t 'v1.1/Datastreams(10)/Observations' -m $new
curl -g -H "Authorization: Token $token" $count
```

A topic that is not allowed:

```fish
$MQ mosquitto_sub -h frost -i demo-sub2 -E -d -t 'v1.1/Things'   # All subscription requests were denied.
```

## Limitations

- nginx sees the WebSocket handshake, not the MQTT topics. **Any member can subscribe to any station's
  topics**, also another project's. The data is simulated and read-only. Per-project rules would need
  FROST's fine-grained MQTT auth with `modelLoader` security files.
- The allow list checks the topic's path only. A query such as `$expand=Datastream/Thing` is accepted, so
  a subscriber can read the entities linked to an Observation (all of them simulated station data).
- A token that expires, or a user who is removed, while the connection is open is not noticed until the
  next connection.
- A token sent as `?access_token=` is not in nginx's access log, but nginx's **error** log writes the
  request line when something goes wrong with the connection. Prefer the header.
- Nothing reaches the phone while the app is closed.

## Problems

| Message or symptom | Fix |
|---|---|
| `service "frost-users" didn't complete successfully` | `$DC logs frost-users` names the variable to set or fix, then `$DC up -d` |
| `FROST answered 401` in Django admin or the simulator | `$DC up -d`; wait a minute after a password change |
| `/mqtt` answers 401 with a fresh login | The access token lasts 15 minutes |
| `Connection Refused: identifier rejected` | Give the client an id (`-i`) |
| `Connection Refused: bad user name or password` | `/mqtt` and 1883 need no login; remove it |
| `All subscription requests were denied` | The topic is not `v1.1/Datastreams(<id>)/Observations` |
