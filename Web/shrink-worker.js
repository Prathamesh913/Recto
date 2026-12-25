import { createShrinkEngine } from './cbz.js';

let shrink = null;
let loading = null;

async function loadEngine() {
  if (shrink) {
    return shrink;
  }
  if (!loading) {
    loading = (async () => {
      const url = new URL('./cbz_shrink.wasm', self.location.href);
      const response = await fetch(url);
      if (!response.ok) {
        throw new Error('The CBZ shrinker WebAssembly module is missing.');
      }
      let instance;
      try {
        ({ instance } = await WebAssembly.instantiateStreaming(response.clone(), {}));
      } catch {
        const bytes = await response.arrayBuffer();
        ({ instance } = await WebAssembly.instantiate(bytes, {}));
      }
      shrink = createShrinkEngine(instance.exports);
      return shrink;
    })();
  }
  return loading;
}

self.onmessage = async (event) => {
  const { id, buffer, maxEdge, quality, targetBytes } = event.data;
  try {
    const engine = await loadEngine();
    const result = engine(new Uint8Array(buffer), { maxEdge, quality, targetBytes });
    if (result.status !== 0 || !result.bytes) {
      self.postMessage({ id, ok: false, status: result.status });
      return;
    }
    self.postMessage(
      { id, ok: true, buffer: result.bytes.buffer, outputBytes: result.bytes.byteLength },
      [result.bytes.buffer]
    );
  } catch (error) {
    self.postMessage({
      id,
      ok: false,
      status: -6,
      message: error instanceof Error ? error.message : String(error),
    });
  }
};
