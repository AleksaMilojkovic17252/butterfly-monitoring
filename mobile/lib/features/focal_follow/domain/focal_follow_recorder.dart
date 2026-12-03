import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:mobile/core/db/app_database.dart';
import 'package:mobile/core/location/location_message.dart';
import 'package:mobile/core/location/location_provider.dart';
import 'package:mobile/core/location/location_source.dart';
import 'package:mobile/core/location/usable_fix.dart';
import 'package:mobile/features/auth/domain/auth_controller.dart';
import 'package:mobile/features/auth/domain/auth_state.dart';
import 'package:mobile/features/focal_follow/data/focal_follow_repository.dart';
import 'package:mobile/features/focal_follow/domain/follow_stats.dart';
import 'package:mobile/features/proposals/data/route_recording_repository.dart';
import 'package:mobile/features/transects/data/transect_repository.dart';
import 'package:mobile/features/visits/data/visit_repository.dart';
import 'package:mobile/features/visits/domain/tracking_controller.dart';

/// Why a follow on the visit [visitId] (null: off a visit) cannot have the
/// GPS, or null when it can. geolocator keeps one position stream for the app
/// (D-087), so while a visit runs on this phone only a follow of that visit is
/// possible, and none while a route is being recorded.
String? followBlock({
  required SurveyVisit? deviceVisit,
  required RouteRecording? recording,
  required String? visitId,
}) {
  if (deviceVisit != null) {
    return deviceVisit.id == visitId
        ? null
        : 'Finish the visit in progress first.';
  }
  if (recording != null) return 'Finish or discard the route recording first.';
  return null;
}

/// [followBlock] with what is on the phone now, for the entry points.
final followBlockedProvider = Provider.family<String?, String?>(
  (ref, visitId) => followBlock(
    deviceVisit: ref.watch(deviceVisitInProgressProvider).value,
    recording: ref.watch(openRecordingProvider).value,
    visitId: visitId,
  ),
);

/// A follow that has been set up but has no position yet, so nothing is saved.
class PendingFollow {
  const PendingFollow({
    required this.projectId,
    required this.visit,
    required this.taxonId,
    required this.individualLabel,
    required this.userId,
  });
  final String projectId;

  /// The visit it belongs to; null off a visit.
  final SurveyVisit? visit;
  final String taxonId;
  final String individualLabel;
  final String userId;
}

/// What the follow recorder is doing, for the follow screen and the GPS
/// sharing in the map and the geometry capture. At most one of [pending] and
/// [sessionId] is set; with neither there is no follow.
class FocalFollowState {
  const FocalFollowState({
    this.pending,
    this.sessionId,
    this.visitId,
    this.mode = manualEstimate,
    this.ownStream = false,
    this.visitPaused = false,
    this.lastPosition,
    this.unsaved = const [],
    this.problem,
    this.saveProblem,
  });

  /// The follow waiting for its first position.
  final PendingFollow? pending;

  /// The open follow in the database.
  final String? sessionId;

  /// The follow's visit; null off a visit.
  final String? visitId;

  /// The chosen mode: `observer_gps` or `manual_estimate`.
  final String mode;

  /// True while the follow runs a GPS stream of its own (not the visit's).
  final bool ownStream;

  /// True while the follow's visit is paused: its tracker is off, so no GPS
  /// positions arrive. Taps still work.
  final bool visitPaused;

  /// The newest fix, in every mode: the observer's dot and the accuracy.
  final Position? lastPosition;

  /// Positions in the buffer, not in the database yet.
  final List<NewFollowPoint> unsaved;

  /// Why no fixes come in; null when all is well. The next fix clears it.
  final String? problem;

  /// Positions that could not be saved; stays for the rest of the follow.
  final String? saveProblem;

  /// True while there is a follow, saved or pending.
  bool get active => pending != null || sessionId != null;

  /// A copy with the given fields changed; the others are kept.
  FocalFollowState copyWith({
    String? mode,
    bool? ownStream,
    bool? visitPaused,
    Position? lastPosition,
    bool clearPosition = false,
    List<NewFollowPoint>? unsaved,
    String? problem,
    bool clearProblem = false,
    String? saveProblem,
  }) {
    return FocalFollowState(
      pending: pending,
      sessionId: sessionId,
      visitId: visitId,
      mode: mode ?? this.mode,
      ownStream: ownStream ?? this.ownStream,
      visitPaused: visitPaused ?? this.visitPaused,
      lastPosition: clearPosition ? null : lastPosition ?? this.lastPosition,
      unsaved: unsaved ?? this.unsaved,
      problem: clearProblem ? null : problem ?? this.problem,
      saveProblem: saveProblem ?? this.saveProblem,
    );
  }
}

