// The website's drawings (img/art/*.svg) are plain pictures: small, safe, and
// every one the styles and pages ask for exists.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync, readdirSync, existsSync, statSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { join } from 'node:path';

const root = fileURLToPath(new URL('..', import.meta.url));
const at = (path) => join(root, path);
const svgs = existsSync(at('img/art')) ? readdirSync(at('img/art')).filter((f) => f.endsWith('.svg')) : [];

test('every picture in img/art is a small, safe SVG', () => {
  for (const f of svgs) {
    const text = readFileSync(at(`img/art/${f}`), 'utf8');
    assert.match(text, /viewBox="/, f);
    assert.doesNotMatch(text, /<script/i, f);
    assert.doesNotMatch(text, /\son[a-z]+\s*=/i, f);
    assert.doesNotMatch(text, /href="(https?:)?\/\//i, f);
    assert.ok(statSync(at(`img/art/${f}`)).size < 30_000, f);
  }
});

test('every img/art picture the styles and pages use exists', () => {
  const css = readdirSync(at('css')).map((f) => readFileSync(at(`css/${f}`), 'utf8')).join('\n');
  const html = readdirSync(root).filter((f) => f.endsWith('.html')).map((f) => readFileSync(at(f), 'utf8')).join('\n');
  const used = [...css.matchAll(/url\(\.\.\/(img\/art\/[^)'"]+)\)/g), ...html.matchAll(/src="(img\/art\/[^"]+)"/g)];
  for (const [, path] of used) assert.ok(existsSync(at(path)), `missing ${path}`);
});
