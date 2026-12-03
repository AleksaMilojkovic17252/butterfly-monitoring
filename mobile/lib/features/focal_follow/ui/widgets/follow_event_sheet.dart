import 'package:flutter/material.dart';
import 'package:mobile/features/focal_follow/domain/follow_event_types.dart';

/// The behaviour events of a focal follow as large tiles in a sheet (T090),
/// opened by "Log event". One tap picks an event and closes the sheet.
class FollowEventSheet extends StatelessWidget {
  const FollowEventSheet({super.key, required this.resting});

  /// True while a rest is running: its tile then ends it.
  final bool resting;

  /// Opens the sheet and returns the code of the tapped event, or null when
  /// it was closed.
  static Future<String?> show(BuildContext context, {required bool resting}) {
    return showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => FollowEventSheet(resting: resting),
    );
  }

  /// Tiles in one row.
  static const _columns = 3;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // "Lost sight" ends the follow, so it is not one of the tiles.
    final types = [
      for (final type in followEventTypes)
        if (type.code != lostSightEvent) type,
    ];

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var start = 0; start < types.length; start += _columns)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  children: [
                    for (var i = start; i < start + _columns; i++) ...[
                      if (i > start) const SizedBox(width: 8),
                      Expanded(
                        child: i < types.length
                            ? _tile(context, types[i])
                            : const SizedBox.shrink(),
                      ),
                    ],
                  ],
                ),
              ),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () => Navigator.pop(context, lostSightEvent),
                style: OutlinedButton.styleFrom(
                  foregroundColor: scheme.error,
                  minimumSize: const Size(0, 52),
                ),
                icon: const Icon(Icons.visibility_off),
                label: const Text('Lost sight (ends the follow)'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _tile(BuildContext context, FollowEventType type) {
    final endsRest = type.code == restingEvent && resting;
    return FilledButton.tonal(
      onPressed: () => Navigator.pop(context, type.code),
      style: FilledButton.styleFrom(
        minimumSize: const Size(0, 88),
        padding: const EdgeInsets.all(6),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(endsRest ? Icons.stop_circle_outlined : type.icon, size: 28),
          const SizedBox(height: 6),
          Text(endsRest ? 'End rest' : type.label, textAlign: TextAlign.center),
        ],
      ),
    );
  }
}
