import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mobile/features/stations/data/station_repository.dart';
import 'package:mobile/features/stations/domain/live_station_controller.dart';
import 'package:mobile/features/stations/domain/station_latest.dart';
import 'package:mobile/features/stations/domain/station_properties.dart';

/// The latest values of a sensor station (T080), asked from the server each
/// time this appears: a heading with a refresh button, then the values in a
/// 2×2 grid with their time, or a box saying why there are none.
///
/// While the phone follows this station over MQTT (T115), newer live values
/// replace the server's answer as they arrive, and a "Live" chip shows that the
/// connection is open.
///
/// It needs only the station's id, so another screen can show it too.
class StationLatestValues extends ConsumerWidget {
  const StationLatestValues({super.key, required this.stationId});
  final String stationId;

  /// Values measured closer together than this share one "Measured" line;
  /// otherwise each tile shows its own time.
  static const _sameTime = Duration(minutes: 10);

  /// Values older than this get the "No new values" row.
  static const _staleAfter = Duration(hours: 1);

  /// Empty readings of every known property, to measure the room of the grid.
  static final _placeholders = StationLatest.values([
    for (final key in stationProperties.keys)
      StationReading(property: key, name: '', unit: ''),
  ]);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // `request` is the state of asking; `latest` is the last answer. While the
    // refresh button's request runs, Riverpod keeps the previous answer.
    final request = ref.watch(stationLatestProvider(stationId));
    final live = ref.watch(liveStationControllerProvider);
    final followed = live.stationId == stationId;
    final latest = overlayLive(
      request.value,
      followed ? live.readings : const {},
    );
    void refresh() => ref.invalidate(stationLatestProvider(stationId));

