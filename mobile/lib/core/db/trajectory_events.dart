import 'package:drift/drift.dart';
import 'package:mobile/core/db/focal_follow_sessions.dart';
import 'package:mobile/core/db/sync_columns.dart';

/// Local copy of the server's `trajectory_event` table (T089): something a
/// followed butterfly did (landing, feeding, ...). The buttons of the follow
/// screen write them through `FocalFollowRepository` (T090); a resting event is
/// updated once more with its end.
///
/// Differences from the server:
/// - `lat`/`lon` instead of a geometry, both null for an event with no place;
/// - `sessionId` is `focal_follow_session` in the pull and in the push payload;
/// - `derived` is the server's: true for events it computed (T091). Those only
///   arrive by pull, and a pushed value is ignored.
class TrajectoryEvents extends Table with SyncColumns {
  TextColumn get id => text()();
  TextColumn get sessionId => text().references(FocalFollowSessions, #id)();

  /// `landing`, `feeding`, `resting`, `territorial`, `oviposition`,
  /// `road_crossing`, `habitat_change`, `lost_sight` or `other`.
  TextColumn get eventType => text()();
  DateTimeColumn get occurredAt => dateTime()();

  /// For events with a duration (resting, feeding).
  DateTimeColumn get endedAt => dateTime().nullable()();
  RealColumn get lat => real().nullable()();
  RealColumn get lon => real().nullable()();

  /// The plant record of the plant involved. No foreign key: pull may bring the
  /// event before the plant record.
  TextColumn get plantResourceId => text().nullable()();
  BoolColumn get derived => boolean().withDefault(const Constant(false))();
  TextColumn get notes => text().withDefault(const Constant(''))();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};

  @override
  List<String> get customConstraints => [
    "CHECK (event_type IN ('landing','feeding','resting','territorial',"
        "'oviposition','road_crossing','habitat_change','lost_sight','other'))",
  ];

  @override
  String get tableName => "trajectory_event";
}
