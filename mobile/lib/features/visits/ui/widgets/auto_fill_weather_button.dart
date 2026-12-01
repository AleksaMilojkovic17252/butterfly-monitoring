import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mobile/core/http/online_provider.dart';
import 'package:mobile/features/stations/data/station_repository.dart';
import 'package:mobile/features/stations/domain/current_weather.dart';

/// The **Auto-fill weather** button of the start and finish forms (T085),
/// shown only while the phone is online. It asks the server for the weather at
/// the transect and hands an answer with values to [onFilled]; otherwise a
/// snack bar says why there is nothing to fill in. While it asks, the form
/// locks its weather fields and save buttons ([onLoadingChanged]).
class AutoFillWeatherButton extends ConsumerStatefulWidget {
  const AutoFillWeatherButton({
    super.key,
    required this.transectId,
    required this.enabled,
    required this.onLoadingChanged,
    required this.onFilled,
  });
  final String transectId;

  /// False while the form saves.
  final bool enabled;

  /// Called with true when a request starts and with false when it has ended.
  final ValueChanged<bool> onLoadingChanged;

  /// Called with an answer that has at least one value.
  final ValueChanged<CurrentWeather> onFilled;

  @override
  ConsumerState<AutoFillWeatherButton> createState() =>
      _AutoFillWeatherButtonState();
}

// The mixin lets the button ask its list view to keep it while it waits.
class _AutoFillWeatherButtonState extends ConsumerState<AutoFillWeatherButton>
    with AutomaticKeepAliveClientMixin {
  /// True while the request runs.
  bool _loading = false;

  /// A list view throws away what is scrolled far out of sight. While a request
  /// runs this button stays, so the answer is not lost.
  @override
  bool get wantKeepAlive => _loading;

  void _setLoading(bool loading) {
    setState(() => _loading = loading);
    // Tells the list view that [wantKeepAlive] changed.
    updateKeepAlive();
  }

  Future<void> _fill() async {
    // Kept in a variable: the form must hear that the request ended even if
    // this button is gone by then, or it would stay locked.
    final onLoadingChanged = widget.onLoadingChanged;
    _setLoading(true);
    onLoadingChanged(true);
    // Never throws, see `StationRepository.currentWeather`.
    final weather = await ref
        .read(stationRepositoryProvider)
        .currentWeather(widget.transectId);
    onLoadingChanged(false);
    // The form was closed meanwhile.
    if (!mounted) return;
    _setLoading(false);
    if (!weather.hasValues) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text(weather.reason ?? 'No weather to fill in.')),
        );
      return;
    }
    widget.onFilled(weather);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context); // Needed by the keep-alive mixin.
    // Hidden offline, and until the first check has answered.
    if (ref.watch(onlineProvider).value != true) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 4),
      child: SizedBox(
        width: double.infinity,
        child: OutlinedButton.icon(
          icon: _loading
              ? const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.cloud_download),
          label: const Text('Auto-fill weather'),
          onPressed: _loading || !widget.enabled ? null : _fill,
        ),
      ),
    );
  }
}
