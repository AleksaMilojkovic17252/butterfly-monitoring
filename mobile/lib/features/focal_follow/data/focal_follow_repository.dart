import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mobile/core/db/app_database.dart';
import 'package:mobile/core/sync/sync_repository.dart';
import 'package:mobile/features/auth/domain/auth_controller.dart';
import 'package:mobile/features/auth/domain/auth_state.dart';
import 'package:mobile/features/focal_follow/data/phone_follows.dart';
import 'package:mobile/features/focal_follow/domain/follow_event_types.dart';
import 'package:mobile/features/focal_follow/domain/follow_stats.dart';
import 'package:mobile/features/focal_follow/domain/follow_track.dart';
import 'package:mobile/features/observations/data/observation_repository.dart';
import 'package:mobile/features/projects/domain/project_closed.dart';
import 'package:mobile/features/visits/data/visit_repository.dart';
import 'package:mobile/features/visits/domain/visit_status.dart';
import 'package:uuid/uuid.dart';

/// One position of a followed butterfly waiting to be stored, with the number
/// it will be stored under. [accuracyM] is null for a tap.
class NewFollowPoint {
  const NewFollowPoint({
    required this.recordedAt,
    required this.lat,
    required this.lon,
    required this.method,
    required this.accuracyM,
    required this.sequenceNumber,
  });
  final DateTime recordedAt;
  final double lat;
  final double lon;

  /// `observer_gps` or `manual_estimate`.
  final String method;
  final double? accuracyM;
  final int sequenceNumber;
}

/// When and where an event happens: a time and the follow's newest position
/// then ([lat] and [lon] are null when it has none).
class FollowMoment {
  const FollowMoment({required this.at, this.lat, this.lon});
  final DateTime at;
  final double? lat;
  final double? lon;
}

/// The focal follows on this phone (T090): the code that records
/// `focal_follow_session`, `focal_follow_point` and `trajectory_event`. Every
/// write is queued for push through [SyncRepository]. The rows are otherwise
/// written only by pull and the sync cleanup, by `ObservationRepository` when
/// the follow's observation is deleted or changes species, and by
/// `VisitRepository.cancelInClosedProject`.
///
/// The user's open follow is their session with no `endedAt` that this phone
/// is recording ([PhoneFollows]). The database row is the truth, so an app that
/// was killed picks the follow up again.
///
/// Deleting a follow goes through its observation (`ObservationRepository.undo`).
class FocalFollowRepository {
  FocalFollowRepository(
    this._db,
    this._sync,
    this._observations,
    this._phoneFollows,
  );
  final AppDatabase _db;
  final SyncRepository _sync;
  final ObservationRepository _observations;
  final PhoneFollows _phoneFollows;

  static const _sessionType = 'focal_follow_session';
  static const _pointType = 'focal_follow_point';
  static const _eventType = 'trajectory_event';

  // --- Reads ---------------------------------------------------------------

  /// The follow [userId] is doing now on this phone, or null. Live. Filtered by
  /// user because pull brings back every member's follows. The ids of the
  /// phone's follows are read when the stream is made: [openFollowProvider]
  /// makes a new one when they change.
  Stream<FocalFollowSession?> watchOpen(String userId) {
    final query = _openQuery(userId)..limit(1);
    return query.watchSingleOrNull();
  }

  /// [watchOpen] once, as it is now.
  Future<FocalFollowSession?> openNow(String userId) {
    final query = _openQuery(userId)..limit(1);
    return query.getSingleOrNull();
  }

  /// Whether this phone is recording follow [sessionId].
  bool startedHere(String sessionId) => _phoneFollows.ids.contains(sessionId);

  /// Drops follow [sessionId] from the phone's list once it has ended or been
  /// deleted. Does nothing while it still runs. Call it after the transaction
  /// that ended the follow: a rolled back end must keep the id.
  Future<void> forgetIfEnded(String sessionId) async {
    if (await isRunning(sessionId)) return;
    await _phoneFollows.remove(sessionId);
  }

  SimpleSelectStatement<$FocalFollowSessionsTable, FocalFollowSession>
  _openQuery(String userId) {
    return _db.select(_db.focalFollowSessions)
      ..where(
        (s) =>
            s.createdById.equals(userId) &
            s.id.isIn(_phoneFollows.ids) &
            s.endedAt.isNull() &
            s.deletedAt.isNull(),
      )
      ..orderBy([(s) => OrderingTerm.desc(s.startedAt)]);
  }

