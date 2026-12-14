import 'package:material_ui/material_ui.dart';

import '../widgets/page_parts.dart';

/// Asks before an order from [current] is dropped for a new one from
/// [next]. True means start the new one; false (or dismissing) keeps it.
Future<bool> confirmStartNew(
  BuildContext context, {
  required String current,
  required String next,
}) async {
  final start = await showDialog<bool>(
    context: context,
    builder: (dialog) => AlertDialog(
      title: const Text('Start a new order?'),
      content: Text(
        'You have an order from $current. Starting one from $next removes it.',
      ),
      actionsPadding: const EdgeInsets.fromLTRB(24, 8, 24, 20),
      actions: [
        StackedDialogActions(
          keep: TextButton(
            onPressed: () => Navigator.of(dialog).pop(false),
            child: Text('Keep $current order'),
          ),
          confirm: FilledButton(
            onPressed: () => Navigator.of(dialog).pop(true),
            child: const Text('Start new order'),
          ),
        ),
      ],
    ),
  );
  return start ?? false;
}
