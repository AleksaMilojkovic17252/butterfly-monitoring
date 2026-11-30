import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dio/dio.dart';
import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mobile/core/db/app_database.dart';
import 'package:mobile/features/stations/data/station_api.dart';
import 'package:mobile/features/stations/domain/station_latest.dart';

/// Sensor stations (T080): the rows pull wrote to this phone, read-only, and
/// their latest values, which are only asked from the server.
class StationRepository {
  StationRepository(this._db, this._api);
  final AppDatabase _db;
  final StationApi _api;

  /// For a failure that has no better sentence.
  static const _failedMessage = 'Could not load the latest values.';

  /// The project's live stations by code, inactive ones included (the map
  /// shows those greyed out).
  Stream<List<SensorStationLink>> watchProjectStations(String projectId) {
    final query = _db.select(_db.sensorStationLinks)
      ..where((s) => s.projectId.equals(projectId) & s.deletedAt.isNull())
      ..orderBy([(s) => OrderingTerm.asc(s.code)]);
    return query.watch();
  }

  /// The station [stationId], or null when it is not on this phone or deleted.
  Stream<SensorStationLink?> watchStation(String stationId) {
    final query = _db.select(_db.sensorStationLinks)
      ..where((s) => s.id.equals(stationId) & s.deletedAt.isNull());
    return query.watchSingleOrNull();
  }

  /// The newest values of the station [stationId] from the server.
  ///
  /// Never throws: every failure becomes a [StationLatest.unavailable] with a
  /// sentence, because a provider that throws is retried by Riverpod (as in
  /// `PhotoRepository.preview`).
  Future<StationLatest> latest(String stationId) async {
    try {
      // With no network at all, say so at once instead of after a timeout.
      final connections = await Connectivity().checkConnectivity();
      if (connections.every((c) => c == ConnectivityResult.none)) {
        return const StationLatest.unavailable(StationLatest.offlineMessage);
      }
      final reply = await _api.latest(stationId);
      if (!reply.registered) {
        return const StationLatest.unavailable(
          'This station has no values yet.',
          canRetry: false,
        );
      }
      return StationLatest.values(reply.readings);
    } on DioException catch (e) {
      return _unavailable(e);
    } catch (e) {
      // Something unexpected, for example an answer that is not the server's.
      debugPrint('Could not read the latest values: $e');
      return const StationLatest.unavailable(_failedMessage);
    }
  }

  /// What a failed request means for the person looking at the station.
  StationLatest _unavailable(DioException e) {
    // The server could not be reached, or did not answer in time.
    const noConnection = {
      DioExceptionType.connectionError,
      DioExceptionType.connectionTimeout,
      DioExceptionType.sendTimeout,
      DioExceptionType.receiveTimeout,
    };
    if (noConnection.contains(e.type)) {
      return const StationLatest.unavailable(StationLatest.offlineMessage);
    }
    final status = e.response?.statusCode;
    return switch (status) {
      // The server is fine, the sensor server behind it is not.
      503 => const StationLatest.unavailable(
        'The sensor server is not answering. Try again later.',
      ),
      404 => const StationLatest.unavailable(
        'This station is no longer on the server.',
        canRetry: false,
      ),
      null => const StationLatest.unavailable(_failedMessage),
      _ => StationLatest.unavailable(
        'Could not load the latest values (server answered $status).',
      ),
    };
  }
}

/// The [StationRepository] on the local database and the server.
final stationRepositoryProvider = Provider<StationRepository>(
  (ref) => StationRepository(
    ref.watch(appDatabaseProvider),
    ref.watch(stationApiProvider),
  ),
);

/// The project's stations, live from the local database.
/// `autoDispose`: the query stops when the map closes.
final projectStationsProvider = StreamProvider.autoDispose
    .family<List<SensorStationLink>, String>(
      (ref, projectId) =>
          ref.watch(stationRepositoryProvider).watchProjectStations(projectId),
    );

/// One station, live from the local database. `autoDispose`: the query stops
/// when nothing follows the station any more.
final stationProvider = StreamProvider.autoDispose
    .family<SensorStationLink?, String>(
      (ref, stationId) =>
          ref.watch(stationRepositoryProvider).watchStation(stationId),
    );

/// The latest values of one station. `autoDispose`: they are asked again each
/// time a station is opened. The refresh button invalidates the provider, and
/// so does `LiveStationController` when its MQTT connection opens or is lost
/// (T115); live values are laid over this answer.
final stationLatestProvider = FutureProvider.autoDispose
    .family<StationLatest, String>(
      (ref, stationId) =>
          ref.watch(stationRepositoryProvider).latest(stationId),
    );
