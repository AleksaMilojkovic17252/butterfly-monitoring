import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';
import 'package:mobile/core/db/app_database.dart';
import 'package:mobile/core/geo/polygon_math.dart';
import 'package:mobile/features/focal_follow/domain/follow_stats.dart';
import 'package:mobile/features/focal_follow/domain/follow_track.dart';
import 'package:mobile/features/focal_follow/ui/widgets/follow_track_map.dart';
import 'package:mobile/features/visits/domain/local_time.dart';
import 'package:mobile/features/visits/domain/walking_time.dart';
import 'package:mobile/features/visits/ui/widgets/header_figure.dart';

/// What an ended follow looks like (T090, T094): how long it lasted, how far
/// the butterfly went, how many events were recorded, the path on a map that
/// takes the rest of the height, and a time slider that moves a marker along
/// it, with a play button that moves the slider. It needs a bounded height.
class FollowSummary extends StatefulWidget {
  const FollowSummary({
    super.key,
    required this.session,
    required this.points,
    required this.events,
    required this.warningM,
    required this.gapS,
  });
  final FocalFollowSession session;
  final List<FocalFollowPoint> points;

  /// Recorded and derived events.
  final List<TrajectoryEvent> events;

  /// The protocol's `gps_accuracy_warning_m`, for the path.
  final double warningM;

  /// The protocol's `gps_gap_s`: a longer step is a break in the path.
  final int gapS;

  @override
  State<FollowSummary> createState() => _FollowSummaryState();
}

class _FollowSummaryState extends State<FollowSummary> {
  /// How many seconds of the follow pass in one second of playing.
  static const _playbackSpeed = 10;

  /// How often the marker moves while playing.
  static const _tick = Duration(milliseconds: 50);

  /// Where the slider is, in milliseconds from the first position.
  double _sliderMs = 0;

  /// Moves the slider while the follow plays; null when paused.
  Timer? _player;

  @override
  void dispose() {
    _player?.cancel();
    super.dispose();
  }

  /// Plays or pauses. Play at the end starts over. A gap is played through,
  /// without a marker.
  void _togglePlay(double maxMs) {
    setState(() {
      if (_player != null) {
        _pause();
        return;
      }
      if (_sliderMs >= maxMs) _sliderMs = 0;
      _player = Timer.periodic(_tick, (_) {
        setState(() {
          final step = _tick.inMilliseconds * _playbackSpeed;
          _sliderMs = math.min(_sliderMs + step, maxMs);
          if (_sliderMs >= maxMs) _pause();
        });
      });
    });
  }

  /// Stops the timer. Call it inside `setState`, so the button changes.
  void _pause() {
    _player?.cancel();
    _player = null;
  }

  @override
  Widget build(BuildContext context) {
    final session = widget.session;
    // Events the server computed (T091) are not the observer's.
    final recorded = [
      for (final e in widget.events)
        if (!e.derived) e,
    ];
    final derived = [
      for (final e in widget.events)
        if (e.derived) e,
    ];

    final fixes = followTrackFixes(widget.points, widget.warningM);
    final pieces = splitAtGaps(fixes, widget.gapS);

    // The slider runs from the first position to the last.
    final maxMs = fixes.length < 2
        ? 0.0
        : fixes.last.time
              .difference(fixes.first.time)
              .inMilliseconds
              .toDouble();
    // The positions can change under the slider (a pull), so it is clamped.
    final sliderMs = _sliderMs.clamp(0.0, maxMs);
    DateTime? time;
    if (fixes.isNotEmpty) {
      // At the right end exactly the last time: whole milliseconds would stop
      // just short of it.
      time = sliderMs >= maxMs && maxMs > 0
          ? fixes.last.time
          : fixes.first.time.add(Duration(milliseconds: sliderMs.round()));
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              HeaderFigure(
                label: 'Duration',
                value: formatWalkingTime(
                  followDuration(session, DateTime.now().toUtc()),
                ),
              ),
              HeaderFigure(
                label: 'Path length',
                value: formatLength(
                  followLengthM(widget.points, widget.warningM),
                ),
              ),
              HeaderFigure(label: 'Events', value: '${recorded.length}'),
            ],
          ),
        ),
        ListTile(
          leading: const Icon(Icons.my_location),
          title: Text(
            'Positions: ${positionMethodLabel(session.positionMethod)} '
            '(${widget.points.length})',
          ),
          subtitle: session.lostSight
              ? const Text('The butterfly was lost from sight.')
              : null,
        ),
        Expanded(
          child: FollowTrackMap(
            projectId: session.projectId,
            pieces: pieces,
            taps: [
              for (final p in widget.points)
                if (p.method == manualEstimate) LatLng(p.lat, p.lon),
            ],
            events: recorded,
            derivedEvents: derived,
            marker: time == null ? null : positionAt(pieces, time),
          ),
        ),
        // One position has no time to slide through.
        if (maxMs > 0 && time != null) _slider(pieces, time, sliderMs, maxMs),
      ],
    );
  }

  /// The time and speed at the slider, the play button and the slider.
  Widget _slider(
    List<List<TrackFix>> pieces,
    DateTime time,
    double value,
    double maxMs,
  ) {
    final segment = segmentAt(pieces, time);
    final String where;
    if (segment == null) {
      where = 'No position (gap)';
    } else {
      final speed = segmentSpeedMps(segment.$1, segment.$2);
      where = speed == null ? '–' : '${speed.toStringAsFixed(1)} m/s';
    }
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        children: [
          Text('${formatLocalTimeWithSeconds(time)} · $where'),
          Row(
            children: [
              const SizedBox(width: 8),
              IconButton.filledTonal(
                tooltip: _player == null ? 'Play' : 'Pause',
                icon: Icon(_player == null ? Icons.play_arrow : Icons.pause),
                onPressed: () => _togglePlay(maxMs),
              ),
              Expanded(
                child: Slider(
                  value: value,
                  max: maxMs,
                  onChanged: (ms) => setState(() => _sliderMs = ms),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
