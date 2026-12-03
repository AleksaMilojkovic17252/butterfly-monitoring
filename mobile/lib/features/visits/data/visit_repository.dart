import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mobile/core/db/app_database.dart';
import 'package:mobile/core/db/sync_status.dart';
import 'package:mobile/core/sync/sync_repository.dart';
import 'package:mobile/core/sync/sync_state_repository.dart';
import 'package:mobile/core/validation/rule_messages.dart';
import 'package:mobile/core/validation/visit_rules.dart';
import 'package:mobile/core/validation/visit_values.dart';
import 'package:mobile/features/auth/domain/auth_controller.dart';
import 'package:mobile/features/auth/domain/auth_state.dart';
import 'package:mobile/features/focal_follow/data/focal_follow_repository.dart';
import 'package:mobile/features/visits/domain/finish_values.dart';
import 'package:mobile/features/visits/domain/route_length.dart';
import 'package:mobile/features/visits/domain/visit_pauses.dart';
import 'package:mobile/features/visits/domain/visit_rule_error.dart';
import 'package:mobile/features/visits/domain/visit_start_values.dart';
import 'package:mobile/features/visits/domain/visit_status.dart';
import 'package:uuid/uuid.dart';

/// The visits on this phone (T034). Pull brings back the caller's own visits
/// and, since T112, the other members' finished ones, so a query that means
/// "mine" filters by `observerId`. Writes go through
/// [SyncRepository.write], so each one is queued for push (T035).
class VisitRepository {
  VisitRepository(this._db, this._sync, this._syncState, this._follows);
  final AppDatabase _db;
  final SyncRepository _sync;
  final SyncStateRepository _syncState;
  final FocalFollowRepository _follows;

  /// The server's entity type and the local table name.
  static const _entityType = 'survey_visit';

  /// Statuses that count as a walked visit in the transect stats: not a draft,
  /// not cancelled. The server counts the same ones
  /// (`surveys.services.COUNTED_STATUSES`).
  static const countedStatuses = [
    'in_progress',
    'completed',
    'synced',
    'reviewed',
    'locked',
  ];

  /// Live list of the transect's walked visits that [observerId] made, newest
  /// first. Filtered by observer because the phone also holds the other
  /// members' finished visits (T112) and, after a logout, another user's.
  Stream<List<SurveyVisit>> watchCountedVisits(
    String transectId,
    String observerId,
  ) {
    final query = _db.select(_db.surveyVisits)
      ..where(
        (visit) =>
            visit.transectId.equals(transectId) &
            visit.observerId.equals(observerId) &
            visit.deletedAt.isNull() &
            visit.status.isIn(countedStatuses),
      )
      ..orderBy([(visit) => OrderingTerm.desc(visit.startedAt)]);
    return query.watch();
  }

  /// Live list of [observerId]'s visits of the transect for the visit list,
  /// newest first, in any status: the ones that have started, and the cancelled
  /// ones, which include a visit recorded as not conducted (T041; it has no
  /// `started_at`, so it is dated by `created_at`). A draft is not listed.
  /// Filtered by observer, as in [watchCountedVisits] (T112).
  Stream<List<SurveyVisit>> watchListedVisits(
    String transectId,
    String observerId,
  ) {
    final query = _db.select(_db.surveyVisits)
      ..where(
        (visit) =>
            visit.transectId.equals(transectId) &
            visit.observerId.equals(observerId) &
            visit.deletedAt.isNull() &
            (visit.startedAt.isNotNull() | visit.status.equals('cancelled')),
      )
      ..orderBy([
        (visit) =>
            OrderingTerm.desc(coalesce([visit.startedAt, visit.createdAt])),
      ]);
    return query.watch();
  }

  /// Live visits of [observerId] in a project, for the map's visit filter
  /// (T059): the same ones and the same order as [watchListedVisits] (a draft
  /// is left out), over all the project's transects. Filtered by observer
  /// because logout keeps the local data.
  Stream<List<SurveyVisit>> watchProjectVisits(
    String projectId,
    String observerId,
  ) {
    final query = _db.select(_db.surveyVisits)
      ..where(
        (visit) =>
            visit.projectId.equals(projectId) &
            visit.observerId.equals(observerId) &
            visit.deletedAt.isNull() &
            (visit.startedAt.isNotNull() | visit.status.equals('cancelled')),
      )
      ..orderBy([
        (visit) =>
            OrderingTerm.desc(coalesce([visit.startedAt, visit.createdAt])),
      ]);
    return query.watch();
  }

  /// Every live visit of the project on this phone, the user's own and the
  /// other members' finished ones (T112), for the whole-project statistics.
  /// The caller checks that the user is a member.
  Stream<List<SurveyVisit>> watchAllProjectVisits(String projectId) {
    final query = _db.select(_db.surveyVisits)
      ..where((v) => v.projectId.equals(projectId) & v.deletedAt.isNull());
    return query.watch();
  }

  /// Live newest draft of the transect by [observerId], or null. The
  /// start-visit form carries on with it, so a transect has at most one draft
  /// from this form. Filtered by observer because logout keeps the local
  /// data, so another user's visits can still be on the phone.
  Stream<SurveyVisit?> watchDraft(String transectId, String observerId) {
    final query = _db.select(_db.surveyVisits)
      ..where(
        (visit) =>
            visit.transectId.equals(transectId) &
            visit.observerId.equals(observerId) &
            visit.deletedAt.isNull() &
            visit.status.equals('draft'),
      )
      ..orderBy([(visit) => OrderingTerm.desc(visit.createdAt)])
      ..limit(1);
    return query.watchSingleOrNull();
  }