  /// One follow, or null when it is not on this phone or was deleted. Live.
  Stream<FocalFollowSession?> watchFollow(String id) {
    final query = _db.select(_db.focalFollowSessions)
      ..where((s) => s.id.equals(id) & s.deletedAt.isNull());
    return query.watchSingleOrNull();
  }

  /// The stored positions of a follow in recorded order. Live. Positions still
  /// in the recorder's buffer are not in it yet.
  Stream<List<FocalFollowPoint>> watchPoints(String sessionId) =>
      _pointsQuery(sessionId).watch();

  SimpleSelectStatement<$FocalFollowPointsTable, FocalFollowPoint> _pointsQuery(
    String sessionId,
  ) {
    return _db.select(_db.focalFollowPoints)
      ..where((p) => p.sessionId.equals(sessionId) & p.deletedAt.isNull())
      ..orderBy([(p) => OrderingTerm.asc(p.sequenceNumber)]);
  }

  /// The events of a follow by time. Live.
  Stream<List<TrajectoryEvent>> watchEvents(String sessionId) {
    final query = _db.select(_db.trajectoryEvents)
      ..where((e) => e.sessionId.equals(sessionId) & e.deletedAt.isNull())
      ..orderBy([(e) => OrderingTerm.asc(e.occurredAt)]);
    return query.watch();
  }

  /// The ended follows of a project, every member's (pull brings them all),
  /// newest first. A running follow is left out. Live.
  Stream<List<FocalFollowSession>> watchEndedFollows(String projectId) {
    final query = _db.select(_db.focalFollowSessions)
      ..where(
        (s) =>
            s.projectId.equals(projectId) &
            s.endedAt.isNotNull() &
            s.deletedAt.isNull(),
      )
      ..orderBy([(s) => OrderingTerm.desc(s.startedAt)]);
    return query.watch();
  }

  /// The stored positions of several follows at once, in recorded order. Live.
  Stream<List<FocalFollowPoint>> watchPointsOf(List<String> sessionIds) {
    final query = _db.select(_db.focalFollowPoints)
      ..where((p) => p.sessionId.isIn(sessionIds) & p.deletedAt.isNull())
      ..orderBy([(p) => OrderingTerm.asc(p.sequenceNumber)]);
    return query.watch();
  }

  /// The number the follow's next position gets: one more than the highest
  /// stored, or 1 for the first.
  Future<int> nextSequenceNumber(String sessionId) async {
    final highest = _db.focalFollowPoints.sequenceNumber.max();
    final query = _db.selectOnly(_db.focalFollowPoints)
      ..addColumns([highest])
      ..where(_db.focalFollowPoints.sessionId.equals(sessionId));
    final row = await query.getSingle();
    return (row.read(highest) ?? 0) + 1;
  }

  /// When the follow's newest stored position was recorded (UTC), or null.
  Future<DateTime?> lastRecordedAt(String sessionId) async {
    final newest = _db.focalFollowPoints.recordedAt.max();
    final query = _db.selectOnly(_db.focalFollowPoints)
      ..addColumns([newest])
      ..where(_db.focalFollowPoints.sessionId.equals(sessionId));
    final row = await query.getSingle();
    return row.read(newest)?.toUtc();
  }

  /// Now, at the follow's newest stored position. Taken before a dialog or a
  /// sheet, so an event keeps the time and place of the button press.
  Future<FollowMoment> momentNow(String sessionId) async {
    final query = _db.select(_db.focalFollowPoints)
      ..where((p) => p.sessionId.equals(sessionId) & p.deletedAt.isNull())
      ..orderBy([(p) => OrderingTerm.desc(p.sequenceNumber)])
      ..limit(1);
    final latest = await query.getSingleOrNull();
    return FollowMoment(
      at: DateTime.now().toUtc(),
      lat: latest?.lat,
      lon: latest?.lon,
    );
  }

  /// Whether the follow is still going: on this phone, not ended or deleted.
  Future<bool> isRunning(String sessionId) async {
    final session = await _row(sessionId);
    return session != null &&
        session.endedAt == null &&
        session.deletedAt == null;
  }

  // --- Writes --------------------------------------------------------------

