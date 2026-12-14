import { test } from 'node:test';
import assert from 'node:assert/strict';
import { pickStores } from '../js/lib/owner-stores.js';

test('stores the owner is linked to, by name; gone stores and repeats dropped', () => {
  const stores = new Map([['drip', { name: 'Drip & Co' }], ['abe', { name: "Abe's Grill" }]]);
  assert.deepEqual(pickStores([{ storeId: 'drip' }, { storeId: 'gone' }, { storeId: 'abe' }, { storeId: 'drip' }], stores),
    [{ id: 'abe', name: "Abe's Grill" }, { id: 'drip', name: 'Drip & Co' }]);
  assert.deepEqual(pickStores([], stores), []);
});