  /// The drafts of [observerId] in a project, newest first, each with its
  /// transect (T105): one per transect, the newest, because the start form
  /// carries on with that one ([watchDraft]). A one-off read for the Start
  /// visit tile. Filtered by
  /// observer because logout keeps the local data (as in [watchDraft]), so
  /// another user's drafts can still be on the phone.
  Future<List<({SurveyVisit visit, Transect transect})>> projectDrafts(
    String projectId,
    String observerId,
  ) async {
    final visits = _db.surveyVisits;
    final transects = _db.transects;
    final query =
        _db.select(visits).join([
            innerJoin(transects, transects.id.equalsExp(visits.transectId)),
          ])
          ..where(
            visits.projectId.equals(projectId) &
                visits.observerId.equals(observerId) &
                visits.status.equals('draft') &
                visits.deletedAt.isNull() &
                transects.deletedAt.isNull(),
          )
          ..orderBy([OrderingTerm.desc(visits.createdAt)]);
    final rows = await query.get();
    final seenTransects = <String>{};
    return [
      for (final row in rows)
        // Newest first, so the first draft of a transect is the one to keep.
        if (seenTransects.add(row.readTable(transects).id))
          (visit: row.readTable(visits), transect: row.readTable(transects)),
    ];
  }

  /// Live visit in progress of [observerId], on any transect, or null. Only
  /// one visit is walked (and tracked, T037) at a time.
  Stream<SurveyVisit?> watchInProgress(String observerId) {
    return _inProgressQuery(observerId).watchSingleOrNull();
  }

  /// Live visit in progress that was started on this phone ([deviceId]), by
  /// any user, or null. The GPS tracker follows it (T037), so an expired
  /// session or a logout does not stop the recording of a walk.
  Stream<SurveyVisit?> watchInProgressOnDevice(String deviceId) {
    final query = _db.select(_db.surveyVisits)
      ..where(
        (visit) =>
            visit.deviceId.equals(deviceId) &
            visit.deletedAt.isNull() &
            visit.status.equals('in_progress'),
      )
      ..orderBy([(visit) => OrderingTerm.desc(visit.startedAt)])
      ..limit(1);
    return query.watchSingleOrNull();
  }

  SimpleSelectStatement<$SurveyVisitsTable, SurveyVisit> _inProgressQuery(
    String observerId,
  ) {
    return _db.select(_db.surveyVisits)
      ..where(
        (visit) =>
            visit.observerId.equals(observerId) &
            visit.deletedAt.isNull() &
            visit.status.equals('in_progress'),
      )
      ..orderBy([(visit) => OrderingTerm.desc(visit.startedAt)])
      ..limit(1);
  }

  /// Saves the form as a draft: a new visit when [draft] is null, otherwise
  /// an update of [draft]. [draft] is the row as the form loaded it (see
  /// [_update]). [protocol] gives the project, protocol version and survey
  /// method of a new visit.
  Future<void> saveDraft({
    required SurveyVisit? draft,
    required ProjectProtocol protocol,
    required String transectId,
    required String observerId,
    required VisitStartValues values,
  }) {
    if (draft == null) {
      return _create(
        protocol: protocol,
        transectId: transectId,
        observerId: observerId,
        values: values,
        status: 'draft',
        startedAt: null,
      );
    }
    return _update(draft, values, status: 'draft', startedAt: null);
  }

  /// Starts the visit: `status = in_progress` and `started_at = now`. A new
  /// visit when [draft] is null, otherwise the draft moves on. Returns the
  /// visit's id, for the active visit screen (T039).
  ///
  /// Throws a [StateError] when [observerId] already has a visit in progress:
  /// the form says so first, this is the check that always holds. It runs in
  /// the same transaction as the write.
  ///
  /// GPS tracking starts by itself: `TrackingController` follows the visit
  /// in progress (T037).
  Future<String> start({
    required SurveyVisit? draft,
    required ProjectProtocol protocol,
    required String transectId,
    required String observerId,
    required VisitStartValues values,
  }) {
    final startedAt = DateTime.now().toUtc();
    return _db.transaction(() async {
      final inProgress = await _inProgressQuery(observerId).getSingleOrNull();
      if (inProgress != null) {
        throw StateError('Another visit is already in progress.');
      }
      // One GPS stream at a time (D-087, T108): the visit tracker and a route
      // recording must never run together.
      final recording = await _db.select(_db.routeRecordings).get();
      if (recording.isNotEmpty) {
        throw StateError(
          'A route recording is in progress. Finish or discard it first.',
        );
      }
      // Nor next to a focal follow with its own stream (T090). With no visit
      // in progress, an open follow on this phone has one.
      if (await _follows.openNow(observerId) != null) {
        throw StateError('A focal follow is in progress. Stop it first.');
      }
      if (draft == null) {
        return _create(
          protocol: protocol,
          transectId: transectId,
          observerId: observerId,
          values: values,
          status: 'in_progress',
          startedAt: startedAt,
        );
      }
      await _update(draft, values, status: 'in_progress', startedAt: startedAt);
      return draft.id;
    });
  }

  /// Pauses the visit in progress (T039) by storing when the pause began.
  /// `pausedAt` is local and never sent, so nothing is queued; the server
  /// learns about the pause on [resume]. The tracker sees the change and
  /// stops GPS. Pausing a paused visit does nothing.
  Future<void> pause(String visitId) {
    return _db.transaction(() async {
      final current = await _inProgressRow(visitId);
      if (current.pausedAt != null) return;
      final query = _db.update(_db.surveyVisits)
        ..where((v) => v.id.equals(visitId));
      await query.write(
        SurveyVisitsCompanion(pausedAt: Value(DateTime.now().toUtc())),
      );
    });
  }

  /// Ends the pause (T039): the time since `pausedAt` is added to
  /// `pausedSeconds`, the pause is added to the `pauses` list (T040, D-068),
  /// `pausedAt` is cleared, and an `update` with `paused_seconds` and
  /// `pauses` is queued. The tracker sees the change and starts GPS
  /// again. Resuming a visit that is not paused does nothing.
  Future<void> resume(String visitId) {
    return _db.transaction(() async {
      final current = await _inProgressRow(visitId);
      if (current.pausedAt == null) return;
      final (:pausedSeconds, :pauses) = closePause(
        current,
        DateTime.now().toUtc(),
      );

      await _sync.write(
        projectId: current.projectId,
        entityType: _entityType,
        entityId: current.id,
        operation: SyncOperation.update,
        payload: {
          'paused_seconds': pausedSeconds,
          'pauses': pausesPayload(pauses),
        },
        baseVersion: current.serverVersion,
        writeRow: () {
          final query = _db.update(_db.surveyVisits)
            ..where((v) => v.id.equals(visitId));
          return query.write(
            SurveyVisitsCompanion(
              pausedSeconds: Value(pausedSeconds),
              pauses: Value(encodePauses(pauses)),
              pausedAt: const Value(null),
            ),
          );
        },
      );
    });
  }

