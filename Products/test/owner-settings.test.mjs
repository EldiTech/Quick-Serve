import { test } from 'node:test';
import assert from 'node:assert/strict';
import { gcashNumber, gcashName, wholeIn, formatPhone } from '../js/lib/owner-settings.js';

test('GCash numbers: 11 digits from 09, spaces and dashes allowed', () => {
  assert.equal(gcashNumber('0945 571 5151'), '09455715151');
  assert.equal(gcashNumber('0945-571-5151'), '09455715151');
  assert.equal(gcashNumber('+639455715151'), null);
  assert.equal(gcashNumber('0845 571 5151'), null);
  assert.equal(gcashNumber('0945 571 515'), null);
});

test('whole numbers in a range', () => {
  assert.equal(wholeIn(' 15 ', 1, 240), 15);
  assert.equal(wholeIn('0', 1, 240), null);
  assert.equal(wholeIn('241', 1, 240), null);
  assert.equal(wholeIn('2.5', 0, 30), null);
  assert.equal(wholeIn('', 0, 30), null);
  assert.equal(wholeIn('0', 0, 30), 0);
});

test('phone numbers show in groups, as the app does', () => {
  assert.equal(formatPhone('09455715151'), '0945 571 5151');
});

test('the name on GCash: trimmed, 1 to 60 characters, an emoji counts once', () => {
  assert.equal(gcashName('  Ana Santos '), 'Ana Santos');
  assert.equal(gcashName('   '), null);
  assert.equal(gcashName('a'.repeat(61)), null);
  assert.equal(gcashName('😀'.repeat(60)), '😀'.repeat(60));
});

test('a phone number that is not 11 digits from 09 shows as it is', () => {
  assert.equal(formatPhone('+639455715151'), '+639455715151');
});
