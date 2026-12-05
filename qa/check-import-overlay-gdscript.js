#!/usr/bin/env node
// Gate: import overlay GDScript must not use bool(evalResult); must verify overlay open via string sentinel.
const fs = require('fs');
const gd = fs.readFileSync('game/scripts/main.gd', 'utf8');
const fails = [];
function need(cond, msg) { if (!cond) fails.push(msg); }
need(!/\bbool\s*\(\s*opened\s*\)/.test(gd), 'must not use bool(opened) on JavaScriptBridge.eval result');
need(gd.includes('_begin_web_import_overlay'), 'missing _begin_web_import_overlay');
need(gd.includes('_force_close_import_ui'), 'missing _force_close_import_ui');
need(gd.includes('_web_import_overlay_open'), 'missing _web_import_overlay_open');
need(gd.includes("__PP_beginImportSave.call") || gd.includes('__PP_beginImportSave.call()'), 'should call begin via JavaScriptObject.call');
need(gd.includes("str(v).strip_edges() == \"1\"") || gd.includes("str(v).strip_edges() == '1'"), 'overlay open check must compare string sentinel');
// Close must clear busy even when overlay never opened
need(/func _hide_settings[\s\S]*_force_close_import_ui[\s\S]*settings_layer\.visible = false/.test(gd), 'Close must force-close import ui then hide settings');
if (fails.length) {
  console.error('qa/check-import-overlay-gdscript.js 失败');
  for (const f of fails) console.error(' -', f);
  process.exit(2);
}
console.log('qa/check-import-overlay-gdscript.js 通过（浏览器打开层仍待复测）');