  /// Marks the visit as recorded partly in battery-saver mode (T038):
  /// queues an `update` with `battery_saver_used = true`. It is never set
  /// back to false, since "used" means at any point of the visit. Does
  /// nothing when it is already true.
  Future<void> markBatterySaverUsed(String visitId) {
    return _db.transaction(() async {
      final current = await _inProgressRow(visitId);
      if (current.batterySaverUsed) return;

      await _sync.write(
        projectId: current.projectId,
        entityType: _entityType,
        entityId: current.id,
        operation: SyncOperation.update,
        payload: {'battery_saver_used': true},
        baseVersion: current.serverVersion,
        writeRow: () {
          final query = _db.update(_db.surveyVisits)
            ..where((v) => v.id.equals(visitId));
          return query.write(
            const SurveyVisitsCompanion(batterySaverUsed: Value(true)),
          );
        },
      );
    });
  }

  /// Finishes the visit (T040): `status = completed`, `ended_at`, the walking
  /// time, the end weather and the true-zero confirmation, in one `update`
  /// that sends only the fields that changed (D-054).
  ///
  /// A focal follow of the visit that is still running ends with it (T090),
  /// in the same transaction; the caller writes the follow recorder's buffer
  /// first.
  ///
  /// A pause that is still running is closed first, as [resume] does. When
  /// this phone recorded the route (the visit's `deviceId` is this phone's),
  /// the update also carries the number of track points and the distance
  /// along them, so the caller must stop the tracker first (its buffer is
  /// written then). A visit walked on another phone sends neither: that phone
  /// has the points.
  ///
  /// Throws a [VisitRuleError] when a rule refuses the visit (V05: the end
  /// weather or a reason is missing; V06: the true-zero confirmation does not
  /// match the observations), and a [StateError] when the visit is gone,
  /// locked or not in progress. Nothing is written then.
  Future<void> finish(String visitId, FinishValues values) {
    return _db.transaction(() async {
      final current = await _inProgressRow(visitId);
      if (!appMayMove(current.status, 'completed')) {
        throw StateError('A ${current.status} visit cannot be finished.');
      }
      final protocol = await _protocolOf(current);
      final end = await _endOfWalk(current, protocol);

      await _checkFinishRules(current, protocol, values);
      final reason = values.weatherMissingReason.trim();

      // Only what differs from the row: an unchanged field resent after the
      // server moved on would be a conflict (D-054).
      final changed = <String, Object?>{
        'status': 'completed',
        ..._endOfWalkPayload(current, end),
      };
      void addIfChanged(String field, Object? before, Object? after) {
        if (before != after) changed[field] = after;
      }

      addIfChanged(
        'temperature_end_c',
        current.temperatureEndC,
        values.temperatureEndC,
      );
      addIfChanged(
        'wind_beaufort_end',
        current.windBeaufortEnd,
        values.windBeaufortEnd,
      );
      addIfChanged(
        'cloud_cover_end_pct',
        current.cloudCoverEndPct,
        values.cloudCoverEndPct,
      );
      addIfChanged(
        'weather_missing_reason',
        current.weatherMissingReason,
        reason,
      );
      addIfChanged(
        'zero_observation_confirmed',
        current.zeroObservationConfirmed,
        values.zeroObservationConfirmed,
      );
      addIfChanged(
        'weather_source_end',
        current.weatherSourceEnd,
        values.weatherSourceEnd,
      );

      await _sync.write(
        projectId: current.projectId,
        entityType: _entityType,
        entityId: current.id,
        operation: SyncOperation.update,
        payload: changed,
        baseVersion: current.serverVersion,
        writeRow: () {
          final query = _db.update(_db.surveyVisits)
            ..where((v) => v.id.equals(visitId));
          return query.write(
            _endOfWalkRow(end).copyWith(
              status: const Value('completed'),
              temperatureEndC: Value(values.temperatureEndC),
              windBeaufortEnd: Value(values.windBeaufortEnd),
              cloudCoverEndPct: Value(values.cloudCoverEndPct),
              weatherMissingReason: Value(reason),
              zeroObservationConfirmed: Value(values.zeroObservationConfirmed),
              weatherSourceEnd: Value(values.weatherSourceEnd),
            ),
          );
        },
      );
      await _stopFollows(current);
    });
  }

