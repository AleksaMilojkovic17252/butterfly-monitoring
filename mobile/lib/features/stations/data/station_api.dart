import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mobile/core/http/dio_provider.dart';
import 'package:mobile/features/stations/domain/current_weather.dart';
import 'package:mobile/features/stations/domain/station_latest.dart';

/// The server's answer to [StationApi.latest].
class StationLatestReply {
  StationLatestReply({required this.registered, required this.readings});

  /// False when the station has nothing on the sensor server yet; [readings]
  /// is then empty.
  final bool registered;

  /// One per measured property.
  final List<StationReading> readings;
}

/// The station endpoint the phone calls (T080) and the weather endpoint (T085).
/// It only builds the requests and maps the replies; the caller decides what a
/// failure means, so a [DioException] is not caught here.
class StationApi {
  StationApi(this._dio);
  final Dio _dio;

  /// Somebody is looking at a spinner, so these requests give up sooner than
  /// others. The server itself waits 5 s for each server behind it.
  Options get _shortWait => Options(
    sendTimeout: const Duration(seconds: 12),
    receiveTimeout: const Duration(seconds: 12),
  );

  /// `GET /api/v1/stations/<id>/latest`: the server asks the sensor server for
  /// the newest values while the phone waits.
  Future<StationLatestReply> latest(String stationId) async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/api/v1/stations/$stationId/latest',
      options: _shortWait,
    );
    final body = response.data!;
    final rows = (body['values'] as List).cast<Map<String, dynamic>>();
    return StationLatestReply(
      registered: body['registered'] as bool,
      readings: [for (final row in rows) _reading(row)],
    );
  }

  /// `GET /api/v1/weather/current?transect=<id>`: the weather at the transect
  /// right now (T085). The server picks the station and asks for its values
  /// while the phone waits.
  Future<CurrentWeather> currentWeather(String transectId) async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/api/v1/weather/current',
      queryParameters: {'transect': transectId},
      options: _shortWait,
    );
    return CurrentWeather.fromJson(response.data!);
  }

  /// One row of the reply's `values`.
  static StationReading _reading(Map<String, dynamic> json) {
    final time = json['phenomenon_time'] as String?;
    return StationReading(
      property: json['property'] as String,
      name: json['name'] as String,
      unit: json['unit'] as String,
      // A whole number may arrive as an int, so it is read as a `num`.
      value: (json['value'] as num?)?.toDouble(),
      // The server's times end in "Z", so this is a UTC time.
      time: time == null ? null : DateTime.parse(time),
    );
  }
}

/// The [StationApi] on the shared [Dio].
final stationApiProvider = Provider<StationApi>(
  (ref) => StationApi(ref.watch(dioProvider)),
);
