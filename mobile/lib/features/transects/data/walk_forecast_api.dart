import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mobile/core/http/dio_provider.dart';

/// The walk-forecast endpoint (T117). It only makes the request; the caller
/// decides what a failure means, so a [DioException] is not caught here.
class WalkForecastApi {
  WalkForecastApi(this._dio);
  final Dio _dio;

  /// `GET /api/v1/projects/<id>/walk-forecast?transect=<id>`: the next 48
  /// hours at the transect. Returns the answer's JSON text as received, which
  /// is what the phone keeps.
  Future<String> fetch(String projectId, String transectId) async {
    final response = await _dio.get<String>(
      '/api/v1/projects/$projectId/walk-forecast',
      queryParameters: {'transect': transectId},
      options: Options(
        // Text, not a decoded map.
        responseType: ResponseType.plain,
        // Somebody may be waiting, so give up sooner than other requests.
        sendTimeout: const Duration(seconds: 12),
        receiveTimeout: const Duration(seconds: 12),
      ),
    );
    return response.data!;
  }
}

/// The [WalkForecastApi] on the shared [Dio].
final walkForecastApiProvider = Provider<WalkForecastApi>(
  (ref) => WalkForecastApi(ref.watch(dioProvider)),
);
