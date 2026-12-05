#!/usr/bin/env node
const fs = require('fs');
const path = 'game/web_shell.html';
const html = fs.readFileSync(path, 'utf8');
const need = ['$GODOT_URL', '$GODOT_CONFIG', '$GODOT_THREADS_ENABLED', '$GODOT_HEAD_INCLUDE', 'new Engine', 'startGame', 'id="canvas"', 'pp-import-input', '__PP_beginImportSave', '__PP_cancelImportSave', '__PP_importOverlayOpen', 'pp-import-entry', '__PP_setImportEntryEnabled', '__PP_importReady', '__pp_import_event', '__pp_import_payload'];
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
if (!/<label[^>]*id=["']pp-import-pick["'][^>]*>[\s\S]*id=["']pp-import-input["']/.test(html)) { console.error('缺少内含 #pp-import-input 的 #pp-import-pick label'); fail = true; }
if (!html.includes('showPicker')) { console.error('缺少 input.showPicker 加固'); fail = true; }
if (fail) process.exit(2);
console.log('qa/check-shell-source.js 通过');
