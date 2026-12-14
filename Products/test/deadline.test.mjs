import { test } from 'node:test';
import assert from 'node:assert/strict';
import { withDeadline } from '../js/lib/deadline.js';

const after = (ms, fn) => new Promise((res, rej) => setTimeout(() => fn(res, rej), ms));

test('in time: settles like the work, onLate never called', async () => {
  let late = 0;
  assert.equal(await withDeadline(after(5, (res) => res('v')), 50, () => late++), 'v');
  await assert.rejects(withDeadline(after(5, (_, rej) => rej(new Error('denied'))), 50, () => late++), /denied/);
  await after(60, (res) => res());
  assert.equal(late, 0);
});

test('too slow: rejects with timeout, then a late success calls onLate(true, value)', async () => {
  const calls = [];
  await assert.rejects(withDeadline(after(40, (res) => res('v')), 10, (...a) => calls.push(a)), /timeout/);
  await after(50, (res) => res());
  assert.deepEqual(calls, [[true, 'v']]);
});

test('too slow: a late failure calls onLate(false)', async () => {
  const calls = [];
  await assert.rejects(withDeadline(after(40, (_, rej) => rej(new Error('x'))), 10, (...a) => calls.push(a)), /timeout/);
  await after(50, (res) => res());
  assert.deepEqual(calls, [[false]]);
});
