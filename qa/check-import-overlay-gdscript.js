#!/usr/bin/env node
// Gate: boot must not touch JS bridge for import; mailbox via eval after arm; click-path get_interface OK.
const fs = require('fs');
const gd = fs.readFileSync('game/scripts/main.gd', 'utf8');
const fails = [];
function need(cond, msg) { if (!cond) fails.push(msg); }
need(!/\bbool\s*\(\s*opened\s*\)/.test(gd), 'must not use bool(opened)');
need(!/__PP_beginImportSave\.call\s*\(/.test(gd), 'must NOT use __PP_beginImportSave.call()');
need(gd.includes('win.__PP_beginImportSave()'), 'must call win.__PP_beginImportSave() as method');
need(gd.includes('win.__PP_importOverlayOpen()'), 'overlay open via window interface');
need(gd.includes('win.__PP_cancelImportSave()'), 'cancel via window interface');
need(gd.includes('_arm_import_mailbox_poll'), 'missing mailbox arm');
need(gd.includes('_poll_import_mailbox'), 'missing mailbox poll');
need(gd.includes('__pp_import_event'), 'must read __pp_import_event');
need(gd.includes('__pp_import_payload'), 'must read __pp_import_payload');
need(gd.includes('_on_import_web_file_text'), 'must handle mailbox text via _on_import_web_file_text');
need(!gd.includes('_register_web_import_callbacks'), 'must not register web import callbacks');
need(!gd.includes('_deferred_boot_web_import'), 'must not deferred-boot import JS bridge');
need(!gd.includes('_set_html_import_entry_enabled'), 'Godot must not enable HTML entry (page owns it)');
need(!gd.includes('_import_cb'), 'must not keep _import_cb');
need(!gd.includes('call_deferred("_deferred_boot_web_import")'), 'must not call_deferred boot import');
need(gd.includes('wait_time = 8.0') || gd.includes('wait_time=8.0'), 'must schedule ~8s mailbox arm fallback');

const readyStart = gd.indexOf('func _ready()');
const readyEnd = gd.indexOf('func _build_chrome()');
need(readyStart >= 0 && readyEnd > readyStart, '_ready bounds');
if (readyStart >= 0 && readyEnd > readyStart) {
  const ready = gd.slice(readyStart, readyEnd);
  need(!ready.includes('create_callback'), '_ready must not create_callback');
  need(!ready.includes('JavaScriptBridge.get_interface'), '_ready must not get_interface');
  need(!ready.includes('__PP_setImportEntryEnabled'), '_ready must not set import entry');
  need(!ready.includes('_start_import_mailbox_poll'), '_ready must not start mailbox poll immediately');
  need(!ready.includes('_poll_import_mailbox'), '_ready must not poll mailbox');
  need(ready.includes('_request_persistent_storage'), 'keep persist eval');
  need(ready.includes('_publish_qa_hook'), 'keep QA eval');
  need(ready.includes('_arm_import_mailbox_poll'), '_ready may schedule arm timer');
}

const pollStart = gd.indexOf('func _poll_import_mailbox');
const pollEnd = gd.indexOf('func _clear_import_mailbox_eval');
need(pollStart >= 0 && pollEnd > pollStart, 'poll bounds');
if (pollStart >= 0 && pollEnd > pollStart) {
  const poll = gd.slice(pollStart, pollEnd);
  need(poll.includes('JavaScriptBridge.eval'), 'poll must use eval');
  need(!/JavaScriptBridge\.get_interface/.test(poll), 'poll must not get_interface');
  need(!poll.includes('JavaScriptBridge.create_callback'), 'poll must not create_callback');
}

const start = gd.indexOf('func _js_flag_on');
const end = gd.indexOf('func _notify_save_result');
need(start >= 0 && end > start, 'import helper bounds');
if (start >= 0 && end > start) {
  const block = gd.slice(start, end);
  need(!block.includes('JavaScriptBridge.create_callback'), 'import helpers must not use create_callback');
  need(!/[A-Za-z0-9_\)]\.call\s*\(/.test(block), 'import helpers must not use .call()');
}
need(/func _hide_settings[\s\S]*_force_close_import_ui[\s\S]*settings_layer\.visible = false/.test(gd), 'Close must force-close then hide');
const allCc = gd.match(/JavaScriptBridge\.create_callback/g) || [];
need(allCc.length === 1, 'exactly one create_callback allowed (photo upload), got ' + allCc.length);
if (fails.length) {
  console.error('qa/check-import-overlay-gdscript.js 失败');
  for (const f of fails) console.error(' -', f);
  process.exit(2);
}
console.log('qa/check-import-overlay-gdscript.js 通过（浏览器启动/导入仍待复测）');
