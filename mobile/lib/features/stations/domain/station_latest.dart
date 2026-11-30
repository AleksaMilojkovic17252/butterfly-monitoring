import 'package:mobile/features/stations/domain/station_properties.dart';

/// One property a sensor station measures, with its newest value (T080), as
/// `GET /api/v1/stations/{id}/latest` sends it or a live MQTT message brings it
/// (T115).
class StationReading {
  const StationReading({
    required this.property,
    required this.name,
    required this.unit,
    this.value,
    this.time,
  });

  /// The server's key of the property, for example `air_temperature`.
  final String property;

  /// The server's English name, for example "Air temperature".
  final String name;

  /// The unit symbol, for example "°C".
  final String unit;

  /// The newest value, or null when the station has none.
  final double? value;

  /// When [value] was measured (UTC), or null when there is no value.
  final DateTime? time;
}

/// The latest values of a station, or why there are none (T080). Made by
/// `StationRepository.latest` and [overlayLive]; nothing of it is stored on the
/// phone.
class StationLatest {
  /// The values the server sent.
  const StationLatest.values(this.readings) : message = null, canRetry = false;

  /// No values: [message] says why, and [canRetry] whether asking again can
  /// help.
  const StationLatest.unavailable(String this.message, {this.canRetry = true})
    : readings = const [];

  /// The sentence shown without a connection (the ticket's wording).
  static const offlineMessage = 'Latest values need a connection';

  /// One per measured property; empty when unavailable.
  final List<StationReading> readings;

  /// Why there are no values, or null when [readings] holds them.
  final String? message;

  /// Whether a Try again button makes sense. Only used with [message].
  final bool canRetry;

  /// True when the values are missing because there is no connection.
  bool get isOffline => message == offlineMessage;

  /// The time of the newest reading (UTC), or null when no reading has one.
  DateTime? get newestTime {
    DateTime? newest;
    for (final reading in readings) {
      final time = reading.time;
      if (time != null && (newest == null || time.isAfter(newest))) {
        newest = time;
      }
    }
    return newest;
  }
}

/// [latest], what `/latest` answered, with the newer of the [live] readings laid
/// over it (T115). Without live readings it is [latest] as it is. With some, the
/// result always holds values, one per known property, also when `/latest` has
/// not answered yet or could not.
StationLatest? overlayLive(
  StationLatest? latest,
  Map<String, StationReading> live,
) {
  if (live.isEmpty) return latest;
  final readings = {
    for (final reading in latest?.readings ?? const <StationReading>[])
      reading.property: reading,
  };
  for (final reading in live.values) {
    final time = readings[reading.property]?.time;
    if (time == null || reading.time!.isAfter(time)) {
      readings[reading.property] = reading;
    }
  }
  return StationLatest.values([
    for (final MapEntry(:key, :value) in stationProperties.entries)
      readings[key] ??
          StationReading(property: key, name: value.name, unit: value.unit),
  ]);
}