  /// Starts a follow at its first position and returns the session id: the
  /// `focal_follow` observation and the session, in one transaction.
  /// [startedAt] is the time of that position; storing the position itself is
  /// the caller's next step ([addPoints]).
  ///
  /// Throws a [StateError] when [userId] already has an open follow, or when
  /// the observation cannot be saved (the visit is no longer in progress, a
  /// rule refuses it).
  Future<String> start({
    required String projectId,
    required SurveyVisit? visit,
    required String taxonId,
    required String individualLabel,
    required String positionMethod,
    required double lat,
    required double lon,
    required double? accuracyM,
    required DateTime startedAt,
    required String userId,
  }) async {
    final id = const Uuid().v4();
    // Before the write: a follow must never exist that this phone does not
    // know as its own. A refused start leaves an unused id behind.
    await _phoneFollows.add(id);
    return _db.transaction(() async {
      final open = await _openQuery(userId).get();
      if (open.isNotEmpty) {
        throw StateError('A focal follow is already in progress.');
      }
      final observationId = await _observations.createFocalFollow(
        projectId: projectId,
        visit: visit,
        taxonId: taxonId,
        lat: lat,
        lon: lon,
        accuracyM: accuracyM,
        observedAt: startedAt,
        recordedById: userId,
      );
      final now = DateTime.now().toUtc();
      final label = individualLabel.trim();
      await _sync.write(
        projectId: projectId,
        entityType: _sessionType,
        entityId: id,
        operation: SyncOperation.create,
        payload: {
          'project': projectId,
          'survey_visit': visit?.id,
          'observation': observationId,
          'taxon': taxonId,
          'individual_label': label,
          'started_at': startedAt.toIso8601String(),
          'ended_at': null,
          'position_method': positionMethod,
          'lost_sight': false,
          'notes': '',
          'created_at': now.toIso8601String(),
        },
        writeRow: () => _db
            .into(_db.focalFollowSessions)
            .insert(
              FocalFollowSessionsCompanion.insert(
                id: id,
                projectId: projectId,
                surveyVisitId: Value(visit?.id),
                observationId: observationId,
                taxonId: taxonId,
                individualLabel: Value(label),
                startedAt: startedAt,
                positionMethod: positionMethod,
                createdAt: now,
                createdById: Value(userId),
              ),
            ),
      );
      return id;
    });
  }

  /// Stores [points] of a follow and queues them as a batch. Does nothing when
  /// the follow is gone or deleted (the points would be orphans), has ended
  /// (Stop and Finish write the recorder's buffer first; what is left over
  /// when something else ended it, like a cancel in a closed project, must not
  /// be queued again), or when its visit is locked (the server would refuse
  /// them).
  Future<void> addPoints(String sessionId, List<NewFollowPoint> points) {
    return _db.transaction(() async {
      if (points.isEmpty) return;
      final session = await _row(sessionId);
      if (session == null || session.deletedAt != null) return;
      if (session.endedAt != null) return;
      if (await _isLocked(session)) return;

      final now = DateTime.now().toUtc();
      final ids = [for (final _ in points) const Uuid().v4()];
      await _sync.writeBatch(
        projectId: session.projectId,
        entityType: _pointType,
        parentId: sessionId,
        rows: [
          for (final (i, p) in points.indexed)
            {
              'id': ids[i],
              'recorded_at': p.recordedAt.toIso8601String(),
              'geometry': _pointGeometry(p.lat, p.lon),
              'method': p.method,
              'sequence_number': p.sequenceNumber,
              'accuracy_m': p.accuracyM,
              'created_at': now.toIso8601String(),
            },
        ],
        writeRows: () => _db.batch((batch) {
          batch.insertAll(_db.focalFollowPoints, [
            for (final (i, p) in points.indexed)
              FocalFollowPointsCompanion.insert(
                id: ids[i],
                sessionId: sessionId,
                recordedAt: p.recordedAt,
                lat: p.lat,
                lon: p.lon,
                accuracyM: Value(p.accuracyM),
                method: p.method,
                sequenceNumber: p.sequenceNumber,
                createdAt: now,
              ),
          ]);
        }),
      );
    });
  }

  /// Keeps the mode the observer switched to, so a follow resumed after the
  /// app was killed carries on in it. [stop] has the last word.
  Future<void> setPositionMethod(String sessionId, String method) {
    return _db.transaction(() async {
      final session = await _writable(sessionId);
      if (session.positionMethod == method) return;
      await _updateSession(session, {
        'position_method': method,
      }, FocalFollowSessionsCompanion(positionMethod: Value(method)));
    });
  }

