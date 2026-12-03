import 'dart:convert';
import 'dart:math';

import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mobile/core/db/app_database.dart';
import 'package:mobile/core/db/sync_columns.dart';
import 'package:mobile/core/db/sync_queue.dart';
import 'package:mobile/core/db/sync_status.dart';
import 'package:mobile/core/sync/sync_api.dart';
import 'package:mobile/core/sync/sync_state_repository.dart';
import 'package:uuid/uuid.dart';

/// What a queue item asks the server to do. [wireName] is the server's name
/// for it (D-050) and what `sync_queue.operation` stores.
enum SyncOperation {
  create,
  update,
  delete,
  createBatch;

  String get wireName => this == createBatch ? 'create_batch' : name;
}

/// The only place that changes a synced row. The row and its queue item are
/// written in one transaction, so both exist or neither does.
///
/// `entityType` is both the server's entity type and the local table name
/// (e.g. `survey_visit`). That table has the [SyncColumns] and an `id` column.
class SyncRepository {
  SyncRepository(this._db);
  final AppDatabase _db;

  /// Same database, so its writes join a running [_db] transaction.
  late final _syncState = SyncStateRepository(_db);

  /// Most rows in one `create_batch` item.
  static const maxBatchRows = 500;

  /// Writes one change to a synced row and queues it, atomically.
  ///
  /// [writeRow] upserts the row (create and update only); this method then sets
  /// `sync_status = pending`. A delete is a soft delete, except when it cancels
  /// a create the server never saw: then the row is removed.
  ///
  /// [payload] has server field names and UTC ISO dates. [baseVersion] is the
  /// row's `serverVersion`, null for a create. With [mergeUpdate] false an
  /// update is always queued as its own item and never merged into an unsent
  /// one, so it keeps its place in the queue (a photo that becomes primary must
  /// be sent after the old primary's unset, D-072).
  Future<void> write({
    required String projectId,
    required String entityType,
    required String entityId,
    required SyncOperation operation,
    required Map<String, Object?> payload,
    int? baseVersion,
    bool mergeUpdate = true,
    Future<void> Function()? writeRow,
  }) {
    if (operation == SyncOperation.createBatch) {
      throw ArgumentError('Use writeBatch for create_batch');
    }
    if (operation != SyncOperation.delete && writeRow == null) {
      throw ArgumentError('writeRow is required for ${operation.name}');
    }
    return _db.transaction(() async {
      // Queue item first: a throw below rolls it back with the row.
      final cancelledCreate = await _enqueue(
        projectId: projectId,
        entityType: entityType,
        entityId: entityId,
        operation: operation,
        payload: payload,
        baseVersion: baseVersion,
        mergeUpdate: mergeUpdate,
      );

      if (operation == SyncOperation.delete) {
        if (cancelledCreate) {
          await _db.customUpdate(
            'DELETE FROM "$entityType" WHERE id = ?',
            variables: [Variable.withString(entityId)],
            updates: _tablesOf(entityType),
          );
        } else {
          await _db.customUpdate(
            'UPDATE "$entityType" SET deleted_at = ?, sync_status = ? WHERE id = ?',
            variables: [
              Variable.withString(DateTime.now().toUtc().toIso8601String()),
              Variable.withString(SyncStatus.pending.name),
              Variable.withString(entityId),
            ],
            updates: _tablesOf(entityType),
          );
        }
      } else {
        await writeRow!();
        await _db.customUpdate(
          'UPDATE "$entityType" SET sync_status = ? WHERE id = ?',
          variables: [
            Variable.withString(SyncStatus.pending.name),
            Variable.withString(entityId),
          ],
          updates: _tablesOf(entityType),
        );
      }
    });
  }

  /// Puts a rejected [item] back in the queue under a new `mutationId` (the
  /// server answers a resent id with the same rejection, D-050) and marks its
  /// row `pending`. `retryCount` 0 makes the item unsent again, so new edits
  /// may merge into it: nothing has been sent under the new id.
  Future<void> retry(SyncQueueItem item) {
    return _db.transaction(() async {
      final query1 = _db.syncQueue.update()
        ..where((t) => t.seq.equals(item.seq));
      await query1.write(
        SyncQueueCompanion(
          status: const Value(QueueStatus.queued),
          mutationId: Value(const Uuid().v4()),
          retryCount: const Value(0),
          nextAttemptAt: const Value(null),
          lastError: const Value(null),
        ),
      );
      await _setRowStatus(item, SyncStatus.pending);
    });
  }

