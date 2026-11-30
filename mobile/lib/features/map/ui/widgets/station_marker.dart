import 'package:flutter/material.dart';

/// A sensor station on the project map (T080): a rounded square with the
/// station's code below it. Every record marker is a circle, so the shape alone
/// says "equipment, not a sighting". An inactive station is grey.
class StationMarker extends StatelessWidget {
  const StationMarker({
    super.key,
    required this.code,
    required this.active,
    required this.onTap,
  });

  /// The station's code, for example "S01". A long one is cut with "…".
  final String code;

  /// False for a station that is not in use.
  final bool active;

  /// What a tap on the square or the code does.
  final VoidCallback onTap;

  /// The room the marker takes on the map: the square with the code below it.
  static const double width = 64;
  static const double height = 50;
  static const double _squareSize = 30;

  /// The `Marker.alignment` that puts the centre of the square, not of the
  /// whole marker, on the station's point. flutter_map puts the point
  /// `height × (1 − y) / 2` below the top of a marker. That has to be half the
  /// square, 15, so `y = 1 − 30 / 50 = 0.4`. Sideways the square is already in
  /// the middle (`x = 0`).
  static const alignment = Alignment(0, 1 - _squareSize / height);

  @override
  Widget build(BuildContext context) {
    final color = active ? Colors.teal.shade700 : Colors.grey.shade500;
    final textColor = active ? Colors.teal.shade700 : Colors.grey.shade700;
    return GestureDetector(
      onTap: onTap,
      // Takes the long press too, so it does not reach the map and start a
      // free observation under the station.
      onLongPress: () {},
      child: Column(
        children: [
          Container(
            width: _squareSize,
            height: _squareSize,
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: Colors.white, width: 2),
            ),
            child: Icon(
              active ? Icons.sensors : Icons.sensors_off,
              size: 18,
              color: Colors.white,
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.9),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: color),
            ),
            child: Text(
              code,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              // The marker has a fixed size on the map, so its label does not
              // grow with the system font size (the popup's text does).
              textScaler: TextScaler.noScaling,
              style: Theme.of(context).textTheme.labelSmall
                  ?.copyWith(color: textColor, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );
  }
}
