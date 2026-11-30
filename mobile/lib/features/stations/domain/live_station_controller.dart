import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mobile/core/config/server_url_notifier.dart';
import 'package:mobile/core/db/app_database.dart';
import 'package:mobile/core/validation/weather_check.dart';
import 'package:mobile/features/auth/data/auth_repository.dart';
import 'package:mobile/features/auth/data/token_storage.dart';
import 'package:mobile/features/auth/domain/auth_controller.dart';
import 'package:mobile/features/auth/domain/auth_state.dart';
import 'package:mobile/features/stations/data/condition_notification.dart';
import 'package:mobile/features/stations/data/live_station_client.dart';
import 'package:mobile/features/stations/data/station_repository.dart';
import 'package:mobile/features/stations/domain/condition_alerts.dart';
import 'package:mobile/features/stations/domain/station_latest.dart';
import 'package:mobile/features/stations/domain/visit_station.dart';
import 'package:mobile/features/transects/data/transect_repository.dart';
import 'package:mobile/features/visits/data/visit_repository.dart';

/// The station the phone wants to follow, and what it needs for that.
class LiveStationTarget {
  const LiveStationTarget({
    required this.serverUrl,
    required this.station,
    required this.datastreamIds,
    required this.protocol,
  });

  final String serverUrl;
  final SensorStationLink station;
  final Map<String, String> datastreamIds;

  /// The station's project protocol, or null while it is not on the phone;
  /// then there is no condition.
  final ProjectProtocol? protocol;

  /// Whether [other] listens to the same topics on the same server, so an open
  /// connection can stay.
  bool sameSubscription(LiveStationTarget? other) =>
      other != null &&
      other.serverUrl == serverUrl &&
      other.station.id == station.id &&
      mapEquals(other.datastreamIds, datastreamIds);
}

/// The station whose map popup is open, or null. Set through
/// [LiveStationController.openPopupStation].
class PopupStationId extends Notifier<String?> {
  @override
  String? build() => null;

  void set(String? stationId) => state = stationId;
}

final popupStationIdProvider = NotifierProvider<PopupStationId, String?>(
  PopupStationId.new,
);

/// Which station to follow now (T115): during a visit on this phone the visit's
/// station ([visitStationProvider]), otherwise the one whose map popup is open.
/// Null when there is none, nobody is logged in, or the station is not active
/// or not registered.
final liveStationTargetProvider = Provider<LiveStationTarget?>((ref) {
  final loggedOut = ref.watch(
    authControllerProvider.select((auth) => auth.profile == null),
  );
  if (loggedOut) return null;

  final SensorStationLink? station;
  if (ref.watch(deviceVisitInProgressProvider).value != null) {
    station = ref.watch(visitStationProvider);
  } else {
    final id = ref.watch(popupStationIdProvider);
    station = id == null ? null : ref.watch(stationProvider(id)).value;
  }
  if (station == null || !canFollowStation(station)) return null;

  return LiveStationTarget(
    serverUrl: ref.watch(serverUrlProvider),
    station: station,
    datastreamIds: stationDatastreamIds(station),
    protocol: ref.watch(projectProtocolProvider(station.projectId)).value,
  );
});

/// Where the MQTT connection stands.
enum LiveConnection {
  /// No station is followed.
  off,

  /// A connection is being opened.
  connecting,

  /// Subscribed: new values arrive by themselves.
  connected,

  /// The last connection failed or was lost; the next try is scheduled.
  waiting,
}

/// What the live connection knows, for the station popup, the strip and the
/// banner on the active visit screen.
class LiveStationState {
  const LiveStationState({
    this.stationId,
    this.connection = LiveConnection.off,
    this.readings = const {},
    this.current,
    this.confirmed,
    this.alert,
  });

  /// The followed station, or null.
  final String? stationId;
  final LiveConnection connection;

  /// The newest live reading of each property that has arrived on this
  /// connection.
  final Map<String, StationReading> readings;

