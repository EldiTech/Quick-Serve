import { test } from 'node:test';
import assert from 'node:assert/strict';
import { formatDate, formatSize, groupHash, readInfo } from '../js/lib/download-info.js';

test('sizes are whole megabytes, kilobytes when tiny, nothing when unknown', () => {
  assert.equal(formatSize(62895763), '60 MB');
  assert.equal(formatSize(1048576), '1 MB');
  assert.equal(formatSize(500 * 1024), '500 KB');
  assert.equal(formatSize(10), '1 KB');
  assert.equal(formatSize(0), '');
  assert.equal(formatSize(NaN), '');
  assert.equal(formatSize(undefined), '');
});

test('dates read in Philippine time, and bad ones are empty', () => {
  assert.equal(formatDate('2026-12-14T05:53:02.232Z'), 'December 14, 2026');
  assert.equal(formatDate('2026-12-31T20:00:00Z'), 'January 1, 2027'); // already the next day in Manila
  assert.equal(formatDate('soon'), '');
  assert.equal(formatDate(undefined), '');
});

test('a checksum is shown in groups of 8, or not at all', () => {
  const hex = 'b395c9b61e21bb3afc9bc82e8c66d9dcf207cdf4f072a2d6ba4f152c2b9a348d';
  assert.equal(groupHash(hex), 'b395c9b6 1e21bb3a fc9bc82e 8c66d9dc f207cdf4 f072a2d6 ba4f152c 2b9a348d');
  assert.equal(groupHash(hex.toUpperCase()), groupHash(hex));
  assert.equal(groupHash('abc'), '');
  assert.equal(groupHash(undefined), '');
});

test('the details file is used only when complete', () => {
  const good = { file: 'QuickServe.apk', version: '1.0.0', sizeBytes: 62895763, builtAt: '2026-12-14T05:53:02Z', minAndroid: '7.0', sha256: 'a'.repeat(64) };
  assert.deepEqual(readInfo(good), {
    file: 'QuickServe.apk', version: '1.0.0', size: '60 MB', date: 'December 14, 2026', sha256: groupHash('a'.repeat(64)), minAndroid: '7.0',
  });
  assert.equal(readInfo({ ...good, file: undefined }), null);
  assert.equal(readInfo({ ...good, version: '' }), null);
  assert.equal(readInfo({ ...good, sizeBytes: 0 }), null);
  assert.equal(readInfo(null), null);
  assert.equal(readInfo('nope'), null);
  assert.equal(readInfo({ ...good, sha256: 'xyz', builtAt: 'x', minAndroid: undefined }).sha256, '');
});
