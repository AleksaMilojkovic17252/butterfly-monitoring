/// What the Finish screen asks for (T040): the weather at the end, the
/// reason when it is missing, the true-zero confirmation, and where the end
/// weather came from (T085). Passed to `VisitRepository.finish`.
class FinishValues {
  const FinishValues({
    required this.temperatureEndC,
    required this.windBeaufortEnd,
    required this.cloudCoverEndPct,
    required this.weatherMissingReason,
    required this.zeroObservationConfirmed,
    required this.weatherSourceEnd,
  });
  final double? temperatureEndC;
  final int? windBeaufortEnd;
  final int? cloudCoverEndPct;

  /// Empty when the end weather is filled in.
  final String weatherMissingReason;
  final bool zeroObservationConfirmed;

  /// A code of `weather_source.dart`, or null when the end weather was typed.
  final String? weatherSourceEnd;
}