  /// Cancels the visit in progress (T041) because of [reason], one of
  /// [startedCancelReasons], with an optional [note]: `status = cancelled`,
  /// `cancel_reason`, `ended_at`, the walking time and, when this phone
  /// recorded the route, the track point count and the distance, in one
  /// `update` that sends only the fields that changed (D-054). The
  /// observations recorded so far are kept. The end weather and the true-zero
  /// confirmation are not touched. A running focal follow of the visit ends,
  /// as in [finish].
  ///
  /// [note] replaces the visit's notes; the Cancel sheet starts with the
  /// current ones. The caller must stop the tracker first, as for [finish].
  ///
  /// Throws a [VisitRuleError] when a rule refuses the visit, and a
  /// [StateError] when the visit is gone, locked or not in progress, or
  /// [reason] is not one of [startedCancelReasons]. Nothing is written then.
  Future<void> cancel(
    String visitId, {
    required String reason,
    required String note,
  }) {
    return _db.transaction(() async {
      final current = await _inProgressRow(visitId);
      if (!appMayMove(current.status, 'cancelled')) {
        throw StateError('A ${current.status} visit cannot be cancelled.');
      }
      if (!startedCancelReasons.contains(reason)) {
        throw StateError('A visit that was started cannot be $reason.');
      }
      final protocol = await _protocolOf(current);
      final end = await _endOfWalk(current, protocol);

      // V07 and V09 are the rules of a cancelled visit. V05 (end weather) is
      // only for a finished one. V06 still fires if the visit carries the
      // true-zero flag and has butterflies (the flag only comes from a pull or
      // an admin; the Finish screen sets it on completing).
      final errors = validateVisit(
        VisitInput.fromVisit(
          current,
          status: 'cancelled',
          cancelReason: reason,
        ),
        VisitRuleContext(
          protocol: protocol,
          transectObservationCount: await _transectObservationCount(current.id),
        ),
      );
      if (errors.isNotEmpty) throw VisitRuleError(errors);

      final changed = <String, Object?>{
        'status': 'cancelled',
        'cancel_reason': reason,
        ..._endOfWalkPayload(current, end),
      };
      if (note != current.notes) changed['notes'] = note;

      await _sync.write(
        projectId: current.projectId,
        entityType: _entityType,
        entityId: current.id,
        operation: SyncOperation.update,
        payload: changed,
        baseVersion: current.serverVersion,
        writeRow: () {
          final query = _db.update(_db.surveyVisits)
            ..where((v) => v.id.equals(visitId));
          return query.write(
            _endOfWalkRow(end).copyWith(
              status: const Value('cancelled'),
              cancelReason: Value(reason),
              notes: Value(note),
            ),
          );
        },
      );
      await _stopFollows(current);
    });
  }

  /// Ends the observer's focal follows of a visit that is ending (T090). A
  /// follow left running would go on after the walk, and once an admin locks
  /// the visit nothing of it could be saved or sent.
  Future<void> _stopFollows(SurveyVisit visit) async {
    final running =
        await (_db.select(_db.focalFollowSessions)..where(
              (f) =>
                  f.surveyVisitId.equals(visit.id) &
                  f.createdById.equals(visit.observerId) &
                  f.endedAt.isNull() &
                  f.deletedAt.isNull(),
            ))
            .get();
    for (final follow in running) {
      // One being recorded on another phone is that phone's to end.
      if (!_follows.startedHere(follow.id)) continue;
      await _follows.stop(
        follow.id,
        chosenMethod: follow.positionMethod,
        lostSight: false,
      );
    }
  }

