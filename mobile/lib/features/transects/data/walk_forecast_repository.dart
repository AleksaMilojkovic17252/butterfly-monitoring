import 'dart:convert';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dio/dio.dart';
import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mobile/core/db/app_database.dart';
import 'package:mobile/core/http/online_provider.dart';
import 'package:mobile/features/transects/data/walk_forecast_api.dart';
import 'package:mobile/features/transects/domain/walk_forecast.dart';

/// The walk forecast of a transect (T117): asked from the server, kept in the
/// local `walk_forecast_cache` table and read from there, so the card also
/// works offline.
class WalkForecastRepository {
  WalkForecastRepository(this._db, this._api);
  final AppDatabase _db;
  final WalkForecastApi _api;

  /// The card asks again by itself when the cached answer is older than this.
  static const staleAfter = Duration(minutes: 30);

  static const _offlineMessage = 'The forecast needs a connection';

  /// For a failure that has no better sentence.
  static const _failedMessage = 'Could not load the forecast.';

  /// The failures that mean the server could not be reached, or did not answer
  /// in time.
  static const _noConnection = {
    DioExceptionType.connectionError,
    DioExceptionType.connectionTimeout,
    DioExceptionType.sendTimeout,
    DioExceptionType.receiveTimeout,
  };

  /// The cached answer for the transect, live; null before the first fetch.
  Stream<WalkForecastCacheRow?> watchCached(String transectId) =>
      _cached(transectId).watchSingleOrNull();

  /// Asks the server and keeps its answer, replacing the one before. An answer
  /// that only gives a reason is kept too, so the card shows the reason.
  ///
  /// Never throws: returns null when it worked, else a sentence saying why it
  /// did not. The cache is then left as it was.
  Future<String?> refresh(String projectId, String transectId) async {
    try {
      if (await _hasNoNetwork()) return _offlineMessage;
      final answer = await _api.fetch(projectId, transectId);
      final now = DateTime.now().toUtc();
      // Throws on an answer the card could not read, so it is not kept.
      WalkForecast.fromJson(
        jsonDecode(answer) as Map<String, dynamic>,
        fetchedAt: now,
      );
      await _db
          .into(_db.walkForecastCache)
          .insertOnConflictUpdate(
            WalkForecastCacheCompanion.insert(
              transectId: transectId,
              payloadJson: answer,
              fetchedAt: now,
            ),
          );
      return null;
    } on DioException catch (e) {
      return _failure(e);
    } catch (e) {
      // Something unexpected, for example an answer that is not the server's.
      debugPrint('Could not read the walk forecast: $e');
      return _failedMessage;
    }
  }

  /// [refresh], but only when there is no cached answer or it is older than
  /// [staleAfter]. A failure is not reported: the card keeps what it has.
  Future<void> refreshIfStale(String projectId, String transectId) async {
    final row = await _cached(transectId).getSingleOrNull();
    if (row != null && DateTime.now().difference(row.fetchedAt) < staleAfter) {
      return;
    }
    await refresh(projectId, transectId);
  }

  /// The query for the transect's cache row.
  SimpleSelectStatement<$WalkForecastCacheTable, WalkForecastCacheRow> _cached(
    String transectId,
  ) =>
      _db.select(_db.walkForecastCache)
        ..where((c) => c.transectId.equals(transectId));

  /// True when the phone has no network at all.
  Future<bool> _hasNoNetwork() async {
    final connections = await Connectivity().checkConnectivity();
    return connections.every((c) => c == ConnectivityResult.none);
  }

  /// What a failed request means for the person looking at the card.
  String _failure(DioException e) {
    if (_noConnection.contains(e.type)) return _offlineMessage;
    return switch (e.response?.statusCode) {
      // The server is fine, the weather server behind it is not.
      503 => 'Weather server is not answering',
      404 => 'Transect not found',
      null => _failedMessage,
      final status => 'Server answered $status',
    };
  }
}

/// The [WalkForecastRepository] on the local database and the server.
final walkForecastRepositoryProvider = Provider<WalkForecastRepository>(
  (ref) => WalkForecastRepository(
    ref.watch(appDatabaseProvider),
    ref.watch(walkForecastApiProvider),
  ),
);

/// The cached walk forecast of one transect, live; null before the first fetch.
/// `autoDispose`: the query stops when the card is gone.
final walkForecastCacheProvider = StreamProvider.autoDispose
    .family<WalkForecast?, String>((ref, transectId) {
      final rows = ref
          .watch(walkForecastRepositoryProvider)
          .watchCached(transectId);
      return rows.map(
        (row) => row == null
            ? null
            : WalkForecast.fromJson(
                jsonDecode(row.payloadJson) as Map<String, dynamic>,
                fetchedAt: row.fetchedAt,
              ),
      );
    });

/// Asks for a new forecast by itself while a card watches it: when the card
/// first appears, and again if the network comes back, but only if the cached
/// answer is old (`refreshIfStale`).
final walkForecastAutoRefreshProvider = FutureProvider.autoDispose
    .family<void, ({String projectId, String transectId})>((ref, key) async {
      // Read before the `await`: the card may be gone after it.
      final repository = ref.watch(walkForecastRepositoryProvider);
      if (!await ref.watch(onlineProvider.future)) return;
      await repository.refreshIfStale(key.projectId, key.transectId);
    });
