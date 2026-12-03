import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';
import 'package:mobile/core/db/app_database.dart';
import 'package:mobile/core/db/sync_status.dart';
import 'package:mobile/features/auth/domain/auth_controller.dart';
import 'package:mobile/features/auth/domain/auth_state.dart';
import 'package:mobile/features/focal_follow/data/focal_follow_repository.dart';
import 'package:mobile/features/focal_follow/domain/focal_follow_recorder.dart';
import 'package:mobile/features/focal_follow/domain/follow_event_types.dart';
import 'package:mobile/features/focal_follow/domain/follow_stats.dart';
import 'package:mobile/features/focal_follow/ui/widgets/follow_event_sheet.dart';
import 'package:mobile/features/focal_follow/ui/widgets/follow_map.dart';
import 'package:mobile/features/focal_follow/ui/widgets/follow_mode_menu.dart';
import 'package:mobile/features/focal_follow/ui/widgets/follow_status_bar.dart';
import 'package:mobile/features/focal_follow/ui/widgets/follow_summary.dart';
import 'package:mobile/features/observations/data/taxon_repository.dart';
import 'package:mobile/features/observations/domain/taxon_search.dart';
import 'package:mobile/features/projects/domain/project_closed.dart';
import 'package:mobile/features/resources/domain/plant_links.dart';
import 'package:mobile/features/resources/ui/widgets/plant_link_sheet.dart';
import 'package:mobile/features/transects/data/transect_repository.dart';
import 'package:mobile/features/visits/data/visit_repository.dart';
import 'package:mobile/features/visits/domain/visit_status.dart';

/// One focal follow (T090), at `/projects/:id/follows/:sessionId`: the live
/// view while it runs, the summary once it ended.
///
/// With no [sessionId] (`follows/pending`) it is the live view of a follow
/// that has no position yet; leaving it then drops the follow. Leaving a
/// saved follow does not stop it: the `FocalFollowRecorder` goes on, and
/// Follow on project home or the active visit comes back here.
///
/// Everything comes from Drift and the recorder, so it works offline.
class FocalFollowScreen extends ConsumerStatefulWidget {
  const FocalFollowScreen({super.key, required this.projectId, this.sessionId});
  final String projectId;

  /// Null while the follow waits for its first position.
  final String? sessionId;

  @override
  ConsumerState<FocalFollowScreen> createState() => _FocalFollowScreenState();
}

class _FocalFollowScreenState extends ConsumerState<FocalFollowScreen> {
  /// Used when the project protocol is not on the phone: the server's default
  /// `gps_accuracy_warning_m`.
  static const _defaultWarningM = 25.0;

  /// Kept for [dispose], where `ref` may no longer be used.
  late final FocalFollowRecorder _recorder;

  Timer? _clock;

  /// True while Stop or Delete runs, so it is not pressed twice.
  bool _busy = false;

  /// Where the live map last was. The map is built anew when a pending follow
  /// is saved, and this keeps the observer's view.
  MapCamera? _camera;

  @override
  void initState() {
    super.initState();
    _recorder = ref.read(focalFollowRecorderProvider.notifier);
    // Makes the time tick.
    _clock = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _clock?.cancel();
    // Does nothing once the follow is saved.
    if (widget.sessionId == null) _recorder.cancelPending();
    super.dispose();
  }

