import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:mobile/core/db/app_database.dart';
import 'package:mobile/features/focal_follow/domain/follow_event_types.dart';

/// The layers of a followed butterfly, shared by the live map and the summary
/// map (T090): the [path] line, a dot for each tapped position ([taps]) and an
/// icon for each event of [events] that has a place. Spread the list into a
/// `FlutterMap`'s `children`.
///
/// [derivedEvents] are the ones the server worked out from the path (T091).
/// They get a smaller grey marker, below the recorded ones. The summary map
/// passes an empty [path] and draws its own, coloured by speed (T094).
List<Widget> followLayers(
  ColorScheme scheme, {
  required List<LatLng> path,
  required List<LatLng> taps,
  required List<TrajectoryEvent> events,
  List<TrajectoryEvent> derivedEvents = const [],
}) {
  return [
    // flutter_map asserts on a line with fewer than 2 points.
    if (path.length >= 2)
      PolylineLayer(
        polylines: [
          Polyline(
            points: path,
            strokeWidth: 4,
            color: scheme.tertiary,
            borderStrokeWidth: 1.5,
            borderColor: Colors.white,
          ),
        ],
      ),
    MarkerLayer(
      markers: [
        for (final event in derivedEvents)
          if (event.lat != null && event.lon != null)
            Marker(
              point: LatLng(event.lat!, event.lon!),
              width: 22,
              height: 22,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Colors.grey.shade200.withValues(alpha: 0.85),
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.grey.shade700, width: 1.5),
                ),
                child: Icon(
                  followEventIcon(event.eventType),
                  size: 13,
                  color: Colors.grey.shade800,
                ),
              ),
            ),
        for (final tap in taps)
          Marker(
            point: tap,
            width: 10,
            height: 10,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: scheme.tertiary,
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 1.5),
              ),
            ),
          ),
        for (final event in events)
          if (event.lat != null && event.lon != null)
            Marker(
              point: LatLng(event.lat!, event.lon!),
              width: 26,
              height: 26,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                  border: Border.all(color: scheme.tertiary, width: 2),
                ),
                child: Icon(
                  followEventIcon(event.eventType),
                  size: 15,
                  color: scheme.tertiary,
                ),
              ),
            ),
      ],
    ),
  ];
}
