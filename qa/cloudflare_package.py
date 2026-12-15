#!/usr/bin/env python3
"""Create a Cloudflare-only static derivative of a verified official Web build.

Does not export Godot, change game data, publish, or modify the source artifact.
Run only on the web/ directory of an official Actions build of the approved SHA.
"""
from __future__ import annotations
import argparse
import gzip
import hashlib
import json
from pathlib import Path
import re
import shutil

LIMIT = 25 * 1024 * 1024
RAW_SIZE = 8 * 1024 * 1024
ANCHOR = "    async function whole() {"
FALLBACK = """    async function whole() {
      // Cloudflare-only: the exact original engine is too large for a single
      // Pages asset. Keep the normal compressed segment path; only the whole
      // engine fallback reads the content-addressed raw pieces.
      if (file === 'index.wasm') {
        const chunks = __CF_RAW_MANIFEST__;
        if (typeof crypto === 'undefined' || !crypto.subtle || typeof AbortController !== 'function' ||
            typeof ReadableStream !== 'function') {
          throw new Error('浏览器不支持安全的游戏引擎加载，请切换较新的浏览器。');
        }
        if (progress.total !== chunks.reduce((sum, item) => sum + item.bytes, 0)) {
          throw new Error('Engine size mismatch');
        }
        const requests = new Set();
        const bytes = [];
        let completed = 0;
        try {
          for (const item of chunks) {
            const url = 'wasm-raw/' + item.sha256 + '.bin';
            const get = reload => readPart(url, reload, requests, item.bytes, n => {
              progress.loaded = Math.min(progress.total - 1, completed + n);
            }).then(value => verify(value, item.sha256));
            const value = await get(false).catch(() => get(true));
            bytes.push(value);
            completed += value.length;
          }
        } catch (error) {
          for (const request of requests) request.abort();
          throw error;
        }
        progress.loaded = progress.total;
        progress.done = true;
        if (!raw) {
          const merged = new Uint8Array(completed);
          let offset = 0;
          for (const value of bytes) { merged.set(value, offset); offset += value.length; }
          return merged.buffer;
        }
        // All bytes verified before Godot sees a successful response.
        let index = 0;
        return new Response(new ReadableStream({
          pull(controller) {
            if (index === bytes.length) { controller.close(); return; }
            const value = bytes[index];
            bytes[index++] = null;
            controller.enqueue(value);
          },
        }), {headers: {'Content-Type':'application/wasm'}});
      }
"""
HEADERS = """# Non-content-addressed files must revalidate during deployment transitions.
/index.html
  Cache-Control: no-cache
/
  Cache-Control: no-cache
/index.js
  Cache-Control: no-cache
/index.pck
  Cache-Control: no-cache
/build-info.json
  Cache-Control: no-cache
/source-build-info.json
  Cache-Control: no-cache
/parts/*
  Cache-Control: public, max-age=31536000, immutable
/small/*
  Cache-Control: public, max-age=31536000, immutable
/wasm-raw/*
  Cache-Control: public, max-age=31536000, immutable
  Content-Type: application/octet-stream
"""

