"""Response times (p50/p95) of typical SensorThings, EDR and Moving Features requests (T095).

Every request goes through nginx on the laptop, with the admin credential from the header file, so
the times include nginx's auth check (cached for 60 s after the first request, D-080). One FMI
request is timed too, without the credential: it measures the Internet as much as FMI.

    evaluation/.venv/bin/python evaluation/interop/timing.py [--base URL] [--runs 20]

Writes evaluation/interop/part2-timing.csv (one row per request and run) and prints a Markdown
table. The base URL defaults to http://localhost:8080.
The ids of a station, a Datastream and a moving feature are looked up first, so it runs on any data.
"""

import argparse
import csv
import datetime as dt
import statistics
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import part2_clients as pc  # noqa: E402

DAY_FROM, DAY_TO = "2026-07-15T00:00:00Z", "2026-07-15T23:59:59Z"
DAY = f"{DAY_FROM}/{DAY_TO}"
HOUR = "2026-07-15T08:00:00Z/2026-07-15T09:00:00Z"
BBOX = "19.82,45.14,19.87,45.17"  # the simulated study area near Novi Sad
POINT = "POINT(19.836 45.15348)"  # station S01, inside the grid


def percentile(values, p):
    ordered = sorted(values)
    k = (len(ordered) - 1) * p / 100
    low, high = int(k), min(int(k) + 1, len(ordered) - 1)
    return ordered[low] + (ordered[high] - ordered[low]) * (k - low)


