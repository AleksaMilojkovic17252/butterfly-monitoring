import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:mobile/core/location/location_provider.dart';
import 'package:mobile/core/db/app_database.dart';
import 'package:mobile/features/focal_follow/ui/follow_layers.dart';
import 'package:mobile/features/focal_follow/ui/widgets/follow_offline_button.dart';
import 'package:mobile/features/map/data/mbtiles_provider.dart';
import 'package:mobile/features/map/domain/offline_tiles.dart';
import 'package:mobile/features/map/ui/widgets/basemap_layers.dart';
import 'package:mobile/features/transects/data/transect_repository.dart';
import 'package:mobile/features/transects/domain/geo_line.dart';

/// The live map of a focal follow (T090): a tap says where the butterfly is
/// now. It shows the transects for context, the path so far, the events and
/// the observer with the accuracy circle. With the project's offline basemap
/// on the phone, a button in the top right corner switches it off and on.
///
/// The camera starts where [camera] says, else on the path or the observer.
/// With none of these it moves to the first fix, unless the user has moved
/// the map by then.
class FollowMap extends ConsumerStatefulWidget {
  const FollowMap({
    super.key,
    required this.projectId,
    required this.path,
    required this.taps,
    required this.events,
    required this.onTap,
    required this.onCameraChanged,
    this.camera,
    this.position,
    this.accuracyM,
  });
  final String projectId;

  /// The butterfly's path so far, in recorded order.
  final List<LatLng> path;

  /// The positions that were tapped.
  final List<LatLng> taps;
  final List<TrajectoryEvent> events;

  /// The user tapped the map.
  final ValueChanged<LatLng> onTap;

  /// The map moved or was tapped; the caller keeps the camera.
  final ValueChanged<MapCamera> onCameraChanged;

  /// Where an earlier instance of this map was, or null.
  final MapCamera? camera;

  /// The observer's newest fix, or null before the first one.
  final LatLng? position;
  final double? accuracyM;

  @override
  ConsumerState<FollowMap> createState() => _FollowMapState();
}

class _FollowMapState extends ConsumerState<FollowMap> {
  /// Close enough to place a butterfly to about a metre.
  static const _zoom = 19.0;

  final _controller = MapController();

  /// True once the camera is where the butterfly is, or the user moved it.
  late bool _placed =
      widget.camera != null ||
      widget.path.isNotEmpty ||
      widget.position != null;

  @override
  void didUpdateWidget(FollowMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    final position = widget.position;
    if (!_placed && position != null) {
      _placed = true;
      _controller.move(position, _zoom);
    }
  }

  @override
  void initState() {
    super.initState();
    if (!_placed) _moveToLastKnown();
  }

  /// Until the first fix, shows where the phone last was.
  Future<void> _moveToLastKnown() async {
    final last = await ref.read(lastKnownPositionProvider.future);
    if (last == null || !mounted || _placed) return;
    _controller.move(LatLng(last.latitude, last.longitude), _zoom);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final transects =
        ref.watch(projectTransectsProvider(widget.projectId)).value ?? [];
    final here = widget.position;
    final start = widget.path.isNotEmpty ? widget.path.last : here;
    // The project's offline basemap, null when this phone has none.
    final mbtiles = ref.watch(mbtilesProvider(widget.projectId)).value;
    final showOffline = ref.watch(offlineTilesProvider);

    final map = FlutterMap(
      mapController: _controller,
      options: MapOptions(
        // Serbia until there is something better to show.
        initialCenter:
            widget.camera?.center ?? start ?? const LatLng(44.0, 21.0),
        initialZoom: widget.camera?.zoom ?? (start == null ? 7 : _zoom),
        maxZoom: 22,
        onTap: (_, place) {
          widget.onCameraChanged(_controller.camera);
          widget.onTap(place);
        },
        onPositionChanged: (camera, hasGesture) {
          if (hasGesture) _placed = true;
          // Not the whole-country view shown before there is anything better.
          if (_placed) widget.onCameraChanged(camera);
        },
        // No rotation: north stays up. No double tap zoom: two quick taps
        // are two positions, and a single tap is not held back.
        interactionOptions: const InteractionOptions(
          flags:
              InteractiveFlag.all &
              ~InteractiveFlag.rotate &
              ~InteractiveFlag.doubleTapZoom &
              ~InteractiveFlag.doubleTapDragZoom,
        ),
      ),
      children: [
        ...basemapLayers(mbtiles, offline: showOffline),
        PolylineLayer(
          polylines: [
            for (final t in transects)
              if (parseLineString(t.geometry) case final line
                  when line.length >= 2)
                Polyline(
                  points: line,
                  strokeWidth: 2,
                  color: Colors.grey.shade700,
                  pattern: StrokePattern.dashed(segments: const [8, 6]),
                ),
          ],
        ),
        if (here != null)
          CircleLayer(
            circles: [
              CircleMarker(
                point: here,
                radius: widget.accuracyM ?? 0,
                useRadiusInMeter: true,
                color: scheme.primary.withValues(alpha: 0.12),
                borderColor: scheme.primary,
                borderStrokeWidth: 1,
              ),
            ],
          ),
        ...followLayers(
          scheme,
          path: widget.path,
          taps: widget.taps,
          events: widget.events,
        ),
        if (here != null)
          MarkerLayer(
            markers: [
              Marker(
                point: here,
                width: 20,
                height: 20,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: scheme.primary,
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 3),
                  ),
                ),
              ),
            ],
          ),
        const SimpleAttributionWidget(
          source: Text('OpenStreetMap contributors'),
        ),
      ],
    );

    // The button lies over the map and not among its layers, so pressing it
    // can never count as a tap on the map.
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
