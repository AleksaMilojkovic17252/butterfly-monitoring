import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:mobile/core/db/app_database.dart';
import 'package:mobile/features/focal_follow/ui/follow_layers.dart';
import 'package:mobile/features/focal_follow/ui/widgets/follow_offline_button.dart';
import 'package:mobile/features/map/data/mbtiles_provider.dart';
import 'package:mobile/features/map/domain/offline_tiles.dart';
import 'package:mobile/features/map/ui/widgets/basemap_layers.dart';

/// The map of the follow summary (T090): the path with its events, fitted to
/// it. It fills the space it gets.
class FollowPathMap extends ConsumerWidget {
  const FollowPathMap({
    super.key,
    required this.projectId,
    required this.path,
    required this.taps,
    required this.events,
  });
  final String projectId;
  final List<LatLng> path;
  final List<LatLng> taps;
  final List<TrajectoryEvent> events;

  /// Room around the fitted path, so no marker hides under the offline button
  /// at the top or the attribution at the bottom.
  static const _fitPadding = EdgeInsets.fromLTRB(40, 64, 40, 56);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (path.isEmpty) {
      return const Center(child: Text('No path to show'));
    }
    final mbtiles = ref.watch(mbtilesProvider(projectId)).value;
    final showOffline = ref.watch(offlineTilesProvider);
    final map = FlutterMap(
      // A new map when the path arrives from the database, so it is fitted.
      key: ValueKey(path.length),
      options: MapOptions(
        initialCameraFit: CameraFit.coordinates(
          coordinates: path,
          padding: _fitPadding,
          maxZoom: 20,
        ),
        maxZoom: 22,
        // No rotation: north stays up.
        interactionOptions: const InteractionOptions(
          flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
        ),
      ),
      children: [
        ...basemapLayers(mbtiles, offline: showOffline),
        ...followLayers(
          Theme.of(context).colorScheme,
          path: path,
          taps: taps,
          events: events,
        ),
        const SimpleAttributionWidget(
          source: Text('OpenStreetMap contributors'),
        ),
      ],
    );
    return Stack(
      fit: StackFit.expand,
      children: [
        map,
        if (mbtiles != null)
          const Positioned(top: 8, right: 8, child: FollowOfflineButton()),
      ],
    );
  }
}
