import 'package:material_ui/material_ui.dart';

import '../auth/validators.dart';
import '../theme/brand.dart';
import '../theme/transitions.dart';
import 'paper_backdrop.dart';

/// The main button of a form. While [busy] it keeps its size and colour,
/// shows a spinner instead of its label and ignores taps, so a slow network
/// can't send the same request twice.
class BusyButton extends StatelessWidget {
  const BusyButton({
    super.key,
    required this.label,
    required this.busy,
    required this.onPressed,
    this.destructive = false,
    this.onDark = false,
  });

  final String label;
  final bool busy;
  final VoidCallback? onPressed;

  /// Red, for actions that can't be undone.
  final bool destructive;

  /// A white button, for use on a navy card.
  final bool onDark;

  @override
  Widget build(BuildContext context) {
    final fill = destructive ? Theme.of(context).colorScheme.error : Brand.navy;
    return FilledButton(
      onPressed: busy ? null : onPressed,
      style: FilledButton.styleFrom(
        backgroundColor: onDark ? Brand.paperLight : fill,
        foregroundColor: onDark ? Brand.navy : null,
        disabledBackgroundColor: busy
            ? (onDark ? Brand.paperLight : fill)
            : null,
        disabledForegroundColor: busy
            ? (onDark ? Brand.navy : Brand.paperLight)
            : null,
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Opacity(opacity: busy ? 0 : 1, child: Text(label)),
          if (busy)
            SizedBox.square(
              dimension: 20,
              child: CircularProgressIndicator(
                strokeWidth: 2.5,
                color: onDark ? Brand.navy : Brand.paperLight,
              ),
            ),
        ],
      ),
    );
  }
}

/// A problem with the whole form (not one field), shown just above its
/// button. Grows into place and is read out by screen readers.
class FormNotice extends StatelessWidget {
  const FormNotice({super.key, required this.message});

  /// Null shows nothing.
  final String? message;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final message = this.message;
    return AnimatedSize(
      duration: brandDuration(context, const Duration(milliseconds: 220)),
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: message == null
          ? const SizedBox(width: double.infinity)
          : Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Semantics(
                liveRegion: true,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: scheme.errorContainer,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 12, 16, 12),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.error_outline_rounded,
                          size: 22,
                          color: scheme.onErrorContainer,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            message,
                            style: Brand.text(
                              15,
                              weight: 700,
                              color: scheme.onErrorContainer,
                              height: 1.35,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
    );
  }
}

/// A password field with a show/hide eye. With [showStrength] it also
/// rates the password as it is typed, on a three-step bar in brand blues.
class PasswordField extends StatefulWidget {
  const PasswordField({
    super.key,
    required this.controller,
    this.label = 'Password',
    this.newPassword = false,
    this.showStrength = false,
    this.onDark = false,
    this.textInputAction = TextInputAction.done,
    this.validator,
    this.errorText,
    this.onSubmitted,
  });

  final TextEditingController controller;
  final String label;

  /// Tells password managers to offer a new, generated password.
  final bool newPassword;
  final bool showStrength;

  /// The strength bar is drawn for a navy background.
  final bool onDark;
  final TextInputAction textInputAction;
  final FormFieldValidator<String>? validator;

  /// A message from the server, shown like a validation error.
  final String? errorText;
  final ValueChanged<String>? onSubmitted;

