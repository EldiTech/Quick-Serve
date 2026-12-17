import 'package:material_ui/material_ui.dart';

import '../theme/brand.dart';
import 'account.dart';

/// Orders need a confirmed email. Checks again first, in case the link was
/// just opened; if the signed-in person still hasn't confirmed it, says so
/// ("Confirm your email to order", with Resend link) and answers false.
/// [then] ends the message: what to do once it is confirmed. Answers false
/// for a guest too, without a word: asking them to log in is the caller's.
Future<bool> checkEmailConfirmed(
  BuildContext context, {
  required String then,
}) async {
  final accounts = AccountScope.repositoryOf(context);
  await accounts.refresh();
  if (!context.mounted) return false;
  final user = accounts.currentUser;
  if (user == null) return false;
  if (user.emailVerified) return true;
  final resend = await showDialog<bool>(
    context: context,
    builder: (_) => ConfirmEmailDialog(email: user.email, then: then),
  );
  if (resend != true || !context.mounted) return false;
  final messenger = ScaffoldMessenger.of(context);
  String said;
  try {
    await accounts.sendEmailVerification();
    said = 'Link sent to ${user.email}.';
  } on AccountException catch (e) {
    said = e.message;
  }
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(said)));
  return false;
}

/// "Confirm your email to order": where the link went, and [then]. Pops
/// true for Resend link.
class ConfirmEmailDialog extends StatelessWidget {
  const ConfirmEmailDialog({
    super.key,
    required this.email,
    required this.then,
  });

  final String email;
  final String then;

  @override
  Widget build(BuildContext context) => AlertDialog(
    icon: const Icon(
      Icons.mark_email_unread_rounded,
      color: Brand.royal,
      size: 36,
    ),
    title: const Text('Confirm your email to order'),
    content: Text(
      'Stores take orders only from confirmed accounts. Open the link we '
      'sent to $email. $then',
      textAlign: TextAlign.center,
      style: Brand.text(16, weight: 600, color: Brand.slate, height: 1.4),
    ),
    actionsPadding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(true),
        child: const Text('Resend link'),
      ),
      FilledButton(
        onPressed: () => Navigator.of(context).pop(false),
        child: const Text('OK'),
      ),
    ],
  );
}
