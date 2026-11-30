import 'package:flutter/material.dart';

/// How the phone shows one property a station measures (T080). The unit is not
/// here: it comes from the server with each value.
class StationPropertyInfo {
  const StationPropertyInfo(this.label, this.icon, this.decimals);

  /// The short name under the value.
  final String label;

  /// The icon in front of the value.
  final IconData icon;

  /// How many decimals the value is shown with.
  final int decimals;
}

/// The properties the phone knows, by the server's key. A key that is not here
/// is not shown.
const stationProperties = <String, StationPropertyInfo>{
  'air_temperature': StationPropertyInfo('Temperature', Icons.thermostat, 1),
  'relative_humidity': StationPropertyInfo('Humidity', Icons.water_drop, 0),
  'wind_speed': StationPropertyInfo('Wind', Icons.air, 1),
  'solar_radiation': StationPropertyInfo('Solar radiation', Icons.wb_sunny, 0),
};