  void _showMessage(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(text), duration: const Duration(seconds: 2)),
      );
  }

  /// Runs a recorder or repository call and shows why when it is refused.
  /// True when it went through.
  Future<bool> _try(Future<void> Function() action) async {
    try {
      await action();
      return true;
    } on StateError catch (error) {
      _showMessage(error.message);
    } catch (error) {
      _showMessage('Could not save: $error');
    }
    return false;
  }

  /// "Log event": takes the time and place first, then asks which event.
  Future<void> _logEvent(
    FocalFollowSession session, {
    required bool resting,
  }) async {
    FollowMoment? taken;
    await _try(() async => taken = await _recorder.moment());
    final moment = taken;
    if (moment == null || !mounted) return;
    final type = await FollowEventSheet.show(context, resting: resting);
    if (type == null || !mounted) return;
    switch (type) {
      case restingEvent:
        await _toggleRest(moment);
      case ovipositionEvent:
        await _recordOviposition(session, moment);
      case lostSightEvent:
        await _loseSight(moment);
      default:
        await _try(() async {
          await _recorder.recordEvent(type, moment);
          _showMessage('${followEventName(type)} recorded');
        });
    }
  }

  /// Starts or ends a rest, at [moment] or now.
  Future<void> _toggleRest([FollowMoment? moment]) async {
    await _try(() async {
      final started = await _recorder.toggleRest(
        moment ?? await _recorder.moment(),
      );
      _showMessage(started ? 'Resting started' : 'Resting ended');
    });
  }

  /// Takes back the latest event or tap.
  Future<void> _undo() async {
    await _try(() async {
      final undone = await _recorder.undo();
      _showMessage(undone ?? 'Nothing to undo');
    });
  }

  /// Offers the plant the eggs were laid on. Closing the sheet records the
  /// event without one.
  Future<void> _recordOviposition(
    FocalFollowSession session,
    FollowMoment moment,
  ) async {
    await _try(() async {
      // A new plant record joins the visit only while the visit runs.
      final visitId = session.surveyVisitId;
      final visit = visitId == null
          ? null
          : ref.read(visitProvider(visitId)).value;
      final plantId = await PlantLinkSheet.show(
        context,
        role: PlantLinkRole.host,
        projectId: session.projectId,
        visitId: visit?.status == 'in_progress' ? visitId : null,
        selectedId: null,
      );
      await _recorder.recordEvent(
        ovipositionEvent,
        moment,
        plantResourceId: plantId,
      );
      _showMessage('Oviposition recorded');
    });
  }

  /// "Lost sight" ends the follow, so it asks first.
  Future<void> _loseSight(FollowMoment moment) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Lost sight of the butterfly?'),
        content: const Text('This ends the follow.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep following'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            style: FilledButton.styleFrom(minimumSize: const Size(0, 40)),
            child: const Text('Lost sight'),
          ),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    await _stop(lostAt: moment);
  }

  /// Ends the follow. With [lostAt] the butterfly was lost from sight then.
  Future<void> _stop({FollowMoment? lostAt}) async {
    setState(() => _busy = true);
    await _try(() => _recorder.stop(lostSight: lostAt != null, lostAt: lostAt));
    if (mounted) setState(() => _busy = false);
  }

  /// Deletes an ended follow with its observation, after asking.
  Future<void> _delete(String sessionId) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete this follow?'),
        content: const Text(
          'Its observation, positions and events are deleted with it.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            style: FilledButton.styleFrom(minimumSize: const Size(0, 40)),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    setState(() => _busy = true);
    // Taken now: once the follow is gone this screen no longer shows it.
    final messenger = ScaffoldMessenger.of(context);
    final repository = ref.read(focalFollowRepositoryProvider);
    if (await _try(() => repository.delete(sessionId))) {
      messenger.showSnackBar(const SnackBar(content: Text('Follow deleted')));
      if (mounted) _leave();
    }
    if (mounted) setState(() => _busy = false);
  }

  /// Back to where the follow was opened from, else to project home.
  void _leave() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/projects/${widget.projectId}');
    }
  }

  @override
  Widget build(BuildContext context) {
    final sessionId = widget.sessionId;
    if (sessionId == null) return _pendingView();

    final session = ref.watch(followProvider(sessionId));
    if (!session.hasValue) {
      return Scaffold(
        appBar: AppBar(),
        body: Center(
          child: session.hasError
              ? Text('${session.error}')
              : const CircularProgressIndicator(),
        ),
      );
    }
    final follow = session.value;
    if (follow == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Focal follow')),
        body: const Center(child: Text('This follow is not on this phone.')),
      );
    }
    return follow.endedAt == null ? _liveView(follow) : _summaryView(follow);
  }

  /// The species and the observer's label, for the app bar.
  String _title(String taxonId, String label) {
    final taxon = ref.watch(taxaByIdsProvider(taxonId)).value?.firstOrNull;
    final name = taxon == null ? 'Focal follow' : taxonTitle(taxon);
    return label.trim().isEmpty ? name : '$name · ${label.trim()}';
  }

  Widget _pendingView() {
    final recorder = ref.watch(focalFollowRecorderProvider);
    // The first position saved the follow: show it under its own address.
    // Checked on every build and not with a listener, because a quick first
    // fix can arrive before this screen is built.
    final savedId = recorder.sessionId;
    if (savedId != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.sessionId == null) {
          context.replace('/projects/${widget.projectId}/follows/$savedId');
        }
      });
    }
    final pending = recorder.pending;
    if (pending == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Focal follow')),
        body: Center(
          child: recorder.sessionId == null
              ? const Text('No follow is being set up.')
              : const CircularProgressIndicator(),
        ),
      );
    }
    final hint = recorder.mode == observerGps
        ? 'Waiting for GPS…'
        : 'Tap the map where the butterfly is';
    return _followScaffold(
      title: _title(pending.taxonId, pending.individualLabel),
      recorder: recorder,
      points: const [],
      events: const [],
      time: Duration.zero,
      hint: hint,
      session: null,
    );
  }

  Widget _liveView(FocalFollowSession session) {
    final recorder = ref.watch(focalFollowRecorderProvider);
    // Watched so Oviposit knows whether the visit still runs.
    final visitId = session.surveyVisitId;
    if (visitId != null) ref.watch(visitProvider(visitId));
    // The recorder picks a follow up a moment after the database has it.
    if (recorder.sessionId != session.id) {
      final userId = ref.watch(authControllerProvider).profile?.id;
      return Scaffold(
        appBar: AppBar(title: const Text('Focal follow')),
        body: Center(
          child:
              session.createdById == userId &&
                  ref
                      .read(focalFollowRepositoryProvider)
                      .startedHere(session.id)
              ? const CircularProgressIndicator()
              : const Text('This follow is being recorded on another phone.'),
        ),
      );
    }
    return _followScaffold(
      title: _title(session.taxonId, session.individualLabel),
      recorder: recorder,
      points: ref.watch(followPointsProvider(session.id)).value ?? [],
      events: ref.watch(followEventsProvider(session.id)).value ?? [],
      time: followDuration(session, DateTime.now().toUtc()),
      hint: null,
      session: session,
    );
  }

  /// The live view, pending or saved: a slim status bar, the map with the
  /// mode on it, and Log event, Undo and Stop below. [session] is null while
  /// pending, which disables all three.
  Widget _followScaffold({
    required String title,
    required FocalFollowState recorder,
    required List<FocalFollowPoint> points,
    required List<TrajectoryEvent> events,
    required Duration time,
    required String? hint,
    required FocalFollowSession? session,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final warningM =
        ref
            .watch(projectProtocolProvider(widget.projectId))
            .value
            ?.gpsAccuracyWarningM ??
        _defaultWarningM;
    // The stored positions and the ones still in the recorder's buffer.
    final stored = points.isEmpty ? 0 : points.last.sequenceNumber;
    final all = [
      ...points,
      for (final p in recorder.unsaved)
        if (p.sequenceNumber > stored)
          FocalFollowPoint(
            id: 'unsaved-${p.sequenceNumber}',
            sessionId: session?.id ?? '',
            recordedAt: p.recordedAt,
            lat: p.lat,
            lon: p.lon,
            accuracyM: p.accuracyM,
            method: p.method,
            sequenceNumber: p.sequenceNumber,
            createdAt: p.recordedAt,
            syncStatus: SyncStatus.pending,
          ),
    ];
    final position = recorder.lastPosition;
    final problem = recorder.problem;
    final resting = events.any(
      (e) => e.eventType == restingEvent && e.endedAt == null && !e.derived,
    );
    // The first position stays: the observation was made there.
    final canUndo =
        events.any((e) => !e.derived) ||
        all.any((p) => p.method == manualEstimate && p.sequenceNumber > 1);

    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            FollowStatusBar(
              time: time,
              lengthM: followLengthM(all, warningM),
              positions: all.length,
              accuracyM: position?.accuracy,
            ),
            if (recorder.visitPaused)
              Material(
                color: scheme.errorContainer,
                child: ListTile(
                  dense: true,
                  leading: Icon(
                    Icons.pause_circle_outline,
                    color: scheme.onErrorContainer,
                  ),
                  title: Text(
                    'The visit is paused. Resume it to record GPS positions.',
                    style: TextStyle(color: scheme.onErrorContainer),
                  ),
                ),
              ),
            if (problem != null)
              Material(
                color: scheme.errorContainer,
                child: ListTile(
                  dense: true,
                  leading: Icon(Icons.gps_off, color: scheme.onErrorContainer),
                  title: Text(
                    problem,
                    style: TextStyle(color: scheme.onErrorContainer),
                  ),
                  trailing: TextButton(
                    onPressed: () => _try(_recorder.retry),
                    child: const Text('Try again'),
                  ),
                ),
              ),
            if (recorder.saveProblem != null)
              Text(
                recorder.saveProblem!,
                style: TextStyle(color: scheme.error),
              ),
            Expanded(
              // A key, so the map (and its camera) stays when a banner above
              // it comes or goes.
              key: const ValueKey('follow-map'),
              child: Stack(
                fit: StackFit.expand,
                // The map first, so it stays when the things on it change.
                children: [
                  FollowMap(
                    projectId: widget.projectId,
                    camera: _camera,
                    onCameraChanged: (camera) => _camera = camera,
                    path: followPathPoints(all, warningM),
                    taps: [
                      for (final p in all)
                        if (p.method == manualEstimate) LatLng(p.lat, p.lon),
                    ],
                    events: events,
                    onTap: (place) => _try(() => _recorder.addTap(place)),
                    position: position == null
                        ? null
                        : LatLng(position.latitude, position.longitude),
                    accuracyM: position?.accuracy,
                  ),
                  Positioned(
                    top: 8,
                    left: 8,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        FollowModeMenu(
                          mode: recorder.mode,
                          onChanged: (mode) =>
                              _try(() => _recorder.setMode(mode)),
                        ),
                        // A running rest is shown, and ends with one tap.
                        if (resting)
                          ActionChip(
                            avatar: const Icon(Icons.stop_circle_outlined),
                            label: const Text('Resting · End'),
                            onPressed: _busy ? null : _toggleRest,
                          ),
                      ],
                    ),
                  ),
                  if (hint != null)
                    Positioned(
                      top: 64,
                      left: 16,
                      right: 16,
                      // Taps go through to the map.
                      child: IgnorePointer(
                        child: Card(
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Text(
                              hint,
                              textAlign: TextAlign.center,
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(8),
              child: Column(
                children: [
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: session == null || _busy
                          ? null
                          : () => _logEvent(session, resting: resting),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 60),
                        textStyle: Theme.of(context).textTheme.titleMedium,
                      ),
                      icon: const Icon(Icons.add),
                      label: const Text('Log event'),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: session == null || _busy || !canUndo
                              ? null
                              : _undo,
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 48),
                          ),
                          icon: const Icon(Icons.undo),
                          label: const Text('Undo'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: session == null || _busy ? null : _stop,
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 48),
                          ),
                          icon: const Icon(Icons.stop),
                          label: const Text('Stop'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _summaryView(FocalFollowSession session) {
    final points = ref.watch(followPointsProvider(session.id)).value ?? [];
    final events = ref.watch(followEventsProvider(session.id)).value ?? [];
    final warningM =
        ref
            .watch(projectProtocolProvider(session.projectId))
            .value
            ?.gpsAccuracyWarningM ??
        _defaultWarningM;
    // Only the user's own follow can be deleted, and not once its visit is
    // locked or its project closed.
    final userId = ref.watch(authControllerProvider).profile?.id;
    final visitId = session.surveyVisitId;
    final visit = visitId == null
        ? null
        : ref.watch(visitProvider(visitId)).value;
    final canDelete =
        session.createdById == userId &&
        !(visit != null && visitIsLocked(visit.status)) &&
        !ref.watch(projectClosedProvider(session.projectId));

    return Scaffold(
      appBar: AppBar(
        title: Text(_title(session.taxonId, session.individualLabel)),
      ),
      body: FollowSummary(
        session: session,
        points: points,
        events: events,
        warningM: warningM,
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Row(
            children: [
              if (canDelete) ...[
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _busy ? null : () => _delete(session.id),
                    icon: const Icon(Icons.delete_outline),
                    label: const Text('Delete follow'),
                  ),
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: FilledButton(
                  onPressed: _leave,
                  child: const Text('Done'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