/// Where the follow's fixes come from.
enum _Gps {
  /// No fixes: there is no follow, or the GPS belongs to something else.
  none,

  /// The tracker of the follow's visit, at the visit's interval.
  visit,

  /// A stream of its own, every second.
  own,
}

/// Records the focal follow in progress (T090).
///
/// A follow of a visit ends when the visit is finished or cancelled
/// (`VisitRepository`).
///
/// It follows [openFollowProvider]: the database row is the truth. An app that
/// was killed during a follow picks the row up at the next start, and the
/// sequence numbers continue. `App` watches this provider to keep it alive.
///
/// Before the first position there is no row yet, only [PendingFollow]. The
/// first usable GPS fix (GPS mode) or the first tap (Tap mode) saves the
/// observation and the session.
///
/// A position is either the observer's (GPS) or the butterfly's (Tap), never
/// both at once: the two in one path would zigzag between them. Switching
/// during the follow puts them one after the other.
///
/// One GPS stream (D-087): a follow of the visit being tracked takes the
/// tracker's fixes and never asks for its own stream. Otherwise it runs a 1 s
/// stream. GPS is on in both modes, for the dot and the accuracy; its fixes
/// are stored only in GPS mode.
///
/// GPS positions are buffered and written every [_flushPoints] positions or
/// every [_flushEvery], before a tap or an event, and on stop. A buffered
/// position is lost if the app is killed.
///
/// Everything that touches the buffer or the database runs one after another
/// ([_serial]), so sequence numbers stay in time order.
class FocalFollowRecorder extends Notifier<FocalFollowState> {
  static const _flushPoints = 10;
  static const _flushEvery = Duration(seconds: 30);
  static const _ownIntervalS = 1;

  /// A first fix older than this is the cached position some phones deliver
  /// first, not where the observer is now.
  static const _staleFix = Duration(seconds: 30);

  /// Used when the project protocol is not on the phone: the server's default
  /// `gps_accuracy_warning_m`.
  static const _defaultWarningM = 25.0;

  _Gps _gps = _Gps.none;
  StreamSubscription<Position>? _subscription;
  Timer? _flushTimer;
  final _buffer = <NewFollowPoint>[];
  int _nextSequenceNumber = 1;

  /// A fix that is not newer than this is dropped.
  DateTime? _lastFixAt;

  Future<void> _chain = Future.value();

  @override
  FocalFollowState build() {
    ref.listen(openFollowProvider, (_, next) {
      // Still loading: wait for the real answer (a row or null).
      if (next.isLoading) return;
      _background(_followSession);
    }, fireImmediately: true);
    // The follow's visit may start, finish or be cancelled, and a route
    // recording takes the GPS. Listening also keeps both providers running,
    // so their `.future` below completes.
    ref.listen(deviceVisitInProgressProvider, (_, _) {
      _background(_updateGps);
    });
    ref.listen(openRecordingProvider, (_, _) => _background(_updateGps));
    ref.listen(trackingControllerProvider.select((t) => t.lastPosition), (
      _,
      position,
    ) {
      if (position == null || _gps != _Gps.visit) return;
      _background(() => _onFix(position));
    });

    // The provider lives as long as the app, so this runs only when the app
    // goes away; the buffer cannot be written then.
    ref.onDispose(() {
      _subscription?.cancel();
      _flushTimer?.cancel();
    });
    return const FocalFollowState();
  }

  /// Sets a follow up and turns GPS on. Nothing is saved until the first
  /// position. Throws a [StateError] when a follow is already running or the
  /// GPS is taken ([followBlock]).
  Future<void> begin(PendingFollow pending, String mode) {
    return _serial(() async {
      if (state.active) {
        throw StateError('A focal follow is already in progress.');
      }
      final blocked = followBlock(
        deviceVisit: await ref.read(deviceVisitInProgressProvider.future),
        recording: await ref.read(openRecordingProvider.future),
        visitId: pending.visit?.id,
      );
      if (blocked != null) throw StateError(blocked);

      _lastFixAt = DateTime.now().toUtc().subtract(_staleFix);
      state = FocalFollowState(
        pending: pending,
        visitId: pending.visit?.id,
        mode: mode,
      );
      await _updateGps();
    });
  }