  /// Throws away a rejected [item] and every other queue item of its entity
  /// (later ones were built on it). Three outcomes:
  /// - `create_batch`: the child rows of every batch of the parent are deleted.
  /// - A create the server never had (`server_version` null): the row is
  ///   deleted. For a visit its track points, observations, plant records,
  ///   habitat features, focal follows and their queued items go too, or they
  ///   would be pushed for a visit the server never gets (T036, T045, T052,
  ///   T054, T090). A focal follow takes its positions and events with it, and
  ///   an observation its focal follow.
  /// - Otherwise the row becomes `synced` and the project's pull cursor goes
  ///   back to 0, so the next pull brings the server's version back.
  Future<void> discard(SyncQueueItem item) {
    return _db.transaction(() async {
      final queryDelete = _db.syncQueue.delete()
        ..where(
          (t) =>
              t.entityType.equals(item.entityType) &
              t.entityId.equals(item.entityId),
        );
      final items = await queryDelete.goAndReturn();

      if (item.operation == SyncOperation.createBatch.wireName) {
        // The parent's other batches were deleted above too, so their rows go
        // as well: a row without a queue item would stay `pending` for ever.
        for (final deleted in items) {
          final json = jsonDecode(deleted.payload) as Map<String, dynamic>;
          final rows = json['rows'] as List;
          final ids = [for (final row in rows) (row as Map)['id'] as String];
          if (ids.isEmpty) continue;
          final marks = List.filled(ids.length, '?').join(', ');
          await _db.customUpdate(
            'DELETE FROM "${item.entityType}" WHERE id IN ($marks)',
            variables: [for (final id in ids) Variable.withString(id)],
            updates: _tablesOf(item.entityType),
          );
        }
        return;
      }

      final row = await _db
          .customSelect(
            'SELECT server_version FROM "${item.entityType}" WHERE id = ?',
            variables: [Variable.withString(item.entityId)],
          )
          .getSingleOrNull();
      final wasCreate = items.any(
        (i) => i.operation == SyncOperation.create.wireName,
      );
      if (wasCreate && row?.readNullable<int>('server_version') == null) {
        if (item.entityType == 'survey_visit') {
          final trackBatches = _db.syncQueue.delete()
            ..where(
              (t) =>
                  t.entityType.equals('survey_track_point') &
                  t.entityId.equals(item.entityId),
            );
          await trackBatches.go();
          final trackPoints = _db.surveyTrackPoints.delete()
            ..where((t) => t.surveyVisitId.equals(item.entityId));
          await trackPoints.go();
          // An observation cannot reach the server before its visit, so all of
          // the visit's observations are unsent too.
          final observations = await (_db.select(
            _db.butterflyObservations,
          )..where((t) => t.surveyVisitId.equals(item.entityId))).get();
          final observationIds = [for (final o in observations) o.id];
          final observationItems = _db.syncQueue.delete()
            ..where(
              (t) =>
                  t.entityType.equals('butterfly_observation') &
                  t.entityId.isIn(observationIds),
            );
          await observationItems.go();
          final observationRows = _db.butterflyObservations.delete()
            ..where((t) => t.surveyVisitId.equals(item.entityId));
          await observationRows.go();
          // The same for the visit's plant records (T052), with their photos.
          final plants = await (_db.select(
            _db.plantResourceObservations,
          )..where((t) => t.surveyVisitId.equals(item.entityId))).get();
          await _dropUnsentPlants([for (final p in plants) p.id]);
          // And its habitat features (T054): no photos or links hang on them.
          final habitats = await (_db.select(
            _db.habitatFeatures,
          )..where((t) => t.surveyVisitId.equals(item.entityId))).get();
          final habitatItems = _db.syncQueue.delete()
            ..where(
              (t) =>
                  t.entityType.equals('habitat_feature') &
                  t.entityId.isIn([for (final h in habitats) h.id]),
            );
          await habitatItems.go();
          final habitatRows = _db.habitatFeatures.delete()
            ..where((t) => t.surveyVisitId.equals(item.entityId));
          await habitatRows.go();
          // And its focal follows (T090).
          final follows = await (_db.select(
            _db.focalFollowSessions,
          )..where((t) => t.surveyVisitId.equals(item.entityId))).get();
          await _dropFollows([for (final f in follows) f.id]);
        }
        if (item.entityType == 'butterfly_observation') {
          final follows = await (_db.select(
            _db.focalFollowSessions,
          )..where((t) => t.observationId.equals(item.entityId))).get();
          await _dropFollows([for (final f in follows) f.id]);
        }
        if (item.entityType == 'focal_follow_session') {
          await dropFollowChildren([item.entityId]);
        }
        if (item.entityType == 'plant_resource_observation') {
          await _dropUnsentPlants([item.entityId]);
        }
        await _db.customUpdate(
          'DELETE FROM "${item.entityType}" WHERE id = ?',
          variables: [Variable.withString(item.entityId)],
          updates: _tablesOf(item.entityType),
        );
        return;
      }

      await _setRowStatus(item, SyncStatus.synced);
      await _syncState.setLastPullCursor(item.projectId, 0);
    });
  }

