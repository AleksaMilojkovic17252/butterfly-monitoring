import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:mobile/core/db/app_database.dart';
import 'package:mobile/core/geo/polygon_math.dart';
import 'package:mobile/features/stations/data/station_repository.dart';
import 'package:mobile/features/stations/domain/station_properties.dart';
import 'package:mobile/features/transects/data/transect_repository.dart';
import 'package:mobile/features/transects/domain/geo_line.dart';
import 'package:mobile/features/transects/domain/section_with_habitat.dart';
import 'package:mobile/features/visits/data/visit_repository.dart';

// Which sensor station the phone follows during a visit (T115, D-124). The
// choice mirrors the server's `choose_station` (D-121), so the live values come
// from the station whose snapshot the server stores for the visit. The phone
// sees only what pull gave it, and measures distances on a flat projection.

/// How far a station that is not linked to the transect may be from it.
const _maxDistanceM = 5000;

/// The station's FROST Datastream ids by property key, as pull stored them.
/// Empty for a station that is not registered.
Map<String, String> stationDatastreamIds(SensorStationLink station) {
  final Object? json;
  try {
    json = jsonDecode(station.sensorthingsDatastreamIds);
  } on FormatException {
    return const {};
  }
  if (json is! Map<String, dynamic>) return const {};
  return {
    for (final MapEntry(:key, :value) in json.entries)
      if (value is String && value.isNotEmpty) key: value,
  };
}

/// Whether the phone can follow [station]: not deleted, active, and with a
/// Datastream for every property.
bool canFollowStation(SensorStationLink station) {
  if (station.deletedAt != null || !station.active) return false;
  final ids = stationDatastreamIds(station);
  return stationProperties.keys.every(ids.containsKey);
}

/// The habitat type with the longest total length over the transect's
/// [sections], or null when no section has one. A tie goes to the lowest
/// habitat type id.
String? mainHabitatId(List<SectionWithHabitat> sections) {
  final lengths = <String, double>{};
  for (final entry in sections) {
    final habitatId = entry.section.habitatTypeId;
    if (habitatId == null) continue;
    final length = lineLengthM(parseLineString(entry.section.geometry));
    lengths[habitatId] = (lengths[habitatId] ?? 0) + length;
  }
  String? main;
  for (final id in lengths.keys.toList()..sort()) {
    if (main == null || lengths[id]! > lengths[main]!) main = id;
  }
  return main;
}

/// The station of a visit on [transect], or null.
///
/// 1. Of the stations linked to the transect, the nearest one in the transect's
///    main habitat, else the nearest one, however far.
/// 2. With none linked, the nearest station within 5 km of the transect line.
///
/// Only stations of the transect's project that [canFollowStation] count. Of
/// two equally near ones the lower code wins. [sections] are the transect's.
SensorStationLink? chooseVisitStation({
  required Transect transect,
  required List<SensorStationLink> stations,
  required List<SectionWithHabitat> sections,
}) {
  final line = parseLineString(transect.geometry);
  double distance(SensorStationLink station) =>
      distanceToLineM(LatLng(station.lat, station.lon), line) ??
      double.infinity;

  final eligible = [
    for (final station in stations)
      if (station.projectId == transect.projectId && canFollowStation(station))
        station,
  ];
  // Nearest first.
  eligible.sort((a, b) {
    final byDistance = distance(a).compareTo(distance(b));
    return byDistance != 0 ? byDistance : a.code.compareTo(b.code);
  });

  final linked = [
    for (final station in eligible)
      if ((jsonDecode(station.transectIds) as List).contains(transect.id))
        station,
  ];
  if (linked.isNotEmpty) {
    final habitatId = mainHabitatId(sections);
    for (final station in linked) {
      if (habitatId != null && station.habitatTypeId == habitatId) {
        return station;
      }
    }
    return linked.first;
  }

  final nearest = eligible.firstOrNull;
  if (nearest == null || distance(nearest) > _maxDistanceM) return null;
  return nearest;
}

/// The station of the visit in progress on this phone, or null: without a visit,
/// without a station for it, or while the rows are still loading.
final visitStationProvider = Provider<SensorStationLink?>((ref) {
  final visit = ref.watch(deviceVisitInProgressProvider).value;
  if (visit == null) return null;
  final transect = ref.watch(transectProvider(visit.transectId)).value;
  final stations = ref.watch(projectStationsProvider(visit.projectId)).value;
  final sections = ref.watch(transectSectionsProvider(visit.transectId)).value;
  if (transect == null || stations == null || sections == null) return null;
  return chooseVisitStation(
    transect: transect,
    stations: stations,
    sections: sections,
  );
});
