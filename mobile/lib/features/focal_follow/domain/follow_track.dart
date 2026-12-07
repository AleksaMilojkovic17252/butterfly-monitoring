import 'package:latlong2/latlong.dart';
import 'package:mobile/core/db/app_database.dart';
import 'package:mobile/core/location/usable_fix.dart';
import 'package:mobile/features/focal_follow/domain/follow_stats.dart';

// The path of a focal follow in time (T094): which positions count, where it
// has gaps, how fast it was and where it was at a moment. Pure Dart.

/// Used when the project protocol is not on the phone: the server's default
/// `gps_accuracy_warning_m`.
const defaultFollowWarningM = 25.0;

/// The same for `gps_gap_s`.
const defaultFollowGapS = 60;

/// An ended follow with its positions, as the project map draws it.
class FollowOnMap {
  const FollowOnMap(this.session, this.points);
  final FocalFollowSession session;
  final List<FocalFollowPoint> points;
}

/// One position of the path with the time it was taken (UTC).
class TrackFix {
  const TrackFix(this.position, this.time);

  /// Where.
  final LatLng position;

  /// When.
  final DateTime time;
}

/// The positions of a follow as the server uses them for its trajectory
/// (D-134): a GPS position too inaccurate for a route is left out (a tap
/// always counts, [warningM] is the protocol's `gps_accuracy_warning_m`), they
/// are ordered by time, and of two with the same time the one with the lower
/// `sequenceNumber` stays.
List<TrackFix> followTrackFixes(
  List<FocalFollowPoint> points,
  double warningM,
) {
  final usable = [
    for (final p in points)
      if (p.method == manualEstimate || isUsableAccuracy(p.accuracyM, warningM))
        p,
  ];
  usable.sort((a, b) {
    final byTime = a.recordedAt.compareTo(b.recordedAt);
    return byTime != 0 ? byTime : a.sequenceNumber.compareTo(b.sequenceNumber);
  });

  final fixes = <TrackFix>[];
  for (final p in usable) {
    // Sorted, so the first of a time is the one to keep.
    if (fixes.isNotEmpty && fixes.last.time.isAtSameMomentAs(p.recordedAt)) {
      continue;
    }
    fixes.add(TrackFix(LatLng(p.lat, p.lon), p.recordedAt));
  }
  return fixes;
}

/// [fixes] cut into pieces where two of them are more than [gapS] seconds
/// apart (the protocol's `gps_gap_s`). Nothing is drawn or interpolated across
/// a gap. A piece can be a single position.
List<List<TrackFix>> splitAtGaps(List<TrackFix> fixes, int gapS) {
  final maxStep = Duration(seconds: gapS);
  final pieces = <List<TrackFix>>[];
  for (final fix in fixes) {
    if (pieces.isEmpty ||
        fix.time.difference(pieces.last.last.time) > maxStep) {
      pieces.add([fix]);
    } else {
      pieces.last.add(fix);
    }
  }
  return pieces;
}

/// The speed from [a] to [b] in metres per second, or null when no time passed.
/// For a GPS follow this is the observer's speed, and over short steps mostly
/// the error of the fixes.
double? segmentSpeedMps(TrackFix a, TrackFix b) {
  final seconds = b.time.difference(a.time).inMicroseconds / 1e6;
  if (seconds <= 0) return null;
  const distance = Distance(roundResult: false);
  return distance.as(LengthUnit.Meter, a.position, b.position) / seconds;
}

/// The names of the speed bands, slowest first, for the legend (m/s).
const speedBandLabels = ['< 0.5', '0.5–1.5', '1.5–3', '> 3'];

/// Which of [speedBandLabels] a speed belongs to. A speed on a limit counts as
/// the faster band.
int speedBand(double mps) {
  if (mps < 0.5) return 0;
  if (mps < 1.5) return 1;
  if (mps < 3) return 2;
  return 3;
}

/// The two positions around [time] inside one piece, or null in a gap or
/// outside the path. At a recorded position it is the segment that ends there.
/// In a piece of one position both are that position.
(TrackFix, TrackFix)? segmentAt(List<List<TrackFix>> pieces, DateTime time) {
  for (final piece in pieces) {
    if (time.isBefore(piece.first.time) || time.isAfter(piece.last.time)) {
      continue;
    }
    // A piece of one position: only at its own time.
    if (piece.length == 1) return (piece.first, piece.first);
    for (var i = 1; i < piece.length; i++) {
      if (!time.isAfter(piece[i].time)) return (piece[i - 1], piece[i]);
    }
  }
  return null;
}

/// Where the path was at [time], on a straight line between the two recorded
/// positions around it. Null in a gap or outside the path.
LatLng? positionAt(List<List<TrackFix>> pieces, DateTime time) {
  final segment = segmentAt(pieces, time);
  if (segment == null) return null;
  final (a, b) = segment;
  final length = b.time.difference(a.time).inMicroseconds;
  if (length == 0) return a.position;
  final share = time.difference(a.time).inMicroseconds / length;
  return LatLng(
    a.position.latitude + (b.position.latitude - a.position.latitude) * share,
    a.position.longitude +
        (b.position.longitude - a.position.longitude) * share,
  );
}