  /// Removes the positions and events of focal follows the server never had,
  /// rows and queue items (T090): nothing could ever accept them. The sessions
  /// themselves stay.
  Future<void> dropFollowChildren(List<String> sessionIds) {
    return _db.transaction(() async {
      if (sessionIds.isEmpty) return;
      final events = await (_db.select(
        _db.trajectoryEvents,
      )..where((t) => t.sessionId.isIn(sessionIds))).get();
      // A point batch's `entityId` is its session, an event's is its own id.
      await (_db.delete(_db.syncQueue)..where(
            (t) =>
                (t.entityType.equals('focal_follow_point') &
                    t.entityId.isIn(sessionIds)) |
                (t.entityType.equals('trajectory_event') &
                    t.entityId.isIn([for (final e in events) e.id])),
          ))
          .go();
      await (_db.delete(
        _db.focalFollowPoints,
      )..where((t) => t.sessionId.isIn(sessionIds))).go();
      await (_db.delete(
        _db.trajectoryEvents,
      )..where((t) => t.sessionId.isIn(sessionIds))).go();
    });
  }

  /// Removes focal follows the server never had, with [dropFollowChildren].
  /// Runs inside [discard]'s transaction.
  Future<void> _dropFollows(List<String> sessionIds) async {
    if (sessionIds.isEmpty) return;
    await dropFollowChildren(sessionIds);
    await (_db.delete(_db.syncQueue)..where(
          (t) =>
              t.entityType.equals('focal_follow_session') &
              t.entityId.isIn(sessionIds),
        ))
        .go();
    await (_db.delete(
      _db.focalFollowSessions,
    )..where((t) => t.id.isIn(sessionIds))).go();
  }

