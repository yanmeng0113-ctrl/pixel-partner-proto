#!/usr/bin/env node
const fs = require('fs');
const path = 'game/web_shell.html';
const html = fs.readFileSync(path, 'utf8');
const need = ['$GODOT_URL', '$GODOT_CONFIG', '$GODOT_THREADS_ENABLED', '$GODOT_HEAD_INCLUDE', 'new Engine', 'startGame', 'id="canvas"', 'pp-import-input', '__PP_beginImportSave', '__PP_cancelImportSave', '__PP_importOverlayOpen', 'pp-import-entry', '__PP_setImportEntryEnabled', '__PP_setImportEntrySuppressed', '__PP_importReady', '__pp_import_event', '__pp_import_payload', 'pp-overlay-block', 'pp-photo-overlay', 'pp_file_input'];
const bad = ['$GODOT_BODY', '$GODOT_HEAD\n', '$GODOT_HEAD<'];
let fail = false;
for (const n of need) {
  if (!html.includes(n) && !(n === '$GODOT_HEAD\n')) {
    // startGame may be .startGame
    if (n === 'startGame' && html.includes('startGame')) continue;
    if (n === 'new Engine' && /new\s+Engine/.test(html)) continue;
    console.error('缺少', n);
    fail = true;
  }
}
if (/\$GODOT_HEAD(?!_INCLUDE)/.test(html)) { console.error('非法 $GODOT_HEAD'); fail = true; }
if (html.includes('$GODOT_BODY')) { console.error('非法 $GODOT_BODY'); fail = true; }

if (!html.includes('id="pp-import-input"')) { console.error('缺少预置 #pp-import-input'); fail = true; }
if (html.includes("i.id = 'pp_import_input'")) { console.error('shell 不应再动态拼 pp_import_input'); fail = true; }
if (!/<label[^>]*for=["']pp-import-input["'][^>]*id=["']pp-import-pick["']|<label[^>]*id=["']pp-import-pick["'][^>]*for=["']pp-import-input["']/.test(html)) { console.error('缺少 for=pp-import-input 的可见 #pp-import-pick'); fail = true; }
const cssPlain = html.replace(/\/\*[\s\S]*?\*\//g, '');
if (/#pp-import-input\s*\{[^}]*opacity\s*:\s*0/.test(cssPlain)) { console.error('#pp-import-input 不应 opacity:0 铺满'); fail = true; }
if (/#pp-import-input\s*\{[^}]*inset\s*:\s*0/.test(cssPlain)) { console.error('#pp-import-input 不应 inset:0 铺满'); fail = true; }
if (html.includes('openFilePicker')) { console.error('不应保留 openFilePicker'); fail = true; }
if (!html.includes('acceptJsonFile') && !html.includes('dataTransfer')) { console.error('缺少拖放导入'); fail = true; }
if (!html.includes('blurImportFocus') && !(html.includes('aria-hidden') && html.includes('.blur('))) { console.error('关闭层前应 blur 焦点'); fail = true; }
if (fail) process.exit(2);
console.log('qa/check-shell-source.js 通过');
