import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:mobile/core/db/app_database.dart';
import 'package:mobile/features/focal_follow/domain/follow_track.dart';
import 'package:mobile/features/focal_follow/ui/follow_layers.dart';
import 'package:mobile/features/focal_follow/ui/widgets/follow_offline_button.dart';
import 'package:mobile/features/map/data/mbtiles_provider.dart';
import 'package:mobile/features/map/domain/offline_tiles.dart';
import 'package:mobile/features/map/ui/widgets/basemap_layers.dart';

/// The map of an ended follow (T090, T094): the path coloured by speed with a
/// legend, the tapped positions, the events and a marker where the time slider
/// is, fitted to the path. It fills the space it gets.
class FollowTrackMap extends ConsumerWidget {
  const FollowTrackMap({
    super.key,
    required this.projectId,
    required this.pieces,
    required this.taps,
    required this.events,
    required this.derivedEvents,
    required this.marker,
  });
  final String projectId;

  /// The path, cut at its gaps (`splitAtGaps`).
  final List<List<TrackFix>> pieces;

  /// The positions that were tapped.
  final List<LatLng> taps;

  /// The events the observer recorded.
  final List<TrajectoryEvent> events;

  /// The events the server worked out.
  final List<TrajectoryEvent> derivedEvents;

  /// Where the time slider is, or null in a gap.
  final LatLng? marker;

  /// One colour per speed band of `speedBand`, slowest first.
  static const _bandColors = [
    Color(0xFF0D0887),
    Color(0xFF9C179E),
    Color(0xFFED7953),
    Color(0xFFF7C31F),
  ];

  /// Room around the fitted path, so none of it hides under the legend and the
  /// offline button at the top or the attribution at the bottom.
  static const _fitPadding = EdgeInsets.fromLTRB(40, 112, 40, 48);

  /// The lines of the path: neighbouring segments of the same band make one
  /// line. A piece of one position has no segment, so no line.
  List<Polyline> _speedLines() {
    final lines = <Polyline>[];
    for (final piece in pieces) {
      var points = <LatLng>[];
      int? band;
      void finishLine() {
        if (band == null) return;
        lines.add(
          Polyline(points: points, strokeWidth: 4, color: _bandColors[band]),
        );
      }

      for (var i = 1; i < piece.length; i++) {
        final speed = segmentSpeedMps(piece[i - 1], piece[i]);
        if (speed == null) continue;
        final next = speedBand(speed);
        if (next != band) {
          finishLine();
          band = next;
          points = [piece[i - 1].position];
        }
        points.add(piece[i].position);
      }
      finishLine();
    }
    return lines;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final coordinates = [
      for (final piece in pieces)
        for (final fix in piece) fix.position,
    ];
    if (coordinates.isEmpty) {
      return const Center(child: Text('No path to show'));
    }
    final mbtiles = ref.watch(mbtilesProvider(projectId)).value;
    final showOffline = ref.watch(offlineTilesProvider);
    final here = marker;
    final map = FlutterMap(
      // A new map when the path arrives from the database, so it is fitted.
      // The slider does not change the key, so it never moves the camera.
      key: ValueKey(coordinates.length),
      options: MapOptions(
        initialCameraFit: CameraFit.coordinates(
          coordinates: coordinates,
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
        PolylineLayer(
          polylines: [
            // A white edge under each piece, then the coloured lines on it.
            for (final piece in pieces)
              if (piece.length >= 2)
                Polyline(
                  points: [for (final fix in piece) fix.position],
                  strokeWidth: 7,
                  color: Colors.white,
                ),
            ..._speedLines(),
          ],
        ),
        ...followLayers(
          Theme.of(context).colorScheme,
          path: const [],
          taps: taps,
          events: events,
          derivedEvents: derivedEvents,
        ),
        if (here != null)
          MarkerLayer(
            markers: [
              Marker(
                point: here,
                width: 20,
                height: 20,
                child: const DecoratedBox(
                  decoration: BoxDecoration(
                    color: Colors.black,
                    shape: BoxShape.circle,
                    border: Border.fromBorderSide(
                      BorderSide(color: Colors.white, width: 3),
                    ),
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
    return Stack(
      fit: StackFit.expand,
      children: [
        map,
        Positioned(top: 8, left: 8, child: _legend(context)),
        if (mbtiles != null)
          const Positioned(top: 8, right: 8, child: FollowOfflineButton()),
      ],
    );
  }

  /// What the colours of the path mean.
  Widget _legend(BuildContext context) {
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: DefaultTextStyle.merge(
          style: Theme.of(context).textTheme.labelSmall,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Speed, m/s'),
              for (final (band, label) in speedBandLabels.indexed)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(width: 18, height: 4, color: _bandColors[band]),
                    const SizedBox(width: 6),
                    Text(label),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}
