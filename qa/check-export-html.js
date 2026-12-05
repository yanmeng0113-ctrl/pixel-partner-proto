#!/usr/bin/env node
// 校验导出/现网 HTML：不得残留错误占位符，须含 Godot 4.4 启动结构。
// 用法：node qa/check-export-html.js <index.html>
// 退出码：0 通过；1 用法/IO；2 结构失败（发布不可用）
const fs = require('fs');

const path = process.argv[2];
if (!path) {
  console.error('用法: node qa/check-export-html.js <index.html>');
  process.exit(1);
}
let html;
try {
  html = fs.readFileSync(path, 'utf8');
} catch (e) {
  console.error('无法读取', path, e.message);
  process.exit(1);
}

const failures = [];
function fail(msg) { failures.push(msg); }

// 错误的自定义占位符（Godot 不会替换）
if (html.includes('$GODOT_HEAD') && !html.includes('$GODOT_HEAD_INCLUDE')) {
  // bare $GODOT_HEAD is bad; HEAD_INCLUDE alone before replace would still be bad if unreplaced in export
}
if (/\$GODOT_HEAD(?!_INCLUDE)/.test(html)) fail('残留非法占位符 $GODOT_HEAD（Godot 4.4 不会替换）');
if (html.includes('$GODOT_BODY')) fail('残留非法占位符 $GODOT_BODY（Godot 4.4 不会替换）');

// 导出后不应再留下可替换占位符
const unreplaced = html.match(/\$GODOT_[A-Z0-9_]+/g) || [];
if (unreplaced.length) fail('导出 HTML 仍含未替换占位符: ' + [...new Set(unreplaced)].join(', '));

if (!/id=["']canvas["']/.test(html) && !/<canvas[\s>]/.test(html)) fail('缺少 canvas#canvas');
if (!/\.js["']/.test(html) && !/script\s+src=/.test(html)) fail('缺少 index.js / GODOT_URL 脚本');
if (!/new\s+Engine\s*\(/.test(html)) fail('缺少 new Engine(...)');
if (!/\.startGame\s*\(/.test(html)) fail('缺少 engine.startGame(...)');
if (!/GODOT_CONFIG/.test(html)) fail('缺少 GODOT_CONFIG');

if (/id=["']pp-rotate["']/.test(html) || /请横屏/.test(html)) fail('残留竖屏拦截 #pp-rotate / 「请横屏」');

if (failures.length) {
  console.error('qa/check-export-html.js 失败：' + path);
  for (const f of failures) console.error(' -', f);
  process.exit(2);
}
console.log('qa/check-export-html.js 通过：', path);
