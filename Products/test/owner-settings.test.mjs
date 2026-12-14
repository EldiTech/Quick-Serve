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

import { fitWithin, smallEnough, MAX_QR_BYTES } from '../js/lib/owner-settings.js';

test('a picture is scaled to at most 1024 px on its longest side, never up', () => {
  assert.deepEqual(fitWithin(3000, 1500, 1024), { w: 1024, h: 512 });
  assert.deepEqual(fitWithin(1000, 4000, 1024), { w: 256, h: 1024 });
  assert.deepEqual(fitWithin(500, 300, 1024), { w: 500, h: 300 });
});

test('quality steps down from 0.9 by 0.1 to 0.5 until the picture fits 600 KiB', async () => {
  assert.equal(MAX_QR_BYTES, 614400);
  const tried = [];
  const encode = (size) => async (q) => { tried.push(q); return new Uint8Array(size(q)); };
  const ok = await smallEnough(encode((q) => (q > 0.65 ? 700_000 : 500_000)), MAX_QR_BYTES);
  assert.equal(ok.length, 500_000);
  assert.deepEqual(tried, [0.9, 0.8, 0.7, 0.6]);
  tried.length = 0;
  assert.equal(await smallEnough(encode(() => 700_000), MAX_QR_BYTES), null);
  assert.deepEqual(tried, [0.9, 0.8, 0.7, 0.6, 0.5]);
});
