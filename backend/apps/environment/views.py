"""Read-only station endpoints: the list the sensor simulator reads (T079, D-120; admins only) and
a station's latest values for the phone (T080, D-122; any member of its project).
"""

import logging

from django.shortcuts import get_object_or_404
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
from apps.environment import frost, services
from apps.environment.models import SensorStationLink
from apps.environment.serializers import (
    StationLatestSerializer,
    StationListQuerySerializer,
    StationListSerializer,
)
from apps.projects.models import Project
from apps.projects.services import projects_for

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