  /// Cancels a visit in progress on this phone only, because an admin closed its
  /// project (T099, D-104). The server accepts nothing more for the visit, so
  /// it cannot be finished or cancelled there, and a queued change would only
  /// be refused. Nothing is queued: everything of this visit that is still
  /// waiting to be sent is dropped.
  ///
  /// - The visit's queue items go, and so do its unsent records (observations,
  ///   plant records, habitat features and their photos, focal follows with
  ///   their positions and events, and track points) along with the photo
  ///   files. A follow that is still running ends.
  /// - A visit the server never had is deleted. Otherwise it becomes
  ///   `cancelled` here, and what the server already has stays as it is.
  /// - A record the server has, with an edit that was never sent, keeps the
  ///   edit on this phone but is no longer marked as waiting.
  ///
  /// Throws a [StateError] when the visit is not in progress or its project is
  /// not closed. The tracker stops by itself: it only follows a visit in
  /// progress.
  Future<void> cancelInClosedProject(String visitId) async {
    final photoFiles = <String>[];
    await _db.transaction(() async {
      final visit = await _inProgressRow(visitId);
      final project = await (_db.select(
        _db.projects,
      )..where((p) => p.id.equals(visit.projectId))).getSingleOrNull();
      if (project?.closedAt == null) {
        throw StateError('The project is open: finish or cancel the visit.');
      }

      // What was recorded on the visit.
      final observations = await (_db.select(
        _db.butterflyObservations,
      )..where((o) => o.surveyVisitId.equals(visitId))).get();
      final plants = await (_db.select(
        _db.plantResourceObservations,
      )..where((p) => p.surveyVisitId.equals(visitId))).get();
      final habitats = await (_db.select(
        _db.habitatFeatures,
      )..where((h) => h.surveyVisitId.equals(visitId))).get();
      final follows = await (_db.select(
        _db.focalFollowSessions,
      )..where((f) => f.surveyVisitId.equals(visitId))).get();
      final followIds = [for (final f in follows) f.id];
      final followEvents = await (_db.select(
        _db.trajectoryEvents,
      )..where((e) => e.sessionId.isIn(followIds))).get();
      final observationIds = [for (final o in observations) o.id];
      final plantIds = [for (final p in plants) p.id];
      final photos =
          await (_db.select(_db.photos)..where(
                (p) =>
                    p.observationId.isIn(observationIds) |
                    p.plantResourceId.isIn(plantIds),
              ))
              .get();

      // Nothing of the visit is sent any more.
      Future<void> dropQueue(String type, List<String> ids) {
        final query = _db.delete(_db.syncQueue)
          ..where((q) => q.entityType.equals(type) & q.entityId.isIn(ids));
        return query.go();
      }

      await dropQueue(_entityType, [visitId]);
      await dropQueue('survey_track_point', [visitId]);
      await dropQueue('butterfly_observation', observationIds);
      await dropQueue('plant_resource_observation', plantIds);
      await dropQueue('habitat_feature', [for (final h in habitats) h.id]);
      await dropQueue('photo', [for (final p in photos) p.id]);
      await dropQueue('focal_follow_session', followIds);
      await dropQueue('focal_follow_point', followIds);
      await dropQueue('trajectory_event', [for (final e in followEvents) e.id]);

      // Records the server never had go. With a visit the server never had,
      // that is all of them.
      final serverHasVisit = visit.serverVersion != null;
      bool unsent(int? serverVersion) =>
          !serverHasVisit || serverVersion == null;
      final unsentObservations = [
        for (final o in observations)
          if (unsent(o.serverVersion)) o.id,
      ];
      final unsentPlants = [
        for (final p in plants)
          if (unsent(p.serverVersion)) p.id,
      ];
      final unsentHabitats = [
        for (final h in habitats)
          if (unsent(h.serverVersion)) h.id,
      ];
      final unsentPhotos = [
        for (final p in photos)
          if (unsent(p.serverVersion) ||
              unsentObservations.contains(p.observationId) ||
              unsentPlants.contains(p.plantResourceId))
            p,
      ];
      photoFiles.addAll([for (final p in unsentPhotos) p.localPath]);
      await (_db.delete(
        _db.photos,
      )..where((p) => p.id.isIn([for (final p in unsentPhotos) p.id]))).go();
      await (_db.delete(
        _db.butterflyObservations,
      )..where((o) => o.id.isIn(unsentObservations))).go();
      await (_db.delete(
        _db.plantResourceObservations,
      )..where((p) => p.id.isIn(unsentPlants))).go();
      await (_db.delete(
        _db.habitatFeatures,
      )..where((h) => h.id.isIn(unsentHabitats))).go();

      // The same for focal follows (T090). Positions have no server version,
      // so like track points the unsent ones are the `pending` ones.
      final unsentFollows = [
        for (final f in follows)
          if (unsent(f.serverVersion)) f.id,
      ];
      await (_db.delete(_db.focalFollowPoints)..where(
            (p) =>
                p.sessionId.isIn(unsentFollows) |
                (p.sessionId.isIn(followIds) &
                    p.syncStatus.equals(SyncStatus.pending.name)),
          ))
          .go();
      await (_db.delete(_db.trajectoryEvents)..where(
            (e) => e.id.isIn([
              for (final e in followEvents)
                if (unsent(e.serverVersion) ||
                    unsentFollows.contains(e.sessionId))
                  e.id,
            ]),
          ))
          .go();
      await (_db.delete(
        _db.focalFollowSessions,
      )..where((f) => f.id.isIn(unsentFollows))).go();

      // Track points that were not sent. Sent ones stay: they are the route.
      await (_db.delete(_db.surveyTrackPoints)..where(
            (t) =>
                t.surveyVisitId.equals(visitId) &
                t.syncStatus.equals(SyncStatus.pending.name),
          ))
          .go();

      // What is left of the visit is no longer waiting to be sent.
      const synced = Value(SyncStatus.synced);
      await (_db.update(_db.butterflyObservations)
            ..where((o) => o.surveyVisitId.equals(visitId)))
          .write(const ButterflyObservationsCompanion(syncStatus: synced));
      await (_db.update(_db.plantResourceObservations)
            ..where((p) => p.surveyVisitId.equals(visitId)))
          .write(const PlantResourceObservationsCompanion(syncStatus: synced));
      await (_db.update(_db.habitatFeatures)
            ..where((h) => h.surveyVisitId.equals(visitId)))
          .write(const HabitatFeaturesCompanion(syncStatus: synced));
      await (_db.update(_db.photos)..where(
            (p) =>
                p.observationId.isIn(observationIds) |
                p.plantResourceId.isIn(plantIds),
          ))
          .write(const PhotosCompanion(syncStatus: synced));
      await (_db.update(_db.focalFollowSessions)
            ..where((f) => f.id.isIn(followIds)))
          .write(const FocalFollowSessionsCompanion(syncStatus: synced));
      await (_db.update(_db.trajectoryEvents)
            ..where((e) => e.sessionId.isIn(followIds)))
          .write(const TrajectoryEventsCompanion(syncStatus: synced));
      await (_db.update(
        _db.focalFollowSessions,
      )..where((f) => f.id.isIn(followIds) & f.endedAt.isNull())).write(
        FocalFollowSessionsCompanion(endedAt: Value(DateTime.now().toUtc())),
      );

      if (serverHasVisit) {
        await (_db.update(
          _db.surveyVisits,
        )..where((v) => v.id.equals(visitId))).write(
          SurveyVisitsCompanion(
            status: const Value('cancelled'),
            cancelReason: const Value('other'),
            endedAt: Value(DateTime.now().toUtc()),
            pausedAt: const Value(null),
            syncStatus: synced,
          ),
        );
      } else {
        await (_db.delete(
          _db.surveyVisits,
        )..where((v) => v.id.equals(visitId))).go();
      }
    });

    // After the commit, so a failed delete cannot undo the cancel.
    for (final path in photoFiles) {
      try {
        await File(path).delete();
      } on FileSystemException {
        // Already gone: nothing to clean up.
      }
    }
  }

  /// Records a visit as not conducted (T041): planned but never walked, so
  /// `started_at` stays empty. With no [draft] a new visit is created as
  /// `cancelled`; with a [draft] that draft is cancelled and keeps its stored
  /// values. Either way `notes` becomes [note]. The weather typed into the
  /// form is not stored: the walk did not happen.
  ///
  /// Nothing is tracked and no permission is needed. Throws a [StateError]
  /// when a rule refuses it or the draft is gone.
  Future<void> recordNotConducted({
    required SurveyVisit? draft,
    required ProjectProtocol protocol,
    required String transectId,
    required String observerId,
    required String note,
  }) {
    if (draft == null) {
      return _create(
        protocol: protocol,
        transectId: transectId,
        observerId: observerId,
        values: VisitStartValues(
          observerCount: 1,
          observerNames: '',
          temperatureC: null,
          windBeaufort: null,
          cloudCoverPct: null,
          precipitation: 'none',
          notes: note,
          weatherSuitable: null,
          weatherSource: null,
        ),
        status: 'cancelled',
        startedAt: null,
        cancelReason: 'not_conducted',
      );
    }
    final values = VisitStartValues.fromVisit(draft).copyWith(notes: note);
    return _update(
      draft,
      values,
      status: 'cancelled',
      startedAt: null,
      cancelReason: 'not_conducted',
    );
  }

