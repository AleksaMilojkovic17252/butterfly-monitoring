import 'package:latlong2/latlong.dart';
import 'package:mobile/core/db/app_database.dart';
import 'package:mobile/core/geo/polygon_math.dart';
import 'package:mobile/core/location/usable_fix.dart';

// Position methods and the figures of a focal follow (T090). Pure Dart.

/// The observer's GPS position stands for the butterfly's.
const observerGps = 'observer_gps';

/// The observer taps the map where the butterfly is.
const manualEstimate = 'manual_estimate';

/// Not a mode to choose: what a session is saved as when the observer switched
/// between the two above during the follow, so it has points of both.
const mixedMethod = 'mixed';

/// What a method is called on the mode chips and the summary.
String positionMethodLabel(String method) => switch (method) {
  observerGps => 'GPS',
  manualEstimate => 'Tap',
  mixedMethod => 'Mixed',
  _ => method,
};

/// The positions that make up the path, in the order they were recorded
/// (`sequenceNumber`). A GPS position that is too inaccurate for a route
/// (`isUsableAccuracy` with the protocol's [warningM]) is left out; a tap
/// always counts.
List<LatLng> followPathPoints(List<FocalFollowPoint> points, double warningM) {
  final ordered = [...points]
    ..sort((a, b) => a.sequenceNumber.compareTo(b.sequenceNumber));
  return [
    for (final p in ordered)
      if (p.method == manualEstimate || isUsableAccuracy(p.accuracyM, warningM))
        LatLng(p.lat, p.lon),
  ];
}

/// Length of the path in metres.
double followLengthM(List<FocalFollowPoint> points, double warningM) =>
    lineLengthM(followPathPoints(points, warningM));

/// How long the follow has lasted: to its end, or to [now] while it runs.
Duration followDuration(FocalFollowSession session, DateTime now) {
  final length = (session.endedAt ?? now).difference(session.startedAt);
  return length.isNegative ? Duration.zero : length;
}

/// The session's `position_method` when it ends, from the [methods] of the
/// points actually recorded: the one kind there is, or mixed with both. The
/// [chosen] mode counts only when there are no points.
String positionMethodFor(Iterable<String> methods, String chosen) {
  final used = methods.toSet();
  if (used.isEmpty) return chosen;
  return used.length == 1 ? used.single : mixedMethod;
}
