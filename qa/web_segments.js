// Inserted in the pinned Godot preloader. Only manifest assets use this path.
// Never replace global fetch, replay a photo upload or reload a running game.
function makeSegmentLoader(manifest) {
  const fallback = new Set();
  const supported = typeof DecompressionStream === 'function' &&
    typeof Blob !== 'undefined' && typeof Blob.prototype.stream === 'function' &&
    typeof AbortController === 'function' && typeof crypto !== 'undefined' && crypto.subtle;
  const weak = typeof location !== 'undefined' && new URLSearchParams(location.search).get('slow') === '1';

  // A slow download that keeps moving must not hit a fixed wall-clock deadline.
  async function readPart(url, reload, active, expected, report) {
    // Adopt an in-flight request only for the exact content hash. The body
    // still goes through normal size, idle timeout and SHA-256 checks.
    const early = !weak && !reload && typeof window !== 'undefined' && window.__PP_earlyBlocks?.get(url);
    if (early) {
      window.__PP_earlyBlocks.delete(url);
      clearTimeout(early.timer);
    }
    const abort = early ? early.abort : new AbortController();
    active.add(abort);
    let timer;
    function heartbeat() {
      clearTimeout(timer);
      timer = setTimeout(() => abort.abort(), 12000);
    }
    heartbeat();
    try {
      const response = early ? await early.response : await fetch(url, {
        cache: reload ? 'reload' : 'force-cache', credentials: 'omit', redirect: 'error', signal: abort.signal,
      });
      if (!response || response.status !== 200) throw new Error('Missing asset segment');
      if (!response.body?.getReader || !expected) {
        const bytes = new Uint8Array(await response.arrayBuffer());
        if (expected && bytes.length !== expected) throw new Error('Truncated asset segment');
        return bytes;
      }
      const reader = response.body.getReader();
      const bytes = new Uint8Array(expected);
      let offset = 0;
      for (;;) {
        const { value, done } = await reader.read();
        if (done) break;
        if (!value.length) continue;
        heartbeat();
        if (offset + value.length > expected) {
          abort.abort();
          throw new Error('Oversized asset segment');
        }
        bytes.set(value, offset);
        offset += value.length;
        report(offset);
      }
      if (offset !== expected) throw new Error('Truncated asset segment');
      return bytes;
    } finally {
      clearTimeout(timer);
      active.delete(abort);
    }
  }

  async function verify(bytes, hash) {
    const digest = new Uint8Array(await crypto.subtle.digest('SHA-256', bytes));
    if (Array.from(digest, n => n.toString(16).padStart(2, '0')).join('') !== hash) {
      throw new Error('Damaged asset segment');
    }
    return bytes;
  }

  return function segments(file, progress, raw, original) {
    const info = manifest[file];
    if (!info) return original();
    const buffers = [];
    const active = new Set();
    // Godot resolves a raw WASM fetch at the headers. A later body failure
    // would bypass its retry loop. Finish the bounded transfer first, then
    // feed a stream without copying the whole engine into a second buffer.
    async function whole() {
      if (!progress.total || typeof AbortController !== 'function' ||
          typeof ReadableStream !== 'function') return original();
      const bytes = await readPart(file, false, active, progress.total, n => {
        progress.loaded = Math.min(n, progress.total - 1);
      });
      progress.loaded = progress.total;
      progress.done = true;
      if (!raw) return bytes.buffer;
      const body = new ReadableStream({
        start(controller) { controller.enqueue(bytes); controller.close(); },
      });
      return new Response(body, {headers: {'Content-Type':'application/wasm'}});
    }
    if (!supported || fallback.has(file)) return whole();
    let pending = 0;
    let received = 0;
    let small = weak && !!info.smallSize;
    let throttled = false;

    async function part(i) {
      const hash = info.parts[i];
      const size = Math.min(info.partSize, info.bytes - i * info.partSize);
      // Count only the high-water mark on retry. Reserve the last byte for integrity.
      let credited = 0;
      function report(offset) {
        const next = Math.max(credited, offset);
        received += next - credited;
        credited = next;
        progress.loaded = Math.floor(progress.total * Math.min(received, info.bytes - 1) / info.bytes);
      }
      const regular = reload => readPart('parts/' + hash + '.bin', reload, active, size, report)
        .then(bytes => verify(bytes, hash));
      if (!small) {
        try { return await regular(false); }
        catch (error) {
          if (fallback.has(file)) throw error;
          if (!info.smallSize) return regular(true);
          small = true;
          throttled = true;
        }
      }
      // The alternate URLs avoid a stalled cached object. Retry just the missing
      // piece and verify the reconstructed block against the original SHA-256.
      const bytes = new Uint8Array(size);
      for (let offset = 0; offset < size; offset += info.smallSize) {
        const url = 'small/' + hash + '-' + (offset / info.smallSize) + '.bin';
        const count = Math.min(info.smallSize, size - offset);
        const get = reload => readPart(url, reload, active, count, n => report(offset + n));
        if (fallback.has(file)) throw new Error('Cancelled download');
        const piece = await get(false).catch(error => {
          if (fallback.has(file)) throw error;
          throttled = true;
          return get(true);
        });
        bytes.set(piece, offset);
        report(offset + count);
      }
      return verify(bytes, hash);
    }

    async function download(worker) {
      while (pending < info.parts.length && !fallback.has(file)) {
        // Let in-flight blocks finish. After an error, only one worker takes new blocks.
        if (throttled && worker > 0) return;
        const i = pending++;
        buffers[i] = await part(i);
      }
    }
    async function assemble() {
      const inflate = new DecompressionStream('gzip');
      const workers = Math.min(small ? 2 : 3, info.parts.length);
      await Promise.all(Array.from({length:workers}, (_, i) => download(i)));
      const body = new Blob(buffers).stream().pipeThrough(inflate);
      const response = new Response(body, {
        headers: { 'Content-Type': raw ? 'application/wasm' : 'application/octet-stream' },
      });
      const value = raw ? response : await response.arrayBuffer();
      progress.loaded = progress.total;
      progress.done = true;
      return value;
    }
    return assemble().catch(() => {
      fallback.add(file);
      for (const request of active) request.abort();
      buffers.length = 0;
      return whole();
    });
  };
}
