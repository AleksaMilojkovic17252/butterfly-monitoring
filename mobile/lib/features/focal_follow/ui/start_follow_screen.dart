import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mobile/features/auth/domain/auth_controller.dart';
import 'package:mobile/features/auth/domain/auth_state.dart';
import 'package:mobile/features/focal_follow/domain/focal_follow_recorder.dart';
import 'package:mobile/features/focal_follow/domain/follow_stats.dart';
import 'package:mobile/features/focal_follow/ui/widgets/follow_mode_chips.dart';
import 'package:mobile/features/observations/ui/widgets/taxon_picker.dart';
import 'package:mobile/features/projects/domain/project_closed.dart';
import 'package:mobile/features/visits/data/visit_repository.dart';
import 'package:mobile/features/visits/ui/tracking_permissions.dart';

/// Sets up a focal follow (T090), at `/projects/:id/follows/new?visit=`: the
/// species, an optional label and how positions are taken. Start saves
/// nothing yet; the first position does.
///
/// A screen of its own and not a sheet, because the species picker needs the
/// height.
class StartFollowScreen extends ConsumerStatefulWidget {
  const StartFollowScreen({super.key, required this.projectId, this.visitId});
  final String projectId;

  /// The visit the follow belongs to, or null off a visit.
  final String? visitId;

  @override
  ConsumerState<StartFollowScreen> createState() => _StartFollowScreenState();
}

class _StartFollowScreenState extends ConsumerState<StartFollowScreen> {
  final _label = TextEditingController();
  String? _taxonId;

  /// Tap by default: phone GPS is coarse for a butterfly (outline §9.3).
  String _mode = manualEstimate;
  bool _starting = false;

  @override
  void dispose() {
    _label.dispose();
    super.dispose();
  }

  Future<void> _start(String userId) async {
    final taxonId = _taxonId;
    if (taxonId == null) return;
    setState(() => _starting = true);
    final recorder = ref.read(focalFollowRecorderProvider.notifier);
    final visitId = widget.visitId;
    final visit = visitId == null
        ? null
        : ref.read(visitProvider(visitId)).value;
    try {
      // Permissions first: Android 14 starts a location service only while
      // the app is in front, not under a system dialog.
      await prepareTracking(context, ref);
      if (!mounted) return;
      await recorder.begin(
        PendingFollow(
          projectId: widget.projectId,
          visit: visit,
          taxonId: taxonId,
          individualLabel: _label.text,
          userId: userId,
        ),
        _mode,
      );
    } on StateError catch (error) {
      if (!mounted) return;
      setState(() => _starting = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.message)));
      return;
    }
    if (!mounted) {
      // The screen was left while starting.
      await recorder.cancelPending();
      return;
    }
    context.replace('/projects/${widget.projectId}/follows/pending');
  }

  @override
  Widget build(BuildContext context) {
    final userId = ref.watch(authControllerProvider).profile?.id;
    final visitId = widget.visitId;
    // Watched so it is loaded by the time Start is pressed.
    final visit = visitId == null ? null : ref.watch(visitProvider(visitId));
    final visitReady = visitId == null || visit?.value != null;
    final closed = ref.watch(projectClosedProvider(widget.projectId));
    // A paused visit has no GPS fixes, so a GPS follow could not start.
    final paused = visit?.value?.pausedAt != null;
    final blocked = closed
        ? projectClosedMessage
        : ref.watch(followBlockedProvider(visitId)) ??
              (paused && _mode == observerGps
                  ? 'The visit is paused. Resume it, or use Tap.'
                  : null);
    final canStart =
        !_starting &&
        blocked == null &&
        visitReady &&
        userId != null &&
        _taxonId != null;

    return Scaffold(
      appBar: AppBar(title: const Text('Focal follow')),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            const SizedBox(height: 8),
            Expanded(
              child: TaxonPicker(
                projectId: widget.projectId,
                selectedId: _taxonId,
                onSelected: (taxon) => setState(() => _taxonId = taxon.id),
              ),
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: Column(
                children: [
                  TextField(
                    controller: _label,
                    maxLength: 50,
                    decoration: const InputDecoration(
                      labelText: 'Label',
                      counterText: '',
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 8),
                  FollowModeChips(
                    mode: _mode,
                    onChanged: (mode) => setState(() => _mode = mode),
                  ),
                  if (blocked != null)
                    Text(
                      blocked,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: canStart ? () => _start(userId) : null,
                      icon: const Icon(Icons.play_arrow),
                      label: const Text('Start'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
