import 'package:material_ui/material_ui.dart';

import '../theme/brand.dart';
import '../widgets/account_form_parts.dart';
import 'account.dart';

/// Bottom sheet that edits one detail. Closes with `true` once saved; on a
/// failure it stays open and says why.
class EditDetailSheet extends StatefulWidget {
  const EditDetailSheet({
    super.key,
    required this.title,
    required this.label,
    required this.initial,
    required this.icon,
    required this.validator,
    required this.save,
    this.hint,
    this.keyboardType = TextInputType.text,
    this.capitalization = TextCapitalization.none,
    this.autofillHints,
  });

  final String title;
  final String label;
  final String initial;
  final IconData icon;
  final FormFieldValidator<String> validator;
  final Future<void> Function(String value) save;
  final String? hint;
  final TextInputType keyboardType;
  final TextCapitalization capitalization;
  final Iterable<String>? autofillHints;

  @override
  State<EditDetailSheet> createState() => _EditDetailSheetState();
}

class _EditDetailSheetState extends State<EditDetailSheet> {
  final _formKey = GlobalKey<FormState>();
  late final _value = TextEditingController(text: widget.initial);
  var _busy = false;
  String? _error;

  @override
  void dispose() {
    _value.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _error = null);
    if (!_formKey.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      await widget.save(_value.text.trim());
      if (mounted) Navigator.of(context).pop(true);
    } on AccountException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(24, 0, 24, 24 + keyboard),
      child: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.title,
              style: Brand.text(22, weight: 900, color: Brand.navy),
            ),
            const SizedBox(height: 18),
            TextFormField(
              controller: _value,
              autofocus: true,
              keyboardType: widget.keyboardType,
              textCapitalization: widget.capitalization,
              textInputAction: TextInputAction.done,
              autofillHints: widget.autofillHints,
              onFieldSubmitted: (_) => _save(),
              validator: widget.validator,
              decoration: InputDecoration(
                labelText: widget.label,
                hintText: widget.hint,
                prefixIcon: Icon(widget.icon),
                errorText: _error,
                errorMaxLines: 2,
              ),
            ),
            const SizedBox(height: 20),
            BusyButton(label: 'Save', busy: _busy, onPressed: _save),
          ],
        ),
      ),
    );
  }
}

/// Asks for the password before deleting the account for good. Closes with
/// `true` once it is gone.
class DeleteAccountDialog extends StatefulWidget {
  const DeleteAccountDialog({super.key});

  @override
  State<DeleteAccountDialog> createState() => _DeleteAccountDialogState();
}

class _DeleteAccountDialogState extends State<DeleteAccountDialog> {
  final _password = TextEditingController();
  var _busy = false;
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _delete() async {
    if (_password.text.isEmpty) {
      setState(() => _error = 'Enter your password to confirm');
      return;
    }
    final repo = AccountScope.repositoryOf(context);
    setState(() {
      _error = null;
      _busy = true;
    });
    try {
      await repo.deleteAccount(password: _password.text);
      if (mounted) Navigator.of(context).pop(true);
    } on AccountException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Delete your account?'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'This permanently deletes your QuickServe account and the details '
              "saved with it. You can't undo this.",
              style: Brand.text(
                16,
                weight: 600,
                color: Brand.slate,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 18),
            PasswordField(
              controller: _password,
              errorText: _error,
              onSubmitted: (_) => _delete(),
            ),
          ],
        ),
      ),
      actionsPadding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        BusyButton(
          label: 'Delete',
          busy: _busy,
          destructive: true,
          onPressed: _delete,
        ),
      ],
    );
  }
}
