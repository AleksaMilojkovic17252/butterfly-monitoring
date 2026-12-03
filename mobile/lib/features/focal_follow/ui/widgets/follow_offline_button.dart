import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mobile/features/map/domain/offline_tiles.dart';

/// Switches the offline basemap off and on over a follow map (T090): the same
/// button and the same setting (`offlineTilesProvider`) as on the transect
/// maps. Show it only when this phone has the project's MBTiles file.
class FollowOfflineButton extends ConsumerWidget {
  const FollowOfflineButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final showOffline = ref.watch(offlineTilesProvider);
    return IconButton.filledTonal(
      // Kept for TalkBack, which reads the tooltip as the label.
      tooltip: 'Offline tiles',
      isSelected: showOffline,
      icon: const Icon(Icons.layers_outlined),
      selectedIcon: const Icon(Icons.layers),
      onPressed: () => ref.read(offlineTilesProvider.notifier).toggle(),
    );
  }
}
