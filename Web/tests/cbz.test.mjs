import test from 'node:test';
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import {
  DEFAULT_TARGET_BYTES,
  PRESETS,
  createStoredZip,
  crc32,
  formatBytes,
  outputFileName,
  resolveTargetBytes,
  savingsPercent,
  uniqueNames,
} from '../cbz.js';

test('target presets resolve to byte budgets', () => {
  assert.equal(DEFAULT_TARGET_BYTES, 15_000_000);
  assert.equal(PRESETS.compact.bytes, 10_000_000);
  assert.equal(resolveTargetBytes('standard'), 15_000_000);
  assert.equal(resolveTargetBytes('compact'), 10_000_000);
  assert.equal(resolveTargetBytes('tablet'), 25_000_000);
  assert.equal(resolveTargetBytes('custom', 12.5), 12_500_000);
  assert.equal(resolveTargetBytes('custom', 0), 1_000_000);
  assert.equal(resolveTargetBytes('custom', 999), 500_000_000);
  assert.equal(resolveTargetBytes('unknown'), DEFAULT_TARGET_BYTES);
});

test('formatBytes and savingsPercent report decimal sizes', () => {
  assert.equal(formatBytes(0), '0 B');
  assert.equal(formatBytes(999), '999 B');
  assert.equal(formatBytes(1_500), '1.5 KB');
  assert.equal(formatBytes(61_416_863), '61.4 MB');
  assert.equal(formatBytes(15_000_000), '15.0 MB');
  assert.equal(formatBytes(1_250_000_000), '1.25 GB');
  assert.equal(Math.round(savingsPercent(1000, 250)), 75);
  assert.equal(savingsPercent(0, 0), 0);
});

test('output names and zip names stay unique', () => {
  assert.equal(outputFileName('comic.cbz'), 'comic-recto.cbz');
  assert.equal(outputFileName('My.Comic.CBZ'), 'My.Comic-recto.cbz');
  assert.equal(outputFileName('comic'), 'comic-recto.cbz');
  assert.deepEqual(
    uniqueNames(['a-recto.cbz', 'a-recto.cbz', 'b-recto.cbz', 'A-RECTO.cbz']),
    ['a-recto.cbz', 'a-recto-2.cbz', 'b-recto.cbz', 'A-RECTO-3.cbz']
  );
  assert.deepEqual(
    uniqueNames(['a.cbz', 'a.cbz', 'a-2.cbz']),
    ['a.cbz', 'a-2.cbz', 'a-2-2.cbz']
  );
});

test('createStoredZip writes a valid archive with CRC-32', () => {
  assert.equal(crc32(new TextEncoder().encode('hello')), 0x3610a686);
  const entries = [
    { name: 'ComicInfo.xml', data: new TextEncoder().encode('<ComicInfo/>') },
    { name: '001.jpg', data: new Uint8Array([0xff, 0xd8, 0xff, 0xd9]) },
  ];
  const zip = createStoredZip(entries);
  assert.equal(zip[0], 0x50);
  assert.equal(zip[1], 0x4b);
  assert.equal(zip[2], 0x03);
  assert.equal(zip[3], 0x04);

  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'recto-web-test-'));
  try {
    const zipPath = path.join(tmp, 'out.zip');
    fs.writeFileSync(zipPath, zip);
    try {
      execFileSync('unzip', ['-t', zipPath], { stdio: 'pipe' });
      const listing = execFileSync('unzip', ['-l', zipPath], { encoding: 'utf8' });
      assert.match(listing, /ComicInfo\.xml/);
      assert.match(listing, /001\.jpg/);
    } catch (error) {
      if (error.code !== 'ENOENT') {
        throw error;
      }
    }
  } finally {
    fs.rmSync(tmp, { recursive: true, force: true });
  }
});
