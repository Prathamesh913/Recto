// Shared browser/Node helpers for the Recto web tools.
// No DOM or Node-specific APIs here so the Web Worker and node tests can import the same code.

export const MB = 1_000_000;
export const DEFAULT_TARGET_BYTES = 15_000_000;
export const DEFAULT_MAX_EDGE = 2560;
export const DEFAULT_QUALITY = 85;
export const MIN_LONG_EDGE = 1080;
export const MIN_QUALITY = 40;
export const MAX_ATTEMPTS = 7;

export const PRESETS = Object.freeze({
  compact: { label: '10 MB', description: 'Compact', bytes: 10 * MB },
  standard: { label: '15 MB', description: 'Standard', bytes: 15 * MB },
  tablet: { label: '25 MB', description: 'Tablet', bytes: 25 * MB },
});

export const CUSTOM_MIN_MB = 1;
export const CUSTOM_MAX_MB = 500;

/**
 * Turn a preset name (or "custom") into a byte budget.
 * Custom values are clamped to 1..500 MB and rounded to whole bytes.
 */
export function resolveTargetBytes(preset, customMegabytes = 15) {
  if (preset === 'custom') {
    const parsed = Number(customMegabytes);
    if (!Number.isFinite(parsed)) {
      return DEFAULT_TARGET_BYTES;
    }
    const clamped = Math.min(CUSTOM_MAX_MB, Math.max(CUSTOM_MIN_MB, parsed));
    return Math.round(clamped * MB);
  }
  const match = PRESETS[preset];
  return match ? match.bytes : DEFAULT_TARGET_BYTES;
}

export function formatBytes(bytes) {
  const value = Number(bytes) || 0;
  if (value < 1000) {
    return `${Math.round(value)} B`;
  }
  if (value < 1_000_000) {
    return `${(value / 1000).toFixed(1)} KB`;
  }
  if (value < 1_000_000_000) {
    return `${(value / 1_000_000).toFixed(1)} MB`;
  }
  return `${(value / 1_000_000_000).toFixed(2)} GB`;
}

export function savingsPercent(inputBytes, outputBytes) {
  if (!(inputBytes > 0)) {
    return 0;
  }
  const saved = Math.max(0, Math.min(inputBytes, inputBytes - outputBytes));
  return (saved / inputBytes) * 100;
}

export function outputFileName(name) {
  const base = String(name || 'comic').replace(/\.cbz$/i, '');
  return `${base}-recto.cbz`;
}

export function uniqueNames(names) {
  const used = new Set();
  return names.map((name) => {
    if (!used.has(name.toLowerCase())) {
      used.add(name.toLowerCase());
      return name;
    }
    const dot = name.lastIndexOf('.');
    const base = dot > 0 ? name.slice(0, dot) : name;
    const ext = dot > 0 ? name.slice(dot) : '';
    let suffix = 2;
    let candidate = `${base}-${suffix}${ext}`;
    while (used.has(candidate.toLowerCase())) {
      suffix += 1;
      candidate = `${base}-${suffix}${ext}`;
    }
    used.add(candidate.toLowerCase());
    return candidate;
  });
}

export function shrinkErrorMessage(status, detail = '') {
  switch (status) {
    case -1:
      return 'The file was empty or invalid.';
    case -2:
      return 'The file could not be read.';
    case -3:
      return 'Could not read this CBZ. It may be damaged or use an unsupported ZIP feature.';
    case -4:
      return 'The compressed comic could not be written.';
    case -5:
      return 'Not enough browser memory to shrink this comic.';
    case -6:
      return detail ? `Compression failed: ${detail}` : 'Compression failed in the browser runtime.';
    default:
      return `Compression failed (code ${status}).`;
  }
}

let crcTable = null;

function getCrcTable() {
  if (crcTable) {
    return crcTable;
  }
  crcTable = new Uint32Array(256);
  for (let i = 0; i < 256; i += 1) {
    let c = i;
    for (let k = 0; k < 8; k += 1) {
      c = (c & 1) ? (0xedb88320 ^ (c >>> 1)) : (c >>> 1);
    }
    crcTable[i] = c >>> 0;
  }
  return crcTable;
}

export function crc32(bytes) {
  const table = getCrcTable();
  let crc = 0xffffffff;
  for (let i = 0; i < bytes.length; i += 1) {
    crc = (crc >>> 8) ^ table[(crc ^ bytes[i]) & 0xff];
  }
  return (crc ^ 0xffffffff) >>> 0;
}

/**
 * Build a stored (uncompressed) ZIP archive. CBZ page images are already
 * compressed, so storing them avoids wasted CPU and keeps the container small.
 */
