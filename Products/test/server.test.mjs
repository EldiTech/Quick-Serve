// Starts the site's own server (tools/serve.mjs) and checks its addresses.
import { test, before, after } from 'node:test';
import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { existsSync, statSync } from 'node:fs';
import { get as httpGet } from 'node:http';
import { fileURLToPath } from 'node:url';

const root = fileURLToPath(new URL('..', import.meta.url));
const PORT = 5392;
const base = `http://localhost:${PORT}`;
let server;

before(() => new Promise((resolve, reject) => {
  server = spawn(process.execPath, ['tools/serve.mjs'], { cwd: root, env: { ...process.env, PORT: String(PORT) } });
  const timer = setTimeout(() => reject(new Error('server did not start')), 8000);
  server.stdout.on('data', (d) => { if (String(d).includes('http://localhost')) { clearTimeout(timer); resolve(); } });
}));
after(() => server?.kill());

const get = (path) => fetch(base + path, { redirect: 'manual' });

test('/ is the landing page', async () => {
  const res = await get('/');
  assert.equal(res.status, 200);
  assert.match(res.headers.get('content-type'), /text\/html/);
  assert.match(await res.text(), /Order ahead\./);
});

test('/manage is the store manager', async () => {
  const res = await get('/manage');
  assert.equal(res.status, 200);
  assert.match(await res.text(), /id="login-form"/);
});

test('/manage/ redirects to /manage', async () => {
  const res = await get('/manage/');
  assert.equal(res.status, 301);
  assert.equal(res.headers.get('location'), '/manage');
});

test('/signup is the sign-up page', async () => {
  const res = await get('/signup');
  assert.equal(res.status, 200);
  assert.match(await res.text(), /id="signup-form"/);
});

test('/signup/ redirects to /signup', async () => {
  const res = await get('/signup/');
  assert.equal(res.status, 301);
  assert.equal(res.headers.get('location'), '/signup');
});

/** Sends [path] exactly as written (fetch would tidy it first). */
const rawGet = (path) => new Promise((resolve, reject) => {
  httpGet({ host: '127.0.0.1', port: PORT, path }, (res) => { res.resume(); resolve(res); }).on('error', reject);
});

test('a trailing-slash redirect never leaves this site', async () => {
  // Decoded, "/%2Fevil.com/" would become "//evil.com", and "/.//evil.com/"
  // tidies to "//evil.com/": both another site.
  for (const path of ['/%2Fevil.com/', '/.//evil.com/']) {
    const res = await rawGet(path);
    assert.equal(res.statusCode, 301, path);
    const location = res.headers.location;
    assert.ok(location.startsWith('/') && !location.startsWith('//'), `${path} → ${location}`);
    assert.equal(new URL(location, base).origin, base, path);
  }
});

test('private files stay private', async () => {
  for (const path of ['/tools/serve.mjs', '/README.md', '/tools/start.cmd', '/test/server.test.mjs']) {
    assert.equal((await get(path)).status, 404, path);
  }
});

test('private files stay private however the address is spelled (Windows ignores case)', async () => {
  for (const path of ['/TOOLS/serve.mjs', '/Tools/publish-apk.mjs', '/readme.md', '/Test/server.test.mjs', '/tools./serve.mjs',
    '/tools::$INDEX_ALLOCATION/serve.mjs', '/README.md::$DATA']) {
    assert.equal((await get(path)).status, 404, path);
  }
});

test('the public Firebase settings are served as a script', async () => {
  const res = await get('/js/firebase/firebase-public.js');
  assert.equal(res.status, 200);
  assert.match(res.headers.get('content-type'), /text\/javascript/);
});

test('menu photos are served as JPEG', async () => {
  const res = await get('/img/menu/sea-salt-cocoa.jpg');
  assert.equal(res.status, 200);
  assert.equal(res.headers.get('content-type'), 'image/jpeg');
});

test('unknown addresses are 404', async () => {
  assert.equal((await get('/nope')).status, 404);
  assert.equal((await get('/img')).status, 404);
});

test('/download is the download page', async () => {
  const res = await get('/download');
  assert.equal(res.status, 200);
  assert.match(res.headers.get('content-type'), /text\/html/);
  assert.match(await res.text(), /id="dl-button"/);
});

test('/download/ redirects to /download', async () => {
  const res = await get('/download/');
  assert.equal(res.status, 301);
  assert.equal(res.headers.get('location'), '/download');
});

test('the app file is saved, not opened, and has its size announced (skipped when not built here)', async (t) => {
  const file = fileURLToPath(new URL('../downloads/QuickServe.apk', import.meta.url));
  if (!existsSync(file)) return t.skip('downloads/QuickServe.apk is not here: run node tools/publish-apk.mjs');
  const res = await fetch(base + '/downloads/QuickServe.apk', { method: 'HEAD' });
  assert.equal(res.status, 200);
  assert.equal(res.headers.get('content-type'), 'application/vnd.android.package-archive');
  assert.match(res.headers.get('content-disposition'), /^attachment; filename="QuickServe\.apk"$/);
  assert.equal(Number(res.headers.get('content-length')), statSync(file).size);
});

test('a folder is not served as a file', async () => {
  assert.equal((await get('/downloads')).status, 404);
  assert.equal((await get('/img')).status, 404);
});

test('the publishing script is not served', async () => {
  assert.equal((await get('/tools/publish-apk.mjs')).status, 404);
});

test('/firebase-messaging-sw.js is served as JavaScript', async () => {
  const res = await get('/firebase-messaging-sw.js');
  assert.equal(res.status, 200);
  assert.match(res.headers.get('content-type'), /javascript/);
});
