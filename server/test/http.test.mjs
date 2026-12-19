import { test, beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { makeHandler, BadRequest, Forbidden } from '../lib/http.js';
import { deviceId } from '../lib/devices.js';
import { memoryStore, memoryAuth } from './memory.mjs';

process.env.ALLOWED_ORIGINS = 'https://quick-serve-7ec9c.web.app,http://localhost:5173';

const fakeRes = () => {
  const res = { statusCode: 200, headers: {}, body: undefined, ended: false };
  res.setHeader = (k, v) => { res.headers[k.toLowerCase()] = v; };
  res.end = (b) => { res.body = b; res.ended = true; };
  return res;
};
const call = async (handler, req) => {
  const res = fakeRes();
  await handler({ headers: {}, ...req }, res);
  return res;
};

let store;
let handler;
beforeEach(async () => {
  store = memoryStore();
  const deps = { store, auth: memoryAuth({ good: 'u1' }) };
  // the same handler api/devices.js builds, with the fakes as its deps
  const { registerDevice, unregisterDevice } = await import('../lib/devices.js');
  handler = makeHandler({
    getDeps: async () => deps,
    methods: {
      POST: async ({ deps, uid, body }) => {
        await registerDevice({ store: deps.store, uid, token: body?.token, platform: body?.platform });
        return { status: 204 };
      },
      DELETE: async ({ deps, uid, body }) => {
        await unregisterDevice({ store: deps.store, uid, token: body?.token });
        return { status: 204 };
      },
    },
  });
});

const good = { authorization: 'Bearer good' };

test('no Authorization header: 401', async () => {
  const res = await call(handler, { method: 'POST', body: { token: 't', platform: 'web' } });
  assert.equal(res.statusCode, 401);
  assert.deepEqual(JSON.parse(res.body), { error: 'unauthenticated' });
});

test('a bad token: 401', async () => {
  const res = await call(handler, { method: 'POST', headers: { authorization: 'Bearer nope' }, body: {} });
  assert.equal(res.statusCode, 401);
});

test('OPTIONS from a listed origin: 204 with the origin echoed', async () => {
  const res = await call(handler, { method: 'OPTIONS', headers: { origin: 'http://localhost:5173' } });
  assert.equal(res.statusCode, 204);
  assert.equal(res.headers['access-control-allow-origin'], 'http://localhost:5173');
  assert.match(res.headers['access-control-allow-headers'], /Authorization/);
});

test('an unlisted origin gets no CORS header', async () => {
  const res = await call(handler, { method: 'OPTIONS', headers: { origin: 'https://evil.example' } });
  assert.equal(res.statusCode, 204);
  assert.equal(res.headers['access-control-allow-origin'], undefined);
});

test('GET: 405', async () => {
  const res = await call(handler, { method: 'GET', headers: good });
  assert.equal(res.statusCode, 405);
});

test('POST with a good token: 204 and the device saved', async () => {
  const res = await call(handler, { method: 'POST', headers: good, body: { token: 'tokA', platform: 'android' } });
  assert.equal(res.statusCode, 204);
  assert.equal(await store.deviceOwner(deviceId('tokA')), 'u1');
});

test('a body that arrives as text still works; garbage text is a 400', async () => {
  let res = await call(handler, { method: 'POST', headers: good, body: JSON.stringify({ token: 'tokB', platform: 'web' }) });
  assert.equal(res.statusCode, 204);
  res = await call(handler, { method: 'POST', headers: good, body: '{nope' });
  assert.equal(res.statusCode, 400);
});

test('bad input: 400; DELETE removes only their own', async () => {
  let res = await call(handler, { method: 'POST', headers: good, body: { token: 'tok', platform: 'ios' } });
  assert.equal(res.statusCode, 400);
  await call(handler, { method: 'POST', headers: good, body: { token: 'tokC', platform: 'web' } });
  res = await call(handler, { method: 'DELETE', headers: good, body: { token: 'tokC' } });
  assert.equal(res.statusCode, 204);
  assert.equal(await store.deviceOwner(deviceId('tokC')), null);
});

test('Forbidden is 403 and other errors are 500', async () => {
  const deps = { auth: memoryAuth({ good: 'u1' }) };
  const h = makeHandler({
    getDeps: async () => deps,
    methods: {
      POST: async () => { throw new Forbidden('no'); },
      DELETE: async () => { throw new Error('boom'); },
    },
  });
  let res = await call(h, { method: 'POST', headers: good });
  assert.equal(res.statusCode, 403);
  const orig = console.error; console.error = () => {};
  try { res = await call(h, { method: 'DELETE', headers: good }); } finally { console.error = orig; }
  assert.equal(res.statusCode, 500);
  assert.deepEqual(JSON.parse(res.body), { error: 'server error' });
  assert.ok(new BadRequest() instanceof Error);
});

test('api/devices.js imports without any settings', async () => {
  const mod = await import('../api/devices.js');
  assert.equal(typeof mod.default, 'function');
});
