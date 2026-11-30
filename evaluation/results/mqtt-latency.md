# MQTT latency: simulator to phone (T115)

**Not measured.** The developer deferred the measurement on 2026-11-30 (T115). The method below is kept for a later
run; numbers are filled in only from a real run.

**The values are simulated, on one laptop and one phone.** The question: how long after the sensor simulator sends an
Observation does the phone have it?

## Method

- **Start:** the simulator's live mode logs the laptop's time just before it POSTs each value
  (`POST sent <time>: Datastream <id>, phenomenonTime <time>.`). FROST publishes the stored Observation over MQTT.
- **End:** a debug build of the app logs the phone's time when the message arrives, before reading it
  (`MQTT_ARRIVAL <time> datastream=<id> phenomenonTime=<time>`).
- So one number covers: the POST to FROST, the insert, the MQTT publish, the WebSocket through nginx, the network to the
  phone (USB or Tailscale) and the MQTT client. It does not include drawing the value on the screen.
- **Pairs:** by Datastream id and `phenomenonTime`; the first 20 of a run. Live mode posts every 10 minutes, one value per
  Datastream, and the phone follows one station (4 Datastreams), so 20 pairs take 5 posts, about 50 minutes. The 4
  values of one post are sent one after another, so they are not independent measurements.
- **App state:** in the foreground, screen on, the station's popup open on the map (S01 of the demo project).

## Clocks

The two times come from two clocks: the laptop's and the phone's, each set by its own network time. Their difference goes
straight into the result and can be as large as the latency itself. It is measured over USB before and after the run: the
phone's time against the middle of the laptop's times just before and after asking for it. The error of one such reading
is up to half its round trip. **Corrected = raw − offset** (offset = phone − laptop). A drift of the offset during the run
is an error that is not corrected.

## Results

| | |
|---|---|
| Date | – |
| Phone, Android | – |
| Path | – (USB `ws://localhost:8080` or Tailscale `wss://`, and the phone's network) |
| Clock offset before / after (ms) | – / – |
| Offset round trip (ms) | – |
| Pairs | – |
| **Median, corrected (ms)** | – |
| **Maximum, corrected (ms)** | – |
| Median / maximum, raw (ms) | – / – |

| # | Datastream | phenomenonTime (UTC) | POST sent (laptop) | Arrived (phone) | Raw ms | Corrected ms |
|--:|--:|---|---|---|--:|--:|
| – | – | – | – | – | – | – |
