/// Checks for the account forms. Each returns the message to show under
/// the field, or null when the value is fine.
library;

final _email = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');
final _phone = RegExp(r'^\+?[0-9][0-9 ()\-]{5,17}[0-9]$');

String? validateEmail(String? value) {
  final v = value?.trim() ?? '';
  if (v.isEmpty) return 'Enter your email address';
  if (!_email.hasMatch(v)) return "That email address doesn't look right";
  return null;
}

/// Firebase accepts 6 characters; QuickServe asks for 8.
const minPasswordLength = 8;

String? validateNewPassword(String? value) =>
    (value ?? '').length < minPasswordLength
    ? 'Use at least $minPasswordLength characters'
    : null;

String? validateName(String? value) {
  final v = value?.trim() ?? '';
  if (v.isEmpty) return 'Enter your name';
  if (v.length > 60) return 'Keep it under 60 characters';
  return null;
}

/// Required, for the account form: the number must be there and look right.
String? validateRequiredPhone(String? value) {
  if ((value?.trim() ?? '').isEmpty) return 'Enter your phone number';
  return validatePhone(value);
}

/// Optional: empty is fine and removes the number.
String? validatePhone(String? value) {
  final v = value?.trim() ?? '';
  if (v.isEmpty) return null;
  if (!_phone.hasMatch(v)) return 'Use numbers only, like 0917 123 4567';
  return null;
}
