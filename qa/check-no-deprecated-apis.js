#!/usr/bin/env node
// Fail if GDScript still uses APIs removed when custom web templates build with deprecated=no.
// Live boot break (2026-12-05): Image.create vanished → main.gd parse error under megalean template.
const fs = require('fs');
const path = require('path');

const root = path.join(__dirname, '..', 'game');
const banned = [
  {
    re: /\bImage\.create\s*\(/g,
    hint: 'use Image.create_empty(...) (Image.create removed when deprecated=no)',
  },
];

function walk(dir, out = []) {
  for (const ent of fs.readdirSync(dir, { withFileTypes: true })) {
    if (ent.name === '.godot' || ent.name === 'export_templates') continue;
    const p = path.join(dir, ent.name);
    if (ent.isDirectory()) walk(p, out);
    else if (ent.name.endsWith('.gd')) out.push(p);
  }
  return out;
}

const files = walk(root);
const failures = [];
for (const file of files) {
  const text = fs.readFileSync(file, 'utf8');
  for (const rule of banned) {
    rule.re.lastIndex = 0;
    let m;
    while ((m = rule.re.exec(text))) {
      const line = text.slice(0, m.index).split(/\n/).length;
      failures.push(`${path.relative(path.join(__dirname, '..'), file)}:${line}: ${m[0]} — ${rule.hint}`);
    }
  }
}

if (failures.length) {
  console.error('qa/check-no-deprecated-apis.js 失败（megalean deprecated=no 会在现网炸）：');
  for (const f of failures) console.error(' -', f);
  process.exit(2);
}
console.log('qa/check-no-deprecated-apis.js 通过：', files.length, '个 .gd');