  /// The condition at the newest temperature or wind message, or null while
  /// one of the two is missing.
  final StationAssessment? current;

  /// The condition that holds (see [ConditionAlertRule]), or null before the
  /// baseline.
  final StationAssessment? confirmed;

  /// The alert to show in the banner, until the observer closes it.
  final StationAssessment? alert;

  /// A copy with the given fields changed; null means "keep". The alert is
  /// cleared with [clearAlert].
  LiveStationState copyWith({
    LiveConnection? connection,
    Map<String, StationReading>? readings,
    StationAssessment? current,
    StationAssessment? confirmed,
    StationAssessment? alert,
    bool clearAlert = false,
  }) {
    return LiveStationState(
      stationId: stationId,
      connection: connection ?? this.connection,
      readings: readings ?? this.readings,
      current: current ?? this.current,
      confirmed: confirmed ?? this.confirmed,
      alert: clearAlert ? null : alert ?? this.alert,
    );
  }
}

/// Keeps one MQTT connection to the station that matters now and raises the
/// survey-condition alerts (T115, D-124). `App` watches it to keep it alive.
///
/// It connects while there is a [liveStationTargetProvider] and either the app
/// is in the foreground or a visit is in progress and not paused: the GPS
/// foreground service then keeps the app running in the background. Otherwise
/// nothing is open and no timer runs.
///
/// A failed or lost connection is tried again after 2, 4, 8 … 60 seconds. The
/// server checks the access token only when the WebSocket opens, so each try
/// starts with a token that is still good.
class LiveStationController extends Notifier<LiveStationState> {
  static const _firstDelay = Duration(seconds: 2);
  static const _longestDelay = Duration(seconds: 60);

  /// A token that expires sooner than this is refreshed before connecting.
  static const _tokenMargin = Duration(minutes: 2);

  /// A value this far ahead of the phone's clock is left out: a backfill of the
  /// simulator also posts the hours still to come (as `/latest`, D-122).
  static const _clockMargin = Duration(minutes: 5);

  /// A value measured longer ago than this is left out: FROST also publishes an
  /// old value that was just filled in or edited, and that says nothing about
  /// the weather now. A station measures every 10 minutes.
  static const _maxAge = Duration(minutes: 30);

  final _alertRule = ConditionAlertRule();

  /// The station being followed: connecting, connected or waiting.
  LiveStationTarget? _following;

  /// The open connection, or null.
  LiveStationClient? _client;

  /// Counts the connection tries. A result of an earlier try, or one that
  /// arrives after a disconnect, is ignored.
  int _attempt = 0;

  Timer? _retryTimer;
  Duration _retryDelay = _firstDelay;

  /// Whether a 401 already led to a refresh since the last good connection.
  bool _refreshedAfter401 = false;

  bool _inForeground = true;

  @override
  LiveStationState build() {
    final lifecycle = AppLifecycleListener(
      onPause: () {
        _inForeground = false;
        _update();
      },
      onResume: () {
        _inForeground = true;
        // No need to sit out a long delay with the user looking.
        if (_retryTimer?.isActive ?? false) {
          _retryTimer?.cancel();
          _retryDelay = _firstDelay;
          _connect();
        }
        _update();
      },
    );
    ref.listen(liveStationTargetProvider, (_, _) => _update());
    ref.listen(deviceVisitInProgressProvider, (_, next) {
      // An alert is about the walk going on. A visit that ended or paused takes
      // its notification along; a lost connection does not.
      final visit = next.value;
      final walking = visit != null && visit.pausedAt == null;
      if (next.hasValue && !walking) _cancelNotification();
      // It also changes what may stay open in the background.
      _update();
    });
    ref.onDispose(() {
      lifecycle.dispose();
      _attempt++;
      _retryTimer?.cancel();
      _client?.close();
    });
    // `_update` changes the state, which does not exist until build returns.
    Future.microtask(_update);
    return const LiveStationState();
  }