  @override
  State<PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends State<PasswordField> {
  var _hidden = true;

  @override
  Widget build(BuildContext context) {
    final field = TextFormField(
      controller: widget.controller,
      obscureText: _hidden,
      enableSuggestions: false,
      autocorrect: false,
      textInputAction: widget.textInputAction,
      autofillHints: [
        widget.newPassword ? AutofillHints.newPassword : AutofillHints.password,
      ],
      onFieldSubmitted: widget.onSubmitted,
      onChanged: widget.showStrength ? (_) => setState(() {}) : null,
      validator: widget.validator,
      decoration: InputDecoration(
        labelText: widget.label,
        prefixIcon: const Icon(Icons.lock_outline_rounded),
        errorText: widget.errorText,
        errorMaxLines: 2,
        helperText: widget.showStrength
            ? 'Use at least $minPasswordLength characters'
            : null,
        suffixIcon: IconButton(
          tooltip: _hidden ? 'Show password' : 'Hide password',
          icon: Icon(
            _hidden ? Icons.visibility_outlined : Icons.visibility_off_outlined,
          ),
          onPressed: () => setState(() => _hidden = !_hidden),
        ),
      ),
    );
    if (!widget.showStrength) return field;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        field,
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: PasswordStrength(
            password: widget.controller.text,
            onDark: widget.onDark,
          ),
        ),
      ],
    );
  }
}

/// How hard a password would be to guess, roughly.
enum Strength { none, tooShort, okay, good, strong }

Strength strengthOf(String password) {
  if (password.isEmpty) return Strength.none;
  if (password.length < minPasswordLength) return Strength.tooShort;
  var score = 0;
  if (password.length >= 12) score++;
  if (RegExp('[A-Za-z]').hasMatch(password) &&
      RegExp(r'\d').hasMatch(password)) {
    score++;
  }
  if (RegExp(r'[^A-Za-z0-9]').hasMatch(password) ||
      (RegExp('[a-z]').hasMatch(password) &&
          RegExp('[A-Z]').hasMatch(password))) {
    score++;
  }
  return switch (score) {
    0 || 1 => Strength.okay,
    2 => Strength.good,
    _ => Strength.strong,
  };
}

/// Three segments that fill as the password gets stronger, with a word.
class PasswordStrength extends StatelessWidget {
  const PasswordStrength({
    super.key,
    required this.password,
    this.onDark = false,
  });

  final String password;
  final bool onDark;

  @override
  Widget build(BuildContext context) {
    final strength = strengthOf(password);
    final (filled, word) = switch (strength) {
      Strength.none => (0, ''),
      Strength.tooShort => (1, 'Too short'),
      Strength.okay => (1, 'Okay'),
      Strength.good => (2, 'Good'),
      Strength.strong => (3, 'Strong'),
    };
    final colour = strength == Strength.tooShort
        ? Brand.bun
        : (onDark ? Brand.sky : Brand.royal);
    final duration = brandDuration(context, const Duration(milliseconds: 240));
    return Semantics(
      label: word.isEmpty ? null : 'Password strength: $word',
      child: Row(
        children: [
          for (var i = 0; i < 3; i++) ...[
            if (i > 0) const SizedBox(width: 6),
            Expanded(
              child: AnimatedContainer(
                duration: duration,
                curve: Curves.easeOutCubic,
                height: 6,
                decoration: BoxDecoration(
                  color: i < filled
                      ? colour
                      : (onDark
                            ? Brand.paperLight.withValues(alpha: 0.18)
                            : Brand.paperDeep),
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
            ),
          ],
          const SizedBox(width: 12),
          SizedBox(
            width: 72,
            child: Text(
              word,
              textAlign: TextAlign.end,
              style: Brand.text(
                13.5,
                weight: 800,
                color: strength == Strength.tooShort
                    ? (onDark ? Brand.bun : _bunInk)
                    : (onDark ? Brand.paperLight : Brand.navy),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The page frame for account pages opened on top of the app (create
/// account, reset password, change password): paper, a back button, and a
/// centred column no wider than a phone.
class AccountPage extends StatelessWidget {
  const AccountPage({super.key, required this.children, this.alignTop = false});

  final List<Widget> children;

  /// Start under the back button instead of centring the content.
  final bool alignTop;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(backgroundColor: Colors.transparent),
      body: Stack(
        children: [
          const Positioned.fill(child: PaperBackdrop()),
          SafeArea(
            child: Align(
              alignment: alignTop ? Alignment.topCenter : Alignment.center,
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 32),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 440),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: children,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The bun colour darkened enough to read as text on paper.
const _bunInk = Color(0xFF9A5A1C);