  /// Removes plant records the server never had, and what hangs on them
  /// (T052): their photos (rows and queue items), and the links from local
  /// observations and focal follow events (T090). Those keep existing, so the
  /// link is cleared in the row and in their queued payloads
  /// (`host_plant_record`, `nectar_plant_record`, `plant_resource`), or the
  /// server would reject them for pointing at a record it does not know. Runs
  /// inside [discard]'s transaction.
  Future<void> _dropUnsentPlants(List<String> plantIds) async {
    if (plantIds.isEmpty) return;

    final photos = await (_db.select(
      _db.photos,
    )..where((t) => t.plantResourceId.isIn(plantIds))).get();
    final photoIds = [for (final photo in photos) photo.id];
    await (_db.delete(_db.syncQueue)..where(
          (t) => t.entityType.equals('photo') & t.entityId.isIn(photoIds),
        ))
        .go();
    await (_db.delete(
      _db.photos,
    )..where((t) => t.plantResourceId.isIn(plantIds))).go();

    final linked =
        await (_db.select(_db.butterflyObservations)..where(
              (t) =>
                  t.hostPlantRecordId.isIn(plantIds) |
                  t.nectarPlantRecordId.isIn(plantIds),
            ))
            .get();
    for (final observation in linked) {
      await (_db.update(
        _db.butterflyObservations,
      )..where((t) => t.id.equals(observation.id))).write(
        ButterflyObservationsCompanion(
          hostPlantRecordId: Value(
            plantIds.contains(observation.hostPlantRecordId)
                ? null
                : observation.hostPlantRecordId,
          ),
          nectarPlantRecordId: Value(
            plantIds.contains(observation.nectarPlantRecordId)
                ? null
                : observation.nectarPlantRecordId,
          ),
        ),
      );
    }
    final queued =
        await (_db.select(_db.syncQueue)..where(
              (t) =>
                  t.entityType.equals('butterfly_observation') &
                  t.entityId.isIn([for (final o in linked) o.id]),
            ))
            .get();
    for (final queueItem in queued) {
      final payload = jsonDecode(queueItem.payload) as Map<String, dynamic>;
      var changed = false;
      for (final key in ['host_plant_record', 'nectar_plant_record']) {
        if (plantIds.contains(payload[key])) {
          payload[key] = null;
          changed = true;
        }
      }
      if (!changed) continue;
      await (_db.update(_db.syncQueue)
            ..where((t) => t.seq.equals(queueItem.seq)))
          .write(SyncQueueCompanion(payload: Value(jsonEncode(payload))));
    }

    final events = await (_db.select(
      _db.trajectoryEvents,
    )..where((t) => t.plantResourceId.isIn(plantIds))).get();
    await (_db.update(_db.trajectoryEvents)
          ..where((t) => t.plantResourceId.isIn(plantIds)))
        .write(const TrajectoryEventsCompanion(plantResourceId: Value(null)));
    final queuedEvents =
        await (_db.select(_db.syncQueue)..where(
              (t) =>
                  t.entityType.equals('trajectory_event') &
                  t.entityId.isIn([for (final e in events) e.id]),
            ))
            .get();
    for (final queueItem in queuedEvents) {
      final payload = jsonDecode(queueItem.payload) as Map<String, dynamic>;
      if (!plantIds.contains(payload['plant_resource'])) continue;
      payload['plant_resource'] = null;
      await (_db.update(_db.syncQueue)
            ..where((t) => t.seq.equals(queueItem.seq)))
          .write(SyncQueueCompanion(payload: Value(jsonEncode(payload))));
    }

    await (_db.delete(_db.syncQueue)..where(
          (t) =>
              t.entityType.equals('plant_resource_observation') &
              t.entityId.isIn(plantIds),
        ))
        .go();
    await (_db.delete(
      _db.plantResourceObservations,
    )..where((t) => t.id.isIn(plantIds))).go();
  }

  /// Queues child rows (track points) as `create_batch` items of at most
  /// [maxBatchRows]. [entityType] is the child table (`survey_track_point`);
  /// [parentId] (the visit, D-050) is the queue's `entityId`. [rows] have
  /// server field names and their own `id`; [writeRows] inserts them locally.
  /// An unsent batch of the same parent is filled up first.
  Future<void> writeBatch({
    required String projectId,
    required String entityType,
    required String parentId,
    required List<Map<String, Object?>> rows,
    required Future<void> Function() writeRows,
  }) {
    return _db.transaction(() async {
      if (rows.isEmpty) return;
      var rest = rows;

      final latest = await _latestItem(entityType, parentId);
      if (latest != null &&
          latest.operation == SyncOperation.createBatch.wireName &&
          _isUnsent(latest)) {
        final stored = jsonDecode(latest.payload) as Map<String, dynamic>;
        final storedRows = List<Object?>.from(stored['rows'] as List);
        final room = maxBatchRows - storedRows.length;
        if (room > 0) {
          final take = rest.length < room ? rest.length : room;
          storedRows.addAll(rest.take(take));
          rest = rest.sublist(take);
          await (_db.update(
            _db.syncQueue,
          )..where((t) => t.seq.equals(latest.seq))).write(
            SyncQueueCompanion(
              payload: Value(jsonEncode({'rows': storedRows})),
            ),
          );
        }
      }

      for (var start = 0; start < rest.length; start += maxBatchRows) {
        final end = start + maxBatchRows < rest.length
            ? start + maxBatchRows
            : rest.length;
        await _insertItem(
          projectId: projectId,
          entityType: entityType,
          entityId: parentId,
          operation: SyncOperation.createBatch,
          payload: {'rows': rest.sublist(start, end)},
        );
      }

      await writeRows();

      final ids = [for (final row in rows) row['id'] as String];
      for (var start = 0; start < ids.length; start += maxBatchRows) {
        final chunk = ids.sublist(
          start,
          start + maxBatchRows < ids.length ? start + maxBatchRows : ids.length,
        );
        final marks = List.filled(chunk.length, '?').join(', ');
        await _db.customUpdate(
          'UPDATE "$entityType" SET sync_status = ? WHERE id IN ($marks)',
          variables: [
            Variable.withString(SyncStatus.pending.name),
            for (final id in chunk) Variable.withString(id),
          ],
          updates: _tablesOf(entityType),
        );
      }
    });
  }

