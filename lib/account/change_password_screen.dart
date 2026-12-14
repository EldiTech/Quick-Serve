import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../auth/validators.dart';
import '../theme/brand.dart';
import '../widgets/account_form_parts.dart';
import 'account.dart';

/// Change password: the current one first (so a borrowed phone can't lock
/// the owner out), then the new one with its strength bar. Closes with
/// `true` once changed.
class ChangePasswordScreen extends StatefulWidget {
  const ChangePasswordScreen({super.key});

  @override
  State<ChangePasswordScreen> createState() => _ChangePasswordScreenState();
}

class _ChangePasswordScreenState extends State<ChangePasswordScreen> {
  final _formKey = GlobalKey<FormState>();
  final _current = TextEditingController();
  final _next = TextEditingController();
  var _busy = false;
  String? _notice;
  final _errors = <AccountField, String>{};

  @override
  void dispose() {
    _current.dispose();
    _next.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() {
      _notice = null;
      _errors.clear();
    });
    if (!_formKey.currentState!.validate()) return;
    final repo = AccountScope.repositoryOf(context);
    setState(() => _busy = true);
    try {
      await repo.changePassword(current: _current.text, next: _next.text);
      TextInput.finishAutofillContext();
      if (mounted) Navigator.of(context).pop(true);
    } on AccountException catch (e) {
      if (!mounted) return;
      setState(() {
        if (e.field == null) {
          _notice = e.message;
        } else {
          _errors[e.field!] = e.message;
        }
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return AccountPage(
      children: [
        Text(
          'Change password',
          style: text.headlineMedium?.copyWith(color: Brand.navy),
        ),
        const SizedBox(height: 6),
        Text(
          'Enter the password you use now, then choose a new one.',
          style: text.bodyLarge?.copyWith(color: Brand.slate),
        ),
        const SizedBox(height: 24),
        Form(
          key: _formKey,
          child: AutofillGroup(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                PasswordField(
                  controller: _current,
                  label: 'Current password',
                  textInputAction: TextInputAction.next,
                  errorText: _errors[AccountField.currentPassword],
                  validator: (v) => (v == null || v.isEmpty)
                      ? 'Enter your current password'
                      : null,
                ),
                const SizedBox(height: 14),
                PasswordField(
                  controller: _next,
                  label: 'New password',
                  newPassword: true,
                  showStrength: true,
                  errorText: _errors[AccountField.password],
                  validator: validateNewPassword,
                  onSubmitted: (_) => _submit(),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 24),
        FormNotice(message: _notice),
        BusyButton(label: 'Update password', busy: _busy, onPressed: _submit),
      ],
    );
  }
}
