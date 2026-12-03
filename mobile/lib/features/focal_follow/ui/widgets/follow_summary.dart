import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';
import 'package:mobile/core/db/app_database.dart';
import 'package:mobile/core/geo/polygon_math.dart';
import 'package:mobile/features/focal_follow/domain/follow_stats.dart';
import 'package:mobile/features/focal_follow/ui/widgets/follow_path_map.dart';
import 'package:mobile/features/visits/domain/walking_time.dart';
import 'package:mobile/features/visits/ui/widgets/header_figure.dart';

/// What an ended follow looks like (T090): how long it lasted, how far the
/// butterfly went, how many events were recorded, and the path on a map that
/// takes the rest of the height. It needs a bounded height.
class FollowSummary extends StatelessWidget {
  const FollowSummary({
    super.key,
    required this.session,
    required this.points,
    required this.events,
    required this.warningM,
  });
  final FocalFollowSession session;
  final List<FocalFollowPoint> points;
  final List<TrajectoryEvent> events;

  /// The protocol's `gps_accuracy_warning_m`, for the path.
  final double warningM;

  @override
  Widget build(BuildContext context) {
    final path = followPathPoints(points, warningM);
    // Events the server computed (T091) are not the observer's.
    final recorded = [
      for (final e in events)
        if (!e.derived) e,
    ];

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
                value: formatLength(followLengthM(points, warningM)),
              ),
              HeaderFigure(label: 'Events', value: '${recorded.length}'),
            ],
          ),
        ),
        ListTile(
          leading: const Icon(Icons.my_location),
          title: Text(
            'Positions: ${positionMethodLabel(session.positionMethod)} '
            '(${points.length})',
          ),
          subtitle: session.lostSight
              ? const Text('The butterfly was lost from sight.')
              : null,
        ),
        Expanded(
          child: FollowPathMap(
            projectId: session.projectId,
            path: path,
            taps: [
              for (final p in points)
                if (p.method == manualEstimate) LatLng(p.lat, p.lon),
            ],
            events: recorded,
          ),
        ),
      ],
    );
  }
}
