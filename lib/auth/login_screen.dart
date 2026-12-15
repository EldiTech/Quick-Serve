import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../about/about_page.dart';
import '../account/account.dart';
import '../theme/brand.dart';
import '../widgets/account_form_parts.dart';
import '../widgets/page_parts.dart';
import 'forgot_password_screen.dart';
import 'sign_up_screen.dart';
import 'validators.dart';

/// Log In tab, for guests. Logging in turns this tab into the Profile.
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  var _busy = false;
  String? _notice;
  String? _emailError;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() {
      _notice = null;
      _emailError = null;
    });
    if (!_formKey.currentState!.validate()) return;
    final repo = AccountScope.repositoryOf(context);
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      await repo.logIn(email: _email.text.trim(), password: _password.text);
      // Lets the phone's password manager offer to save the login.
      TextInput.finishAutofillContext();
      final name = repo.currentUser?.firstName ?? '';
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              name.isEmpty ? 'Welcome back!' : 'Welcome back, $name!',
            ),
          ),
        );
    } on AccountException catch (e) {
      if (!mounted) return;
      setState(() {
        if (e.field == AccountField.email) {
          _emailError = e.message;
        } else {
          _notice = e.message;
        }
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _open(Widget page) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

  /// Sign-up comes back with an email when the account was made but could
  /// not be signed in to; it is filled in here, ready to log in.
  void _openSignUp() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SignUpScreen(initialEmail: _email.text.trim()),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      bottom: false,
      child: LayoutBuilder(
        builder: (context, box) => SingleChildScrollView(
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: box.maxHeight),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(24, 16, 24, 40),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: Image.asset(
                          Brand.logoAsset,
                          width: 168,
                          height: 105,
                          semanticLabel: 'QuickServe',
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'Log in',
                        textAlign: TextAlign.center,
                        style: Brand.text(
                          36,
                          weight: 900,
                          color: Brand.navy,
                          height: 1.15,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Order ahead and follow your orders live.',
                        textAlign: TextAlign.center,
                        style: Brand.text(
                          17,
                          weight: 500,
                          color: Brand.slate,
                          height: 1.3,
                        ),
                      ),
                      const SizedBox(height: 24),
                      SoftCard(
                        padding: const EdgeInsets.all(20),
                        child: Form(
                          key: _formKey,
                          child: AutofillGroup(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                TextFormField(
                                  controller: _email,
                                  keyboardType: TextInputType.emailAddress,
                                  textInputAction: TextInputAction.next,
                                  autocorrect: false,
                                  autofillHints: const [AutofillHints.email],
                                  onChanged: (_) {
                                    if (_emailError != null) {
                                      setState(() => _emailError = null);
                                    }
                                  },
                                  decoration: InputDecoration(
                                    labelText: 'Email',
                                    prefixIcon: const Icon(
                                      Icons.mail_outline_rounded,
                                    ),
                                    errorText: _emailError,
                                  ),
                                  validator: validateEmail,
                                ),
                                const SizedBox(height: 14),
                                PasswordField(
                                  controller: _password,
                                  onSubmitted: (_) => _submit(),
                                  validator: (v) => (v == null || v.isEmpty)
                                      ? 'Enter your password'
                                      : null,
                                ),
                                Align(
                                  alignment: Alignment.centerRight,
                                  child: TextButton(
                                    style: TextButton.styleFrom(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 4,
                                        vertical: 10,
                                      ),
                                      minimumSize: const Size(0, 40),
                                      tapTargetSize:
                                          MaterialTapTargetSize.shrinkWrap,
                                    ),
                                    onPressed: () => _open(
                                      ForgotPasswordScreen(
                                        initialEmail: _email.text.trim(),
                                      ),
                                    ),
                                    child: const Text('Forgot password?'),
                                  ),
                                ),
                                const SizedBox(height: 8),
                                FormNotice(message: _notice),
                                BusyButton(
                                  label: 'Log in',
                                  busy: _busy,
                                  onPressed: _submit,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 18),
                      Wrap(
                        alignment: WrapAlignment.center,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 4,
                        children: [
                          Text(
                            'New here?',
                            style: Brand.text(
                              16,
                              weight: 600,
                              color: Brand.slate,
                            ),
                          ),
                          TextButton(
                            onPressed: _openSignUp,
                            child: const Text('Create an account'),
                          ),
                        ],
                      ),
                      TextButton(
                        onPressed: () => _open(const AboutPage()),
                        child: const Text('About QuickServe'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