def requests_to_time(base, headers):
    sta, ogc, mf = f"{base}/sta/v1.1", f"{base}/ogc", f"{base}/api/v1/mf"

    things, _ = pc.sta_list(sta, "Things", {"$select": "@iot.id,name", "$top": 100}, headers)
    thing = next(t["@iot.id"] for t in things if t["name"].startswith("S01"))
    streams, _ = pc.sta_list(
        sta, f"Things({thing})/Datastreams", {"$select": "@iot.id,name", "$top": 10}, headers
    )
    stream = streams[0]["@iot.id"]
    r, _ = pc.get(f"{mf}/collections/focal-follows/items", {"limit": 1}, headers)
    r.raise_for_status()
    follow = r.json()["features"][0]["id"]

    now = dt.datetime.now(dt.UTC).replace(minute=0, second=0, microsecond=0)
    next_day = f"{now:%Y-%m-%dT%H:%M:%SZ}/{now + dt.timedelta(hours=24):%Y-%m-%dT%H:%M:%SZ}"
    cov = pc.COVJSON
    t = [
        # (standard, name, url, params, accept, send credential)
        ("STA", "Things with Locations", f"{sta}/Things", {"$expand": "Locations"}, None, True),
        (
            "STA",
            "one Datastream, one day of Observations",
            f"{sta}/Datastreams({stream})/Observations",
            {
                "$filter": f"phenomenonTime ge {DAY_FROM} and phenomenonTime le {DAY_TO}",
                "$orderby": "phenomenonTime asc",
                "$top": 1000,
                "$select": "phenomenonTime,result",
            },
            None,
            True,
        ),
        (
            "STA",
            "latest value per Datastream of a station",
            f"{sta}/Things({thing})",
            {"$expand": "Datastreams($expand=Observations($orderby=phenomenonTime desc;$top=1))"},
            None,
            True,
        ),
        (
            "EDR",
            "weather-stations locations/{id}, one day, 4 parameters",
            f"{ogc}/collections/weather-stations/locations/{thing}",
            {"datetime": DAY},
            cov,
            True,
        ),
        (
            "EDR",
            "weather-stations area, one hour",
            f"{ogc}/collections/weather-stations/area",
            {
                "coords": "POLYGON((19.82 45.14,19.87 45.14,19.87 45.17,19.82 45.17,19.82 45.14))",
                "datetime": HOUR,
            },
            cov,
            True,
        ),
        (
            "EDR",
            "weather-stations items",
            f"{ogc}/collections/weather-stations/items",
            {"f": "json"},
            None,
            True,
        ),
        (
            "EDR",
            "weather-grid position, one day",
            f"{ogc}/collections/weather-grid/position",
            {"coords": POINT, "datetime": DAY},
            cov,
            True,
        ),
        (
            "EDR",
            "weather-grid cube, one hour",
            f"{ogc}/collections/weather-grid/cube",
            {"bbox": BBOX, "datetime": HOUR},
            cov,
            True,
        ),
        (
            "EDR",
            "weather-forecast position, whole forecast",
            f"{ogc}/collections/weather-forecast/position",
            {"coords": POINT},
            cov,
            True,
        ),
        (
            "EDR",
            "FMI ecmwf position, next 24 h (Internet)",
            "https://opendata.fmi.fi/edr/collections/ecmwf/position",
            {
                "coords": "POINT(19.8357 45.1536)",
                "datetime": next_day,
                "parameter-name": "temperature,humidity,windums,windvms,precipitation1h",
            },
            cov,
            False,
        ),
        (
            "MF",
            "focal-follows items, limit 10",
            f"{mf}/collections/focal-follows/items",
            {"limit": 10},
            None,
            True,
        ),
        (
            "MF",
            "observer-routes items, bbox and a month",
            f"{mf}/collections/observer-routes/items",
            {"bbox": BBOX, "datetime": "2026-06-01T00:00:00Z/2026-06-30T23:59:59Z"},
            None,
            True,
        ),
        (
            "MF",
            "one follow's tgsequence",
            f"{mf}/collections/focal-follows/items/{follow}/tgsequence",
            None,
            None,
            True,
        ),
        (
            "MF",
            "one follow's tproperties/speed",
            f"{mf}/collections/focal-follows/items/{follow}/tproperties/speed",
            None,
            None,
            True,
        ),
        (
            "OAPIF",
            "butterfly-observations items, limit 100 (Part 1 baseline)",
            f"{ogc}/collections/butterfly-observations/items",
            {"f": "json", "limit": 100},
            None,
            True,
        ),
    ]
    return t


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("--base", default="http://localhost:8080")
    parser.add_argument("--runs", type=int, default=20)
    parser.add_argument("--warmup", type=int, default=2)
    parser.add_argument("--header-file", default="~/.ogc-header")
    parser.add_argument("--out", default=str(Path(__file__).resolve().parent / "part2-timing.csv"))
    args = parser.parse_args()

    headers = pc.load_headers(args.header_file)
    rows, summary = [], []
    for standard, name, url, params, accept, auth in requests_to_time(args.base, headers):
        h = headers if auth else None
        kwargs = {"accept": accept} if accept else {}
        times, statuses, size = [], set(), 0
        for run in range(args.warmup + args.runs):
            r, ms = pc.get(url, params, h, **kwargs)
            if run < args.warmup:
                continue
            times.append(ms)
            statuses.add(r.status_code)
            size = len(r.content)
            rows.append(
                {
                    "standard": standard,
                    "request": name,
                    "run": run - args.warmup + 1,
                    "status": r.status_code,
                    "ms": round(ms, 1),
                    "bytes": size,
                }
            )
        summary.append(
            (
                standard,
                name,
                args.runs,
                "/".join(map(str, sorted(statuses))),
                statistics.median(times),
                percentile(times, 95),
                size,
            )
        )
        print(f"{standard:5} {name[:60]:60} p50 {summary[-1][4]:8.1f} ms", file=sys.stderr)

    with open(args.out, "w", newline="") as f:
        writer = csv.DictWriter(f, fieldnames=list(rows[0]))
        writer.writeheader()
        writer.writerows(rows)

    print(
        f"\nDate {dt.datetime.now(dt.UTC):%Y-%m-%d %H:%M} UTC, {args.runs} runs after "
        f"{args.warmup} warm-up, base {args.base}\n"
    )
    print("| Standard | Request | Runs | Status | p50 ms | p95 ms | Bytes |")
    print("|---|---|--:|---|--:|--:|--:|")
    for standard, name, runs, status, p50, p95, size in summary:
        print(f"| {standard} | {name} | {runs} | {status} | {p50:.1f} | {p95:.1f} | {size} |")


if __name__ == "__main__":
    main()
