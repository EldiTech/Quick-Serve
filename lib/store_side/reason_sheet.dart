import 'package:material_ui/material_ui.dart';

import '../order/order_record.dart';
import '../theme/brand.dart';

/// Said under the reason when it is empty or too long.
const reasonErrorMessage = 'Give a reason (up to 120 characters)';

/// Asks the store why, in a sheet: [title], any [quickPicks] (a tap fills
/// in the reason), a typed reason of 1–120 characters, and Send. Gives the
/// reason, trimmed; null when the sheet is closed.
Future<String?> askReason(
  BuildContext context, {
  required String title,
  List<String> quickPicks = const [],
}) => showModalBottomSheet<String>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (_) => _ReasonSheet(title: title, quickPicks: quickPicks),
);

class _ReasonSheet extends StatefulWidget {
  const _ReasonSheet({required this.title, required this.quickPicks});

  final String title;
  final List<String> quickPicks;

  @override
  State<_ReasonSheet> createState() => _ReasonSheetState();
}

class _ReasonSheetState extends State<_ReasonSheet> {
  final _reason = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  void _pick(String pick) {
    _reason.value = TextEditingValue(
      text: pick,
      selection: TextSelection.collapsed(offset: pick.length),
    );
    setState(() => _error = null);
  }

  void _send() {
    final reason = _reason.text.trim();
    if (reason.isEmpty || reason.characters.length > maxReasonLength) {
      setState(() => _error = reasonErrorMessage);
      return;
    }
    Navigator.of(context).pop(reason);
  }

  @override
  Widget build(BuildContext context) {
    final typed = _reason.text.trim();
    return Padding(
      // Above the keyboard.
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.title,
              style: Brand.text(22, weight: 900, color: Brand.navy),
            ),
            if (widget.quickPicks.isNotEmpty) ...[
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final pick in widget.quickPicks)
                    ChoiceChip(
                      label: Text(pick),
                      selected: typed == pick,
                      onSelected: (_) => _pick(pick),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 16),
            TextField(
              controller: _reason,
              maxLength: maxReasonLength,
              textCapitalization: TextCapitalization.sentences,
              textInputAction: TextInputAction.send,
              decoration: InputDecoration(
                labelText: 'Reason',
                errorText: _error,
              ),
              // Also re-marks the quick pick that matches what's typed.
              onChanged: (_) => setState(() => _error = null),
              onSubmitted: (_) => _send(),
            ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: _send,
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(52),
                textStyle: Brand.text(16, weight: 900),
              ),
              child: const Text('Send'),
            ),
          ],
        ),
      ),
    );
  }
}
