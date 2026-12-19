// The pages that go online must not need a file firebase.json leaves out of
// hosting, or they break on the live site. Follows every script, import and
// stylesheet each page loads.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { existsSync, readFileSync, readdirSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { dirname, join, normalize, relative } from 'node:path';

const root = fileURLToPath(new URL('..', import.meta.url));
const ignore = JSON.parse(readFileSync(join(root, '..', 'firebase.json'), 'utf8')).hosting.ignore;

/** A firebase.json ignore pattern (glob) as a test on a path inside Products/. */
function globTest(pattern) {
  const re = pattern.split(/(\*\*\/|\*\*|\*)/).map((part) => {
    if (part === '**/') return '(?:.*/)?';
    if (part === '**') return '.*';
    if (part === '*') return '[^/]*';
    return part.replace(/[.+?^${}()|[\]\\]/g, '\\$&');
  }).join('');
  return new RegExp(`^${re}$`);
}
const PATTERNS = ignore.map(globTest);
const leftOut = (path) => PATTERNS.some((p) => p.test(path));

function loads(page) {
  const seen = new Set();
  const queue = [];
  const html = readFileSync(join(root, page), 'utf8');
  for (const [, src] of html.matchAll(/<script[^>]*\ssrc="([^"]+)"/g)) queue.push(normalize(join(root, src)));
  for (const [, href] of html.matchAll(/<link[^>]*rel="stylesheet"[^>]*href="([^"]+)"/g)) {
    if (!/^https?:/.test(href)) queue.push(normalize(join(root, href)));
  }
  while (queue.length) {
    const file = queue.shift();
    if (seen.has(file)) continue;
    seen.add(file);
    if (!file.endsWith('.js')) continue;
    const code = readFileSync(file, 'utf8');
    for (const [, a, b] of code.matchAll(/(?:import|export)[^'"]*?from\s*['"](\.{1,2}\/[^'"]+)['"]|import\(\s*['"](\.{1,2}\/[^'"]+)['"]\s*\)/g)) {
      queue.push(normalize(join(dirname(file), a ?? b)));
    }
  }
  return [page, ...[...seen].map((f) => relative(root, f).replaceAll('\\', '/'))];
}

for (const page of ['index.html', 'signup.html', 'download.html', 'store.html']) {
  test(`${page} needs nothing that hosting leaves out`, () => {
    const missing = loads(page).filter(leftOut);
    assert.deepEqual(missing, [], `${page} needs ${missing.join(', ')}`);
  });
}

test('the check sees what hosting leaves out', () => {
  assert.ok(loads('manage.html').filter(leftOut).includes('js/manage.js'));
  assert.ok(leftOut('tools/serve.mjs'));
  assert.ok(leftOut('downloads/QuickServe.apk'));
  assert.ok(!leftOut('js/lib/stores.js'));
});

test('every picture in img/art is published', () => {
  const art = existsSync(join(root, 'img/art')) ? readdirSync(join(root, 'img/art')) : [];
  assert.deepEqual(art.map((f) => `img/art/${f}`).filter(leftOut), []);
});

test('firebase-messaging-sw.js is served', () => {
  assert.ok(existsSync(join(root, 'firebase-messaging-sw.js')));
  assert.ok(!leftOut('firebase-messaging-sw.js'));
});
