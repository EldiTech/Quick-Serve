import { test } from 'node:test';
import assert from 'node:assert/strict';
import { loginAccount } from '../js/lib/owner-login.js';

test('the staff username is its quickserve.local account, in any case, with spaces around it', () => {
  assert.deepEqual(loginAccount(' QuickServe2026 '), { kind: 'username', email: 'quickserve2026@quickserve.local' });
});

test('an email is used as it is', () => {
  assert.deepEqual(loginAccount('  ana@example.com '), { kind: 'email', email: 'ana@example.com' });
  assert.deepEqual(loginAccount('quickserve2026@quickserve.local'),
    { kind: 'email', email: 'quickserve2026@quickserve.local' });
});

test('the old admin gate is gone: "admin" is just a username Firebase will check', () => {
  assert.deepEqual(loginAccount('admin'), { kind: 'username', email: 'admin@quickserve.local' });
});

test('anything else is neither', () => {
  assert.equal(loginAccount(''), null);
  assert.equal(loginAccount('ana@x'), null);
  assert.equal(loginAccount('two words'), null);
  assert.equal(loginAccount('-dash'), null);
});
