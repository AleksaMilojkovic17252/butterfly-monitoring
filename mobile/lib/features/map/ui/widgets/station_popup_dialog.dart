import 'package:flutter/material.dart';
import 'package:mobile/core/db/app_database.dart';
import 'package:mobile/features/stations/ui/widgets/station_latest_values.dart';

/// The popup of a sensor station tapped on the project map (T080): what the
/// station is and, for an active one, its latest values from the server. It
/// looks like `MapFeatureDialog`, but has no Open button, because a station has
/// no screen of its own. The content scrolls if it does not fit.
class StationPopupDialog extends StatelessWidget {
  const StationPopupDialog({
    super.key,
    required this.station,
    required this.habitatName,
    required this.transectCodes,
  });
  final SensorStationLink station;

  /// The name of the station's habitat type, or null when it has none.
  final String? habitatName;

  /// The codes of the transects the station serves.
  final List<String> transectCodes;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Dialog(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${station.code} · ${station.name}',
              style: theme.textTheme.titleLarge,
            ),
            if (station.isSimulated || !station.active)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    if (station.isSimulated)
                      _chip(
                        context,
                        Icons.sensors,
                        'Simulated station',
                        theme.colorScheme.secondaryContainer,
                        theme.colorScheme.onSecondaryContainer,
                      ),
                    if (!station.active)
                      _chip(
                        context,
                        Icons.sensors_off,
                        'Inactive',
                        Colors.grey.shade300,
                        Colors.black87,
                      ),
                  ],
                ),
              ),
            const SizedBox(height: 8),
            _line('Habitat', habitatName ?? '–'),
            _line(
              'Linked transects',
              transectCodes.isEmpty ? 'None' : transectCodes.join(', '),
            ),
            const Divider(height: 24),
            // An inactive station is not asked for values at all.
            if (station.active)
              StationLatestValues(stationId: station.id)
            else
              Text(
                'Inactive station: no values are recorded',
                style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
              ),
            const SizedBox(height: 16),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Close'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// A "label: value" line, as in `MapFeatureDialog`.
  Widget _line(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: '$label: ',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            TextSpan(text: value),
          ],
        ),
      ),
    );
  }

  /// A small filled label with an icon. Not a Material `Chip`, which cuts its
  /// text off in a large font; this one wraps it.
  Widget _chip(
    BuildContext context,
    IconData icon,
    String text,
    Color background,
    Color foreground,
  ) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        // Only as wide as its content.
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: foreground),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              text,
              style: Theme.of(context).textTheme.labelLarge
                  ?.copyWith(color: foreground),
            ),
          ),
        ],
      ),
    );
  }
}
