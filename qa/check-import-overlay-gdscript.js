#!/usr/bin/env node
// Gate: import must use get_interface method calls; never GDScript Object.call / eval DOM checks.
const fs = require('fs');
const gd = fs.readFileSync('game/scripts/main.gd', 'utf8');
const fails = [];
function need(cond, msg) { if (!cond) fails.push(msg); }
need(!/\bbool\s*\(\s*opened\s*\)/.test(gd), 'must not use bool(opened)');
need(!/__PP_beginImportSave\.call\s*\(/.test(gd), 'must NOT use __PP_beginImportSave.call() (GDScript Object.call)');
need(gd.includes('win.__PP_beginImportSave()'), 'must call win.__PP_beginImportSave() as method');
need(gd.includes('_register_web_import_callbacks'), 'missing _register_web_import_callbacks');
need(gd.includes('_force_close_import_ui'), 'missing _force_close_import_ui');
need(gd.includes('_web_import_overlay_open'), 'missing _web_import_overlay_open');
need(gd.includes('win.__PP_importOverlayOpen()'), 'overlay open must use win.__PP_importOverlayOpen()');
need(gd.includes('win.__PP_cancelImportSave()'), 'cancel must use win.__PP_cancelImportSave()');
// import helper block should not use JavaScriptBridge.eval
const start = gd.indexOf('func _js_flag_on');
const end = gd.indexOf('func _notify_save_result');
need(start >= 0 && end > start, 'import helper block bounds');
if (start >= 0 && end > start) {
  const block = gd.slice(start, end);
  need(!block.includes('JavaScriptBridge.eval'), 'import helpers must not use JavaScriptBridge.eval');
}
need(/func _hide_settings[\s\S]*_force_close_import_ui[\s\S]*settings_layer\.visible = false/.test(gd), 'Close must force-close then hide');
need(gd.includes('_register_web_import_callbacks()'), 'callbacks must be registered (ready/path)');
if (fails.length) {
  console.error('qa/check-import-overlay-gdscript.js 失败');
  for (const f of fails) console.error(' -', f);
  process.exit(2);
}
console.log('qa/check-import-overlay-gdscript.js 通过（浏览器打开层仍待复测）');
