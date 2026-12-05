#!/usr/bin/env node
const fs = require('fs');
const path = 'game/web_shell.html';
const html = fs.readFileSync(path, 'utf8');
const need = ['$GODOT_URL', '$GODOT_CONFIG', '$GODOT_THREADS_ENABLED', '$GODOT_HEAD_INCLUDE', 'new Engine', 'startGame', 'id="canvas"'];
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
if (fail) process.exit(2);
console.log('qa/check-shell-source.js 通过');
