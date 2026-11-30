from rest_framework import serializers

from apps.core.serializers import GeoJSONField
from apps.environment import frost
from apps.environment.models import SensorStationLink


class SensorStationLinkSyncSerializer(serializers.ModelSerializer):
    """A station row as pulled to the phone (T078), read-only. The phone subscribes to the
    Datastream ids over MQTT (T115); it never calls FROST over HTTP. The Thing id and
    `metadata_json` stay on the server."""

    geometry = GeoJSONField()
    transects = serializers.PrimaryKeyRelatedField(many=True, read_only=True)

    class Meta:
        model = SensorStationLink
        exclude = [
            "created_by",
            "updated_by",
            "sensorthings_thing_id",
            "metadata_json",
        ]


class SimulatorStationSerializer(serializers.ModelSerializer):
    """A registered station as the sensor simulator reads it (T079), read-only."""

    lon = serializers.FloatField(source="geometry.x", read_only=True)
    lat = serializers.FloatField(source="geometry.y", read_only=True)
    habitat_type = serializers.CharField(
        source="habitat_type.code", read_only=True, allow_null=True, help_text="Habitat type code"
    )
    thing_id = serializers.CharField(source="sensorthings_thing_id", read_only=True)
    datastream_ids = serializers.DictField(
        source="sensorthings_datastream_ids",
        child=serializers.CharField(),
        read_only=True,
        help_text="FROST Datastream id by property: " + ", ".join(frost.OBSERVED_PROPERTIES),
    )
    foi_id = serializers.SerializerMethodField(help_text="FROST FeatureOfInterest id")

    class Meta:
        model = SensorStationLink
        fields = [
            "id",
            "code",
            "name",
            "lon",
            "lat",
            "habitat_type",
            "thing_id",
            "datastream_ids",
            "foi_id",
        ]
        read_only_fields = ["id", "code", "name"]

    def get_foi_id(self, station) -> str:
        return str(station.metadata_json[frost.FOI_KEY])


class SimulatorProjectSerializer(serializers.Serializer):
    id = serializers.UUIDField()
    time_zone = serializers.CharField(help_text="IANA time zone of the project's protocol")
    weather_lat = serializers.FloatField(help_text="Where simweather is worked out, WGS 84")
    weather_lon = serializers.FloatField(help_text="Where simweather is worked out, WGS 84")


class StationListSerializer(serializers.Serializer):
    project = SimulatorProjectSerializer()
    stations = SimulatorStationSerializer(many=True)


class StationListQuerySerializer(serializers.Serializer):
    project = serializers.UUIDField()


class StationValueSerializer(serializers.Serializer):
    """One observed property's newest value (T080)."""

    property = serializers.ChoiceField(choices=list(frost.OBSERVED_PROPERTIES))
    name = serializers.CharField(help_text="Name of the property, in English")
    unit = serializers.CharField(help_text="Unit symbol, e.g. °C")
    value = serializers.FloatField(allow_null=True, help_text="Null when there is no observation")
    phenomenon_time = serializers.DateTimeField(
        allow_null=True,
        help_text="Time the value refers to (UTC, ISO 8601); null when there is no observation",
    )


class StationLatestSerializer(serializers.Serializer):
    station_id = serializers.UUIDField()
    registered = serializers.BooleanField(help_text="Whether the station has its entities in FROST")
    values = StationValueSerializer(
        many=True, help_text="One row per observed property; empty when not registered"
    )
