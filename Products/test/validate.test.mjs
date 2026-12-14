import { test } from 'node:test';
import assert from 'node:assert/strict';
import { validateName, validateEmail, validatePhone, validateNewPassword, MIN_PASSWORD } from '../js/lib/validate.js';

test('a name is needed, up to 60 characters', () => {
  assert.equal(validateName(''), 'Enter your name.');
  assert.equal(validateName('   '), 'Enter your name.');
  assert.equal(validateName('x'.repeat(61)), 'Keep it under 60 characters.');
  assert.equal(validateName('x'.repeat(60)), null);
  assert.equal(validateName(' Ana Reyes '), null);
});

test('an email is needed and must look like one', () => {
  assert.equal(validateEmail(''), 'Enter your email address.');
  assert.equal(validateEmail('ana@x'), "That email address doesn't look right.");
  assert.equal(validateEmail('ana @example.com'), "That email address doesn't look right.");
  assert.equal(validateEmail(' ana@example.com '), null);
});

test('a phone number is needed, written with numbers', () => {
  assert.equal(validatePhone(''), 'Enter your phone number.');
  assert.equal(validatePhone('0917 123 4567'), null);
  assert.equal(validatePhone('+63 (917) 123-4567'), null);
  assert.equal(validatePhone('call me'), 'Use numbers only, like 0917 123 4567.');
  assert.equal(validatePhone('12345'), 'Use numbers only, like 0917 123 4567.');
});

test('a new password has at least 8 characters', () => {
  assert.equal(MIN_PASSWORD, 8);
  assert.equal(validateNewPassword(''), 'Use at least 8 characters.');
  assert.equal(validateNewPassword('1234567'), 'Use at least 8 characters.');
  assert.equal(validateNewPassword('12345678'), null);
});
