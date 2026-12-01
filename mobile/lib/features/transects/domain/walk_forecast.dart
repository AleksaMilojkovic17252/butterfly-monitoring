import 'package:mobile/core/db/app_database.dart';
import 'package:mobile/core/validation/weather_check.dart';

/// One hour of the walk forecast (T117), as the server answers it.
class ForecastHour {
  const ForecastHour({
    required this.time,
    required this.temperatureC,
    required this.windMs,
    required this.windBeaufort,
    required this.cloudCoverPct,
    required this.precipitationMm,
    required this.daylight,
  });

  /// One row of the answer's `hours`.
  factory ForecastHour.fromJson(Map<String, dynamic> json) {
    return ForecastHour(
      // The server's times end in "Z", so this is a UTC time.
      time: DateTime.parse(json['time'] as String),
      // A whole number may arrive as an int, so it is read as a `num`.
      temperatureC: (json['temperature_c'] as num).toDouble(),
      windMs: (json['wind_ms'] as num).toDouble(),
      windBeaufort: json['wind_beaufort'] as int,
      cloudCoverPct: json['cloud_cover_pct'] as int,
      precipitationMm: (json['precipitation_mm'] as num).toDouble(),
      daylight: json['daylight'] as bool,
    );
  }

  /// The start of the hour, UTC.
  final DateTime time;
  final double temperatureC;
  final double windMs;

  /// [windMs] as a Beaufort force, worked out by the server.
  final int windBeaufort;
  final int cloudCoverPct;

  /// Millimetres in this hour.
  final double precipitationMm;

  /// Whether the sun is up at [time], worked out by the server.
  final bool daylight;
}

/// The walk forecast of a transect: real ECMWF model data (T117, D-130). It is
/// what `GET /api/v1/projects/<id>/walk-forecast` answered the last time, read
/// from this phone's cache.
class WalkForecast {
  const WalkForecast({
    required this.fetchedAt,
    this.runTime,
    this.reason,
    this.hours = const [],
  });

  /// The server's answer, which this phone got at [fetchedAt].
  factory WalkForecast.fromJson(
    Map<String, dynamic> json, {
    required DateTime fetchedAt,
  }) {
    // Null when there is no forecast for the project.
    final runTime = json['run_time'] as String?;
    final hours = (json['hours'] as List).cast<Map<String, dynamic>>();
    return WalkForecast(
      fetchedAt: fetchedAt,
      runTime: runTime == null ? null : DateTime.parse(runTime),
      reason: json['reason'] as String?,
      hours: [for (final hour in hours) ForecastHour.fromJson(hour)],
    );
  }

  /// When this phone got the answer.
  final DateTime fetchedAt;

  /// When the forecast run started, UTC; null without a forecast.
  final DateTime? runTime;

  /// Why there are no hours, or null when there are some.
  final String? reason;

  /// One per hour, oldest first, nights included.
  final List<ForecastHour> hours;

  /// The hours worth showing at [now]: those in daylight that have not started
  /// yet. An old cached answer has fewer of them, or none.
  List<ForecastHour> upcomingDaylight(DateTime now) => [
    for (final hour in hours)
      if (hour.daylight && !hour.time.isBefore(now)) hour,
  ];
}

/// The visit form's precipitation code (`precipitationValues`) for [mm] of
/// rain in an hour (D-130). The protocol check only tells `none` from the rest.
String precipitationFromMm(double mm) {
  if (mm <= 0.1) return 'none';
  if (mm <= 0.5) return 'drizzle';
  if (mm <= 2.5) return 'light_rain';
  return 'rain';
}

/// The protocol thresholds [hour] fails, as sentences (W06). An empty list
/// means the hour suits a walk.
List<String> failedFor(ProjectProtocol protocol, ForecastHour hour) {
  return failedWeatherThresholds(
    protocol: protocol,
    temperatureC: hour.temperatureC,
    windBeaufort: hour.windBeaufort,
    cloudCoverPct: hour.cloudCoverPct,
    precipitation: precipitationFromMm(hour.precipitationMm),
  );
}
