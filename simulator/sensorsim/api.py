"""The stations and their FROST ids, read from Django (`GET /api/v1/stations`)."""

import requests

TIMEOUT = 30


class ApiError(Exception):
    """Django could not be reached or refused the request."""


def stations(django_url, authorization, project):
    """`{"project": {...}, "stations": [...]}`. `authorization` is the whole header value of an
    admin, e.g. `Token <key>`."""
    url = f"{django_url.rstrip('/')}/api/v1/stations"
    try:
        response = requests.get(
            url,
            params={"project": project},
            headers={"Authorization": authorization},
            timeout=TIMEOUT,
        )
    except requests.RequestException as error:
        raise ApiError(f"Django at {url} cannot be reached ({type(error).__name__}).") from error
    if not response.ok:
        raise ApiError(f"Django answered {response.status_code} to {url}: {response.text[:300]}")
    try:
        return response.json()
    except ValueError as error:
        raise ApiError(f"Django sent no JSON for {url}.") from error
