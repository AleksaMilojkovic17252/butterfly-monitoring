import 'package:flutter/material.dart';
import 'package:mobile/core/geo/polygon_math.dart';
import 'package:mobile/features/visits/domain/walking_time.dart';

/// The slim bar above the follow map (T090): time, path length and number of
/// positions, and the GPS accuracy, with a warning when it is too coarse to
/// track a butterfly's small movements (outline §9.3).
class FollowStatusBar extends StatelessWidget {
  const FollowStatusBar({
    super.key,
    required this.time,
    required this.lengthM,
    required this.positions,
    required this.accuracyM,
  });
  final Duration time;
  final double lengthM;
  final int positions;

  /// Accuracy of the newest fix in metres, or null before the first one.
  final double? accuracyM;

  /// Above this the warning is shown.
  static const _warningAboveM = 5.0;

  static const _warning =
      'Phone GPS is too coarse for small movements; prefer tap estimates';

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final accuracy = accuracyM;
    final coarse = accuracy != null && accuracy > _warningAboveM;
    final color = coarse ? scheme.onErrorContainer : scheme.onSurface;
    final figures = text.titleSmall?.copyWith(color: color);

    return Material(
      color: coarse ? scheme.errorContainer : scheme.surfaceContainerHighest,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${formatWalkingTime(time)} · ${formatLength(lengthM)} · '
                    '$positions ${positions == 1 ? 'point' : 'points'}',
                    style: figures,
                  ),
                ),
                Icon(Icons.gps_fixed, size: 16, color: color),
                const SizedBox(width: 4),
                Text(
                  accuracy == null
                      ? 'No GPS fix yet'
                      : 'GPS ± ${accuracy.round()} m',
                  style: figures,
                ),
              ],
            ),
            if (coarse)
              Text(_warning, style: text.bodySmall?.copyWith(color: color)),
          ],
        ),
      ),
    );
  }
}
