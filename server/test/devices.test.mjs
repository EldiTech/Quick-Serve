import { test } from 'node:test';
import assert from 'node:assert/strict';
import { registerDevice, unregisterDevice, deviceId } from '../lib/devices.js';
import { BadRequest } from '../lib/http.js';
import { memoryStore } from './memory.mjs';

test('deviceId is the hex sha256 of the token', () => {
  assert.equal(deviceId('abc'), 'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad');
});

test('a token that moves between accounts goes to the new one only', async () => {
  const store = memoryStore();
  await registerDevice({ store, uid: 'u1', token: 'tokA', platform: 'android' });
  assert.equal(await store.deviceOwner(deviceId('tokA')), 'u1');
  await registerDevice({ store, uid: 'u2', token: 'tokA', platform: 'android' }); // the phone changes hands
  assert.deepEqual((await store.devicesOf(['u1'])).length, 0);
  assert.deepEqual((await store.devicesOf(['u2'])).map((d) => d.token), ['tokA']);
  await unregisterDevice({ store, uid: 'u1', token: 'tokA' }); // not theirs: kept
  assert.equal(await store.deviceOwner(deviceId('tokA')), 'u2');
  await unregisterDevice({ store, uid: 'u2', token: 'tokA' }); // theirs: removed
  assert.equal(await store.deviceOwner(deviceId('tokA')), null);
});

test('bad tokens and platforms are refused', async () => {
  const store = memoryStore();
  await assert.rejects(registerDevice({ store, uid: 'u1', token: 'x'.repeat(4097), platform: 'web' }), BadRequest);
  await assert.rejects(registerDevice({ store, uid: 'u1', token: '', platform: 'web' }), BadRequest);
  await assert.rejects(registerDevice({ store, uid: 'u1', token: 42, platform: 'web' }), BadRequest);
  await assert.rejects(registerDevice({ store, uid: 'u1', token: 'tok', platform: 'ios' }), BadRequest);
  await assert.rejects(unregisterDevice({ store, uid: 'u1', token: undefined }), BadRequest);
  await registerDevice({ store, uid: 'u1', token: 'x'.repeat(4096), platform: 'web' }); // the limit itself is fine
  assert.equal(store.devices.size, 1);
});
