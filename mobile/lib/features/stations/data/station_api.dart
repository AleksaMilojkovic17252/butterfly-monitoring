import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mobile/core/http/dio_provider.dart';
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

/// The station endpoint the phone calls (T080). It only builds the request and
/// maps the reply; the caller decides what a failure means, so a
/// [DioException] is not caught here.
class StationApi {
  StationApi(this._dio);
  final Dio _dio;

  /// `GET /api/v1/stations/<id>/latest`: the server asks the sensor server for
  /// the newest values while the phone waits.
  Future<StationLatestReply> latest(String stationId) async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/api/v1/stations/$stationId/latest',
      options: Options(
        // Somebody is looking at a spinner, so this gives up sooner than other
        // requests. The server itself waits 5 s for the sensor server.
        sendTimeout: const Duration(seconds: 12),
        receiveTimeout: const Duration(seconds: 12),
      ),
    );
    final body = response.data!;
    final rows = (body['values'] as List).cast<Map<String, dynamic>>();
    return StationLatestReply(
      registered: body['registered'] as bool,
      readings: [for (final row in rows) _reading(row)],
    );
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