  /// Drops a follow that has no position yet (the user left the screen). Does
  /// nothing once it is saved.
  Future<void> cancelPending() {
    return _serial(() async {
      if (state.pending == null) return;
      await _stopGps();
      state = const FocalFollowState();
    });
  }

  /// Records where the observer tapped, in Tap mode.
  Future<void> addTap(LatLng place) {
    return _serial(() async {
      if (!state.active || state.mode == observerGps) return;
      final now = DateTime.now().toUtc();
      final pending = state.pending;
      if (pending != null) {
        await _createSession(
          pending,
          recordedAt: now,
          lat: place.latitude,
          lon: place.longitude,
          method: manualEstimate,
          accuracyM: null,
        );
        return;
      }
      // The buffered GPS positions first, so the numbers stay in time order.
      await _writeBuffer();
      _addToBuffer(
        recordedAt: now,
        lat: place.latitude,
        lon: place.longitude,
        method: manualEstimate,
        accuracyM: null,
      );
      await _writeBuffer();
    });
  }

  /// Switches between GPS and Tap. The mode button changes at once.
  Future<void> setMode(String mode) {
    state = state.copyWith(mode: mode);
    return _serial(() async {
      final id = state.sessionId;
      if (id == null) return;
      await ref.read(focalFollowRepositoryProvider).setPositionMethod(id, mode);
    });
  }

  /// Now, at the newest position: taken when "Log event" is pressed, so the
  /// event keeps that time and place however long the choice takes.
  Future<FollowMoment> moment() {
    return _serial(() async {
      final id = _openId();
      await _writeBuffer();
      return ref.read(focalFollowRepositoryProvider).momentNow(id);
    });
  }

  /// Records an event of [type] at [at] (from [moment]).
  Future<void> recordEvent(
    String type,
    FollowMoment at, {
    String? plantResourceId,
  }) {
    return _serial(
      () => ref
          .read(focalFollowRepositoryProvider)
          .addEvent(_openId(), type, at, plantResourceId: plantResourceId),
    );
  }

  /// Starts or ends a rest at [at]; true when one started.
  Future<bool> toggleRest(FollowMoment at) {
    return _serial(
      () => ref.read(focalFollowRepositoryProvider).toggleRest(_openId(), at),
    );
  }

  /// Takes back the latest event or tap and returns what to tell the
  /// observer, or null when there is nothing to undo.
  Future<String?> undo() {
    return _serial(() async {
      final id = _openId();
      await _writeBuffer();
      return ref.read(focalFollowRepositoryProvider).undoLast(id);
    });
  }

  /// Ends the follow and turns its GPS off. With [lostSight] the butterfly
  /// was lost from sight, at [lostAt].
  Future<void> stop({bool lostSight = false, FollowMoment? lostAt}) {
    return _serial(() async {
      final id = _openId();
      await _writeBuffer();
      await ref
          .read(focalFollowRepositoryProvider)
          .stop(
            id,
            chosenMethod: state.mode,
            lostSight: lostSight,
            lostAt: lostAt,
          );
      await ref.read(focalFollowRepositoryProvider).forgetIfEnded(id);
      await _reset();
    });
  }

  /// Writes the buffered positions now. For the Finish screen, before the
  /// visit and with it the follow ends.
  Future<void> flush() => _serial(_writeBuffer);

  /// Tries again after GPS stopped or never started (location off, permission
  /// refused). Asks for the permission again.
  Future<void> retry() {
    return _serial(() async {
      await _stopGps();
      await _updateGps(askPermission: true);
    });
  }