  /// A station's map popup opened.
  void openPopupStation(String stationId) =>
      ref.read(popupStationIdProvider.notifier).set(stationId);

  /// The station popup closed.
  void closePopupStation() =>
      ref.read(popupStationIdProvider.notifier).set(null);

  /// The observer closed the alert banner.
  void dismissAlert() {
    state = state.copyWith(clearAlert: true);
    _cancelNotification();
  }

  void _cancelNotification() =>
      unawaited(ref.read(conditionNotificationProvider).cancel());

  /// Connects, disconnects or changes station, so that the connection matches
  /// what is wanted now.
  void _update() {
    final target = ref.read(liveStationTargetProvider);
    final visit = ref.read(deviceVisitInProgressProvider).value;
    // GPS, and with it the foreground service, is off while a visit is paused.
    final mayRun = _inForeground || (visit != null && visit.pausedAt == null);

    if (target == null || !mayRun) {
      if (_following != null) {
        _disconnect();
        state = const LiveStationState();
        _trace('off');
      }
    } else if (target.sameSubscription(_following)) {
      // Only the protocol or the station's other fields changed.
      _following = target;
    } else {
      _disconnect();
      _following = target;
      state = LiveStationState(stationId: target.station.id);
      _connect();
    }
  }

  /// Drops the connection and everything about the followed station. The caller
  /// sets the state.
  void _disconnect() {
    _attempt++;
    _retryTimer?.cancel();
    _retryDelay = _firstDelay;
    _refreshedAfter401 = false;
    _client?.close();
    _client = null;
    _following = null;
    _alertRule.reset();
  }

  /// One try to connect to [_following].
  Future<void> _connect() async {
    final target = _following;
    if (target == null) return;
    final attempt = ++_attempt;
    state = state.copyWith(connection: LiveConnection.connecting);
    _trace('connecting to ${target.station.code} at ${target.serverUrl}');
    final client = LiveStationClient(
      serverUrl: target.serverUrl,
      stationId: target.station.id,
      datastreamIds: target.datastreamIds,
      onReading: (reading) {
        if (attempt == _attempt) _onReading(reading);
      },
      onLost: () {
        if (attempt == _attempt) _onLost();
      },
    );
    try {
      final token = await _accessToken();
      if (attempt != _attempt) return;
      await client.connect(token);
      // Something else was wanted while this was connecting.
      if (attempt != _attempt) {
        client.close();
        return;
      }
      _client = client;
      _retryDelay = _firstDelay;
      _refreshedAfter401 = false;
      state = state.copyWith(connection: LiveConnection.connected);
      _trace('connected to ${target.station.code}');
      // MQTT sends no history, so ask once more for the newest values.
      ref.invalidate(stationLatestProvider(target.station.id));
    } catch (error) {
      if (attempt != _attempt) return;
      debugPrint('Live station values: could not connect: $error');
      if (error is WebSocketException &&
          error.httpStatusCode == 401 &&
          !_refreshedAfter401) {
        _refreshedAfter401 = true;
        if (await _tryRefresh()) {
          if (attempt == _attempt) await _connect();
          return;
        }
        if (attempt != _attempt) return;
      }
      // After the first failed try the screens ask `/latest` again, so without
      // a network they say so. Not after every try: they would flicker.
      if (_retryDelay == _firstDelay) {
        ref.invalidate(stationLatestProvider(target.station.id));
      }
      _scheduleRetry();
    }
  }

  /// The stored access token, refreshed first when it expires soon. Throws
  /// `AuthException` when a needed refresh fails.
  Future<String> _accessToken() async {
    final token = await ref.read(tokenStorageProvider).readAccess();
    if (token != null && !_expiresSoon(token)) return token;
    return ref.read(authRepositoryProvider).refresh();
  }

