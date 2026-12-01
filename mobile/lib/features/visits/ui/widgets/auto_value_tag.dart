import 'package:flutter/material.dart';

/// Small label next to a weather value that Auto-fill put in (T085): "auto",
/// or "auto · estimate" for the cloud cover. It goes when the value is edited.
class AutoValueTag extends StatelessWidget {
  const AutoValueTag({super.key, required this.label});
  final String label;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: scheme.secondaryContainer,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall
            ?.copyWith(color: scheme.onSecondaryContainer),
      ),
    );
  }
}