  /// Acts on the open follow, after [openFollowProvider] reported a change.
  /// The database is read again here: what the provider sent may be old by the
  /// time this runs.
  Future<void> _followSession() async {
    // The app may be going away: then there is nothing left to act on.
    if (!ref.mounted) return;
    final userId = ref.read(authControllerProvider).profile?.id;
    final session = userId == null
        ? null
        : await ref.read(focalFollowRepositoryProvider).openNow(userId);
    if (!ref.mounted) return;
    if (session == null) {
      // Idle or still pending: nothing to do.
      final id = state.sessionId;
      if (id == null) return;
      // Ended by something else (finish, cancel), deleted, or the user logged
      // out. After a logout it still runs and stays in the phone's list.
      await _writeBuffer();
      await ref.read(focalFollowRepositoryProvider).forgetIfEnded(id);
      await _reset();
      return;
    }
    if (session.id == state.sessionId) return;

    // A follow from an earlier run of the app: carry it on.
    await _writeBuffer();
    final repository = ref.read(focalFollowRepositoryProvider);
    _nextSequenceNumber = await repository.nextSequenceNumber(session.id);
    _lastFixAt = await repository.lastRecordedAt(session.id);
    state = FocalFollowState(
      sessionId: session.id,
      visitId: session.surveyVisitId,
      // A session saved as `mixed` is not a mode to choose: carry on in Tap.
      mode: session.positionMethod == observerGps
          ? observerGps
          : manualEstimate,
      ownStream: state.ownStream,
      lastPosition: state.lastPosition,
    );
    _startFlushTimer();
    await _updateGps();
  }

  /// Takes the GPS the follow should have now: the visit's tracker, its own
  /// stream or nothing. A running source is left alone when it still fits.
  Future<void> _updateGps({bool askPermission = false}) async {
    if (!state.active) return;
    // A follow that has just ended with its visit must not start a stream of
    // its own; [_followSession] is about to reset the recorder.
    final id = state.sessionId;
    if (id != null &&
        !await ref.read(focalFollowRepositoryProvider).isRunning(id)) {
      return;
    }
    final deviceVisit = await ref.read(deviceVisitInProgressProvider.future);
    final recording = await ref.read(openRecordingProvider.future);
    final blocked = followBlock(
      deviceVisit: deviceVisit,
      recording: recording,
      visitId: state.visitId,
    );
    final paused =
        deviceVisit != null &&
        deviceVisit.id == state.visitId &&
        deviceVisit.pausedAt != null;
    if (paused != state.visitPaused) {
      state = state.copyWith(visitPaused: paused);
    }
    final wanted = blocked != null
        ? _Gps.none
        : deviceVisit != null
        ? _Gps.visit
        : _Gps.own;
    if (wanted == _gps && blocked == null) return;

    await _stopGps();
    _gps = wanted;
    switch (wanted) {
      case _Gps.none:
        state = state.copyWith(problem: blocked);
      case _Gps.visit:
        // Shown on the map only; it is stored when the next fix arrives.
        state = state.copyWith(
          lastPosition: ref.read(trackingControllerProvider).lastPosition,
          clearProblem: true,
        );
      case _Gps.own:
        await _startOwnStream(askPermission);
    }
  }

  Future<void> _startOwnStream(bool askPermission) async {
    final failure = await checkLocationAllowed(
      ref.read(locationProvider),
      ask: askPermission,
    );
    if (failure != null) {
      state = state.copyWith(problem: locationMessage(failure));
      return;
    }
    _subscription = ref
        .read(locationSourceProvider)
        .positions(
          intervalS: _ownIntervalS,
          accuracy: LocationAccuracy.high,
          title: 'Focal follow',
          text: 'Recording your position every $_ownIntervalS s',
        )
        .listen(
          (position) => _background(() => _onFix(position)),
          onError: (Object error) {
            state = state.copyWith(problem: 'GPS error: $error');
          },
          onDone: () {
            _subscription = null;
            state = state.copyWith(ownStream: false, problem: 'GPS stopped.');
          },
        );
    state = state.copyWith(ownStream: true, clearProblem: true);
  }

  /// Ends the follow's own stream (and its notification). The visit's tracker
  /// is never touched.
  Future<void> _stopGps() async {
    await _subscription?.cancel();
    _subscription = null;
    _gps = _Gps.none;
    if (state.ownStream) state = state.copyWith(ownStream: false);
  }

  /// A fix from the tracker or from the follow's own stream.
  Future<void> _onFix(Position position) async {
    if (!state.active) return;
    final at = position.timestamp.toUtc();
    final last = _lastFixAt;
    if (last != null && !at.isAfter(last)) return;
    _lastFixAt = at;
    state = state.copyWith(lastPosition: position, clearProblem: true);
    if (state.mode == manualEstimate) return;

    final accuracy = _storedAccuracy(position.accuracy);
    final pending = state.pending;
    if (pending != null) {
      // Only a fix good enough for a route starts the follow.
      final protocol = await ref
          .read(transectRepositoryProvider)
          .watchProtocol(pending.projectId)
          .first;
      final warningM = protocol?.gpsAccuracyWarningM ?? _defaultWarningM;
      if (!isUsableAccuracy(accuracy, warningM)) return;
      await _createSession(
        pending,
        recordedAt: at,
        lat: position.latitude,
        lon: position.longitude,
        method: observerGps,
        accuracyM: accuracy,
      );
      return;
    }
    _addToBuffer(
      recordedAt: at,
      lat: position.latitude,
      lon: position.longitude,
      method: observerGps,
      accuracyM: accuracy,
    );
    if (_buffer.length >= _flushPoints) await _writeBuffer();
  }

