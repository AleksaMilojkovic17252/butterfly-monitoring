import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mobile/core/db/app_database.dart';
import 'package:mobile/core/validation/protocol_window.dart';
import 'package:mobile/core/validation/visit_values.dart';
import 'package:mobile/features/transects/data/walk_forecast_repository.dart';
import 'package:mobile/features/transects/domain/walk_forecast.dart';
import 'package:mobile/features/visits/domain/local_time.dart';

/// The walk forecast of a transect (T117): a strip of the coming daylight
/// hours, each green or red against the project protocol's weather thresholds.
/// Tapping an hour shows its values and what fails.
///
/// The server's last answer is kept on the phone, so the card also works
/// offline. Before the first answer it holds only a button.
class WalkForecastCard extends ConsumerStatefulWidget {
  const WalkForecastCard({
    super.key,
    required this.projectId,
    required this.transectId,
    required this.protocol,
  });
  final String projectId;
  final String transectId;

  /// Null when the project's protocol is not on this phone.
  final ProjectProtocol? protocol;

  @override
  ConsumerState<WalkForecastCard> createState() => _WalkForecastCardState();
}

/// The only state of the card is whether a tapped request is running.
class _WalkForecastCardState extends ConsumerState<WalkForecastCard> {
  static const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

  /// Takes the place of a button's icon while a request runs.
  static const _spinner = SizedBox(
    width: 20,
    height: 20,
    child: CircularProgressIndicator(strokeWidth: 2),
  );

  /// True while the request of a tapped button runs.
  bool _asking = false;