  /// The end of a walk worked out for [finish] and [cancel]: the time, the
  /// walking time without the pauses (a pause still running is closed, as
  /// [resume] does) and, when this phone recorded the route (the visit's
  /// `deviceId` is this phone's), the number of track points and the distance
  /// along them. A visit walked on another phone gets neither: that phone has
  /// the points. The caller must stop the tracker first, its buffer is written
  /// then.
  Future<_WalkEnd> _endOfWalk(
    SurveyVisit current,
    ProjectProtocol protocol,
  ) async {
    final now = DateTime.now().toUtc();
    final (:pausedSeconds, :pauses) = closePause(current, now);
    final startedAt = current.startedAt ?? now;
    final walkedSeconds = now.difference(startedAt).inSeconds - pausedSeconds;

    final recordedHere = current.deviceId == await _syncState.deviceId();
    int? trackPointCount;
    double? distanceWalkedM;
    if (recordedHere) {
      final points =
          await (_db.select(_db.surveyTrackPoints)
                ..where((t) => t.surveyVisitId.equals(current.id))
                ..orderBy([
                  (t) => OrderingTerm.asc(t.recordedAt),
                  (t) => OrderingTerm.asc(t.sequenceNumber),
                ]))
              .get();
      trackPointCount = points.length;
      // The server stores one decimal (`Decimal(8,1)`).
      distanceWalkedM = double.parse(
        routeLengthM(points, protocol.gpsAccuracyWarningM).toStringAsFixed(1),
      );
    }
    return _WalkEnd(
      endedAt: now,
      durationSeconds: walkedSeconds < 0 ? 0 : walkedSeconds,
      pausedSeconds: pausedSeconds,
      pauses: pauses,
      recordedHere: recordedHere,
      trackPointCount: trackPointCount,
      distanceWalkedM: distanceWalkedM,
    );
  }

  /// The fields of [end] that differ from [current], as a push payload (only
  /// what changed, D-054: an unchanged field resent after the server moved on
  /// would be a conflict).
  Map<String, Object?> _endOfWalkPayload(SurveyVisit current, _WalkEnd end) {
    return {
      'ended_at': end.endedAt.toIso8601String(),
      'duration_seconds': end.durationSeconds,
      if (current.pausedSeconds != end.pausedSeconds)
        'paused_seconds': end.pausedSeconds,
      if (current.pausedAt != null) 'pauses': pausesPayload(end.pauses),
      if (end.recordedHere && current.distanceWalkedM != end.distanceWalkedM)
        'distance_walked_m': end.distanceWalkedM,
      if (end.recordedHere && current.trackPointCount != end.trackPointCount)
        'track_point_count': end.trackPointCount,
    };
  }

  /// The columns of [end] for the local row.
  SurveyVisitsCompanion _endOfWalkRow(_WalkEnd end) {
    return SurveyVisitsCompanion(
      endedAt: Value(end.endedAt),
      durationSeconds: Value(end.durationSeconds),
      pausedSeconds: Value(end.pausedSeconds),
      pauses: Value(encodePauses(end.pauses)),
      pausedAt: const Value(null),
      // Left as they are for a visit walked on another phone.
      distanceWalkedM: end.recordedHere
          ? Value(end.distanceWalkedM)
          : const Value.absent(),
      trackPointCount: end.recordedHere
          ? Value(end.trackPointCount)
          : const Value.absent(),
    );
  }

  /// Checks the rules of [finish] without writing anything, so the Finish
  /// screen can refuse before it stops the tracker. Throws what [finish]
  /// throws for a rule or a missing visit.
  Future<void> checkCanFinish(String visitId, FinishValues values) {
    return _db.transaction(() async {
      final current = await _inProgressRow(visitId);
      await _checkFinishRules(current, await _protocolOf(current), values);
    });
  }

  /// The project's protocol for [visit], or a [StateError] when it is not on
  /// this phone.
  Future<ProjectProtocol> _protocolOf(SurveyVisit visit) async {
    final protocol = await (_db.select(
      _db.projectProtocols,
    )..where((p) => p.projectId.equals(visit.projectId))).getSingleOrNull();
    if (protocol == null) {
      throw StateError("The project's protocol is not on this phone.");
    }
    return protocol;
  }

  /// Throws a [VisitRuleError] when [current] with [values] may not be
  /// completed: V05 (end weather), V06 (true zero) or V07.
  Future<void> _checkFinishRules(
    SurveyVisit current,
    ProjectProtocol protocol,
    FinishValues values,
  ) async {
    final errors = validateVisit(
      VisitInput(
        status: 'completed',
        startedAt: current.startedAt,
        temperatureStartC: current.temperatureStartC,
        temperatureEndC: values.temperatureEndC,
        windBeaufortStart: current.windBeaufortStart,
        windBeaufortEnd: values.windBeaufortEnd,
        cloudCoverStartPct: current.cloudCoverStartPct,
        cloudCoverEndPct: values.cloudCoverEndPct,
        precipitation: current.precipitation,
        weatherMissingReason: values.weatherMissingReason.trim(),
        zeroObservationConfirmed: values.zeroObservationConfirmed,
      ),
      VisitRuleContext(
        protocol: protocol,
        transectObservationCount: await _transectObservationCount(current.id),
      ),
    );
    if (errors.isNotEmpty) throw VisitRuleError(errors);
  }

  /// The visit [visitId] as it is now, for a pause, resume or finish. Throws a
  /// [StateError] when it is gone or no longer in progress (finished,
  /// cancelled or locked by a pull meanwhile).
  Future<SurveyVisit> _inProgressRow(String visitId) async {
    final current = await (_db.select(
      _db.surveyVisits,
    )..where((v) => v.id.equals(visitId))).getSingleOrNull();
    if (current == null || current.deletedAt != null) {
      throw StateError('The visit is no longer on this phone.');
    }
    if (current.status != 'in_progress') {
      throw StateError('The visit is no longer in progress.');
    }
    return current;
  }