  /// Records an event of [type] at [moment]. It has no end; a resting event
  /// gets one from [endRest] or [stop].
  Future<void> addEvent(
    String sessionId,
    String type,
    FollowMoment moment, {
    String? plantResourceId,
  }) {
    return _db.transaction(() async {
      final session = await _writable(sessionId);
      await _insertEvent(session, type, moment, plantResourceId);
    });
  }

  /// Ends the open rest, or starts one when there is none, at [moment].
  /// Returns true when a rest started.
  Future<bool> toggleRest(String sessionId, FollowMoment moment) {
    return _db.transaction(() async {
      final session = await _writable(sessionId);
      final open = await _openRests(sessionId);
      if (open.isEmpty) {
        await _insertEvent(session, restingEvent, moment, null);
        return true;
      }
      for (final rest in open) {
        await _endRest(session, rest, moment.at);
      }
      return false;
    });
  }

  /// Sets the end of the resting event [rest] of [session] to [at].
  Future<void> _endRest(
    FocalFollowSession session,
    TrajectoryEvent rest,
    DateTime at,
  ) {
    // The server refuses an event that ends before it began.
    final end = at.isBefore(rest.occurredAt) ? rest.occurredAt : at;
    return _sync.write(
      projectId: session.projectId,
      entityType: _eventType,
      entityId: rest.id,
      operation: SyncOperation.update,
      payload: {'ended_at': end.toUtc().toIso8601String()},
      baseVersion: rest.serverVersion,
      writeRow: () =>
          (_db.update(_db.trajectoryEvents)..where((e) => e.id.equals(rest.id)))
              .write(TrajectoryEventsCompanion(endedAt: Value(end))),
    );
  }

  /// Takes back the observer's latest action of a running follow and returns
  /// what to tell them, or null when there is nothing to undo. An action is a
  /// logged event, the end of a rest, or a tapped position; each call goes one
  /// further back. GPS positions are not actions. Worked out from the stored
  /// rows, so it still works after the app was killed.
  ///
  /// The follow's first position stays: the observation was made there.
  Future<String?> undoLast(String sessionId) {
    return _db.transaction(() async {
      final session = await _writable(sessionId);
      if (session.endedAt != null) return null;

      final events =
          await (_db.select(_db.trajectoryEvents)..where(
                (e) =>
                    e.sessionId.equals(sessionId) &
                    e.derived.equals(false) &
                    e.deletedAt.isNull(),
              ))
              .get();
      final taps = [
        for (final p in await _pointsQuery(sessionId).get())
          if (p.method == manualEstimate && p.sequenceNumber > 1) p,
      ];

      // The newest of: a tap, an event, the end of a rest.
      DateTime? latestAt;
      Future<String> Function()? undo;
      void consider(DateTime at, Future<String> Function() action) {
        if (latestAt != null && !at.isAfter(latestAt!)) return;
        latestAt = at;
        undo = action;
      }

      for (final tap in taps) {
        consider(tap.recordedAt, () => _removeTap(tap));
      }
      for (final event in events) {
        consider(event.occurredAt, () => _removeEvent(session, event));
        final endedAt = event.endedAt;
        if (event.eventType == restingEvent && endedAt != null) {
          consider(endedAt, () => _reopenRest(session, event));
        }
      }
      return await undo?.call();
    });
  }

  Future<String> _removeTap(FocalFollowPoint tap) async {
    final removed = await _sync.removeBatchRow(
      entityType: _pointType,
      parentId: tap.sessionId,
      rowId: tap.id,
    );
    if (!removed) {
      throw StateError('This position was already sent and cannot be undone.');
    }
    return 'Tap removed';
  }

  Future<String> _removeEvent(
    FocalFollowSession session,
    TrajectoryEvent event,
  ) async {
    await _sync.write(
      projectId: session.projectId,
      entityType: _eventType,
      entityId: event.id,
      operation: SyncOperation.delete,
      payload: {},
      baseVersion: event.serverVersion,
    );
    return '${followEventName(event.eventType)} removed';
  }

  Future<String> _reopenRest(
    FocalFollowSession session,
    TrajectoryEvent rest,
  ) async {
    await _sync.write(
      projectId: session.projectId,
      entityType: _eventType,
      entityId: rest.id,
      operation: SyncOperation.update,
      payload: {'ended_at': null},
      baseVersion: rest.serverVersion,
      writeRow: () =>
          (_db.update(_db.trajectoryEvents)..where((e) => e.id.equals(rest.id)))
              .write(const TrajectoryEventsCompanion(endedAt: Value(null))),
    );
    return 'Rest running again';
  }

