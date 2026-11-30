import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mobile/core/validation/weather_check.dart';
import 'package:mobile/features/stations/domain/condition_alerts.dart';
import 'package:mobile/features/stations/domain/live_station_controller.dart';
import 'package:mobile/features/stations/domain/visit_station.dart';
import 'package:mobile/features/visits/data/visit_repository.dart';

/// Shown on the active visit screen when the station's survey condition has
/// changed (T115): suitable, unsuitable with the reasons, or "check cloud
/// cover". It stays until the observer closes it, the next alert replaces it,
/// or the connection to the station ends.
class StationConditionBanner extends ConsumerWidget {
  const StationConditionBanner({super.key, required this.visitId});
  final String visitId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final inProgress = ref.watch(deviceVisitInProgressProvider).value;
    final station = ref.watch(visitStationProvider);
    final live = ref.watch(liveStationControllerProvider);
    final alert = live.alert;
    if (inProgress?.id != visitId ||
        station == null ||
        live.stationId != station.id ||
        alert == null) {
      return const SizedBox.shrink();
    }

    final scheme = Theme.of(context).colorScheme;
    final (background, foreground, icon) = switch (alert.condition) {
      StationCondition.suitable => (
        scheme.primaryContainer,
        scheme.onPrimaryContainer,
        Icons.check_circle,
      ),
      StationCondition.unsuitable => (
        scheme.errorContainer,
        scheme.onErrorContainer,
        Icons.warning,
      ),
      StationCondition.checkCloud => (
        scheme.tertiaryContainer,
        scheme.onTertiaryContainer,
        Icons.cloud,
      ),
    };
    final text = conditionAlertText(station.code, alert);

    return Material(
      color: background,
      child: ListTile(
        leading: Icon(icon, color: foreground),
        title: Text(text.title, style: TextStyle(color: foreground)),
        subtitle: Text(text.text, style: TextStyle(color: foreground)),
        trailing: IconButton(
          tooltip: 'Dismiss',
          icon: Icon(Icons.close, color: foreground),
          onPressed: () =>
              ref.read(liveStationControllerProvider.notifier).dismissAlert(),
        ),
      ),
    );
  }
}
