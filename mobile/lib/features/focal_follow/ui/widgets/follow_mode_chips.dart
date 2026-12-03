import 'package:flutter/material.dart';
import 'package:mobile/features/focal_follow/domain/follow_stats.dart';

/// The GPS / Tap choice on the set-up screen of a focal follow (T090).
class FollowModeChips extends StatelessWidget {
  const FollowModeChips({
    super.key,
    required this.mode,
    required this.onChanged,
  });

  /// `observer_gps` or `manual_estimate`.
  final String mode;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      alignment: WrapAlignment.center,
      children: [
        for (final method in const [observerGps, manualEstimate])
          ChoiceChip(
            label: Text(positionMethodLabel(method)),
            selected: method == mode,
            onSelected: (_) => onChanged(method),
          ),
      ],
    );
  }
}
