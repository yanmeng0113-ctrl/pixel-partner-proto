#!/usr/bin/env node
// Inspect the shipped Web ABI without instantiating Godot or running a browser.
// Dependencies are pinned to Godot 4.4.1's platform/web/javascript_bridge_singleton.cpp:
// https://github.com/godotengine/godot/blob/4.4.1-stable/platform/web/javascript_bridge_singleton.cpp
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const dependencies = {
  eval: ['godot_js_eval'],
  download_buffer: ['godot_js_os_download_buffer'],
  create_callback: ['godot_js_wrapper_create_cb', 'godot_js_wrapper_object_set_cb_ret'],
  get_interface: ['godot_js_wrapper_interface_get'],
};

// Ignore GDScript comments and string literals, including the inline JS bodies.
// Preserve line breaks so a missing ABI entry reports the original call site.
function codeOnly(source) {
  return source.replace(/#[^\n]*|"""(?:\\[\s\S]|(?!""")[\s\S])*"""|'''(?:\\[\s\S]|(?!''')[\s\S])*'''|"(?:\\[\s\S]|[^"\\])*"|'(?:\\[\s\S]|[^'\\])*'/g,
    match => match.replace(/[^\n]/g, ' '));
}

function bridgeCalls(project) {
  const calls = [];
  function visit(directory) {
    for (const entry of fs.readdirSync(directory, { withFileTypes: true }).sort((a, b) => a.name.localeCompare(b.name))) {
      if (entry.name.startsWith('.')) continue;
      const filename = path.join(directory, entry.name);
      if (entry.isDirectory()) visit(filename);
      else if (entry.isFile() && entry.name.endsWith('.gd')) {
        const source = codeOnly(fs.readFileSync(filename, 'utf8'));
        for (const match of source.matchAll(/\bJavaScriptBridge\s*\.\s*(\w+)\s*\(/g)) {
          calls.push({ method: match[1], file: path.relative(project, filename), line: source.slice(0, match.index).split('\n').length });
        }
      }
    }
  }
  visit(project);
  return calls;
}

function check(project, directory) {
  const calls = bridgeCalls(project);
  // WebAssembly.Module compiles/validates the bytes only; no imports are provided,
  // no engine is instantiated, and no DOM, browser, or network is involved.
  const module = new WebAssembly.Module(fs.readFileSync(path.join(directory, 'index.wasm')));
  const imports = WebAssembly.Module.imports(module);
  const functions = new Set(imports.filter(item => item.module === 'env' && item.kind === 'function').map(item => item.name));
  const javascript = fs.readFileSync(path.join(directory, 'index.js'), 'utf8');
  new vm.Script(javascript, { filename: 'index.js' }); // Syntax check only.
  const importObject = javascript.match(/\b(?:var|let|const)\s+wasmImports\s*=\s*\{([^{}]*)\}/);
  if (!importObject) throw new Error('index.js has no supported Godot 4.4.1 wasmImports object');
  const errors = [];
  for (const call of calls) {
    const needed = dependencies[call.method];
    const at = `${call.file}:${call.line} JavaScriptBridge.${call.method}`;
    if (!needed) {
      errors.push(`${at}: no pinned ABI mapping; review this method before release`);
      continue;
    }
    for (const name of needed) {
      if (!functions.has(name)) errors.push(`${at}: index.wasm does not import env.${name}`);
      const binding = importObject[1].match(new RegExp(`(?:^|,)\\s*["']?${name}["']?\\s*:\\s*([\\w$]+)\\s*(?=,|$)`));
      if (!binding || !new RegExp(`\\bfunction\\s+${binding[1]}\\s*\\(`).test(javascript)) {
        errors.push(`${at}: index.js has no implemented wasmImports binding for ${name}`);
      }
    }
  }
  if (errors.length) throw new Error(errors.join('\n'));
  return { methods: [...new Set(calls.map(call => call.method))].sort(), calls: calls.length, wasm_imports: imports.length };
}

if (require.main === module) {
  try {
    if (process.argv.length !== 4) throw new Error('Usage: node check-web-runtime-bridge.cjs <archived-game-directory> <exported-web-directory>');
    console.log('WEB_RUNTIME_BRIDGE_PASS ' + JSON.stringify(check(process.argv[2], process.argv[3])));
  } catch (error) {
    console.error('WEB_RUNTIME_BRIDGE_FAIL: ' + error.message);
    process.exitCode = 1;
  }
}

module.exports = { bridgeCalls, check };
