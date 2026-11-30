import 'package:mobile/core/validation/weather_check.dart';

/// Decides when a station's condition has really changed (T115, D-124).
///
/// A condition is evaluated after every temperature or wind message. It is
/// confirmed when two evaluations in a row that the **same property** caused
/// agree on it. Counting any two evaluations would not do: temperature and wind
/// of one moment arrive one after the other, so one gust would confirm itself,
/// and the next calm value would take it back.
///
/// The first confirmed condition is the baseline. Every later change of the
/// confirmed condition is one alert.
class ConditionAlertRule {
  /// The condition at the last message of each property.
  final _lastByProperty = <String, StationCondition>{};

  /// The condition that holds, or null before the baseline.
  StationCondition? get confirmed => _confirmed;
  StationCondition? _confirmed;

  /// Takes the [condition] evaluated after a message of [property]. True when
  /// this raises an alert.
  bool add(String property, StationCondition condition) {
    final previous = _lastByProperty[property];
    _lastByProperty[property] = condition;
    if (previous != condition || condition == _confirmed) return false;

    final isBaseline = _confirmed == null;
    _confirmed = condition;
    return !isBaseline;
  }

  /// Forgets everything, for a new connection.
  void reset() {
    _lastByProperty.clear();
    _confirmed = null;
  }
}

/// The two lines that tell the observer about an alert of the station
/// [stationCode], in the banner and in the notification. Neither says anything
/// about rain or snow, which no station measures.
({String title, String text}) conditionAlertText(
  String stationCode,
  StationAssessment assessment,
) {
  return switch (assessment.condition) {
    StationCondition.suitable => (
      title: 'Station $stationCode: suitable',
      text: 'Temperature and wind are within the protocol.',
    ),
    StationCondition.unsuitable => (
      title: 'Station $stationCode: unsuitable',
      text: assessment.reasons.join('\n'),
    ),
    StationCondition.checkCloud => (
      title: 'Station $stationCode: check cloud cover',
      text: 'Check cloud cover: the station has no cloud value.',
    ),
  };
}
