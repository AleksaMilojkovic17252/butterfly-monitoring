import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mobile/features/stations/data/station_repository.dart';
import 'package:mobile/features/stations/domain/live_station_controller.dart';
import 'package:mobile/features/stations/domain/station_latest.dart';
import 'package:mobile/features/stations/domain/station_properties.dart';
import 'package:mobile/features/stations/domain/visit_station.dart';
import 'package:mobile/features/visits/data/visit_repository.dart';

/// The values of the visit's sensor station on the active visit screen (T115):
/// the station's code, the four values and when they were measured. They are
/// the server's latest ones, with newer live values laid over them as they
/// arrive. Without a connection it says so.
///
/// Nothing is shown for a visit that is not this phone's visit in progress, or
/// that has no station.
class StationStrip extends ConsumerWidget {
  const StationStrip({super.key, required this.visitId});
  final String visitId;

  /// A value this much older than the newest one shows its own time.
  static const _sameTime = Duration(minutes: 10);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final inProgress = ref.watch(deviceVisitInProgressProvider).value;
    final station = ref.watch(visitStationProvider);
    if (inProgress?.id != visitId || station == null) {
      return const SizedBox.shrink();
    }
    final live = ref.watch(liveStationControllerProvider);
    final latest = overlayLive(
      ref.watch(stationLatestProvider(station.id)).value,
      live.stationId == station.id ? live.readings : const {},
    );
    final newest = latest?.newestTime;
    final theme = Theme.of(context);

    return Material(
      color: theme.colorScheme.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    station.isSimulated
                        ? '${station.code} · Simulated station'
                        : station.code,
                    style: theme.textTheme.labelLarge,
                  ),
                ),
                if (newest != null)
                  Text(
                    formatStationTime(newest),
                    style: theme.textTheme.bodySmall,
                  ),
              ],
            ),
            const SizedBox(height: 2),
            if (latest == null)
              const Text('Fetching latest values…')
            else if (latest.message != null)
              Text(latest.message!)
            else
              // Wraps onto a second line when the four do not fit.
              Wrap(
                spacing: 16,
                runSpacing: 2,
                children: [
                  for (final reading in latest.readings)
                    if (stationProperties.containsKey(reading.property))
                      _value(context, reading, newest),
                ],
              ),
          ],
        ),
      ),
    );
  }

  /// One value with its icon. [newest] is the time shown for the whole strip.
  Widget _value(
    BuildContext context,
    StationReading reading,
    DateTime? newest,
  ) {
    final info = stationProperties[reading.property]!;
    var text = formatStationValue(
      property: reading.property,
      value: reading.value,
      unit: reading.unit,
    );
    final time = reading.time;
    if (time != null && newest != null && newest.difference(time) > _sameTime) {
      text = '$text (${formatStationTime(time)})';
    }
    return Semantics(
      // Read as one sentence, for example "Temperature 21.4 °C".
      container: true,
      excludeSemantics: true,
      label: '${info.label} $text',
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            info.icon,
            size: 18,
            color: Theme.of(context).colorScheme.primary,
          ),
          const SizedBox(width: 4),
          Text(text),
        ],
      ),
    );
  }
}
