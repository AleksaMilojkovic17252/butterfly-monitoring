import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:logger/logger.dart';
import 'package:mobile/features/stations/domain/station_latest.dart';
import 'package:mobile/features/stations/domain/station_properties.dart';
import 'package:mqtt_client/mqtt_client.dart';
import 'package:mqtt_client/mqtt_server_client.dart';
import 'package:uuid/uuid.dart';

/// The topic of the Observations of one FROST Datastream (D-123 point 8). The
/// query asks for the value and its time, and for the owner of the Datastream,
/// which [readStationMessage] checks.
String stationTopic(String datastreamId) =>
    'v1.1/Datastreams($datastreamId)/Observations'
    r'?$select=phenomenonTime,result'
    r'&$expand=Datastream($select=properties;'
    r'$expand=ObservedProperty($select=definition))';

/// The reading in the MQTT message [payload] that arrived on the topic of the
/// station [stationId]'s [property], or null when it must not be used.
///
/// **The owner check** (D-123 point 8): the phone has only the stored Datastream
/// ids, and FROST's ids start again when its database is made anew (D-119). So
/// an id can belong to another station, or to another property, until the
/// station is registered again. A message counts only when it names this
/// station and this property's definition.
StationReading? readStationMessage({
  required String stationId,
  required String property,
  required String payload,
}) {
  final info = stationProperties[property];
  if (info == null) return null;
  final Object? json;
  try {
    json = jsonDecode(payload);
  } on FormatException {
    return null;
  }
  // The pattern matches only a message with all of these, of these types.
  if (json
      case {
        'phenomenonTime': final String phenomenonTime,
        'result': final num result,
        'Datastream': {
          'properties': {'station_link_id': final String owner},
          'ObservedProperty': {'definition': final String definition},
        },
      }
      when owner == stationId && definition == info.definition) {
    // A time can be an interval "start/end"; it counts at its start.
    final time = DateTime.tryParse(phenomenonTime.split('/').first);
    if (time == null) return null;
    return StationReading(
      property: property,
      name: info.name,
      unit: info.unit,
      value: result.toDouble(),
      time: time.toUtc(),
    );
  }
  return null;
}

/// One MQTT connection, over a WebSocket through nginx `/mqtt`, to the topics of
/// one station (T115). It only receives. It connects once: after [close], or
/// after a lost connection, a new client is made.
class LiveStationClient {
  LiveStationClient({
    required this.serverUrl,
    required this.stationId,
    required this.datastreamIds,
    required this.onReading,
    required this.onLost,
  });

  /// The server the app talks to, for example `http://localhost:8080`.
  final String serverUrl;
  final String stationId;

  /// The station's FROST Datastream ids by property key.
  final Map<String, String> datastreamIds;

  /// A message passed the owner check.
  final void Function(StationReading reading) onReading;

  /// An open connection ended without [close].
  final void Function() onLost;

  /// Seconds between pings, well under nginx's hour without data.
  static const _keepAliveS = 30;

  /// Seconds without an answer to a ping after which the connection is dead,
  /// for example in airplane mode.
  static const _noPingAnswerS = 10;

  /// Milliseconds for opening the WebSocket, again for MQTT's answer, and
  /// again for the answers to the subscriptions.
  static const _connectTimeoutMs = 10000;

  /// One line a message, which is easy to find in logcat.
  static final _log = Logger(printer: SimplePrinter(colors: false));

  MqttServerClient? _client;

  /// The topics a dropped message was already reported for.
  final _reportedTopics = <String>{};

  /// The property whose Datastream each subscribed topic names.
  late final Map<String, String> _propertyByTopic = {
    for (final property in stationProperties.keys)
      if (datastreamIds[property] case final id?) stationTopic(id): property,
  };

