#!/usr/bin/env node
// Static gate: web_shell mailbox import — no Godot callback objects.
const fs = require('fs');
const html = fs.readFileSync('game/web_shell.html', 'utf8');
const fails = [];
function need(cond, msg) { if (!cond) fails.push(msg); }
const cssPlain = html.replace(/\/\*[\s\S]*?\*\//g, '').replace(/\/\/.*$/gm, '');
need(html.includes('id="pp-import-overlay"'), 'missing #pp-import-overlay');
need(html.includes('id="pp-import-input"'), 'missing #pp-import-input');
need(/<label[^>]*id=["']pp-import-pick["']/.test(html), 'missing #pp-import-pick label');
need(html.includes('__PP_beginImportSave'), 'missing __PP_beginImportSave');
need(html.includes('__PP_cancelImportSave'), 'missing __PP_cancelImportSave');
need(html.includes('__PP_importOverlayOpen'), 'missing __PP_importOverlayOpen');
need(html.includes('id="pp-import-entry"'), 'missing HTML #pp-import-entry button');
need(html.includes('__PP_setImportEntryEnabled'), 'missing __PP_setImportEntryEnabled');
need(html.includes('__PP_importReady'), 'missing __PP_importReady');
need(html.includes('__pp_import_event'), 'missing mailbox __pp_import_event');
need(html.includes('__pp_import_payload'), 'missing mailbox __pp_import_payload');
need(html.includes("__pp_import_event = 'ok'") || html.includes('__pp_import_event = "ok"'), 'finish ok must set mailbox event');
need(html.includes("__pp_import_event = 'cancel'") || html.includes('__pp_import_event = "cancel"'), 'finish cancel must set mailbox event');
need(!html.includes('__pp_import_cb'), 'must not keep __pp_import_cb callback hook');
need(!html.includes('__pp_import_cancel_cb'), 'must not keep __pp_import_cancel_cb');
need(!html.includes('__pp_import_busy_cb'), 'must not keep __pp_import_busy_cb');
need(/id="pp-import-entry"[^>]*\bdisabled\b/.test(html) || html.includes("__PP_setImportEntryEnabled(false)"), 'entry should start disabled until Godot ready');
need(/getElementById\(['"]pp-import-entry['"]\)|#pp-import-entry/.test(html) && html.includes("__PP_beginImportSave"), 'entry should open beginImportSave');
need(html.includes("return 'ok'") || html.includes('return "ok"') || /return overlay\.classList\.contains\('open'\) \? 'ok'/.test(html), 'beginImportSave should return ok/failed string');
need(html.includes("input.addEventListener('cancel'"), 'missing input cancel unlock');
need(!/#pp-import-input\s*\{[^}]*display\s*:\s*none/.test(cssPlain), 'pp-import-input CSS must not use display:none');
need(!/getElementById\(['"]pp_import_input['"]\)[\s\S]{0,200}display\s*=\s*['"]none['"]/.test(html), 'must not recreate hidden pp_import_input');
need(!html.includes("i.id = 'pp_import_input'"), 'legacy dynamic pp_import_input create still present');

need(/<label[^>]*for=["']pp-import-input["'][^>]*id=["']pp-import-pick["']|<label[^>]*id=["']pp-import-pick["'][^>]*for=["']pp-import-input["']/.test(html), 'visible label must use for=pp-import-input');
need(!/#pp-import-input\s*\{[^}]*inset\s*:\s*0/.test(cssPlain), 'file input must not cover button with inset:0');
need(!/#pp-import-input\s*\{[^}]*opacity\s*:\s*0/.test(cssPlain), 'file input must not use opacity:0 overlay');
need(!html.includes('openFilePicker'), 'must not keep openFilePicker click blocker');
need(!/pp-import-pick[\s\S]{0,400}preventDefault/.test(html.replace(/\/\*[\s\S]*?\*\//g,'').replace(/\/\/.*$/gm,'')), 'pp-import-pick must not preventDefault native file click');
need(html.includes('或把存档文件拖到这里') || html.includes('drag') || html.includes('onDrop') || html.includes('drop'), 'must support drag-drop import');
need(html.includes('blurImportFocus') || html.includes('activeElement') && html.includes('aria-hidden'), 'must blur before aria-hidden');
need(/#pp-import-card[^{]*\{[^}]*pointer-events\s*:\s*auto/.test(html) || html.includes('pointer-events: auto'), 'import card/overlay should allow pointer-events');
need(/startGame[\s\S]{0,500}__PP_setImportEntryEnabled\(true\)/.test(html) || /hideBoot\(\)[\s\S]{0,300}__PP_setImportEntryEnabled\(true\)/.test(html), 'page must enable import entry after startGame/hideBoot');
need(html.includes("window.__PP_importReady = true") || html.includes('__PP_importReady = true'), 'page must set __PP_importReady true when enabling');
if (fails.length) {
  console.error('qa/check-import-shell.js 失败');
  for (const f of fails) console.error(' -', f);
  process.exit(2);
}
console.log('qa/check-import-shell.js 通过（文件选择器本体仍待浏览器复测）');
