import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../account/account.dart';
import '../account/member_ticket.dart';
import '../theme/brand.dart';
import '../widgets/account_form_parts.dart';
import 'validators.dart';
import 'welcome_screen.dart';

/// Create account. The whole form lives inside a member ticket. The account
/// is made at once and a link to confirm the email goes out; the welcome
/// screen then takes this page's place.
class SignUpScreen extends StatefulWidget {
  const SignUpScreen({super.key, this.initialEmail = ''});

  /// What was already typed on the log-in form, if anything.
  final String initialEmail;

  @override
  State<SignUpScreen> createState() => _SignUpScreenState();
}

class _SignUpScreenState extends State<SignUpScreen> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  late final _email = TextEditingController(text: widget.initialEmail);
  final _phone = TextEditingController();
  final _password = TextEditingController();
  var _busy = false;
  String? _notice;
  final _errors = <AccountField, String>{};

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _phone.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    setState(() {
      _notice = null;
      _errors.clear();
    });
    if (!_formKey.currentState!.validate()) return;
    final repo = AccountScope.repositoryOf(context);
    setState(() => _busy = true);
    try {
      await repo.signUp(
        name: _name.text.trim(),
        email: _email.text.trim(),
        phone: _phone.text.trim(),
        password: _password.text,
      );
      TextInput.finishAutofillContext();
      // Closed meanwhile (checkout takes the customer back once signed in):
      // the page under it is someone else's, so leave it be.
      if (!mounted || ModalRoute.of(context)?.isCurrent == false) return;
      final user = repo.currentUser;
      final navigator = Navigator.of(context);
      if (user == null) {
        navigator.pop();
      } else {
        navigator.pushReplacement(
          MaterialPageRoute<void>(builder: (_) => WelcomeScreen(user: user)),
        );
      }
      // Stays busy: the page is on its way out.
    } on AccountException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        if (e.field == null) {
          _notice = e.message;
        } else {
          _errors[e.field!] = e.message;
        }
      });
    } catch (e) {
      // Never leave the button spinning with no way out.
      debugPrint('Creating the account failed: $e');
      if (mounted) {
        setState(() {
          _busy = false;
          _notice = 'Something went wrong. Try again.';
        });
      }
    }
  }

  void _clearError(AccountField field) {
    if (_errors.containsKey(field)) setState(() => _errors.remove(field));
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return AccountPage(
      alignTop: true,
      children: [
        Hero(
          tag: MemberTicket.heroTag,
          flightShuttleBuilder: MemberTicket.flightShuttle,
          child: FormTicket(
            title: 'Create your account',
            subtitle: 'One account for every store.',
            child: Form(
              key: _formKey,
              child: AutofillGroup(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextFormField(
                      controller: _name,
                      textCapitalization: TextCapitalization.words,
                      textInputAction: TextInputAction.next,
                      autofillHints: const [AutofillHints.name],
                      onChanged: (_) => _clearError(AccountField.name),
                      decoration: InputDecoration(
                        labelText: 'Full name',
                        prefixIcon: const Icon(Icons.person_outline_rounded),
                        errorText: _errors[AccountField.name],
                      ),
                      validator: validateName,
                    ),
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: _email,
                      keyboardType: TextInputType.emailAddress,
                      textInputAction: TextInputAction.next,
                      autocorrect: false,
                      autofillHints: const [AutofillHints.email],
                      onChanged: (_) => _clearError(AccountField.email),
                      decoration: InputDecoration(
                        labelText: 'Email',
                        prefixIcon: const Icon(Icons.mail_outline_rounded),
                        errorText: _errors[AccountField.email],
                        errorMaxLines: 2,
                      ),
                      validator: validateEmail,
                    ),
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: _phone,
                      keyboardType: TextInputType.phone,
                      textInputAction: TextInputAction.next,
                      autofillHints: const [AutofillHints.telephoneNumber],
                      onChanged: (_) => _clearError(AccountField.phone),
                      decoration: InputDecoration(
                        labelText: 'Phone number',
                        hintText: '0917 123 4567',
                        prefixIcon: const Icon(Icons.phone_outlined),
                        errorText: _errors[AccountField.phone],
                        errorMaxLines: 2,
                      ),
                      validator: validateRequiredPhone,
                    ),
                    const SizedBox(height: 14),
                    PasswordField(
                      controller: _password,
                      newPassword: true,
                      showStrength: true,
                      onDark: true,
                      errorText: _errors[AccountField.password],
                      validator: validateNewPassword,
                      onSubmitted: (_) => _submit(),
                    ),
                    const SizedBox(height: 20),
                    FormNotice(message: _notice),
                    BusyButton(
                      label: 'Create account',
                      busy: _busy,
                      onDark: true,
                      onPressed: _submit,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 14),
        Text(
          "We'll email you a link to confirm your address.",
          textAlign: TextAlign.center,
          style: text.bodyMedium?.copyWith(color: Brand.slate),
        ),
        const SizedBox(height: 4),
        Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 4,
          children: [
            Text(
              'Already have an account?',
              style: text.bodyMedium?.copyWith(color: Brand.slate),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Log in'),
            ),
          ],
        ),
      ],
    );
  }
}