  /// Live row of one visit, or null when it is not on this phone.
  Stream<SurveyVisit?> watchVisit(String visitId) {
    final query = _db.select(_db.surveyVisits)
      ..where((visit) => visit.id.equals(visitId) & visit.deletedAt.isNull());
    return query.watchSingleOrNull();
  }

  /// Number of live observations recorded on a visit, kept up to date (T039's
  /// header counts them).
  Stream<int> watchObservationCount(String visitId) {
    final count = _db.butterflyObservations.id.count();
    final query = _db.selectOnly(_db.butterflyObservations)
      ..addColumns([count])
      ..where(
        _db.butterflyObservations.surveyVisitId.equals(visitId) &
            _db.butterflyObservations.deletedAt.isNull(),
      );
    return query.map((row) => row.read(count) ?? 0).watchSingle();
  }

  /// Inserts a new visit and queues its `create`, and returns its id. The
  /// payload holds every field the phone sets; the server fills in the rest.
  Future<String> _create({
    required ProjectProtocol protocol,
    required String transectId,
    required String observerId,
    required VisitStartValues values,
    required String status,
    required DateTime? startedAt,
    String cancelReason = '',
  }) async {
    final id = const Uuid().v4();
    final deviceId = await _syncState.deviceId();
    final createdAt = DateTime.now().toUtc();

    _checkRules(
      VisitInput(
        status: status,
        startedAt: startedAt,
        temperatureStartC: values.temperatureC,
        windBeaufortStart: values.windBeaufort,
        cloudCoverStartPct: values.cloudCoverPct,
        precipitation: values.precipitation,
        cancelReason: cancelReason,
      ),
      protocol,
      0,
    );

    await _sync.write(
      projectId: protocol.projectId,
      entityType: _entityType,
      entityId: id,
      operation: SyncOperation.create,
      payload: {
        'project': protocol.projectId,
        'transect': transectId,
        'observer': observerId,
        'protocol_version': protocol.protocolVersion,
        'survey_method': protocol.surveyMethod,
        'device_id': deviceId,
        'created_at': createdAt.toIso8601String(),
        'status': status,
        'started_at': startedAt?.toIso8601String(),
        if (cancelReason.isNotEmpty) 'cancel_reason': cancelReason,
        ...values.toPayload(),
      },
      writeRow: () => _db
          .into(_db.surveyVisits)
          .insert(
            _rowValues(
              values,
              status: status,
              startedAt: startedAt,
              cancelReason: cancelReason,
            ).copyWith(
              id: Value(id),
              projectId: Value(protocol.projectId),
              transectId: Value(transectId),
              observerId: Value(observerId),
              protocolVersion: Value(protocol.protocolVersion),
              surveyMethod: Value(protocol.surveyMethod),
              deviceId: Value(deviceId),
              createdAt: Value(createdAt),
            ),
          ),
    );
    return id;
  }

  /// Updates the visit [opened] and queues an `update` with only the fields
  /// that changed (D-054, D-058): an unchanged field resent after the server
  /// moved on would be a conflict. Nothing changed means nothing is queued.
  ///
  /// [opened] is the row as the form loaded it, and the changes are worked
  /// out against it, not against the row as it is now: a pull may have
  /// updated the row while the form was open, and those server values must
  /// not come back as the user's edits. `baseVersion` and the status check
  /// use the current row.
  Future<void> _update(
    SurveyVisit opened,
    VisitStartValues values, {
    required String status,
    required DateTime? startedAt,
    String cancelReason = '',
  }) {
    return _db.transaction(() async {
      final current = await (_db.select(
        _db.surveyVisits,
      )..where((v) => v.id.equals(opened.id))).getSingleOrNull();
      if (current == null || current.deletedAt != null) {
        throw StateError('The draft is no longer on this phone.');
      }
      if (visitIsLocked(current.status)) {
        throw StateError('An admin has locked this visit.');
      }
      if (current.status != status && !appMayMove(current.status, status)) {
        throw StateError('A ${current.status} visit cannot become $status.');
      }
      final protocol = await (_db.select(
        _db.projectProtocols,
      )..where((p) => p.projectId.equals(current.projectId))).getSingleOrNull();
      if (protocol == null) {
        throw StateError("The project's protocol is not on this phone.");
      }
      _checkRules(
        _storedInput(current, values, status, startedAt, cancelReason),
        protocol,
        await _transectObservationCount(current.id),
      );
      final before = {
        ...VisitStartValues.fromVisit(opened).toPayload(),
        'status': opened.status,
        'started_at': opened.startedAt?.toUtc().toIso8601String(),
        'cancel_reason': opened.cancelReason,
      };
      final after = {
        ...values.toPayload(),
        'status': status,
        'started_at': startedAt?.toIso8601String(),
        'cancel_reason': cancelReason,
      };
      final changed = {
        for (final field in after.keys)
          if (after[field] != before[field]) field: after[field],
      };
      if (changed.isEmpty) return;

      await _sync.write(
        projectId: current.projectId,
        entityType: _entityType,
        entityId: current.id,
        operation: SyncOperation.update,
        payload: changed,
        baseVersion: current.serverVersion,
        writeRow: () {
          final query = _db.update(_db.surveyVisits)
            ..where((v) => v.id.equals(current.id));
          return query.write(
            _rowValues(
              values,
              status: status,
              startedAt: startedAt,
              cancelReason: cancelReason,
            ),
          );
        },
      );
    });
  }

  /// The visit as it will be stored: the row [current] with the form's
  /// [values], [status] and [startedAt].
  VisitInput _storedInput(
    SurveyVisit current,
    VisitStartValues values,
    String status,
    DateTime? startedAt,
    String cancelReason,
  ) {
    return VisitInput(
      status: status,
      startedAt: startedAt,
      temperatureStartC: values.temperatureC,
      temperatureEndC: current.temperatureEndC,
      windBeaufortStart: values.windBeaufort,
      windBeaufortEnd: current.windBeaufortEnd,
      cloudCoverStartPct: values.cloudCoverPct,
      cloudCoverEndPct: current.cloudCoverEndPct,
      precipitation: values.precipitation,
      weatherMissingReason: current.weatherMissingReason,
      zeroObservationConfirmed: current.zeroObservationConfirmed,
      cancelReason: cancelReason,
    );
  }