  /// Ends the follow: closes an open rest, sets `ended_at`, `lost_sight` and
  /// the `position_method` of the points recorded ([chosenMethod] when they do
  /// not decide it). With [lostSight] a "lost sight" event is recorded too,
  /// at [lostAt] (now when not given). Ending an ended follow does nothing.
  ///
  /// When an admin has locked the visit meanwhile, the follow ends on this
  /// phone only and nothing is queued: the server would refuse it, and an open
  /// follow would block the next visit.
  Future<void> stop(
    String sessionId, {
    required String chosenMethod,
    required bool lostSight,
    FollowMoment? lostAt,
  }) {
    return _db.transaction(() async {
      final session = await _row(sessionId);
      if (session == null || session.deletedAt != null) return;
      if (session.endedAt != null) return;
      final now = DateTime.now().toUtc();
      final end = now.isBefore(session.startedAt) ? session.startedAt : now;

      if (await _isLocked(session)) {
        await (_db.update(_db.focalFollowSessions)
              ..where((s) => s.id.equals(sessionId)))
            .write(FocalFollowSessionsCompanion(endedAt: Value(end)));
        return;
      }

      if (lostSight) {
        await _insertEvent(
          session,
          lostSightEvent,
          lostAt ?? await momentNow(sessionId),
          null,
        );
      }
      for (final rest in await _openRests(sessionId)) {
        await _endRest(session, rest, end);
      }
      final points = await _pointsQuery(sessionId).get();
      final method = positionMethodFor([
        for (final p in points) p.method,
      ], chosenMethod);
      await _updateSession(
        session,
        {
          'ended_at': end.toIso8601String(),
          'lost_sight': lostSight,
          'position_method': method,
        },
        FocalFollowSessionsCompanion(
          endedAt: Value(end),
          lostSight: Value(lostSight),
          positionMethod: Value(method),
        ),
      );
    });
  }

  /// Deletes a follow by taking back its observation, which deletes the
  /// session with it. Throws a [StateError] when the visit is locked.
  Future<void> delete(String sessionId) async {
    final session = await _writable(sessionId);
    await _observations.undo(session.observationId);
  }

  // --- Helpers -------------------------------------------------------------

  Future<void> _updateSession(
    FocalFollowSession session,
    Map<String, Object?> changed,
    FocalFollowSessionsCompanion row,
  ) {
    return _sync.write(
      projectId: session.projectId,
      entityType: _sessionType,
      entityId: session.id,
      operation: SyncOperation.update,
      payload: changed,
      baseVersion: session.serverVersion,
      writeRow: () => (_db.update(
        _db.focalFollowSessions,
      )..where((s) => s.id.equals(session.id))).write(row),
    );
  }

  Future<void> _insertEvent(
    FocalFollowSession session,
    String type,
    FollowMoment moment,
    String? plantResourceId,
  ) {
    final id = const Uuid().v4();
    final now = DateTime.now().toUtc();
    final lat = moment.lat;
    final lon = moment.lon;
    return _sync.write(
      projectId: session.projectId,
      entityType: _eventType,
      entityId: id,
      operation: SyncOperation.create,
      payload: {
        'focal_follow_session': session.id,
        'event_type': type,
        'occurred_at': moment.at.toIso8601String(),
        'ended_at': null,
        'geometry': lat == null || lon == null
            ? null
            : _pointGeometry(lat, lon),
        'plant_resource': plantResourceId,
        'notes': '',
        'created_at': now.toIso8601String(),
      },
      writeRow: () => _db
          .into(_db.trajectoryEvents)
          .insert(
            TrajectoryEventsCompanion.insert(
              id: id,
              sessionId: session.id,
              eventType: type,
              occurredAt: moment.at,
              lat: Value(lat),
              lon: Value(lon),
              plantResourceId: Value(plantResourceId),
              createdAt: now,
            ),
          ),
    );
  }

  /// The resting events of a follow that have not ended.
  Future<List<TrajectoryEvent>> _openRests(String sessionId) {
    final query = _db.select(_db.trajectoryEvents)
      ..where(
        (e) =>
            e.sessionId.equals(sessionId) &
            e.eventType.equals(restingEvent) &
            e.endedAt.isNull() &
            e.derived.equals(false) &
            e.deletedAt.isNull(),
      );
    return query.get();
  }

  Future<FocalFollowSession?> _row(String id) {
    return (_db.select(
      _db.focalFollowSessions,
    )..where((s) => s.id.equals(id))).getSingleOrNull();
  }

