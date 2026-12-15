import { test } from 'node:test';
import assert from 'node:assert/strict';
import { pageCount, clampPage, pageSlice, pageOfGroups, pageNumbers } from '../js/lib/pager.js';

test('page counts and clamping', () => {
  assert.equal(pageCount(0, 20), 1);
  assert.equal(pageCount(20, 20), 1);
  assert.equal(pageCount(21, 20), 2);
  assert.equal(clampPage(5, 21, 20), 2);  // the list shrank under the page
  assert.equal(clampPage(0, 21, 20), 1);
});

test('a page of a plain list', () => {
  const items = Array.from({ length: 45 }, (_, i) => i + 1);
  assert.deepEqual(pageSlice(items, 1, 20), items.slice(0, 20));
  assert.deepEqual(pageSlice(items, 3, 20), [41, 42, 43, 44, 45]);
  assert.deepEqual(pageSlice(items, 9, 20), [41, 42, 43, 44, 45]);
});

test('a section that runs over a page break is on both pages, with its whole count', () => {
  const groups = [
    { section: 'Coffee', items: ['c1', 'c2', 'c3'] },
    { section: 'Tea', items: ['t1', 't2', 't3', 't4'] },
    { section: 'Food', items: ['f1'] },
  ];
  assert.deepEqual(pageOfGroups(groups, 1, 5), [
    { section: 'Coffee', items: ['c1', 'c2', 'c3'], total: 3 },
    { section: 'Tea', items: ['t1', 't2'], total: 4 },
  ]);
  assert.deepEqual(pageOfGroups(groups, 2, 5), [
    { section: 'Tea', items: ['t3', 't4'], total: 4 },
    { section: 'Food', items: ['f1'], total: 1 },
  ]);
  assert.deepEqual(pageOfGroups([], 1, 5), []);
});

test('page numbers keep the ends and the neighbours', () => {
  assert.deepEqual(pageNumbers(1, 5), [1, 2, '…', 5]);
  assert.deepEqual(pageNumbers(3, 5), [1, 2, 3, 4, 5]);
  assert.deepEqual(pageNumbers(6, 12), [1, '…', 5, 6, 7, '…', 12]);
  assert.deepEqual(pageNumbers(1, 1), [1]);
});