def sha(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()

def describe(root: Path, exclude=()) -> dict:
    result = {}
    for p in sorted(root.rglob('*')):
        if p.is_symlink():
            raise ValueError(f"Unexpected symlink: {p}")
        if p.is_file():
            name = p.relative_to(root).as_posix()
            if name not in exclude:
                data = p.read_bytes()
                result[name] = {"bytes": len(data), "sha256": sha(data)}
    return result

def create(source: Path, out: Path, expected: str) -> dict:
    if not re.fullmatch(r"[0-9a-f]{40}", expected):
        raise ValueError("Require a full expected source SHA")
    if source.resolve() == out.resolve() or source.resolve() in out.resolve().parents:
        raise ValueError("Output must be separate from source")
    source_info = (source/'build-info.json').read_bytes()
    info = json.loads(source_info)
    if info.get('schema_version') != 1 or info.get('source_sha') != expected:
        raise ValueError("Wrong source commit or artifact schema")
    actual = describe(source, ('build-info.json',))
    if actual != info.get('files'):
        raise ValueError("Source artifact fingerprints do not match")
    engine = (source/'index.js').read_text('utf-8')
    page = (source/'index.html').read_text('utf-8')
    match = re.search(r"const loadSegments = makeSegmentLoader\((\{.*\})\);", engine)
    config = re.search(r"const GODOT_CONFIG = (\{[^;]+\});", page)
    if not match or not config or engine.count(ANCHOR) != 1:
        raise ValueError("Unexpected existing segment loader")
    if f'src="index.js?v={actual["index.js"]["sha256"]}"' not in page:
        raise ValueError("Unexpected script version fingerprint")
    manifest = json.loads(match.group(1))
    for name in ('index.wasm', 'index.pck'):
        chunks = []
        for key in manifest[name]['parts']:
            if not re.fullmatch('[0-9a-f]{64}', key):
                raise ValueError("Unsafe segment key")
            b = (source/'parts'/f'{key}.bin').read_bytes()
            if sha(b) != key: raise ValueError("Invalid primary compressed part")
            small_size = manifest[name]['smallSize']
            for i, start in enumerate(range(0, len(b), small_size)):
                if (source/'small'/f'{key}-{i}.bin').read_bytes() != b[start:start+small_size]:
                    raise ValueError("Invalid compressed recovery piece")
            chunks.append(b)
        compressed = b''.join(chunks)
        if (len(compressed) != manifest[name]['bytes'] or
            gzip.decompress(compressed) != (source/name).read_bytes() or
            json.loads(config.group(1))['fileSizes'][name] != actual[name]['bytes']):
            raise ValueError("Logical export differs from segmented assets")
    if actual['index.wasm']['bytes'] <= LIMIT:
        raise ValueError("WASM does not need Cloudflare adaptation")
    if out.exists(): raise ValueError("Output already exists")
    shutil.copytree(source, out, ignore=shutil.ignore_patterns('index.wasm','build-info.json'))
    raw = (source/'index.wasm').read_bytes()
    chunks = []
    (out/'wasm-raw').mkdir()
    for offset in range(0, len(raw), RAW_SIZE):
        b = raw[offset:offset+RAW_SIZE]
        h = sha(b)
        (out/'wasm-raw'/f'{h}.bin').write_bytes(b)
        chunks.append({'bytes':len(b), 'sha256':h})
    patch = FALLBACK.replace('__CF_RAW_MANIFEST__',json.dumps(chunks,separators=(',',':')))
    updated_engine = engine.replace(ANCHOR,patch,1)
    (out/'index.js').write_bytes(updated_engine.encode('utf-8'))
    updated_page = page.replace(f'src="index.js?v={actual["index.js"]["sha256"]}"',
                                f'src="index.js?v={sha(updated_engine.encode())}"',1)
    (out/'index.html').write_bytes(updated_page.encode('utf-8'))
    (out/'source-build-info.json').write_bytes(source_info)
    (out/'_headers').write_text(HEADERS,encoding='utf-8')
    output = describe(out)
    if any(item['bytes'] > LIMIT for item in output.values()):
        raise ValueError("At least one Pages asset exceeds 25 MiB")
    for name,item in actual.items():
        if name not in ('index.wasm','index.js','index.html') and output.get(name)!=item:
            raise ValueError(f"Unexpected change to {name}")
    recovered=b''.join((out/'wasm-raw'/f'{x["sha256"]}.bin').read_bytes() for x in chunks)
    if recovered!=raw: raise ValueError("Raw transport altered engine bytes")
    receipt = {
        'schema_version':2,'target':'cloudflare-pages',
        'source_sha':expected,'source_tree':info['source_tree'],
        'engine_version':info['engine_version'],'source_build_info_sha256':sha(source_info),
        'logical_wasm':actual['index.wasm'],'logical_pck':actual['index.pck'],
        'raw_wasm_chunks':chunks,'files':output}
    (out/'build-info.json').write_text(json.dumps(receipt,indent=2)+'\n',encoding='utf-8')
    if describe(out,('build-info.json',))!=output: raise ValueError("Candidate fingerprint mismatch")
    return receipt

if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--source',type=Path,required=True)
    parser.add_argument('--output',type=Path,required=True)
    parser.add_argument('--expected-source',required=True)
    args=parser.parse_args()
    result=create(args.source,args.output,args.expected_source)
    print(json.dumps({k:v for k,v in result.items() if k!='files'},indent=2))
    print('CF_PACKAGE_VERIFIED files=',len(result['files'])+1,'max_asset=',max(x['bytes'] for x in result['files'].values()))
