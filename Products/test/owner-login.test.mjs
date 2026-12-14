import { test } from 'node:test';
import assert from 'node:assert/strict';
import { classifyLogin } from '../js/lib/owner-login.js';

const gate = { username: 'admin', password: 'admin' };

test('the owner username works in any case, with spaces around it', () => {
  assert.equal(classifyLogin(' Admin ', 'admin', gate), 'gate');
});

test('the owner username with the wrong password is refused', () => {
  assert.equal(classifyLogin('admin', 'nope', gate), 'gate-wrong');
});

test('an email goes to Firebase', () => {
  assert.equal(classifyLogin('ana@example.com', 'x', gate), 'email');
  assert.equal(classifyLogin('  ana@example.com ', 'x', gate), 'email');
});

test('anything else is unknown', () => {
  assert.equal(classifyLogin('ana', 'x', gate), 'unknown');
  assert.equal(classifyLogin('', 'x', gate), 'unknown');
  assert.equal(classifyLogin('ana@x', 'x', gate), 'unknown');
});
