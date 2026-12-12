// Inserted inside the pinned Godot Web preloader by web_build.py. Only static
// files in this build's manifest participate. Never wrap the browser's fetch.
function makeSegmentLoader(manifest) {
  const fallback = new Set();
  const supported = typeof DecompressionStream === 'function' &&
    typeof Blob !== 'undefined' && typeof Blob.prototype.stream === 'function' &&
    typeof AbortController === 'function' && typeof crypto !== 'undefined' && crypto.subtle;

  async function getPart(hash, retry) {
    const abort = new AbortController();
    const timer = setTimeout(() => abort.abort(), 30000);
    try {
      const response = await fetch('parts/' + hash + '.bin', {
        cache: retry ? 'reload' : 'force-cache', credentials: 'omit', redirect: 'error', signal: abort.signal,
      });
      if (response.status !== 200) throw new Error('Missing asset segment');
      const bytes = await response.arrayBuffer();
      const digest = new Uint8Array(await crypto.subtle.digest('SHA-256', bytes));
      if (Array.from(digest, n => n.toString(16).padStart(2, '0')).join('') !== hash) {
        throw new Error('Damaged asset segment');
      }
      return bytes;
    } finally {
      clearTimeout(timer);
    }
  }

  return function segments(file, progress, raw, original) {
    const info = manifest[file];
    if (!supported || !info || fallback.has(file)) return original();
    const buffers = [];
    let pending = 0;
    let received = 0;
    async function download() {
      while (pending < info.parts.length && !fallback.has(file)) {
        const i = pending++;
        const hash = info.parts[i];
        const bytes = await getPart(hash, false).catch(() => getPart(hash, true));
        buffers[i] = bytes;
        received += bytes.byteLength;
        progress.loaded = Math.floor(progress.total * received / info.bytes);
      }
    }
    async function assemble() {
      // Keep only the compressed parts in memory. Stream the engine to WebAssembly.
      const inflate = new DecompressionStream('gzip');
      await Promise.all(Array.from({ length: Math.min(3, info.parts.length) }, download));
      const body = new Blob(buffers).stream().pipeThrough(inflate);
      const response = new Response(body, {
        headers: { 'Content-Type': raw ? 'application/wasm' : 'application/octet-stream' },
      });
      const value = raw ? response : await response.arrayBuffer();
      progress.done = true;
      return value;
    }
    return assemble().catch(() => {
      // Old browsers, missing assets or cache failures still have the original URL.
      fallback.add(file);
      return original();
    });
  };
}