  /// Takes the child row [rowId] of [parentId] out of a `create_batch` item
  /// that was never sent, and deletes the local row (T090, Undo of a tapped
  /// position). A batch left empty is removed. Returns false, changing
  /// nothing, when no unsent batch holds the row: the server may have it.
  Future<bool> removeBatchRow({
    required String entityType,
    required String parentId,
    required String rowId,
  }) {
    return _db.transaction(() async {
      final items =
          await (_db.select(_db.syncQueue)..where(
                (t) =>
                    t.entityType.equals(entityType) &
                    t.entityId.equals(parentId),
              ))
              .get();
      for (final item in items) {
        if (!_isUnsent(item)) continue;
        final json = jsonDecode(item.payload) as Map<String, dynamic>;
        final rows = json['rows'] as List;
        final kept = [
          for (final row in rows)
            if ((row as Map)['id'] != rowId) row,
        ];
        if (kept.length == rows.length) continue;

        final queued = _db.syncQueue;
        if (kept.isEmpty) {
          await (_db.delete(queued)..where((t) => t.seq.equals(item.seq))).go();
        } else {
          await (_db.update(
            queued,
          )..where((t) => t.seq.equals(item.seq))).write(
            SyncQueueCompanion(payload: Value(jsonEncode({'rows': kept}))),
          );
        }
        await _db.customUpdate(
          'DELETE FROM "$entityType" WHERE id = ?',
          variables: [Variable.withString(rowId)],
          updates: _tablesOf(entityType),
        );
        return true;
      }
      return false;
    });
  }

  /// The `seq` of the newest queue item, or 0 when the queue is empty.
  Future<int> lastSeq() async {
    final newest = _db.syncQueue.seq.max();
    final query = _db.selectOnly(_db.syncQueue)..addColumns([newest]);
    final row = await query.getSingle();
    return row.read(newest) ?? 0;
  }

  /// Changes not yet synced: every item in the queue, in any status. Items
  /// leave the queue only when the server accepted them.
  Future<int> unsyncedCount() => _db.syncQueue.count().getSingle();

  /// Live version of [unsyncedCount]: emits again whenever the queue changes.
  /// With [projectId] it counts only that project's items.
  Stream<int> watchUnsyncedCount({String? projectId}) {
    return _db.syncQueue
        .count(
          where: projectId == null
              ? null
              : (t) => t.projectId.equals(projectId),
        )
        .watchSingle();
  }

  /// Queues the change, merging into the entity's last item when allowed.
  /// Returns true when a delete cancelled a queued create (and the queue items
  /// that followed it).
  Future<bool> _enqueue({
    required String projectId,
    required String entityType,
    required String entityId,
    required SyncOperation operation,
    required Map<String, Object?> payload,
    required int? baseVersion,
    required bool mergeUpdate,
  }) async {
    // A delete cancels a create the server never saw, together with every
    // later update of it (a photo made primary before its first push has an
    // update item of its own, see `mergeUpdate`). Nothing of the entity may
    // have been sent: a sent item may already be applied.
    if (operation == SyncOperation.delete) {
      final items =
          await (_db.select(_db.syncQueue)..where(
                (t) =>
                    t.entityType.equals(entityType) &
                    t.entityId.equals(entityId),
              ))
              .get();
      final hasUnsentCreate = items.any(
        (i) => i.operation == SyncOperation.create.wireName && _isUnsent(i),
      );
      if (hasUnsentCreate && items.every(_isUnsent)) {
        await (_db.delete(_db.syncQueue)..where(
              (t) =>
                  t.entityType.equals(entityType) & t.entityId.equals(entityId),
            ))
            .go();
        return true;
      }
    }

    final latest = await _latestItem(entityType, entityId);

    // Merge only into an unsent item. A sent one may already be applied under
    // its mutationId, and the server would answer `duplicate` to merged changes.
    if (latest != null && _isUnsent(latest)) {
      final latestIsCreate = latest.operation == SyncOperation.create.wireName;
      final latestIsUpdate = latest.operation == SyncOperation.update.wireName;

      if ((latestIsCreate || latestIsUpdate) &&
          operation == SyncOperation.update &&
          mergeUpdate) {
        // Keeps seq, mutationId and baseVersion; the seq keeps queue order.
        final old = jsonDecode(latest.payload) as Map<String, dynamic>;
        await (_db.update(
          _db.syncQueue,
        )..where((t) => t.seq.equals(latest.seq))).write(
          SyncQueueCompanion(payload: Value(jsonEncode({...old, ...payload}))),
        );
        return false;
      }
    }

    await _insertItem(
      projectId: projectId,
      entityType: entityType,
      entityId: entityId,
      operation: operation,
      payload: payload,
      baseVersion: baseVersion,
    );
    return false;
  }