  /// True when the JWT [token] expires within [_tokenMargin], or its expiry
  /// cannot be read.
  static bool _expiresSoon(String token) {
    try {
      // A JWT is three base64 parts; the middle one holds the claims.
      final claims = base64Url.normalize(token.split('.')[1]);
      final json = jsonDecode(utf8.decode(base64Url.decode(claims))) as Map;
      final expires = DateTime.fromMillisecondsSinceEpoch(
        (json['exp'] as int) * 1000,
        isUtc: true,
      );
      return expires.difference(DateTime.now().toUtc()) < _tokenMargin;
    } catch (_) {
      return true;
    }
  }

  /// Refreshes the tokens; false when that fails. A rejected session is not
  /// ended here: the next request of dio does that.
  Future<bool> _tryRefresh() async {
    try {
      await ref.read(authRepositoryProvider).refresh();
      return true;
    } catch (_) {
      return false;
    }
  }

  /// The open connection ended: the live values are no longer live.
  void _onLost() {
    final stationId = state.stationId!;
    _trace('connection lost');
    _attempt++;
    _client?.close();
    _client = null;
    _alertRule.reset();
    state = LiveStationState(stationId: stationId);
    // Asked again, so without a network the screens say so instead of showing
    // the answer from before.
    ref.invalidate(stationLatestProvider(stationId));
    _scheduleRetry();
  }

  void _scheduleRetry() {
    state = state.copyWith(connection: LiveConnection.waiting);
    _retryTimer?.cancel();
    _retryTimer = Timer(_retryDelay, _connect);
    final doubled = _retryDelay * 2;
    _retryDelay = doubled > _longestDelay ? _longestDelay : doubled;
  }

  /// Debug builds only: lets a phone test see in logcat when the phone
  /// connects, and that it stops.
  void _trace(String message) {
    if (kDebugMode) debugPrint('Live station: $message');
  }

  /// A live value that passed the owner check. It counts when it was measured
  /// about now and is newer than the one the property already has.
  void _onReading(StationReading reading) {
    final time = reading.time!;
    final now = DateTime.now().toUtc();
    // Traced, because a phone with a wrong clock would leave out every value.
    if (time.isAfter(now.add(_clockMargin))) {
      _trace('left out ${reading.property} of $time: ahead of the clock');
      return;
    }
    if (time.isBefore(now.subtract(_maxAge))) {
      _trace('left out ${reading.property} of $time: too old');
      return;
    }
    final before = state.readings[reading.property]?.time;
    if (before != null && !time.isAfter(before)) return;

    state = state.copyWith(
      readings: {...state.readings, reading.property: reading},
    );
    if (reading.property == 'air_temperature' ||
        reading.property == 'wind_speed') {
      _evaluate(reading.property);
    }
  }

  /// Checks the newest temperature and wind against the protocol after a new
  /// value of [property].
  void _evaluate(String property) {
    final protocol = _following?.protocol;
    if (protocol == null) return;
    final assessment = stationCondition(
      protocol: protocol,
      temperatureC: state.readings['air_temperature']?.value,
      windMs: state.readings['wind_speed']?.value,
    );
    if (assessment == null) return;

    final alerts = _alertRule.add(property, assessment.condition);
    final holds = assessment.condition == _alertRule.confirmed;
    state = state.copyWith(
      current: assessment,
      // The newest reasons of the condition that holds.
      confirmed: holds ? assessment : null,
      alert: alerts ? assessment : null,
    );
    if (alerts) _notifyIfAway(assessment);
  }

  /// A notification for an alert during a visit when the app is not in front.
  void _notifyIfAway(StationAssessment assessment) {
    final inFront =
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    final station = _following?.station;
    final inVisit = ref.read(deviceVisitInProgressProvider).value != null;
    if (inFront || !inVisit || station == null) return;
    final text = conditionAlertText(station.code, assessment);
    unawaited(
      ref
          .read(conditionNotificationProvider)
          .show(title: text.title, text: text.text),
    );
  }
}

final liveStationControllerProvider =
    NotifierProvider<LiveStationController, LiveStationState>(
      LiveStationController.new,
    );