  /// Opens the connection with [accessToken] and subscribes. Returns once every
  /// topic is granted. Throws when any of that fails; a refused token is a
  /// `WebSocketException` with `httpStatusCode` 401.
  Future<void> connect(String accessToken) async {
    // `Uri` gives the scheme in lower case, however the address was typed.
    final server = Uri.parse(serverUrl);
    final url = server
        .replace(
          scheme: server.scheme == 'https' ? 'wss' : 'ws',
          path: '${server.path}/mqtt',
        )
        .toString();
    // Completes when the server has answered every subscription.
    final subscribed = Completer<void>();
    var unanswered = _propertyByTopic.length;
    // FROST refuses an empty id, and drops the older of two equal ones.
    final clientId = 'bm-${const Uuid().v4()}';
    final client =
        MqttServerClient.withPort(
            url,
            clientId,
            // Given apart: `mqtt_client` always puts its own into the address.
            server.port,
            // The controller retries, with a fresh token each time.
            maxConnectionAttempts: 1,
          )
          ..useWebSocket = true
          ..websocketProtocols = MqttClientConstants.protocolsSingleDefault
          // nginx checks the token when the WebSocket opens, and FROST gets
          // none: MQTT itself has no user name or password.
          ..websocketHeader = {'Authorization': 'Bearer $accessToken'}
          ..connectionTimeout = _connectTimeoutMs
          ..connectTimeoutPeriod = _connectTimeoutMs
          ..keepAlivePeriod = _keepAliveS
          ..disconnectOnNoResponsePeriod = _noPingAnswerS
          ..onSubscribed = (_) {
            if (--unanswered == 0 && !subscribed.isCompleted) {
              subscribed.complete();
            }
          }
          ..onSubscribeFail = (topic) {
            _log.w('MQTT subscription refused: $topic');
            if (!subscribed.isCompleted) {
              subscribed.completeError(
                StateError('MQTT subscription refused: $topic'),
              );
            }
          };
    client.setProtocolV311();

    try {
      final status = await client.connect();
      if (status?.state != MqttConnectionState.connected) {
        throw StateError('MQTT not connected: $status');
      }
      client.updates!.listen(_onMessages);
      for (final topic in _propertyByTopic.keys) {
        client.subscribe(topic, MqttQos.atMostOnce);
      }
      await subscribed.future.timeout(
        const Duration(milliseconds: _connectTimeoutMs),
      );
      // The connection can end while the answers are awaited.
      if (client.connectionStatus?.state != MqttConnectionState.connected) {
        throw StateError('MQTT connection closed while subscribing');
      }
    } catch (_) {
      // Also after a failure: stops the client's keep-alive timer.
      client.disconnect();
      rethrow;
    }
    client.onDisconnected = onLost;
    _client = client;
  }

  /// Closes an open connection; [onLost] is not called. Does not stop a
  /// [connect] that is still running (`mqtt_client` cannot), so the controller
  /// calls this after it has returned.
  void close() {
    final client = _client;
    if (client == null) return;
    _client = null;
    client.onDisconnected = null;
    client.disconnect();
  }

  void _onMessages(List<MqttReceivedMessage<MqttMessage>> messages) {
    final arrived = DateTime.now().toUtc();
    for (final received in messages) {
      final message = received.payload as MqttPublishMessage;
      final property = _propertyByTopic[received.topic];
      final reading = property == null
          ? null
          : readStationMessage(
              stationId: stationId,
              property: property,
              payload: utf8.decode(
                message.payload.message,
                allowMalformed: true,
              ),
            );
      // For the latency measurement (T115, evaluation/results/mqtt-latency.md).
      if (kDebugMode) {
        _log.i(
          'MQTT_ARRIVAL ${arrived.toIso8601String()} '
          'datastream=${datastreamIds[property]} '
          'phenomenonTime=${reading?.time?.toIso8601String() ?? 'not used'}',
        );
      }
      if (reading != null) {
        onReading(reading);
      } else if (_reportedTopics.add(received.topic)) {
        _log.w(
          'Dropped MQTT messages on ${received.topic}: not this station '
          "($stationId) and its topic's property",
        );
      }
    }
  }
}
