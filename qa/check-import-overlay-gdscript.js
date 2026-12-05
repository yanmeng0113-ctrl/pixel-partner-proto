#!/usr/bin/env node
// Gate: import path must use mailbox + Timer poll; no create_callback on import helpers.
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
need(gd.includes('_poll_import_mailbox'), 'missing mailbox poll');
need(gd.includes('_start_import_mailbox_poll'), 'missing mailbox poll start');
need(gd.includes('__pp_import_event'), 'must read __pp_import_event');
need(gd.includes('__pp_import_payload'), 'must read __pp_import_payload');
need(gd.includes('_on_import_web_file_text'), 'must handle mailbox text via _on_import_web_file_text');
need(!gd.includes('_register_web_import_callbacks'), 'must not register web import callbacks');
need(!gd.includes('_import_cb'), 'must not keep _import_cb');
need(!gd.includes('_import_cancel_cb'), 'must not keep _import_cancel_cb');
need(!gd.includes('_import_busy_cb'), 'must not keep _import_busy_cb');
const readyStart = gd.indexOf('func _ready()');
const readyEnd = gd.indexOf('func _build_chrome()');
need(readyStart >= 0 && readyEnd > readyStart, '_ready bounds');
if (readyStart >= 0 && readyEnd > readyStart) {
  const ready = gd.slice(readyStart, readyEnd);
  need(!ready.includes('create_callback'), '_ready must not create_callback');
  need(ready.includes('call_deferred("_deferred_boot_web_import")'), '_ready must defer web import boot');
}
const start = gd.indexOf('func _js_flag_on');
const end = gd.indexOf('func _notify_save_result');
need(start >= 0 && end > start, 'import helper bounds');
if (start >= 0 && end > start) {
  const block = gd.slice(start, end);
  need(!block.includes('JavaScriptBridge.eval'), 'import helpers must not use JavaScriptBridge.eval');
  need(!block.includes('JavaScriptBridge.create_callback'), 'import helpers must not use create_callback');
  need(!/[A-Za-z0-9_\)]\.call\s*\(/.test(block), 'import helpers must not use .call()');
}
need(gd.includes('_set_html_import_entry_enabled'), 'missing HTML entry enable helper');
need(gd.includes('__PP_setImportEntryEnabled') || gd.includes('_set_html_import_entry_enabled(true)'), 'must enable HTML entry after ready');
need(/func _hide_settings[\s\S]*_force_close_import_ui[\s\S]*settings_layer\.visible = false/.test(gd), 'Close must force-close then hide');
// create_callback may remain only for photo upload path
const allCc = gd.match(/JavaScriptBridge\.create_callback/g) || [];
need(allCc.length === 1, 'exactly one create_callback allowed (photo upload), got ' + allCc.length);
if (fails.length) {
  console.error('qa/check-import-overlay-gdscript.js 失败');
  for (const f of fails) console.error(' -', f);
  process.exit(2);
}
console.log('qa/check-import-overlay-gdscript.js 通过（浏览器启动/导入仍待复测）');
