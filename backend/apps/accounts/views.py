from base64 import b64encode

from drf_spectacular.utils import extend_schema
from rest_framework import serializers, status
from rest_framework.authentication import TokenAuthentication
from rest_framework.permissions import AllowAny
from rest_framework.response import Response
from rest_framework.views import APIView
from rest_framework_simplejwt.authentication import JWTAuthentication
from rest_framework_simplejwt.exceptions import TokenError
from rest_framework_simplejwt.tokens import RefreshToken
from rest_framework_simplejwt.views import TokenObtainPairView, TokenRefreshView

from apps.accounts.authentication import OgcBasicAuthentication
from apps.accounts.permissions import IsAdminGroup, IsMemberOfAnyProject
from apps.accounts.serializers import LoginSerializer, UserSerializer
from apps.environment import frost


class LoginView(TokenObtainPairView):
    serializer_class = LoginSerializer


class RefreshView(TokenRefreshView):
    pass


class LogoutSerializer(serializers.Serializer):
    refresh = serializers.CharField()


class LogoutView(APIView):
    permission_classes = [AllowAny]
    authentication_classes = []

    @extend_schema(request=LogoutSerializer, responses={205: None})
    def post(self, request):
        serializer = LogoutSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        try:
            RefreshToken(serializer.validated_data["refresh"]).blacklist()
        except TokenError as exc:
            raise serializers.ValidationError({"refresh": str(exc)}) from exc
        return Response(status=status.HTTP_205_RESET_CONTENT)


class MeView(APIView):
    @extend_schema(responses=UserSerializer)
    def get(self, request):
        return Response(UserSerializer(request.user).data)


class OgcVerifyView(APIView):
    """Called only by nginx auth_request for /ogc and /sta (T069): 204, 401 or 403.

    The 204 carries FROST's admin credential in `X-Frost-Authorization`, which nginx sends to FROST
    in place of the client's for /sta (T115), so this view must stay closed from outside.
    """

    # Basic first: DRF takes the 401 challenge from the first class (Basic realm="ogc").
    authentication_classes = [OgcBasicAuthentication, JWTAuthentication, TokenAuthentication]
    permission_classes = [IsAdminGroup]

    @extend_schema(exclude=True)
    def get(self, request):
        headers = {}
        if credentials := frost.admin_credentials():
            encoded = b64encode(":".join(credentials).encode()).decode()
            headers["X-Frost-Authorization"] = f"Basic {encoded}"
        return Response(status=status.HTTP_204_NO_CONTENT, headers=headers)


class MqttVerifyView(APIView):
    """Called only by nginx auth_request for /mqtt (T115): 204, 401 or 403.

    nginx sees the WebSocket handshake only, so a member may subscribe to any station's topics.
    """

    authentication_classes = [JWTAuthentication]
    permission_classes = [IsMemberOfAnyProject]

    @extend_schema(exclude=True)
    def get(self, request):
        return Response(status=status.HTTP_204_NO_CONTENT)
