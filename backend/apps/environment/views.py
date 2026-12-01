"""Read-only station and weather endpoints: the list the sensor simulator reads (T079, D-120; admins
only), a station's latest values for the phone (T080, D-122; any member of its project), the
weather at a transect for the app's auto-fill (T085, D-129; any member of its project) and the walk
forecast of a transect (T117, D-130; any member of its project).
"""

import logging

from django.shortcuts import get_object_or_404
from django.utils import timezone
from drf_spectacular.types import OpenApiTypes
from drf_spectacular.utils import OpenApiParameter, extend_schema
from rest_framework import status
from rest_framework.authentication import TokenAuthentication
from rest_framework.exceptions import APIException, ValidationError
from rest_framework.permissions import IsAuthenticated
from rest_framework.response import Response
from rest_framework.views import APIView
from rest_framework_simplejwt.authentication import JWTAuthentication

from apps.accounts.permissions import IsAdminGroup
from apps.environment import edr, frost, services, walk_forecast, weather_now
from apps.environment.models import SensorStationLink
from apps.environment.serializers import (
    CurrentWeatherQuerySerializer,
    CurrentWeatherSerializer,
    StationLatestSerializer,
    StationListQuerySerializer,
    StationListSerializer,
    WalkForecastQuerySerializer,
    WalkForecastSerializer,
)
from apps.projects.models import Project
from apps.projects.services import projects_for
from apps.transects.services import transects_for

logger = logging.getLogger(__name__)

# Seconds per request to FROST while the phone waits, as for the visit's snapshots (T081).
LATEST_TIMEOUT = 5


class SensorServerUnreachable(APIException):
    status_code = status.HTTP_503_SERVICE_UNAVAILABLE
    default_detail = "Sensor server not answering"
    default_code = "sensor_server_unreachable"


class SensorServerFailed(APIException):
    status_code = status.HTTP_502_BAD_GATEWAY
    default_detail = "Sensor server answered with an error"
    default_code = "sensor_server_error"


class WeatherServerUnreachable(APIException):
    status_code = status.HTTP_503_SERVICE_UNAVAILABLE
    default_detail = "Weather server not answering"
    default_code = "weather_server_unreachable"


class WeatherServerFailed(APIException):
    status_code = status.HTTP_502_BAD_GATEWAY
    default_detail = "Weather server answered with an error"
    default_code = "weather_server_error"


def _weather_server_error(error):
    """The API error for an `EdrError`: 503 when the server does not answer, else 502."""
    # pygeoapi answers 5xx when FROST, which one of its collections reads, does not answer.
    if isinstance(error, edr.EdrUnreachable) or (error.status or 0) >= 500:
        return WeatherServerUnreachable()
    return WeatherServerFailed()


class StationListView(APIView):
    # JWT first: DRF takes the 401 challenge from the first class. A personal token is accepted
    # because the simulator runs unattended, and a JWT lasts 15 minutes.
    authentication_classes = [JWTAuthentication, TokenAuthentication]
    permission_classes = [IsAuthenticated, IsAdminGroup]

    @extend_schema(
        parameters=[OpenApiParameter("project", OpenApiTypes.UUID, required=True)],
        responses=StationListSerializer,
        description="A project's live, active, simulated stations that are registered in FROST, "
        "with their FROST ids, and the inputs of the simulated weather. Admins only.",
    )
    def get(self, request):
        query = StationListQuerySerializer(data=request.query_params)
        query.is_valid(raise_exception=True)
        project = get_object_or_404(
            Project.objects.alive().select_related("protocol"),
            pk=query.validated_data["project"],
        )
        protocol = getattr(project, "protocol", None)
        if protocol is None:
            raise ValidationError({"project": ["The project has no protocol."]})
        point = services.project_weather_point(project)
        if point is None:
            raise ValidationError({"project": ["The project has no active transect."]})
        body = {
            "project": {
                "id": project.pk,
                "time_zone": protocol.time_zone,
                "weather_lat": point[0],
                "weather_lon": point[1],
            },
            "stations": services.simulated_stations(project),
        }
        return Response(StationListSerializer(body).data)


