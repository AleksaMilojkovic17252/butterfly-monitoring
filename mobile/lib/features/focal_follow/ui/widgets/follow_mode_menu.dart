import 'package:flutter/material.dart';
import 'package:mobile/features/focal_follow/domain/follow_stats.dart';

/// The position mode during a follow (T090): a small button on the map that
/// shows the current one and opens the two choices.
class FollowModeMenu extends StatelessWidget {
  const FollowModeMenu({
    super.key,
    required this.mode,
    required this.onChanged,
  });

  /// `observer_gps` or `manual_estimate`.
  final String mode;
  final ValueChanged<String> onChanged;

  /// What each choice records, shown under its name in the menu.
  static const _descriptions = {
    observerGps: 'Your GPS position',
    manualEstimate: 'Where you tap the map',
  };

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return PopupMenuButton<String>(
      tooltip: 'Position mode',
      initialValue: mode,
      onSelected: onChanged,
      position: PopupMenuPosition.under,
      itemBuilder: (context) => [
        for (final MapEntry(key: method, value: description)
            in _descriptions.entries)
          PopupMenuItem(
            value: method,
            child: ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(positionMethodLabel(method)),
              subtitle: Text(description),
              trailing: method == mode ? const Icon(Icons.check) : null,
            ),
          ),
      ],
      child: Material(
        color: scheme.secondaryContainer,
        elevation: 2,
        borderRadius: BorderRadius.circular(20),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                positionMethodLabel(mode),
                style: TextStyle(color: scheme.onSecondaryContainer),
              ),
              Icon(Icons.arrow_drop_down, color: scheme.onSecondaryContainer),
            ],
          ),
        ),
      ),
    );
  }
}