    final Widget body;
    if (latest == null || (request.isLoading && latest.message != null)) {
      // The first request, or a Try again.
      body = _box(context, _loading(context));
    } else if (latest.message != null) {
      body = _box(context, _unavailable(context, latest, refresh));
    } else {
      body = _values(context, latest, refreshing: request.isLoading);
    }
    // Asking again cannot help, for example when the station is gone.
    final pointless = latest?.message != null && latest?.canRetry == false;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              // Wraps the chip onto a second line in a large font.
              child: Wrap(
                spacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    'Latest values',
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  if (followed && live.connection == LiveConnection.connected)
                    _liveChip(context),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Refresh',
              icon: const Icon(Icons.refresh),
              onPressed: request.isLoading || pointless ? null : refresh,
            ),
          ],
        ),
        body,
      ],
    );
  }

  /// The small label shown while new values arrive by themselves.
  Widget _liveChip(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: theme.colorScheme.primaryContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        // Only as wide as its content.
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.circle,
            size: 8,
            color: theme.colorScheme.onPrimaryContainer,
          ),
          const SizedBox(width: 4),
          Text(
            'Live',
            style: theme.textTheme.labelMedium?.copyWith(
              color: theme.colorScheme.onPrimaryContainer,
            ),
          ),
        ],
      ),
    );
  }

  /// A muted box with [child] in the middle, as high as the values will be, so
  /// the popup does not jump when they arrive. The height comes from an
  /// invisible grid under [child], which is right at any font size. A long
  /// message in a large font makes the box higher instead of being cut off.
  Widget _box(BuildContext context, Widget child) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Visibility(
            visible: false,
            maintainSize: true,
            maintainAnimation: true,
            maintainState: true,
            child: _values(context, _placeholders, refreshing: false),
          ),
          Padding(padding: const EdgeInsets.all(8), child: child),
        ],
      ),
    );
  }

  /// The spinner of a first request.
  Widget _loading(BuildContext context) {
    return const Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: 24,
          height: 24,
          child: CircularProgressIndicator(strokeWidth: 3),
        ),
        SizedBox(height: 8),
        Text('Fetching latest values…', textAlign: TextAlign.center),
      ],
    );
  }

  /// Why there are no values, with Try again when it can help.
  Widget _unavailable(
    BuildContext context,
    StationLatest latest,
    VoidCallback retry,
  ) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          latest.isOffline ? Icons.cloud_off : Icons.error_outline,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
        const SizedBox(height: 4),
        Text(latest.message!, textAlign: TextAlign.center),
        if (latest.canRetry)
          TextButton(onPressed: retry, child: const Text('Try again')),
      ],
    );
  }

  /// The grid, the time line and, for old values, the "No new values" row.
  /// While [refreshing] a thin progress bar runs above the grid.
  Widget _values(
    BuildContext context,
    StationLatest latest, {
    required bool refreshing,
  }) {
    // Properties this app does not know are left out.
    final readings = [
      for (final reading in latest.readings)
        if (stationProperties.containsKey(reading.property)) reading,
    ];
    final newest = latest.newestTime;
    final ownTimes =
        newest != null &&
        readings.any(
          (r) => r.time != null && newest.difference(r.time!) > _sameTime,
        );

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // The room is always there, so a refresh does not move the grid.
        SizedBox(
          height: 8,
          child: refreshing
              ? const Align(
                  alignment: Alignment.topCenter,
                  child: LinearProgressIndicator(minHeight: 3),
                )
              : null,
        ),
        // Two tiles a row, both as high as the higher one.
        for (var i = 0; i < readings.length; i += 2)
          Padding(
            padding: EdgeInsets.only(top: i == 0 ? 0 : 8),
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: _tile(context, readings[i], ownTimes)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: i + 1 < readings.length
                        ? _tile(context, readings[i + 1], ownTimes)
                        : const SizedBox(),
                  ),
                ],
              ),
            ),
          ),
        if (!ownTimes)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              newest == null
                  ? 'Nothing measured yet'
                  : 'Measured ${formatStationTime(newest)} · ${_ago(newest)}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        if (newest != null && DateTime.now().difference(newest) > _staleAfter)
          _staleRow(newest),
      ],
    );
  }

  /// One value: the icon and the value with its unit, and the short name below.
  /// With [showTime] the value's own time comes last. A missing value is "–".
  Widget _tile(BuildContext context, StationReading reading, bool showTime) {
    final theme = Theme.of(context);
    final info = stationProperties[reading.property]!;
    final value = reading.value;
    final text = formatStationValue(
      property: reading.property,
      value: value,
      unit: reading.unit,
    );
    final time = reading.time == null ? null : formatStationTime(reading.time!);
    return Semantics(
      // Read as one sentence, for example "Temperature 21.4 °C, at 14:30".
      container: true,
      excludeSemantics: true,
      label: value == null
          ? '${info.label}: no value'
          : '${info.label} $text${time == null ? '' : ', at $time'}',
      child: Container(
        // At least this high; a large font makes it higher.
        constraints: const BoxConstraints(minHeight: 64),
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(info.icon, size: 20, color: theme.colorScheme.primary),
                const SizedBox(width: 4),
                // Expanded, so a long value wraps inside its tile.
                Expanded(child: Text(text, style: theme.textTheme.titleMedium)),
              ],
            ),
            Text(info.label, style: theme.textTheme.bodySmall),
            if (showTime && time != null)
              Text(time, style: theme.textTheme.bodySmall),
          ],
        ),
      ),
    );
  }

  /// The amber row under old values, for example while the simulator's live
  /// mode is stopped. It explains the old numbers, which stay visible.
  Widget _staleRow(DateTime newest) {
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: Colors.amber.shade100,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          const Icon(Icons.schedule, size: 20, color: Colors.black87),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'No new values for ${_age(DateTime.now().difference(newest))}',
              style: const TextStyle(color: Colors.black87),
            ),
          ),
        ],
      ),
    );
  }

  /// "8 min ago"; "just now" under a minute, which includes a time a little
  /// ahead of the phone's clock.
  static String _ago(DateTime time) {
    final age = DateTime.now().difference(time);
    return age.inMinutes < 1 ? 'just now' : '${_age(age)} ago';
  }

  /// A duration in its largest whole unit: "8 min", "3 h", "2 d".
  static String _age(Duration age) {
    if (age.inHours < 1) return '${age.inMinutes} min';
    if (age.inDays < 1) return '${age.inHours} h';
    return '${age.inDays} d';
  }
}
