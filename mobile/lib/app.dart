import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mobile/core/router.dart';
import 'package:mobile/core/sync/sync_triggers.dart';
import 'package:mobile/core/theme/app_theme.dart';
import 'package:mobile/features/focal_follow/domain/focal_follow_recorder.dart';
import 'package:mobile/features/proposals/domain/route_recorder.dart';
import 'package:mobile/features/stations/domain/live_station_controller.dart';
import 'package:mobile/features/visits/domain/tracking_controller.dart';

class App extends ConsumerWidget {
  const App({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(syncTriggersProvider);
    // Records the route of the visit in progress, also after a restart.
    ref.watch(trackingControllerProvider);
    // Records the route proposal in progress (T108), also after a restart.
    ref.watch(routeRecorderProvider);
    // Records the focal follow in progress (T090), also after a restart. The
    // notifier only: a fix every second must not rebuild the whole app.
    ref.watch(focalFollowRecorderProvider.notifier);
    // Follows the visit's station over MQTT and raises its alerts (T115). The
    // notifier only: new values must not rebuild the whole app.
    ref.watch(liveStationControllerProvider.notifier);
    return MaterialApp.router(
      title: 'Butterfly Monitoring',
      theme: AppTheme.light,
      routerConfig: ref.watch(routerProvider),
    );
  }
}
