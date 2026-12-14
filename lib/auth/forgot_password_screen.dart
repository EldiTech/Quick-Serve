import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../account/account.dart';
import '../theme/brand.dart';
import '../theme/transitions.dart';
import '../widgets/account_form_parts.dart';
import 'validators.dart';

/// Forgot password: asks for the email, sends a reset link, then says
/// where it went, with a short wait before it can be sent again.
class ForgotPasswordScreen extends StatefulWidget {
  const ForgotPasswordScreen({super.key, this.initialEmail = ''});

  final String initialEmail;

  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  static const _resendWait = 30;

  final _formKey = GlobalKey<FormState>();
  late final _email = TextEditingController(text: widget.initialEmail);
  var _busy = false;
  String? _notice;
  String? _emailError;

  /// Where the last link went; null until one is sent.
  String? _sentTo;
  var _secondsToResend = 0;
  Timer? _countdown;

  @override
  void dispose() {
    _countdown?.cancel();
    _email.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    setState(() {
      _notice = null;
      _emailError = null;
    });
    if (_sentTo == null && !_formKey.currentState!.validate()) return;
    final email = _sentTo ?? _email.text.trim();
    final repo = AccountScope.repositoryOf(context);
    setState(() => _busy = true);
    try {
      await repo.sendPasswordReset(email);
      if (!mounted) return;
      setState(() {
        _sentTo = email;
        _secondsToResend = _resendWait;
      });
      _countdown?.cancel();
      _countdown = Timer.periodic(const Duration(seconds: 1), (timer) {
        if (!mounted) return timer.cancel();
        setState(() => _secondsToResend--);
        if (_secondsToResend <= 0) timer.cancel();
      });
    } on AccountException catch (e) {
      if (!mounted) return;
      setState(() {
        if (e.field == AccountField.email && _sentTo == null) {
          _emailError = e.message;
        } else {
          _notice = e.message;
        }
      });
      if (_sentTo != null) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AccountPage(
      children: [
        AnimatedSwitcher(
          duration: brandDuration(context, BrandMotion.tab),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          child: _sentTo == null ? _form(context) : _sent(context, _sentTo!),
        ),
      ],
    );
  }

  Widget _form(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Form(
      key: _formKey,
      child: Column(
        key: const ValueKey('form'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Reset your password',
            style: text.headlineMedium?.copyWith(color: Brand.navy),
          ),
          const SizedBox(height: 6),
          Text(
            "Enter the email you use for QuickServe and we'll send you a link "
            'to choose a new password.',
            style: text.bodyLarge?.copyWith(color: Brand.slate),
          ),
          const SizedBox(height: 24),
          TextFormField(
            controller: _email,
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.send,
            autocorrect: false,
            autofillHints: const [AutofillHints.email],
            onFieldSubmitted: (_) => _send(),
            decoration: InputDecoration(
              labelText: 'Email',
              prefixIcon: const Icon(Icons.mail_outline_rounded),
              errorText: _emailError,
            ),
            validator: validateEmail,
          ),
          const SizedBox(height: 24),
          FormNotice(message: _notice),
          BusyButton(label: 'Send link', busy: _busy, onPressed: _send),
        ],
      ),
    );
  }

  Widget _sent(BuildContext context, String email) {
    final text = Theme.of(context).textTheme;
    final wait = _secondsToResend;
    return Column(
      key: const ValueKey('sent'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Align(
          alignment: Alignment.centerLeft,
          child: Icon(
            Icons.mark_email_read_outlined,
            size: 56,
            color: Brand.royal,
          ),
        ),
        const SizedBox(height: 16),
        Text(
          'Check your email',
          style: text.headlineMedium?.copyWith(color: Brand.navy),
        ),
        const SizedBox(height: 6),
        Text.rich(
          TextSpan(
            children: [
              const TextSpan(text: "If there's a QuickServe account for "),
              TextSpan(
                text: email,
                style: const TextStyle(
                  color: Brand.ink,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const TextSpan(
                text:
                    ', a link to reset its password is on its way. '
                    'It can take a minute to arrive; check your spam folder too.',
              ),
            ],
          ),
          style: text.bodyLarge?.copyWith(color: Brand.slate),
        ),
        const SizedBox(height: 28),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Back to log in'),
        ),
        const SizedBox(height: 8),
        Center(
          child: TextButton(
            onPressed: wait > 0 || _busy ? null : _send,
            child: Text(wait > 0 ? 'Send again in ${wait}s' : 'Send again'),
          ),
        ),
      ],
    );
  }
}
