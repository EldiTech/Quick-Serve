import { test } from 'node:test';
import assert from 'node:assert/strict';
import { accountMessage } from '../js/lib/account-errors.js';

test('wrong email or password at sign-in: one message, never says which', () => {
  for (const code of ['auth/invalid-credential', 'auth/wrong-password', 'auth/user-not-found',
    'auth/invalid-login-credentials']) {
    assert.deepEqual(accountMessage(code, 'logIn'), { message: "That email and password don't match.", field: null });
  }
});

test('an email that already has an account, at sign-up', () => {
  assert.deepEqual(accountMessage('auth/email-already-in-use', 'signUp'),
    { message: 'There is already an account with this email.', field: 'email' });
});

test('codes work with or without the auth/ prefix', () => {
  assert.equal(accountMessage('invalid-email', 'signUp').field, 'email');
  assert.equal(accountMessage('auth/invalid-email', 'logIn').field, 'email');
});

test('a weak password belongs on the password field', () => {
  assert.deepEqual(accountMessage('auth/weak-password', 'signUp'),
    { message: 'Choose a stronger password: at least 8 characters.', field: 'password' });
});

test('offline, too many tries, and anything unknown', () => {
  assert.equal(accountMessage('auth/network-request-failed', 'logIn').message,
    "You're offline. Check your connection and try again.");
  assert.equal(accountMessage('auth/too-many-requests', 'logIn').message,
    'Too many tries in a row. Wait a minute, then try again.');
  assert.deepEqual(accountMessage('auth/something-new', 'signUp'),
    { message: 'Something went wrong. Try again.', field: null });
});
