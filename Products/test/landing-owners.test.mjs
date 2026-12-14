import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const html = readFileSync(new URL('../index.html', import.meta.url), 'utf8');
const owners = html.slice(html.indexOf('id="owners"'), html.indexOf('</section>', html.indexOf('id="owners"')));

test('the owner section talks about running the store, not the staff manager', () => {
  assert.ok(owners.length > 0);
  assert.doesNotMatch(owners, /store manager|live preview|Before you order/i);
  for (const perk of ['Orders on a big screen', 'Check payments at a glance', 'Sold out in one switch', 'Pause when it gets busy']) {
    assert.ok(owners.includes(perk), perk);
  }
  assert.ok(owners.includes('href="/store"'));
});