class StationLatestView(APIView):
    # The default authentication (JWT) and permission (signed in). Who may see which station is the
    # queryset: a project the user is not a member of answers 404 (D-036).

    @extend_schema(
        responses=StationLatestSerializer,
        description="The newest value of each property a station measures, read from the sensor "
        "server (FROST) at the time of the request. 503 when it does not answer, 502 when it "
        "answers with an error.",
    )
    def get(self, request, pk):
        station = get_object_or_404(
            SensorStationLink.objects.alive().filter(project__in=projects_for(request.user)),
            pk=pk,
        )
        try:
            values = services.latest_values(station, LATEST_TIMEOUT)
        except frost.FrostUnreachable as error:
            logger.warning("station %s: latest values not read: %s", station.pk, error)
            raise SensorServerUnreachable() from error
        except frost.FrostError as error:
            logger.warning("station %s: latest values not read: %s", station.pk, error)
            raise SensorServerFailed() from error
        body = {
            "station_id": station.pk,
            "registered": values is not None,
            "values": values or [],
        }
        return Response(StationLatestSerializer(body).data)


class CurrentWeatherView(APIView):
    # As `StationLatestView`: JWT, and a transect of a project the user is not a member of is 404.

    @extend_schema(
        parameters=[
            OpenApiParameter("transect", OpenApiTypes.UUID, required=True),
            OpenApiParameter("time", OpenApiTypes.DATETIME, description="Default: now"),
        ],
        responses=CurrentWeatherSerializer,
        description="The weather of the last 30 minutes at the transect's station, read through "
        "OGC API - EDR, for the app's auto-fill; with no station, from the weather grid. All "
        "values are simulated. 200 with `reason` when there is nothing to give, 503 when the EDR "
        "server or the sensor server does not answer, 502 when the EDR server answers with "
        "another error.",
    )
    def get(self, request):
        query = CurrentWeatherQuerySerializer(data=request.query_params)
        query.is_valid(raise_exception=True)
        transect = get_object_or_404(
            transects_for(request.user).select_related("project"),
            pk=query.validated_data["transect"],
        )
        at = query.validated_data.get("time") or timezone.now()
        try:
            weather = weather_now.current_weather(transect, at)
        except edr.EdrError as error:
            logger.warning("transect %s: current weather not read: %s", transect.pk, error)
            raise _weather_server_error(error) from error
        return Response(CurrentWeatherSerializer(weather).data)


class WalkForecastView(APIView):
    # As `StationLatestView`: JWT, and a project the user is not a member of is 404, as is a
    # transect that is not that project's.

    @extend_schema(
        parameters=[OpenApiParameter("transect", OpenApiTypes.UUID, required=True)],
        responses=WalkForecastSerializer,
        description="Hourly weather of the next 48 hours at the midpoint of a transect, from the "
        "real ECMWF forecast read through OGC API - EDR (`weather-forecast`). 200 with `reason` "
        "and no hours when there is no forecast for the project or the place, 503 when the EDR "
        "server does not answer, 502 when it answers with an error.",
    )
    def get(self, request, project_id):
        query = WalkForecastQuerySerializer(data=request.query_params)
        query.is_valid(raise_exception=True)
        project = get_object_or_404(projects_for(request.user), pk=project_id)
        transect = get_object_or_404(
            transects_for(request.user).filter(project=project),
            pk=query.validated_data["transect"],
        )
        try:
            forecast = walk_forecast.for_transect(transect, timezone.now())
        except edr.EdrError as error:
            logger.warning("transect %s: walk forecast not read: %s", transect.pk, error)
            raise _weather_server_error(error) from error
        return Response(WalkForecastSerializer(forecast).data)
