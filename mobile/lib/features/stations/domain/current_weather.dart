/// The weather at a transect right now, as `GET /api/v1/weather/current`
/// answers it (T085), or why there is none. Made by
/// `StationRepository.currentWeather`; nothing of it is stored on the phone but
/// what a visit form takes over. Every value is simulated.
class CurrentWeather {
  const CurrentWeather({
    this.temperatureC,
    this.windMs,
    this.windBeaufort,
    this.cloudCoverPctEstimate,
    this.source,
    this.stationCode,
    this.stationName,
    this.reason,
    this.queryUrl,
  });

  /// No values: [reason] says why.
  const CurrentWeather.unavailable(String message) : this(reason: message);

  /// The server's reply. Any value may be null.
  factory CurrentWeather.fromJson(Map<String, dynamic> json) {
    // Null when no station covers the transect.
    final station = json['station'] as Map<String, dynamic>?;
    return CurrentWeather(
      // A whole number may arrive as an int, so it is read as a `num`.
      temperatureC: (json['temperature_c'] as num?)?.toDouble(),
      windMs: (json['wind_ms'] as num?)?.toDouble(),
      windBeaufort: json['wind_beaufort'] as int?,
      cloudCoverPctEstimate: json['cloud_cover_pct_estimate'] as int?,
      source: json['source'] as String?,
      stationCode: station?['code'] as String?,
      stationName: station?['name'] as String?,
      reason: json['reason'] as String?,
      queryUrl: json['query_url'] as String?,
    );
  }

  final double? temperatureC;
  final double? windMs;

  /// [windMs] as a Beaufort force, worked out by the server.
  final int? windBeaufort;

  /// Estimated from the station's solar radiation, in steps of 10 %. Null when
  /// the sun is too low.
  final int? cloudCoverPctEstimate;

  /// The server's collection the values come from: `weather-stations` or
  /// `weather-grid`.
  final String? source;

  /// The station's code and name; null when the values come from the grid.
  final String? stationCode;
  final String? stationName;

  /// Why there are no values, or null when there are some.
  final String? reason;

  /// The query behind the values, as the server sent it to its weather server.
  final String? queryUrl;

  /// Whether there is anything to put into a form.
  bool get hasValues =>
      temperatureC != null ||
      windBeaufort != null ||
      cloudCoverPctEstimate != null;
}
