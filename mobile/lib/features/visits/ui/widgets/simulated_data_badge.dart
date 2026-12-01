import 'package:flutter/material.dart';
import 'package:mobile/features/stations/domain/current_weather.dart';

/// "Simulated data · S01" above the weather fields while they show auto-filled
/// values (T085), so nobody takes them for measurements.
class SimulatedDataBadge extends StatelessWidget {
  const SimulatedDataBadge({super.key, required this.weather});

  /// The answer the values come from, or null when it is not known: a reopened
  /// draft, as the visit does not store the station.
  final CurrentWeather? weather;

  String get _text {
    final answer = weather;
    if (answer == null) return 'Simulated data';
    // No station code means the values come from the grid.
    return 'Simulated data ${answer.stationCode ?? 'weather grid'}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final foreground = theme.colorScheme.onSecondaryContainer;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: theme.colorScheme.secondaryContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        // Only as wide as its content.
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.sensors, size: 16, color: foreground),
          const SizedBox(width: 4),
          // Wraps in a large font instead of being cut off.
          Flexible(
            child: Text(
              _text,
              style: theme.textTheme.labelLarge?.copyWith(color: foreground),
            ),
          ),
        ],
      ),
    );
  }
}