  /// The refresh button and "Get forecast": asks the server now, and says why
  /// in a snack bar when it did not work.
  Future<void> _refresh() async {
    setState(() => _asking = true);
    final error = await ref
        .read(walkForecastRepositoryProvider)
        .refresh(widget.projectId, widget.transectId);
    // The card may have been scrolled away or closed in the meantime.
    if (!mounted) return;
    setState(() => _asking = false);
    if (error != null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error)));
    }
  }

  @override
  Widget build(BuildContext context) {
    // Watching it is what makes it run. A new answer arrives through the cache
    // below; here only whether it is still asking matters.
    final autoRefresh = ref.watch(
      walkForecastAutoRefreshProvider((
        projectId: widget.projectId,
        transectId: widget.transectId,
      )),
    );
    // One request at a time: the buttons are off while either kind runs.
    final busy = _asking || autoRefresh.isLoading;
    final cache = ref.watch(walkForecastCacheProvider(widget.transectId));
    // Empty until the cache is read, so the button does not flash.
    if (!cache.hasValue && !cache.hasError) {
      return const Card(child: SizedBox(height: 48));
    }
    final forecast = cache.value;

    if (forecast == null) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Center(
            child: TextButton.icon(
              icon: busy ? _spinner : const Icon(Icons.cloud_download_outlined),
              label: const Text('Get forecast'),
              onPressed: busy ? null : _refresh,
            ),
          ),
        ),
      );
    }

    final small = Theme.of(context).textTheme.bodySmall;
    final runTime = forecast.runTime;
    return Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 12, right: 4),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Forecast: ECMWF',
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                ),
                IconButton(
                  tooltip: 'Refresh forecast',
                  icon: busy ? _spinner : const Icon(Icons.refresh),
                  onPressed: busy ? null : _refresh,
                ),
              ],
            ),
          ),
          _body(context, forecast),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Fetched at ${formatLocalDateTime(forecast.fetchedAt)}',
                  style: small,
                ),
                if (runTime != null)
                  Text(
                    'Forecast run of ${formatLocalDateTime(runTime)}',
                    style: small,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// The strip, or a sentence saying why there is none.
  Widget _body(BuildContext context, WalkForecast forecast) {
    final reason = forecast.reason;
    if (reason != null) return _note(reason);
    final protocol = widget.protocol;
    if (protocol == null) {
      return _note('No protocol on this phone, so hours cannot be judged.');
    }
    final hours = forecast.upcomingDaylight(DateTime.now());
    if (hours.isEmpty) {
      return _note('No daylight hours left in this forecast.');
    }
    return _strip(context, protocol, hours);
  }

  Widget _note(String text) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Text(text),
    );
  }

  /// The hours side by side, scrolled sideways. The first hour of each day at
  /// the study site has the day above it.
  Widget _strip(
    BuildContext context,
    ProjectProtocol protocol,
    List<ForecastHour> hours,
  ) {
    // A sideways list needs a set height and width, so both grow with the
    // system font size. The factor is how much text of a cell's size grows:
    // newer Android enlarges small text far more than large sizes, so scaling
    // the height itself would leave the cells too small.
    final factor = MediaQuery.textScalerOf(context).scale(14) / 14;
    return SizedBox(
      // The icon and the spacing do not grow with the font.
      height: 44 + 76 * factor,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        itemCount: hours.length,
        separatorBuilder: (context, index) => const SizedBox(width: 6),
        itemBuilder: (context, index) {
          final site = siteTimeIn(protocol.timeZone, hours[index].time);
          final newDay =
              index == 0 ||
              siteTimeIn(protocol.timeZone, hours[index - 1].time).day !=
                  site.day;
          return SizedBox(
            width: 60 * factor,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  // An empty line keeps the other cells at the same height.
                  newDay ? _day(site) : '',
                  maxLines: 1,
                  softWrap: false,
                  // A long date may reach into the next cell's empty line.
                  overflow: TextOverflow.visible,
                  style: Theme.of(context).textTheme.labelSmall,
                ),
                Expanded(child: _cell(context, protocol, hours[index])),
              ],
            ),
          );
        },
      ),
    );
  }

  /// One hour: local time, temperature and wind force, green when it suits a
  /// walk and red when not. The icon says the same without colour.
  Widget _cell(
    BuildContext context,
    ProjectProtocol protocol,
    ForecastHour hour,
  ) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final suitable = failedFor(protocol, hour).isEmpty;
    final background = suitable
        ? scheme.primaryContainer
        : scheme.errorContainer;
    final foreground = suitable
        ? scheme.onPrimaryContainer
        : scheme.onErrorContainer;
    final time = _time(siteTimeIn(protocol.timeZone, hour.time));
    final temperature = '${hour.temperatureC.round()} °C';

    return Semantics(
      // Read as one sentence by a screen reader.
      button: true,
      excludeSemantics: true,
      label:
          '$time, $temperature, wind ${hour.windBeaufort} Beaufort, '
          '${suitable ? 'suitable' : 'not suitable'}',
      onTap: () => _showHour(context, protocol, hour),
      child: Material(
        color: background,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () => _showHour(context, protocol, hour),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                time,
                style: theme.textTheme.labelMedium?.apply(color: foreground),
              ),
              Text(
                temperature,
                style: theme.textTheme.titleSmall?.apply(color: foreground),
              ),
              Text(
                '${hour.windBeaufort} Bft',
                style: theme.textTheme.bodySmall?.apply(color: foreground),
              ),
              Icon(
                suitable ? Icons.check : Icons.close,
                size: 16,
                color: foreground,
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// The dialog of one hour: its values, then the failed thresholds or that it
  /// suits a walk.
  void _showHour(
    BuildContext context,
    ProjectProtocol protocol,
    ForecastHour hour,
  ) {
    final site = siteTimeIn(protocol.timeZone, hour.time);
    final failed = failedFor(protocol, hour);
    final rain = precipitationLabel(precipitationFromMm(hour.precipitationMm));
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('${_day(site)} ${_time(site)}'),
        // Scrolls when a large font does not fit.
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Temperature ${hour.temperatureC} °C'),
            Text('Wind ${hour.windBeaufort} Bft (${hour.windMs} m/s)'),
            Text('Cloud cover ${hour.cloudCoverPct} %'),
            Text('Precipitation ${hour.precipitationMm} mm ($rain)'),
            const SizedBox(height: 12),
            if (failed.isEmpty)
              Text(
                'Suitable for a walk',
                style: Theme.of(context).textTheme.titleSmall,
              ),
            for (final threshold in failed)
              Text(
                threshold,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  /// "Wed 2.12." for a time at the study site.
  static String _day(DateTime site) =>
      '${_weekdays[site.weekday - 1]} ${site.day}.${site.month}.';

  /// "14:00" for a time at the study site. Not `formatLocalTime`, which would
  /// turn it into the phone's zone.
  static String _time(DateTime site) =>
      '${site.hour}:${site.minute.toString().padLeft(2, '0')}';
}