  Future<void> _insertItem({
    required String projectId,
    required String entityType,
    required String entityId,
    required SyncOperation operation,
    required Map<String, Object?> payload,
    int? baseVersion,
  }) async {
    await _db
        .into(_db.syncQueue)
        .insert(
          SyncQueueCompanion.insert(
            mutationId: const Uuid().v4(),
            projectId: projectId,
            entityType: entityType,
            entityId: entityId,
            operation: operation.wireName,
            baseVersion: Value(baseVersion),
            payload: jsonEncode(payload),
            createdAt: DateTime.now().toUtc(),
            status: QueueStatus.queued,
          ),
        );
  }

  /// The newest queue item (highest seq) of an entity, or null.
  Future<SyncQueueItem?> _latestItem(String entityType, String entityId) {
    return (_db.select(_db.syncQueue)
          ..where(
            (t) =>
                t.entityType.equals(entityType) & t.entityId.equals(entityId),
          )
          ..orderBy([(t) => OrderingTerm.desc(t.seq)])
          ..limit(1))
        .getSingleOrNull();
  }

  /// Puts items left `inFlight` by an interrupted run back to `queued`, with
  /// `retryCount` raised so they no longer count as unsent (see [_isUnsent]).
  /// They keep their `mutationId`: if the server did apply them, the resend
  /// comes back as `duplicate`. Call it at the start of every run.
  Future<void> recoverInFlight() {
    return _db.transaction(() async {
      await (_db.update(
        _db.syncQueue,
      )..where((t) => t.status.equalsValue(QueueStatus.inFlight))).write(
        SyncQueueCompanion.custom(
          status: Constant(QueueStatus.queued.name),
          retryCount: _db.syncQueue.retryCount + const Constant(1),
          nextAttemptAt: const Constant<DateTime>(null),
        ),
      );
    });
  }

  /// The next items to push: `queued` ones in `seq` order, at most [max]. Items
  /// of an entity with a `conflict` item are held back (skipped), and so are
  /// the positions of a focal follow that is still running: the server cannot
  /// delete a position, so Undo only works while it is here (T090). The batch
  /// stops, rather than skips, at the first item that is not due yet (unless
  /// [ignoreBackoff]) and before an `update` or `delete` of an entity that is
  /// already in the batch, so later items never overtake earlier ones.
  Future<List<SyncQueueItem>> nextBatch({
    required bool ignoreBackoff,
    int max = 100,
  }) {
    return _db.transaction(() async {
      final queued =
          await (_db.select(_db.syncQueue)
                ..where((t) => t.status.equalsValue(QueueStatus.queued))
                ..orderBy([(t) => OrderingTerm.asc(t.seq)]))
              .get();
      final conflicts = await (_db.select(
        _db.syncQueue,
      )..where((t) => t.status.equalsValue(QueueStatus.conflict))).get();

      final held = {for (final item in conflicts) _entityKey(item)};
      final running = await (_db.select(
        _db.focalFollowSessions,
      )..where((s) => s.endedAt.isNull() & s.deletedAt.isNull())).get();
      for (final session in running) {
        held.add('focal_follow_point/${session.id}');
      }
      final batchKeys = <String>{};
      final batch = <SyncQueueItem>[];
      final now = DateTime.now();

      for (final item in queued) {
        final key = _entityKey(item);
        if (held.contains(key)) continue;

        final due = item.nextAttemptAt;
        if (!ignoreBackoff && due != null && due.isAfter(now)) break;

        final changesExisting =
            item.operation == SyncOperation.update.wireName ||
            item.operation == SyncOperation.delete.wireName;
        if (changesExisting && batchKeys.contains(key)) break;

        batch.add(item);
        batchKeys.add(key);
        if (batch.length == max) break;
      }
      return batch;
    });
  }