export function createStoredZip(entries) {
  const encoder = new TextEncoder();
  const locals = [];
  const centrals = [];
  const dosTime = 0;
  const dosDate = 0x0021; // 1980-01-01, the earliest valid DOS date
  let offset = 0;

  for (const entry of entries) {
    const nameBytes = encoder.encode(entry.name);
    const data = entry.data instanceof Uint8Array ? entry.data : new Uint8Array(entry.data);
    const crc = crc32(data);

    const local = new Uint8Array(30 + nameBytes.length);
    const localView = new DataView(local.buffer);
    localView.setUint32(0, 0x04034b50, true);
    localView.setUint16(4, 20, true);
    localView.setUint16(6, 0x0800, true);
    localView.setUint16(8, 0, true);
    localView.setUint16(10, dosTime, true);
    localView.setUint16(12, dosDate, true);
    localView.setUint32(14, crc, true);
    localView.setUint32(18, data.length, true);
    localView.setUint32(22, data.length, true);
    localView.setUint16(26, nameBytes.length, true);
    localView.setUint16(28, 0, true);
    local.set(nameBytes, 30);

    const central = new Uint8Array(46 + nameBytes.length);
    const centralView = new DataView(central.buffer);
    centralView.setUint32(0, 0x02014b50, true);
    centralView.setUint16(4, 20, true);
    centralView.setUint16(6, 20, true);
    centralView.setUint16(8, 0x0800, true);
    centralView.setUint16(10, 0, true);
    centralView.setUint16(12, dosTime, true);
    centralView.setUint16(14, dosDate, true);
    centralView.setUint32(16, crc, true);
    centralView.setUint32(20, data.length, true);
    centralView.setUint32(24, data.length, true);
    centralView.setUint16(28, nameBytes.length, true);
    centralView.setUint16(30, 0, true);
    centralView.setUint16(32, 0, true);
    centralView.setUint16(34, 0, true);
    centralView.setUint16(36, 0, true);
    centralView.setUint32(38, 0, true);
    centralView.setUint32(42, offset, true);
    central.set(nameBytes, 46);

    locals.push(local, data);
    centrals.push(central);
    offset += local.length + data.length;
  }

  let centralSize = 0;
  for (const central of centrals) {
    centralSize += central.length;
  }
  const eocd = new Uint8Array(22);
  const eocdView = new DataView(eocd.buffer);
  eocdView.setUint32(0, 0x06054b50, true);
  eocdView.setUint16(4, 0, true);
  eocdView.setUint16(6, 0, true);
  eocdView.setUint16(8, centrals.length, true);
  eocdView.setUint16(10, centrals.length, true);
  eocdView.setUint32(12, centralSize, true);
  eocdView.setUint32(16, offset, true);
  eocdView.setUint16(20, 0, true);

  const total = offset + centralSize + eocd.length;
  const out = new Uint8Array(total);
  let position = 0;
  for (const part of locals) {
    out.set(part, position);
    position += part.length;
  }
  for (const central of centrals) {
    out.set(central, position);
    position += central.length;
  }
  out.set(eocd, position);
  return out;
}

/**
 * Wrap a WebAssembly instance's exports in a synchronous CBZ shrink function.
 * `shrink(inputBytes, { maxEdge, quality, targetBytes })` returns
 * `{ status, bytes }`, where status 0 means success and a negative status
 * matches the Blood `STATUS_*` codes.
 */
export function createShrinkEngine(wasmExports) {
  const e = wasmExports;
  if (typeof e.__wasm_call_ctors === 'function') {
    e.__wasm_call_ctors();
  }
  if (typeof e.blood_alloc !== 'function' || typeof e.blood_free !== 'function' || typeof e.recto_cbz_shrink_bytes !== 'function') {
    throw new Error('The CBZ shrinker WebAssembly module is missing expected exports.');
  }

  return function shrink(inputBytes, options = {}) {
    const len = inputBytes.byteLength >>> 0;
    if (len === 0) {
      return { status: -1, bytes: null };
    }
    const maxEdge = options.maxEdge ?? DEFAULT_MAX_EDGE;
    const quality = options.quality ?? DEFAULT_QUALITY;
    const targetBytes = BigInt(options.targetBytes ?? DEFAULT_TARGET_BYTES);
    let inPtr = 0;
    let outPtr = 0;
    try {
      inPtr = e.blood_alloc(len, 16) >>> 0;
      if (!inPtr) {
        return { status: -5, bytes: null };
      }
      outPtr = e.blood_alloc(len, 16) >>> 0;
      if (!outPtr) {
        return { status: -5, bytes: null };
      }
      new Uint8Array(e.memory.buffer, inPtr, len).set(inputBytes);
      const result = e.recto_cbz_shrink_bytes(inPtr, len, outPtr, len, maxEdge, quality, targetBytes);
      if (typeof result !== 'bigint' || result < 0n) {
        return { status: typeof result === 'bigint' ? Number(result) : -6, bytes: null };
      }
      const written = Number(result);
      const bytes = new Uint8Array(e.memory.buffer, outPtr, written).slice();
      return { status: 0, bytes };
    } finally {
      if (inPtr) {
        e.blood_free(inPtr, len);
      }
      if (outPtr) {
        e.blood_free(outPtr, len);
      }
    }
  };
}