  /// Saves the pending follow at its first position, then that position as
  /// point 1. The GPS keeps running.
  Future<void> _createSession(
    PendingFollow pending, {
    required DateTime recordedAt,
    required double lat,
    required double lon,
    required String method,
    required double? accuracyM,
  }) async {
    final id = await ref
        .read(focalFollowRepositoryProvider)
        .start(
          projectId: pending.projectId,
          visit: pending.visit,
          taxonId: pending.taxonId,
          individualLabel: pending.individualLabel,
          positionMethod: state.mode,
          lat: lat,
          lon: lon,
          accuracyM: accuracyM,
          startedAt: recordedAt,
          userId: pending.userId,
        );
    _nextSequenceNumber = 1;
    state = FocalFollowState(
      sessionId: id,
      visitId: state.visitId,
      mode: state.mode,
      ownStream: state.ownStream,
      visitPaused: state.visitPaused,
      lastPosition: state.lastPosition,
    );
    _addToBuffer(
      recordedAt: recordedAt,
      lat: lat,
      lon: lon,
      method: method,
      accuracyM: accuracyM,
    );
    await _writeBuffer();
    _startFlushTimer();
  }

  /// Puts a position in the buffer under the next sequence number.
  void _addToBuffer({
    required DateTime recordedAt,
    required double lat,
    required double lon,
    required String method,
    required double? accuracyM,
  }) {
    _buffer.add(
      NewFollowPoint(
        recordedAt: recordedAt,
        lat: lat,
        lon: lon,
        method: method,
        accuracyM: accuracyM,
        sequenceNumber: _nextSequenceNumber,
      ),
    );
    _nextSequenceNumber++;
    state = state.copyWith(unsaved: List.of(_buffer));
  }

  /// Writes the buffered positions of the open follow and empties the buffer.
  Future<void> _writeBuffer() async {
    final id = state.sessionId;
    if (id == null || _buffer.isEmpty) return;
    final points = List.of(_buffer);
    _buffer.clear();
    try {
      await ref.read(focalFollowRepositoryProvider).addPoints(id, points);
    } catch (error) {
      state = state.copyWith(
        saveProblem: 'Some positions could not be saved: $error',
      );
    }
    state = state.copyWith(unsaved: const []);
  }

  void _startFlushTimer() {
    _flushTimer?.cancel();
    _flushTimer = Timer.periodic(_flushEvery, (_) => _background(_writeBuffer));
  }

  /// Back to "no follow".
  Future<void> _reset() async {
    await _stopGps();
    _flushTimer?.cancel();
    _flushTimer = null;
    _buffer.clear();
    _lastFixAt = null;
    state = const FocalFollowState();
  }

  /// The open session's id; a [StateError] when there is none.
  String _openId() {
    final id = state.sessionId;
    if (id == null) throw StateError('No focal follow is in progress.');
    return id;
  }

  /// Runs [action] after everything asked before it. The caller gets its
  /// result or error; a failed action does not stop the later ones.
  Future<T> _serial<T>(Future<T> Function() action) {
    final result = _chain.then((_) => action());
    _chain = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  /// [_serial] for what no screen waits for: an error is shown as a problem.
  void _background(Future<void> Function() action) {
    _serial(action).catchError((Object error) {
      if (!ref.mounted) return;
      state = state.copyWith(
        problem: error is StateError
            ? error.message
            : 'Focal follow failed: $error',
      );
    });
  }

  /// [metres] as the server stores it (`Decimal(6,1)`). A value it cannot
  /// take is sent as null: one bad row rejects the whole batch.
  static double? _storedAccuracy(double metres) {
    if (!metres.isFinite || metres < 0) return null;
    final rounded = (metres * 10).round() / 10;
    return rounded <= 99999.9 ? rounded : null;
  }
}

final focalFollowRecorderProvider =
    NotifierProvider<FocalFollowRecorder, FocalFollowState>(
      FocalFollowRecorder.new,
    );
