// Checks for the sign-up form, the same rules as the app (lib/auth/validators.dart).
// Each returns the message to show under the field, or null when the value is fine.
import { EMAIL } from './owner-login.js';

const PHONE = /^\+?[0-9][0-9 ()\-]{5,17}[0-9]$/;

/** Firebase accepts 6 characters; QuickServe asks for 8. */
export const MIN_PASSWORD = 8;

export function validateName(value) {
  const v = String(value ?? '').trim();
  if (!v) return 'Enter your name.';
  if (v.length > 60) return 'Keep it under 60 characters.';
  return null;
}

export function validateEmail(value) {
  const v = String(value ?? '').trim();
  if (!v) return 'Enter your email address.';
  if (!EMAIL.test(v)) return "That email address doesn't look right.";
  return null;
}

export function validatePhone(value) {
  const v = String(value ?? '').trim();
  if (!v) return 'Enter your phone number.';
  if (!PHONE.test(v)) return 'Use numbers only, like 0917 123 4567.';
  return null;
}

export function validateNewPassword(value) {
  return String(value ?? '').length < MIN_PASSWORD ? `Use at least ${MIN_PASSWORD} characters.` : null;
}