  /// Identifies the entity a queue item belongs to.
  String _entityKey(SyncQueueItem item) =>
      '${item.entityType}/${item.entityId}';

  /// Marks [items] as being sent (`inFlight`) and returns them as they are in
  /// the queue now. Only `status` changes, so an edit merged into an item's
  /// payload in the meantime is never overwritten. An edit can still have been
  /// merged between [nextBatch] and this call, so send the returned items, not
  /// [items]. An item that was cancelled in that gap is not returned.
  Future<List<SyncQueueItem>> markSending(List<SyncQueueItem> items) {
    return _db.transaction(() async {
      final seqs = items.map((element) => element.seq).toList();
      await (_db.update(_db.syncQueue)..where((t) => t.seq.isIn(seqs))).write(
        SyncQueueCompanion(status: Value(QueueStatus.inFlight)),
      );
      return (_db.select(_db.syncQueue)
            ..where((t) => t.seq.isIn(seqs))
            ..orderBy([(t) => OrderingTerm.asc(t.seq)]))
          .get();
    });
  }

  /// Puts [items] back to `queued` after a failed push: `retryCount` goes up,
  /// `nextAttemptAt` is set by [backoffDelay], and [error] is kept in
  /// `lastError`. The payload and `mutationId` stay as they are, so the resend
  /// is recognised by the server if the first attempt got through.
  Future<void> markNetworkFailure(List<SyncQueueItem> items, Object error) {
    return _db.transaction(() async {
      for (final item in items) {
        final retries = item.retryCount + 1;
        await (_db.update(
          _db.syncQueue,
        )..where((t) => t.seq.equals(item.seq))).write(
          SyncQueueCompanion(
            status: Value(QueueStatus.queued),
            retryCount: Value(retries),
            nextAttemptAt: Value(
              DateTime.now().toUtc().add(backoffDelay(retries)),
            ),
            lastError: Value(error.toString()),
          ),
        );
      }
    });
  }

  /// Applies the server's answers to a pushed batch, matching them to [items]
  /// by `mutationId`. Accepted items leave the queue; `conflict` and `rejected`
  /// ones stay in it with that status (and so does their row). An item with no
  /// answer is treated as a network failure. All of it is one transaction.
  Future<void> applyPushResults(
    List<SyncQueueItem> items,
    List<PushResult> results,
  ) {
    return _db.transaction(() async {
      final byId = {for (final result in results) result.mutationId: result};
      final unanswered = <SyncQueueItem>[];

      for (final item in items) {
        final result = byId[item.mutationId];
        if (result == null) {
          unanswered.add(item);
          continue;
        }
        switch (result.status) {
          case PushResultStatus.applied:
          case PushResultStatus.merged:
          case PushResultStatus.duplicate:
            await _applyAccepted(item, result.serverVersion);
          case PushResultStatus.conflict:
            await _holdItem(item, QueueStatus.conflict, SyncStatus.conflict);
          case PushResultStatus.rejected:
            await _holdItem(
              item,
              QueueStatus.rejected,
              SyncStatus.rejected,
              error: result.errors,
            );
        }
      }

      await markNetworkFailure(unanswered, 'no result from the server');
    });
  }

