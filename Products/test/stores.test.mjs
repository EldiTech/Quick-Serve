// Run from Products/: node --test "test/*.test.mjs"
import { test } from 'node:test';
import assert from 'node:assert/strict';
import {
  badge, validImage, categoryLabel, categoryKinds, tileColors, menuOrder,
} from '../js/lib/stores.js';

test('badge: a trailing number, else the first letter, else ?', () => {
  assert.equal(badge('Store 12'), '12');
  assert.equal(badge('west side'), 'W');
  assert.equal(badge('  '), '?');
});

test('validImage: only data URLs of web pictures', () => {
  assert.equal(validImage('data:image/png;base64,AAAA'), true);
  assert.equal(validImage('https://x.y/a.png'), false);
});

test('categoryLabel: the list first, then the old free text', () => {
  assert.equal(categoryLabel({ categories: ['Food', 'Beverages'] }), 'Food & Beverages');
  assert.equal(categoryLabel({ category: 'Food and Beverages' }), 'Food & Beverages');
  assert.equal(categoryLabel({ category: 'Snacks' }), 'Snacks');
});

test('categoryKinds: fork for food, cup for drinks', () => {
  assert.deepEqual(categoryKinds('Food & Beverages'), ['food', 'cup']);
  assert.deepEqual(categoryKinds('Kape'), ['cup']);
  assert.deepEqual(categoryKinds(''), []);
});

test('tileColors: the saved tile, else royal', () => {
  assert.deepEqual(tileColors('nope'), ['#3F74CC', '#1D4FA3']);
  assert.deepEqual(tileColors('bun'), ['#EFA45A', '#C9772C']);
});

test('menuOrder: order first (missing = 0), then name', () => {
  const list = [{ name: 'B', order: 2 }, { name: 'A', order: 2 }, { name: 'C', order: 1 }, { name: 'D' }];
  assert.deepEqual(list.sort(menuOrder).map((s) => s.name), ['D', 'C', 'A', 'B']);
});
