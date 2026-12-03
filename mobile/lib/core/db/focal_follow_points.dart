import 'package:drift/drift.dart';
import 'package:mobile/core/db/focal_follow_sessions.dart';
import 'package:mobile/core/db/sync_columns.dart';

/// Local copy of the server's `focal_follow_point` table (T089): one position
/// of a followed butterfly. Points are only added, in `create_batch` pushes of
/// their session: `FocalFollowRepository.addPoints` (T090) writes the follow
/// recorder's buffer and each tap. They stay in the queue until the follow
/// ends (`SyncRepository.nextBatch`), so a tap can be undone.
///
/// Unlike track points (`survey_track_point`), pull brings these back, for the
/// whole project (D-133). That is why they have `deletedAt`: a pulled point can
/// arrive as deleted.
///
/// Differences from the server:
/// - `lat`/`lon` instead of a geometry; the payload sends them as a GeoJSON
///   Point;
/// - `sessionId` is `focal_follow_session` in the pull;
/// - decimals are `real`.
class FocalFollowPoints extends Table with SyncColumns {
  TextColumn get id => text()();
  TextColumn get sessionId => text().references(FocalFollowSessions, #id)();

  /// Two points of a session may have the same time; both are kept (D-133).
  DateTimeColumn get recordedAt => dateTime()();
  RealColumn get lat => real()();
  RealColumn get lon => real()();
  RealColumn get accuracyM => real().nullable()();

  /// `observer_gps` or `manual_estimate`.
  TextColumn get method => text()();

  /// Order of the point within its session.
  IntColumn get sequenceNumber => integer()();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};

  @override
  List<Set<Column>> get uniqueKeys => [
    {sessionId, sequenceNumber},
  ];

  @override
  List<String> get customConstraints => [
    "CHECK (method IN ('observer_gps','manual_estimate'))",
  ];

  @override
  String get tableName => "focal_follow_point";
}
