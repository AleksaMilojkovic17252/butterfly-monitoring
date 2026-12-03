import 'package:drift/drift.dart';
import 'package:mobile/core/db/projects.dart';
import 'package:mobile/core/db/sync_columns.dart';

/// Local copy of the server's `focal_follow_session` table (T089): one
/// butterfly followed for a few minutes. Its positions are in
/// `focal_follow_point` and what it did in `trajectory_event`. Pull brings back
/// every member's follows of the project; the phone's own are written by
/// `FocalFollowRepository` (T090), created at their first position and open
/// until `endedAt` is set.
///
/// Differences from the server:
/// - `createdById` is the server's `recorded_by`, the user who made the follow;
///   there is no separate `recordedById`. The screens compare it with the
///   signed-in user to tell their follows from other members' (D-133);
/// - no `updatedBy`.
class FocalFollowSessions extends Table with SyncColumns {
  TextColumn get id => text()();
  TextColumn get projectId => text().references(Projects, #id)();

  /// The visit during which it happened; null for a follow off a visit.
  TextColumn get surveyVisitId => text().nullable()();

  /// The butterfly observation (source `focal_follow`) made when the follow
  /// started. Same taxon and visit; the server checks it.
  TextColumn get observationId => text()();
  TextColumn get taxonId => text()();
  TextColumn get individualLabel => text().withDefault(const Constant(''))();
  DateTimeColumn get startedAt => dateTime()();
  DateTimeColumn get endedAt => dateTime().nullable()();

  /// `observer_gps`, `manual_estimate` or `mixed`.
  TextColumn get positionMethod => text()();

  /// The follow ended because the butterfly was lost from sight.
  BoolColumn get lostSight => boolean().withDefault(const Constant(false))();
  TextColumn get notes => text().withDefault(const Constant(''))();
  DateTimeColumn get createdAt => dateTime()();

  /// Who made the follow. Its points and events have no creator of their own:
  /// they belong to the follow.
  TextColumn get createdById => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};

  @override
  List<String> get customConstraints => [
    "CHECK (position_method IN ('observer_gps','manual_estimate','mixed'))",
  ];

  /// Same as the entity type, so the pull applier, the tombstone SQL and
  /// `SyncRepository` find the table by it.
  @override
  String get tableName => "focal_follow_session";
}