  /// How many live transect observations the visit has on this phone.
  Future<int> _transectObservationCount(String visitId) {
    final count = _db.butterflyObservations.id.count();
    final query = _db.selectOnly(_db.butterflyObservations)
      ..addColumns([count])
      ..where(
        _db.butterflyObservations.surveyVisitId.equals(visitId) &
            _db.butterflyObservations.deletedAt.isNull() &
            _db.butterflyObservations.source.equals('transect'),
      );
    return query.map((row) => row.read(count) ?? 0).getSingle();
  }

  /// Throws a [StateError] with the rule messages (V05-V07) when [input] may
  /// not be stored. V05 and V06 only fire in [finish].
  void _checkRules(VisitInput input, ProjectProtocol protocol, int count) {
    final errors = validateVisit(
      input,
      VisitRuleContext(protocol: protocol, transectObservationCount: count),
    );
    if (errors.isNotEmpty) throw StateError(ruleErrorText(errors));
  }

  /// The form's columns of a visit row, for an insert or an update.
  SurveyVisitsCompanion _rowValues(
    VisitStartValues values, {
    required String status,
    required DateTime? startedAt,
    required String cancelReason,
  }) {
    return SurveyVisitsCompanion(
      observerCount: Value(values.observerCount),
      observerNames: Value(values.observerNames),
      temperatureStartC: Value(values.temperatureC),
      windBeaufortStart: Value(values.windBeaufort),
      cloudCoverStartPct: Value(values.cloudCoverPct),
      precipitation: Value(values.precipitation),
      notes: Value(values.notes),
      weatherSuitable: Value(values.weatherSuitable),
      weatherSourceStart: Value(values.weatherSource),
      status: Value(status),
      startedAt: Value(startedAt),
      cancelReason: Value(cancelReason),
    );
  }
}

/// The values [VisitRepository._endOfWalk] works out when a walk ends.
class _WalkEnd {
  const _WalkEnd({
    required this.endedAt,
    required this.durationSeconds,
    required this.pausedSeconds,
    required this.pauses,
    required this.recordedHere,
    required this.trackPointCount,
    required this.distanceWalkedM,
  });
  final DateTime endedAt;

  /// The walking time, without the pauses.
  final int durationSeconds;
  final int pausedSeconds;
  final List<VisitPause> pauses;

  /// True when this phone recorded the route; the two fields below are null
  /// when it did not.
  final bool recordedHere;
  final int? trackPointCount;
  final double? distanceWalkedM;
}

final visitRepositoryProvider = Provider<VisitRepository>(
  (ref) => VisitRepository(
    ref.watch(appDatabaseProvider),
    ref.watch(syncRepositoryProvider),
    ref.watch(syncStateRepositoryProvider),
    ref.watch(focalFollowRepositoryProvider),
  ),
);

/// One visit, live, or null when it is not on this phone (T039).
final visitProvider = StreamProvider.family<SurveyVisit?, String>(
  (ref, visitId) => ref.watch(visitRepositoryProvider).watchVisit(visitId),
);

/// The logged-in user's newest draft of a transect, or null (T035).
final transectDraftProvider = StreamProvider.family<SurveyVisit?, String>((
  ref,
  transectId,
) {
  final userId = ref.watch(authControllerProvider).profile?.id;
  if (userId == null) return Stream.value(null);
  return ref.watch(visitRepositoryProvider).watchDraft(transectId, userId);
});

/// The logged-in user's visits of a project, for the map (T059).
/// `autoDispose`: the query stops when the map closes.
final projectVisitsProvider = StreamProvider.autoDispose
    .family<List<SurveyVisit>, String>((ref, projectId) {
      final userId = ref.watch(authControllerProvider).profile?.id;
      if (userId == null) return Stream.value(const []);
      return ref
          .watch(visitRepositoryProvider)
          .watchProjectVisits(projectId, userId);
    });

/// Every visit of a project on this phone, the user's own and the other
/// members' finished ones (T112). Only the whole-project statistics read it;
/// every other list uses [projectVisitsProvider] or the transect providers,
/// which are the user's own. Empty unless the user is a member of the project.
final allProjectVisitsProvider = StreamProvider.autoDispose
    .family<List<SurveyVisit>, String>((ref, projectId) {
      final profile = ref.watch(authControllerProvider).profile;
      if (profile == null || !profile.isMemberOf(projectId)) {
        return Stream.value(const []);
      }
      return ref
          .watch(visitRepositoryProvider)
          .watchAllProjectVisits(projectId);
    });

/// The logged-in user's visit in progress on any transect, or null (T035).
final visitInProgressProvider = StreamProvider<SurveyVisit?>((ref) {
  final userId = ref.watch(authControllerProvider).profile?.id;
  if (userId == null) return Stream.value(null);
  return ref.watch(visitRepositoryProvider).watchInProgress(userId);
});

/// The visit in progress started on this phone, by any user, or null (T037).
/// Rebuilt when the logged-in user changes, so the device id is read again
/// after Remove data (which deletes it).
final deviceVisitInProgressProvider = StreamProvider<SurveyVisit?>((
  ref,
) async* {
  ref.watch(authControllerProvider.select((auth) => auth.profile?.id));
  // Everything from `ref` before the await: a login while it waits rebuilds
  // this provider, and the old `ref` may not be used any more.
  final repository = ref.watch(visitRepositoryProvider);
  final deviceId = await ref.watch(syncStateRepositoryProvider).deviceId();
  yield* repository.watchInProgressOnDevice(deviceId);
});

/// Number of observations recorded on a visit (T039's header); null while the
/// first count is loading.
final visitObservationCountProvider = StreamProvider.family<int, String>(
  (ref, visitId) =>
      ref.watch(visitRepositoryProvider).watchObservationCount(visitId),
);
