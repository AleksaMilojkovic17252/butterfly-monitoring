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


class CurrentWeatherQuerySerializer(serializers.Serializer):
    transect = serializers.UUIDField()
    time = serializers.DateTimeField(required=False)

    def validate_time(self, value):
        # At the ends of the datetime range, taking the window off the time overflows.
        if not 1900 <= value.year <= 2100:
            raise serializers.ValidationError("Use a year from 1900 to 2100.")
        return value


class WeatherStationSerializer(serializers.Serializer):
    id = serializers.UUIDField()
    code = serializers.CharField()
    name = serializers.CharField()


class WeatherWindowSerializer(serializers.Serializer):
    start = serializers.DateTimeField()
    end = serializers.DateTimeField()


class CurrentWeatherSerializer(serializers.Serializer):
    """The weather at a transect for the app's auto-fill (T085), as
    `weather_now.current_weather` builds it. Any value may be null."""

    temperature_c = serializers.FloatField(allow_null=True, help_text="Air temperature, °C")
    wind_ms = serializers.FloatField(allow_null=True, help_text="Wind speed, m/s")
    wind_beaufort = serializers.IntegerField(
        allow_null=True, help_text="Wind force from `wind_ms`, Beaufort 0-12"
    )
    cloud_cover_pct_estimate = serializers.IntegerField(
        allow_null=True,
        help_text="Cloud cover in %, in steps of 10, estimated from solar radiation; null with "
        "the sun below 10°",
    )
    # Not a ChoiceField: the OpenAPI schema already has enums for other fields named `source`.
    source = serializers.CharField(
        allow_null=True,
        help_text="The EDR collection asked, `weather-stations` or `weather-grid`; null when "
        "none covers the transect",
    )
    station = WeatherStationSerializer(allow_null=True, help_text="Null without a station")
    selection = serializers.ChoiceField(
        choices=["linked-habitat", "linked-nearest", "nearest-5km"],
        allow_null=True,
        help_text="How the station was chosen (T081)",
    )
    window = WeatherWindowSerializer(help_text="The 30 minutes before the asked time")
    query_url = serializers.CharField(
        allow_null=True,
        help_text="The EDR query behind the values (internal address). The grid's covers the "
        "whole hours around the window.",
    )
    simulated = serializers.BooleanField(help_text="Always true: the sensors are simulated")
    reason = serializers.CharField(
        allow_null=True, help_text="Why there are no values; null when there are some"
    )


class WalkForecastQuerySerializer(serializers.Serializer):
    transect = serializers.UUIDField()


class ForecastPointSerializer(serializers.Serializer):
    lon = serializers.FloatField(help_text="WGS 84")
    lat = serializers.FloatField(help_text="WGS 84")


class ForecastHourSerializer(serializers.Serializer):
    time = serializers.DateTimeField(help_text="The whole hour (UTC)")
    temperature_c = serializers.FloatField(help_text="Air temperature at 2 m, °C")
    wind_ms = serializers.FloatField(help_text="Wind speed at 10 m, m/s")
    wind_beaufort = serializers.IntegerField(
        help_text="Wind force from the wind speed, Beaufort 0-12"
    )
    cloud_cover_pct = serializers.IntegerField(help_text="Total cloud cover, %")
    precipitation_mm = serializers.FloatField(
        help_text="Precipitation in the hour, mm: its share of the 3-hour forecast step, rounded "
        "up to 0.01"
    )
    daylight = serializers.BooleanField(help_text="Whether the sun is up at the hour")


class WalkForecastSerializer(serializers.Serializer):
    """The walk forecast of a transect (T117), as `walk_forecast.for_transect` builds it."""

    run_time = serializers.DateTimeField(
        allow_null=True, help_text="Start of the forecast run (UTC); null without a forecast"
    )
    fetched_at = serializers.DateTimeField(
        allow_null=True, help_text="When the server downloaded the run (UTC)"
    )
    point = ForecastPointSerializer(help_text="The transect's midpoint")
    cell = ForecastPointSerializer(
        allow_null=True, help_text="The centre of the forecast grid cell the values come from"
    )
    source = serializers.CharField(help_text="Where the values come from")
    attribution = serializers.CharField(help_text="The attribution to show with the values")
    real_data = serializers.BooleanField(help_text="Always true: real model data, not simulated")
    query_url = serializers.CharField(
        allow_null=True, help_text="The EDR query behind the values (internal address)"
    )
    reason = serializers.CharField(
        allow_null=True, help_text="Why there are no hours; null when there are some"
    )
    hours = ForecastHourSerializer(many=True)
