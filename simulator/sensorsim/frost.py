"""The SensorThings calls: what is already there, and posting new Observations.

FROST gives each client links built from its request (D-118), so `nextLink`s can be followed as
they are, from inside the Compose network and through nginx `/sta/`.
"""

from datetime import UTC, datetime

import requests

TIMEOUT = 60
PAGE = 10000  # FROST's maxTop
BATCH = 1000  # rows per CreateObservations request
COMPONENTS = ["phenomenonTime", "resultTime", "result", "FeatureOfInterest/id"]


class FrostError(Exception):
    """FROST could not be reached or refused something."""


def iso(moment):
    return moment.astimezone(UTC).strftime("%Y-%m-%dT%H:%M:%SZ")


def _ref(entity_id):
    # Django stores the ids as text; FROST's are numbers.
    return int(entity_id) if str(entity_id).isdigit() else entity_id


class Frost:
    def __init__(self, base_url, authorization=None):
        self.base_url = base_url.rstrip("/")
        self.session = requests.Session()
        if authorization:
            self.session.headers["Authorization"] = authorization

    def _request(self, method, url, **kwargs):
        try:
            response = self.session.request(method, url, timeout=TIMEOUT, **kwargs)
        except requests.RequestException as error:
            raise FrostError(
                f"FROST cannot be reached at {url} ({type(error).__name__})."
            ) from error
        if not response.ok:
            raise FrostError(
                f"FROST answered {response.status_code} to {method} {url}: {response.text[:300]}"
            )
        return response

    def _json(self, method, url, **kwargs):
        try:
            return self._request(method, url, **kwargs).json()
        except ValueError as error:
            raise FrostError(f"FROST sent no JSON for {url}.") from error

    def station_problem(self, station):
        """Why the station's stored ids must not be written to, or None. A stored id alone proves
        nothing: ids start again when FROST's database is made anew (D-119)."""
        entities = [("Datastreams", entity_id) for entity_id in station["datastream_ids"].values()]
        entities.append(("FeaturesOfInterest", station["foi_id"]))
        for entity_set, entity_id in entities:
            url = f"{self.base_url}/{entity_set}({entity_id})"
            try:
                entity = self._json("GET", url, params={"$select": "properties"})
            except FrostError as error:
                return str(error)
            if (entity.get("properties") or {}).get("station_link_id") != station["id"]:
                return f"{entity_set}({entity_id}) in FROST is not this station's."
        return None

    def observations(self, datastream_id, first, last, select):
        """The Datastream's Observations with `first <= phenomenonTime <= last`, by time."""
        url = f"{self.base_url}/Datastreams({datastream_id})/Observations"
        params = {
            "$filter": f"phenomenonTime ge {iso(first)} and phenomenonTime le {iso(last)}",
            "$select": select,
            "$orderby": "phenomenonTime asc",
            "$top": PAGE,
        }
        while url:
            page = self._json("GET", url, params=params)
            yield from page["value"]
            url, params = page.get("@iot.nextLink"), None

    def existing_times(self, datastream_id, first, last):
        """The `phenomenonTime`s the Datastream already has in the range."""
        return {
            # The simulator posts instants; of an interval someone else posted, take the start.
            datetime.fromisoformat(row["phenomenonTime"].split("/")[0])
            for row in self.observations(datastream_id, first, last, "phenomenonTime")
        }

    def count(self, datastream_id):
        url = f"{self.base_url}/Datastreams({datastream_id})/Observations"
        return self._json("GET", url, params={"$count": "true", "$top": 0})["@iot.count"]

    def create_observations(self, datastream_id, foi_id, rows):
        """Post `[(time, value)]` with the CreateObservations dataArray extension, in batches.
        `resultTime` is the phenomenonTime (D-120)."""
        for start in range(0, len(rows), BATCH):
            batch = rows[start : start + BATCH]
            body = [
                {
                    "Datastream": {"@iot.id": _ref(datastream_id)},
                    "components": COMPONENTS,
                    "dataArray@iot.count": len(batch),
                    "dataArray": [
                        [iso(moment), iso(moment), value, _ref(foi_id)] for moment, value in batch
                    ],
                }
            ]
            created = self._json("POST", f"{self.base_url}/CreateObservations", json=body)
            # A refused row still answers 201: its place in the list is an "error ..." text.
            errors = [item for item in created if str(item).startswith("error")]
            if errors or len(created) != len(batch):
                raise FrostError(
                    f"CreateObservations on Datastream {datastream_id}: {len(errors)} of "
                    f"{len(batch)} rows refused, {len(created)} answers. "
                    f"{errors[0] if errors else ''}"
                )

    def create_observation(self, datastream_id, foi_id, moment, value):
        self._request(
            "POST",
            f"{self.base_url}/Datastreams({datastream_id})/Observations",
            json={
                "phenomenonTime": iso(moment),
                "resultTime": iso(moment),
                "result": value,
                "FeatureOfInterest": {"@iot.id": _ref(foi_id)},
            },
        )
