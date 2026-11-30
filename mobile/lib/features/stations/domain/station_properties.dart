import 'package:flutter/material.dart';
import 'package:mobile/features/visits/domain/local_time.dart';

/// How the phone shows one property a station measures (T080), and what it
/// needs to read a live value of it (T115).
class StationPropertyInfo {
  const StationPropertyInfo({
    required this.label,
    required this.icon,
    required this.decimals,
    required this.name,
    required this.unit,
    required this.definition,
  });

  /// The short name under the value.
  final String label;

  /// The icon in front of the value.
  final IconData icon;

  /// How many decimals the value is shown with.
  final int decimals;

  /// The server's English name. A value from `/latest` brings its own; a live
  /// MQTT message has none.
  final String name;

  /// The unit symbol, also only needed for a live value.
  final String unit;

  /// The `definition` of the property's ObservedProperty in FROST, the same as
  /// in the server's `frost.OBSERVED_PROPERTIES`. A live value is used only
  /// when its message names this definition.
  final String definition;
}

/// The CF standard names as NERC Vocabulary Server URIs (D-117 point 2).
const _cfNames = 'https://vocab.nerc.ac.uk/standard_name/';

/// The properties the phone knows, by the server's key. A key that is not here
/// is not shown.
const stationProperties = <String, StationPropertyInfo>{
  'air_temperature': StationPropertyInfo(
    label: 'Temperature',
    icon: Icons.thermostat,
    decimals: 1,
    name: 'Air temperature',
    unit: '°C',
    definition: '${_cfNames}air_temperature/',
  ),
  'relative_humidity': StationPropertyInfo(
    label: 'Humidity',
    icon: Icons.water_drop,
    decimals: 0,
    name: 'Relative humidity',
    unit: '%',
    definition: '${_cfNames}relative_humidity/',
  ),
  'wind_speed': StationPropertyInfo(
    label: 'Wind',
    icon: Icons.air,
    decimals: 1,
    name: 'Wind speed',
    unit: 'm/s',
    definition: '${_cfNames}wind_speed/',
  ),
  'solar_radiation': StationPropertyInfo(
    label: 'Solar radiation',
    icon: Icons.wb_sunny,
    decimals: 0,
    name: 'Global solar radiation',
    unit: 'W/m²',
    definition: '${_cfNames}surface_downwelling_shortwave_flux_in_air/',
  ),
};

/// "14:30" for a time today, with the date for any other day (local time).
String formatStationTime(DateTime time) {
  final local = time.toLocal();
  final today = DateUtils.isSameDay(local, DateTime.now());
  return today ? formatLocalTime(local) : formatLocalDateTime(local);
}

/// A reading with its unit, for example "21.4 °C", or "–" without a value. The
/// reading's property must be one of [stationProperties].
String formatStationValue({
  required String property,
  required double? value,
  required String unit,
}) {
  if (value == null) return '–';
  final decimals = stationProperties[property]!.decimals;
  return '${value.toStringAsFixed(decimals)} $unit';
}
