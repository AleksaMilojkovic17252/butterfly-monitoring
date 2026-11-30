// W06, see docs/requirements/validation-rules.md
import 'dart:math';

import 'package:mobile/core/db/app_database.dart';
import 'package:mobile/core/validation/visit_values.dart';

// Weather suitability against the project protocol (protocol.md §3, T035).
// Suitable = no precipitation (unless the protocol allows it), wind ≤ max,
// and either temperature ≥ `sunnyTemperatureC`, or temperature ≥
// `minTemperatureC` with cloud ≤ `maxCloudCoverPctIfCool`.

/// The thresholds the given weather fails, as sentences for the form. An
/// empty list means the weather is suitable. Every value must be set; the form
/// checks only once all of them are.
List<String> failedWeatherThresholds({
  required ProjectProtocol protocol,
  required double temperatureC,
  required int windBeaufort,
  required int cloudCoverPct,
  required String precipitation,
}) {
  final p = protocol;
  final failed = <String>[];

  if (precipitation != 'none' && !p.allowPrecipitation) {
    failed.add(
      '${precipitationLabel(precipitation)}: the protocol needs no rain',
    );
  }
  if (windBeaufort > p.maxWindBeaufort) {
    failed.add('Wind $windBeaufort Bft is above ${p.maxWindBeaufort} Bft');
  }

  // Warm enough for any cloud: nothing more to check.
  if (temperatureC >= p.sunnyTemperatureC) return failed;

  if (temperatureC < p.minTemperatureC) {
    failed.add(
      'Temperature ${_number(temperatureC)} °C is below '
      '${_number(p.minTemperatureC)} °C',
    );
  } else if (cloudCoverPct > p.maxCloudCoverPctIfCool) {
    failed.add(
      'Cloud $cloudCoverPct % is above ${p.maxCloudCoverPctIfCool} % '
      'at under ${_number(p.sunnyTemperatureC)} °C',
    );
  }
  return failed;
}

// A sensor station's values against the same thresholds (T115, D-124). A
// station measures temperature and wind speed, but no cloud cover and no
// precipitation: cloud cover is left to the observer, and precipitation is
// neither evaluated nor claimed.

/// The Beaufort force of a wind speed of [v] metres per second, at most 12:
/// B = round((v / 0.836)^(2/3)). It is the inverse of v = 0.836 · B^1.5
/// (Icelandic Meteorological Office), the formula the sensor simulator uses the
/// other way (T079, D-117 point 5).
int beaufortFromMs(double v) {
  final force = pow(max(v, 0) / 0.836, 2 / 3);
  return min(force.round(), 12);
}

/// What a station's values say about walking now.
enum StationCondition {
  /// Wind and temperature pass, at any cloud cover.
  suitable,

  /// The wind or the temperature fails.
  unsuitable,

  /// Between the two temperature thresholds: the answer depends on the cloud
  /// cover, which no station measures.
  checkCloud,
}

/// A [StationCondition] and, when it is unsuitable, why.
class StationAssessment {
  const StationAssessment(this.condition, [this.reasons = const []]);

  final StationCondition condition;

  /// The thresholds that fail, as sentences. Empty unless unsuitable.
  final List<String> reasons;
}

/// The condition of a station's [temperatureC] and [windMs] against the
/// protocol, in the order of W06: wind above the maximum is unsuitable; at
/// `sunnyTemperatureC` or warmer it is suitable; below `minTemperatureC` it is
/// unsuitable; in between the cloud cover decides. Null while either value is
/// missing.
StationAssessment? stationCondition({
  required ProjectProtocol protocol,
  required double? temperatureC,
  required double? windMs,
}) {
  if (temperatureC == null || windMs == null) return null;
  final p = protocol;
  final failed = <String>[];

  final wind = beaufortFromMs(windMs);
  if (wind > p.maxWindBeaufort) {
    failed.add(
      'Wind $wind Bft (${windMs.toStringAsFixed(1)} m/s) is above '
      '${p.maxWindBeaufort} Bft',
    );
  }
  final sunny = temperatureC >= p.sunnyTemperatureC;
  if (!sunny && temperatureC < p.minTemperatureC) {
    failed.add(
      'Temperature ${_number(temperatureC)} °C is below '
      '${_number(p.minTemperatureC)} °C',
    );
  }

  if (failed.isNotEmpty) {
    return StationAssessment(StationCondition.unsuitable, failed);
  }
  return StationAssessment(
    sunny ? StationCondition.suitable : StationCondition.checkCloud,
  );
}

/// 13.0 → "13", 13.5 → "13.5"
String _number(double value) => value == value.roundToDouble()
    ? value.toInt().toString()
    : value.toString();