  /// The session as it is now. Throws a [StateError] when it is gone or its
  /// visit is locked.
  Future<FocalFollowSession> _writable(String id) async {
    final session = await _row(id);
    if (session == null || session.deletedAt != null) {
      throw StateError('This focal follow is no longer on this phone.');
    }
    if (await _isLocked(session)) throw StateError('The visit is locked.');
    return session;
  }

  /// Whether an admin has locked the follow's visit. A follow with no visit is
  /// never locked.
  Future<bool> _isLocked(FocalFollowSession session) async {
    final visitId = session.surveyVisitId;
    if (visitId == null) return false;
    final visit = await (_db.select(
      _db.surveyVisits,
    )..where((v) => v.id.equals(visitId))).getSingleOrNull();
    return visit != null && visitIsLocked(visit.status);
  }

  static Map<String, Object?> _pointGeometry(double lat, double lon) => {
    'type': 'Point',
    'coordinates': [lon, lat],
  };
}

final focalFollowRepositoryProvider = Provider<FocalFollowRepository>(
  (ref) => FocalFollowRepository(
    ref.watch(appDatabaseProvider),
    ref.watch(syncRepositoryProvider),
    ref.watch(observationRepositoryProvider),
    ref.watch(phoneFollowsProvider.notifier),
  ),
);

/// The signed-in user's open follow on this phone, or null.
final openFollowProvider = StreamProvider<FocalFollowSession?>((ref) {
  // A new follow is a new id: the query has to be made again.
  ref.watch(phoneFollowsProvider);
  final userId = ref.watch(authControllerProvider).profile?.id;
  if (userId == null) return Stream.value(null);
  return ref.watch(focalFollowRepositoryProvider).watchOpen(userId);
});

/// One follow, live (T090).
final followProvider = StreamProvider.autoDispose
    .family<FocalFollowSession?, String>(
      (ref, id) => ref.watch(focalFollowRepositoryProvider).watchFollow(id),
    );

/// The stored positions of a follow in recorded order.
final followPointsProvider = StreamProvider.autoDispose
    .family<List<FocalFollowPoint>, String>(
      (ref, id) => ref.watch(focalFollowRepositoryProvider).watchPoints(id),
    );

/// [FocalFollowRepository.watchEndedFollows]. Empty unless the signed-in user
/// is a member of the project, because logout keeps the local rows (T112).
final _endedFollowsProvider = StreamProvider.autoDispose
    .family<List<FocalFollowSession>, String>((ref, projectId) {
      final profile = ref.watch(authControllerProvider).profile;
      if (profile == null || !profile.isMemberOf(projectId)) {
        return Stream.value(const []);
      }
      return ref
          .watch(focalFollowRepositoryProvider)
          .watchEndedFollows(projectId);
    });

/// The ended follows of a project with their positions, for the map layer
/// (T094). Two queries: when the follows change, the positions are asked for
/// again.
final projectFollowsProvider = StreamProvider.autoDispose
    .family<List<FollowOnMap>, String>((ref, projectId) {
      final sessions =
          ref.watch(_endedFollowsProvider(projectId)).value ?? const [];
      return ref
          .watch(focalFollowRepositoryProvider)
          .watchPointsOf([for (final s in sessions) s.id])
          .map((points) {
            final bySession = <String, List<FocalFollowPoint>>{};
            for (final point in points) {
              (bySession[point.sessionId] ??= []).add(point);
            }
            return [
              for (final s in sessions)
                FollowOnMap(s, bySession[s.id] ?? const []),
            ];
          });
    });

/// Whether the signed-in user may delete this follow: only their own, and not
/// once its visit is locked or its project closed.
final canDeleteFollowProvider = Provider.autoDispose
    .family<bool, FocalFollowSession>((ref, session) {
      final userId = ref.watch(authControllerProvider).profile?.id;
      final visitId = session.surveyVisitId;
      final visit = visitId == null
          ? null
          : ref.watch(visitProvider(visitId)).value;
      return session.createdById == userId &&
          !(visit != null && visitIsLocked(visit.status)) &&
          !ref.watch(projectClosedProvider(session.projectId));
    });

/// The events of a follow by time.
final followEventsProvider = StreamProvider.autoDispose
    .family<List<TrajectoryEvent>, String>(
      (ref, id) => ref.watch(focalFollowRepositoryProvider).watchEvents(id),
    );
