import 'package:drift/drift.dart';

/// The server's last walk forecast of each transect (T117), kept so the card
/// shows it offline. Local only: it is never synced, so there are no
/// `SyncColumns` and no foreign keys.
@DataClassName('WalkForecastCacheRow')
class WalkForecastCache extends Table {
  TextColumn get transectId => text()();

  /// The answer of the walk-forecast endpoint as received, JSON.
  TextColumn get payloadJson => text()();

  /// When this phone got the answer.
  DateTimeColumn get fetchedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {transectId};

  @override
  String get tableName => 'walk_forecast_cache';
}
