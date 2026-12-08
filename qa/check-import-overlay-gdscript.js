#!/usr/bin/env node
// Gate: import path must use eval only — no get_interface; hide settings clears busy first.
const fs = require('fs');
const gd = fs.readFileSync('game/scripts/main.gd', 'utf8');
const fails = [];
function need(cond, msg) { if (!cond) fails.push(msg); }
need(!/\bbool\s*\(\s*opened\s*\)/.test(gd), 'must not use bool(opened)');
need(!/__PP_beginImportSave\.call\s*\(/.test(gd), 'must NOT use __PP_beginImportSave.call()');
need(gd.includes('_arm_import_mailbox_poll'), 'missing mailbox arm');
need(gd.includes('_poll_import_mailbox'), 'missing mailbox poll');
need(gd.includes('__pp_import_event'), 'must read __pp_import_event');
need(gd.includes('__pp_import_payload'), 'must read __pp_import_payload');
need(gd.includes('_on_import_web_file_text'), 'must handle mailbox text via _on_import_web_file_text');
need(!gd.includes('_register_web_import_callbacks'), 'must not register web import callbacks');
need(!gd.includes('_deferred_boot_web_import'), 'must not deferred-boot import JS bridge');
need(!gd.includes('_set_html_import_entry_enabled'), 'Godot must not enable HTML entry (page owns it)');
need(!gd.includes('_import_cb'), 'must not keep _import_cb');
need(!gd.includes('func _web_window'), 'must not keep _web_window helper');
need(gd.includes('wait_time = 8.0') || gd.includes('wait_time=8.0'), 'must schedule ~8s mailbox arm fallback');
need(gd.includes('__PP_beginImportSave'), 'must invoke __PP_beginImportSave via eval');
need(gd.includes('__PP_cancelImportSave'), 'must invoke __PP_cancelImportSave via eval');

const readyStart = gd.indexOf('func _ready()');
const readyEnd = gd.indexOf('func _build_chrome()');
need(readyStart >= 0 && readyEnd > readyStart, '_ready bounds');
if (readyStart >= 0 && readyEnd > readyStart) {
  const ready = gd.slice(readyStart, readyEnd);
  need(!ready.includes('create_callback'), '_ready must not create_callback');
  need(!ready.includes('JavaScriptBridge.get_interface'), '_ready must not get_interface');
  need(!ready.includes('__PP_setImportEntryEnabled'), '_ready must not set import entry');
  need(!ready.includes('_start_import_mailbox_poll'), '_ready must not start mailbox poll immediately');
  need(!ready.includes('_start_upload_mailbox_poll'), '_ready must not start upload polling');
  need(ready.includes('_request_persistent_storage'), 'keep persist eval');
  need(ready.includes('_publish_qa_hook'), 'keep QA eval');
}

const start = gd.indexOf('func _js_flag_on');
const end = gd.indexOf('func _notify_save_result');
need(start >= 0 && end > start, 'import helper bounds');
if (start >= 0 && end > start) {
  const block = gd.slice(start, end);
  need(!block.includes('JavaScriptBridge.create_callback'), 'import helpers must not use create_callback');
  need(!block.includes('JavaScriptBridge.get_interface'), 'import helpers must not use get_interface');
  need(!/[A-Za-z0-9_\)]\.call\s*\(/.test(block), 'import helpers must not use .call()');
  need(block.includes('JavaScriptBridge.eval'), 'import helpers must use eval');
  need(/JavaScriptBridge\.eval\([\s\S]*?,\s*true\s*\)/.test(block), 'import eval should use global context true');
  need(block.includes('_begin_web_import_overlay'), 'missing begin overlay helper');
  need(block.includes('_force_close_import_ui'), 'missing force close helper');
}

const hideStart = gd.indexOf('func _hide_settings');
const hideEnd = gd.indexOf('func _confirm_reset');
need(hideStart >= 0 && hideEnd > hideStart, 'hide_settings bounds');
if (hideStart >= 0 && hideEnd > hideStart) {
  const hide = gd.slice(hideStart, hideEnd);
  need(hide.includes('_import_ui_busy = false'), 'hide_settings must clear busy first');
  need(/settings_layer\.visible\s*=\s*false/.test(hide), 'hide_settings must hide layer');
  const busyIdx = hide.indexOf('_import_ui_busy = false');
  const visIdx = hide.indexOf('settings_layer.visible = false');
  need(busyIdx >= 0 && visIdx > busyIdx, 'busy clear must precede settings hide');
}

const allCc = gd.match(/JavaScriptBridge\.create_callback/g) || [];
need(allCc.length === 0, 'release template requires zero create_callback calls, got ' + allCc.length);
need(!/JavaScriptBridge\.get_interface\s*\(/.test(gd), 'release template must not use get_interface');
need(gd.includes('_poll_upload_mailbox') && gd.includes('__pp_upload_mailbox'), 'photo upload must use a token mailbox');
need(!gd.includes('__pp_upload_cb'), 'photo upload must not depend on a JavaScriptObject callback');
if (fails.length) {
  console.error('qa/check-import-overlay-gdscript.js 失败');
  for (const f of fails) console.error(' -', f);
  process.exit(2);
}
console.log('qa/check-import-overlay-gdscript.js 通过（浏览器启动/导入仍待复测）');
