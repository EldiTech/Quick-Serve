import { test } from 'node:test';
import assert from 'node:assert/strict';
import { menuGroups } from '../js/lib/owner-menu.js';

const item = (id, name, section, order) => ({ id, name, section, order, price: 100 });
const menu = [
  item('w', 'Water', 'Drinks', 1), item('c', 'Cookie', 'Pastries', 2), item('m', 'Mocha', 'Coffee', 3),
  item('l', 'Latte', 'Coffee', 1), item('k', 'Croissant', 'Pastries', 1), item('x', 'Extra', '', 1),
];

test("sections in the store's order, then the rest; items in menu order; no section is Other", () => {
  const groups = menuGroups(menu, ['Coffee', 'Pastries'], '');
  assert.deepEqual(groups.map((g) => g.section), ['Coffee', 'Pastries', 'Other', 'Drinks']);
  assert.deepEqual(groups[0].items.map((i) => i.id), ['l', 'm']);
  assert.deepEqual(groups[1].items.map((i) => i.id), ['k', 'c']);
});

test('search by name ignores case and accents; empty groups are dropped', () => {
  const groups = menuGroups([...menu, item('j', 'Jalapeño Bun', 'Pastries', 3)], ['Coffee'], 'jalapeno');
  assert.deepEqual(groups.map((g) => [g.section, g.items.map((i) => i.id)]), [['Pastries', ['j']]]);
  assert.deepEqual(menuGroups(menu, undefined, 'zzz'), []);
});
