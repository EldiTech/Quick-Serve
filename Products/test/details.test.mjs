import { test } from 'node:test';
import assert from 'node:assert/strict';
import {
  INVITE_ALPHABET, PIN_BOX, PIN_FORMAT_ERROR, PIN_PLACE_ERROR,
  inviteDoc, newInviteCode, parsePin, pinText,
} from '../js/lib/details.js';

test('parsePin reads "latitude, longitude", with or without the space', () => {
  assert.deepEqual(parsePin('14.5995, 120.9842'), { lat: 14.5995, lng: 120.9842 });
  assert.deepEqual(parsePin('14.5995,120.9842'), { lat: 14.5995, lng: 120.9842 });
});

test('parsePin: nothing pasted means no pin', () => {
  assert.equal(parsePin(''), null);
  assert.equal(parsePin('   '), null);
});

test('parsePin refuses a pin outside the Philippines', () => {
  assert.throws(() => parsePin('40.7, -74.0'), { message: PIN_PLACE_ERROR });
  assert.equal(PIN_BOX.latMin, 4);
  assert.equal(PIN_BOX.lngMax, 127);
});

test('parsePin refuses text that is not two numbers', () => {
  assert.throws(() => parsePin('abc'), { message: PIN_FORMAT_ERROR });
});

test('pinText writes the pin back the way parsePin reads it', () => {
  const pin = { lat: 14.5995, lng: 120.9842 };
  assert.equal(pinText(pin), '14.5995, 120.9842');
  assert.deepEqual(parsePin(pinText(pin)), pin);
  assert.equal(pinText(null), '');
  assert.equal(pinText(undefined), '');
});

test('newInviteCode takes one letter per random byte, byte % 32', () => {
  assert.equal(newInviteCode(() => Uint8Array.from([0, 1, 31, 32, 33, 63, 64, 255])), 'AB9AB9A9');
});

test('a real invite code is 8 characters from the alphabet', () => {
  const code = newInviteCode();
  assert.equal(code.length, 8);
  for (const ch of code) assert.ok(INVITE_ALPHABET.includes(ch), `${ch} is in the alphabet`);
});

test('an invite lasts 7 days and starts unused', () => {
  const invite = inviteDoc('drip-and-co', 'admin1', new Date('2026-12-13T00:00:00Z'));
  assert.equal(invite.expiresAt.toISOString(), '2026-12-20T00:00:00.000Z');
  assert.equal(invite.usedBy, null);
  assert.equal(invite.storeId, 'drip-and-co');
  assert.equal(invite.createdBy, 'admin1');
});
