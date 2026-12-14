// The public pages (landing, sign-up) must never load firebase-config.js,
// which holds the owner login. Follows every script and import they load.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { dirname, join, normalize, relative } from 'node:path';

const root = fileURLToPath(new URL('..', import.meta.url));

function loads(page) {
  const seen = new Set();
  const queue = [];
  const html = readFileSync(join(root, page), 'utf8');
  for (const [, src] of html.matchAll(/<script[^>]*\ssrc="([^"]+)"/g)) queue.push(normalize(join(root, src)));
  for (const [, href] of html.matchAll(/<link[^>]*rel="modulepreload"[^>]*href="([^"]+)"/g)) {
    if (!/^https?:/.test(href)) queue.push(normalize(join(root, href)));
  }
  while (queue.length) {
    const file = queue.shift();
    if (seen.has(file)) continue;
    seen.add(file);
    const code = readFileSync(file, 'utf8');
    for (const [, spec] of code.matchAll(/(?:import|export)[^'"]*?from\s*['"](\.{1,2}\/[^'"]+)['"]|import\(\s*['"](\.{1,2}\/[^'"]+)['"]\s*\)/g)) {
      queue.push(normalize(join(dirname(file), spec)));
    }
  }
  return [...seen].map((f) => relative(root, f).replaceAll('\\', '/'));
}

for (const page of ['index.html', 'signup.html', 'download.html', 'store.html']) {
  test(`${page} never loads firebase-config.js`, () => {
    const files = loads(page);
    assert.ok(!files.includes('js/firebase/firebase-config.js'), `${page} loads: ${files.join(', ')}`);
    assert.doesNotMatch(readFileSync(join(root, page), 'utf8'), /firebase-config/);
  });
}

test('the store manager does load it (the check can see imports)', () => {
  assert.ok(loads('manage.html').includes('js/firebase/firebase-config.js'));
});

test('the download button links to the app file in the GitHub repository', () => {
  const html = readFileSync(join(root, 'download.html'), 'utf8');
  const href = /id="dl-button"\s+href="([^"]+)"/.exec(html)?.[1];
  assert.match(href, /^https:\/\/raw\.githubusercontent\.com\/EldiTech\/Quick-Serve\/main\/Products\/downloads\/QuickServe\.apk$/);
});