  /// The server has this change: drop the item, record the row's new version,
  /// and rebase the entity's later items onto it. The row is `synced` only when
  /// nothing else is queued for it. A `create_batch` has no version and its
  /// `entityId` is the parent, so it marks the child rows listed in its payload.
  Future<void> _applyAccepted(SyncQueueItem item, int? serverVersion) async {
    await (_db.delete(
      _db.syncQueue,
    )..where((t) => t.seq.equals(item.seq))).go();

    if (item.operation == SyncOperation.createBatch.wireName) {
      final payload = jsonDecode(item.payload) as Map<String, dynamic>;
      final ids = [
        for (final row in payload['rows'] as List)
          (row as Map<String, dynamic>)['id'] as String,
      ];
      if (ids.isEmpty) return;
      final marks = List.filled(ids.length, '?').join(', ');
      await _db.customUpdate(
        'UPDATE "${item.entityType}" SET sync_status = ? WHERE id IN ($marks)',
        variables: [
          Variable.withString(SyncStatus.synced.name),
          for (final id in ids) Variable.withString(id),
        ],
        updates: _tablesOf(item.entityType),
      );
      return;
    }

    if (serverVersion != null) {
      await _db.customUpdate(
        'UPDATE "${item.entityType}" SET server_version = ? WHERE id = ?',
        variables: [
          Variable.withInt(serverVersion),
          Variable.withString(item.entityId),
        ],
        updates: _tablesOf(item.entityType),
      );
      // A later update or delete was queued before the version was known.
      await (_db.update(_db.syncQueue)..where(
            (t) =>
                t.entityType.equals(item.entityType) &
                t.entityId.equals(item.entityId) &
                t.operation.isIn([
                  SyncOperation.update.wireName,
                  SyncOperation.delete.wireName,
                ]),
          ))
          .write(SyncQueueCompanion(baseVersion: Value(serverVersion)));
    }

    final left =
        await (_db.select(_db.syncQueue)..where(
              (t) =>
                  t.entityType.equals(item.entityType) &
                  t.entityId.equals(item.entityId),
            ))
            .get();
    if (left.isEmpty) {
      await _setRowStatus(item, SyncStatus.synced);
    }
  }

  /// Keeps [item] in the queue with [queueStatus] (`conflict` or `rejected`),
  /// stores [error] as its `lastError` when given, and gives its row
  /// [rowStatus]. For a `create_batch` the row update matches nothing.
  Future<void> _holdItem(
    SyncQueueItem item,
    QueueStatus queueStatus,
    SyncStatus rowStatus, {
    String? error,
  }) async {
    await (_db.update(
      _db.syncQueue,
    )..where((t) => t.seq.equals(item.seq))).write(
      SyncQueueCompanion(
        status: Value(queueStatus),
        lastError: Value.absentIfNull(error),
      ),
    );
    await _setRowStatus(item, rowStatus);
  }

  /// Sets `sync_status` on the item's entity row.
  Future<void> _setRowStatus(SyncQueueItem item, SyncStatus status) {
    return _db.customUpdate(
      'UPDATE "${item.entityType}" SET sync_status = ? WHERE id = ?',
      variables: [
        Variable.withString(status.name),
        Variable.withString(item.entityId),
      ],
      updates: _tablesOf(item.entityType),
    );
  }

  /// Every local table by its SQL name (`survey_visit`, ...). Built once, on
  /// first use: the tables do not change while the app runs.
  late final Map<String, TableInfo> _tablesByName = {
    for (final table in _db.allTables) table.actualTableName: table,
  };

  /// The Drift table behind [entityType], as a set for `customUpdate`'s
  /// `updates:`: raw SQL does not tell Drift which table changed, and without it
  /// the screens watching that table would not refresh (D-051). Empty when the
  /// type has no local table.
  Set<TableInfo> _tablesOf(String entityType) {
    final table = _tablesByName[entityType];
    return table == null ? {} : {table};
  }

  /// True while an item has not been sent. T030 must raise `retryCount` or set
  /// `inFlight` before sending, or this goes wrong.
  bool _isUnsent(SyncQueueItem item) =>
      item.status == QueueStatus.queued && item.retryCount == 0;
}

/// How long to wait before the next attempt: `min(2^retryCount s, 900 s)`
/// times a random factor between 0.8 and 1.2, so clients do not retry in step.
/// The exponent is capped first so a large [retryCount] cannot overflow. Pass
/// [random] to get a repeatable result.
Duration backoffDelay(int retryCount, [Random? random]) {
  final n = min(retryCount, 10);
  final base = min(1 << n, 900);
  final jitter = 0.8 + 0.4 * (random ?? Random()).nextDouble();
  return Duration(milliseconds: (base * jitter * 1000).round());
}

final syncRepositoryProvider = Provider<SyncRepository>(
  (ref) => SyncRepository(ref.watch(appDatabaseProvider)),
);
