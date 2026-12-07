import 'package:flutter/material.dart';

/// Asks before an ended follow is deleted from its summary (T090, T094). True
/// when the user said Delete.
Future<bool> confirmDeleteFollow(BuildContext context) async {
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
  return sure == true;
}
