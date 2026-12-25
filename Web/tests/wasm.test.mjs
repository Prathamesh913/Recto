import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import zlib from 'node:zlib';
import { createShrinkEngine, createStoredZip, crc32 } from '../cbz.js';

const wasmBytes = fs.readFileSync(new URL('../cbz_shrink.wasm', import.meta.url));
const { instance } = await WebAssembly.instantiate(wasmBytes, {});
const shrink = createShrinkEngine(instance.exports);

function pngChunk(type, data) {
  const len = Buffer.alloc(4);
  len.writeUInt32BE(data.length, 0);
  const typeBuf = Buffer.from(type, 'latin1');
  const crc = Buffer.alloc(4);
  crc.writeUInt32BE(crc32(Buffer.concat([typeBuf, data])), 0);
  return Buffer.concat([len, typeBuf, data, crc]);
}

function makePng(width, height) {
  const raw = Buffer.alloc(height * (1 + width * 3));
  let at = 0;
  for (let y = 0; y < height; y += 1) {
    raw[at++] = 0;
    for (let x = 0; x < width; x += 1) {
      const n = (x * 37 + y * 17 + ((x * y) % 251)) & 255;
      raw[at++] = n;
      raw[at++] = (x * 5 + y * 29) & 255;
      raw[at++] = (n + y) & 255;
    }
  }
  const ihdr = Buffer.alloc(13);
  ihdr.writeUInt32BE(width, 0);
  ihdr.writeUInt32BE(height, 4);
  ihdr[8] = 8;
  ihdr[9] = 2;
  const idat = zlib.deflateSync(raw, { level: 6 });
  return Buffer.concat([
    Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]),
    pngChunk('IHDR', ihdr),
    pngChunk('IDAT', idat),
    pngChunk('IEND', Buffer.alloc(0)),
  ]);
}

test('Blood wasm shrinks a PNG CBZ and keeps non-image entries', () => {
  const png = makePng(480, 720);
  const comicInfo = Buffer.from('<ComicInfo><Title>Wasm Test</Title></ComicInfo>');
  const cbz = createStoredZip([
    { name: '001.png', data: png },
    { name: 'ComicInfo.xml', data: comicInfo },
  ]);
  const result = shrink(new Uint8Array(cbz), {
    maxEdge: 2560,
    quality: 85,
    targetBytes: 15_000_000,
  });
  assert.equal(result.status, 0);
  assert.ok(result.bytes, 'bytes returned');
  assert.ok(
    result.bytes.length < cbz.length,
    `expected smaller output: ${result.bytes.length} < ${cbz.length}`
  );
  const output = Buffer.from(result.bytes);
  assert.ok(output.includes(Buffer.from('001.jpg')), 'PNG renamed to JPG');
  assert.ok(output.includes(Buffer.from('ComicInfo.xml')));
  assert.equal(output.includes(Buffer.from('001.png')), false);
  assert.ok(output.includes(Buffer.from([0xff, 0xd8, 0xff])), 'JPEG data present');
});

test('Blood wasm honors a smaller byte target', () => {
  const png = makePng(480, 720);
  const cbz = createStoredZip([{ name: '001.png', data: png }]);
  const first = shrink(new Uint8Array(cbz), {
    maxEdge: 2560,
    quality: 85,
    targetBytes: 0,
  });
  assert.equal(first.status, 0);
  const target = Math.max(20_000, Math.floor(first.bytes.length * 0.6));
  const second = shrink(new Uint8Array(cbz), {
    maxEdge: 2560,
    quality: 85,
    targetBytes: target,
  });
  assert.equal(second.status, 0);
  assert.ok(
    second.bytes.length <= target,
    `expected ${second.bytes.length} <= ${target}`
  );
  assert.ok(second.bytes.length < first.bytes.length);
});

test('Blood wasm reports invalid archives', () => {
  const result = shrink(new TextEncoder().encode('not a zip'), {});
  assert.equal(result.status, -3);
  assert.equal(result.bytes, null);
});
