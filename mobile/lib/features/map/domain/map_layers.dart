import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The layers of the project map (T059) that the Layers sheet switches.
/// Plants came with T052, habitats with T054, other members' observations
/// with T112, sensor stations with T080 and focal follows with T094. The
/// basemap is two layers, so the offline MBTiles file can be shown without
/// OpenStreetMap and the other way round.
enum MapLayer {
  transects('Transects'),
  sections('Sections'),
  observations('Observations'),
  otherObservations("Other members' observations"),
  plants('Plants'),
  habitats('Habitats'),
  sensorStations('Sensor stations'),
  visitRoute('Visit route'),
  focalFollows('Focal follows'),
  offlineBasemap('Offline basemap'),
  osm('OpenStreetMap');

  const MapLayer(this.label);

  /// The name in the Layers sheet.
  final String label;
}

/// Which layers are on. All are on when the map opens, and the choice lasts
/// while the map is open (`autoDispose`, not saved).
class MapLayersNotifier extends Notifier<Set<MapLayer>> {
  @override
  Set<MapLayer> build() => {...MapLayer.values};

  /// Turns [layer] on or off.
  void toggle(MapLayer layer, bool on) {
    state = on ? {...state, layer} : ({...state}..remove(layer));
  }
}

final mapLayersProvider =
    NotifierProvider.autoDispose<MapLayersNotifier, Set<MapLayer>>(
      MapLayersNotifier.new,
    );
