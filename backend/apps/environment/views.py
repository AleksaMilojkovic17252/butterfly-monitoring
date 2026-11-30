"""The station list the sensor simulator reads (T079, D-120). Admins only, read-only."""

from django.shortcuts import get_object_or_404
from drf_spectacular.types import OpenApiTypes
from drf_spectacular.utils import OpenApiParameter, extend_schema
from rest_framework.authentication import TokenAuthentication
from rest_framework.exceptions import ValidationError
from rest_framework.permissions import IsAuthenticated
from rest_framework.response import Response
from rest_framework.views import APIView
from rest_framework_simplejwt.authentication import JWTAuthentication

from apps.accounts.permissions import IsAdminGroup
from apps.environment import services
from apps.environment.serializers import StationListQuerySerializer, StationListSerializer
from apps.projects.models import Project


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
