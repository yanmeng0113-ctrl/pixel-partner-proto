#!/usr/bin/env node
// Gate: import callbacks must not register synchronously in _ready; use deferred/post-frame.
const fs = require('fs');
const gd = fs.readFileSync('game/scripts/main.gd', 'utf8');
const fails = [];
function need(cond, msg) { if (!cond) fails.push(msg); }
need(!/\bbool\s*\(\s*opened\s*\)/.test(gd), 'must not use bool(opened)');
need(!/__PP_beginImportSave\.call\s*\(/.test(gd), 'must NOT use __PP_beginImportSave.call()');
need(gd.includes('win.__PP_beginImportSave()'), 'must call win.__PP_beginImportSave() as method');
need(gd.includes('win.__PP_importOverlayOpen()'), 'overlay open via window interface');
need(gd.includes('win.__PP_cancelImportSave()'), 'cancel via window interface');
need(gd.includes('_deferred_boot_web_import'), 'missing deferred boot import');
need(gd.includes('call_deferred("_deferred_boot_web_import")'), 'must call_deferred boot import');
const readyStart = gd.indexOf('func _ready()');
const readyEnd = gd.indexOf('func _build_chrome()');
need(readyStart >= 0 && readyEnd > readyStart, '_ready bounds');
if (readyStart >= 0 && readyEnd > readyStart) {
  const ready = gd.slice(readyStart, readyEnd);
  need(!ready.includes('_register_web_import_callbacks()'), '_ready must not sync-register web import callbacks');
  need(ready.includes('call_deferred("_deferred_boot_web_import")'), '_ready must defer web import boot');
}
const start = gd.indexOf('func _js_flag_on');
const end = gd.indexOf('func _notify_save_result');
need(start >= 0 && end > start, 'import helper bounds');
if (start >= 0 && end > start) {
  const block = gd.slice(start, end);
  need(!block.includes('JavaScriptBridge.eval'), 'import helpers must not use JavaScriptBridge.eval');
}
need(gd.includes('_set_html_import_entry_enabled'), 'missing HTML entry enable helper');
need(gd.includes('__PP_setImportEntryEnabled') || gd.includes('_set_html_import_entry_enabled(true)'), 'must enable HTML entry after ready');
need(/func _hide_settings[\s\S]*_force_close_import_ui[\s\S]*settings_layer\.visible = false/.test(gd), 'Close must force-close then hide');
if (fails.length) {
  console.error('qa/check-import-overlay-gdscript.js 失败');
  for (const f of fails) console.error(' -', f);
  process.exit(2);
}
console.log('qa/check-import-overlay-gdscript.js 通过（浏览器启动/导入仍待复测）');
