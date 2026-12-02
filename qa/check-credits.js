// 核对样本致谢：credits.json、index.json、SAMPLE-SOURCES.md、docs/CREDITS.md。
// 用法（仓库根目录）：node qa/check-credits.js
const fs = require("fs");
const path = require("path");
const { generateMarkdown, CREDITS_JSON, OUT, ROOT } = require("./generate-credits-md.js");

const errors = [];
function fail(msg) {
  errors.push(msg);
}

function read(rel) {
  const p = path.join(ROOT, rel);
  if (!fs.existsSync(p)) {
    fail(`缺少文件 ${rel}`);
    return null;
  }
  return fs.readFileSync(p, "utf8");
}

const creditsRaw = read("game/samples/credits.json");
const indexRaw = read("game/samples/index.json");
const sourcesRaw = read("docs/SAMPLE-SOURCES.md");
const mdRaw = read("docs/CREDITS.md");
if (!creditsRaw || !indexRaw || !sourcesRaw || !mdRaw) {
  finish();
}

let credits, index;
try {
  credits = JSON.parse(creditsRaw);
} catch (e) {
  fail(`game/samples/credits.json 不是合法 JSON：${e.message}`);
}
try {
  index = JSON.parse(indexRaw);
} catch (e) {
  fail(`game/samples/index.json 不是合法 JSON：${e.message}`);
}
if (!credits || !index) finish();

if (typeof credits !== "object" || Array.isArray(credits) || !Array.isArray(credits.items)) {
  fail("credits.json 须为含 items 数组的对象");
  finish();
}
if (!Array.isArray(index)) {
  fail("index.json 须为数组");
  finish();
}

const items = credits.items;
const creditFiles = items.map((it) => String(it.file || ""));
const indexFiles = index.map((it) => String(it.file || ""));

if (items.length !== 19) {
  fail(`credits.json 应为 19 条，实际 ${items.length}`);
}
if (index.length !== 19) {
  fail(`index.json 应为 19 条，实际 ${index.length}`);
}

const creditSet = new Set(creditFiles);
const indexSet = new Set(indexFiles);
for (const f of indexSet) {
  if (!creditSet.has(f)) fail(`index.json 中的 ${f} 在 credits.json 中缺失`);
}
for (const f of creditSet) {
  if (!indexSet.has(f)) fail(`credits.json 中的 ${f} 不在 index.json（试玩样本库）里`);
}
if (creditSet.has("sample_duck_01.jpg") || indexSet.has("sample_duck_01.jpg")) {
  fail("未使用的鸭子样本 sample_duck_01.jpg 不应出现在 credits.json 或 index.json");
}

const seen = new Set();
items.forEach((it, i) => {
  const file = String(it.file || "");
  const label = String(it.label || "");
  const license = String(it.license || "");
  const source = String(it.source || "");
  if (!file) fail(`credits.items[${i}] 缺少 file`);
  if (seen.has(file)) fail(`credits.json 重复文件 ${file}`);
  seen.add(file);
  if (!label) fail(`${file} 缺少 label`);
  if (it.author === "") {
    fail(`${file} 的 author 为空字符串，取不到时应为 null，不要编造或留空串`);
  } else if (it.author !== null && typeof it.author !== "string") {
    fail(`${file} 的 author 应为字符串或 null，实际是 ${typeof it.author}`);
  } else if (typeof it.author === "string" && it.author.trim() === "") {
    fail(`${file} 的 author 为空白，取不到时应为 null`);
  }
  if (!license) fail(`${file} 缺少 license`);
  if (!source) fail(`${file} 缺少 source`);
  else if (!/commons\.wikimedia\.org/i.test(source)) {
    fail(`${file} 的 source 不是 Wikimedia Commons URL：${source}`);
  }
});

if (!sourcesRaw.includes("共 19 张")) {
  fail("docs/SAMPLE-SOURCES.md 应写明「共 19 张」");
}
if (sourcesRaw.includes("共 20 张")) {
  fail("docs/SAMPLE-SOURCES.md 仍写着「共 20 张」");
}
if (/sample_duck_01\.jpg/.test(sourcesRaw)) {
  fail("docs/SAMPLE-SOURCES.md 仍含未使用的鸭子样本 sample_duck_01.jpg");
}
for (const f of indexFiles) {
  if (!sourcesRaw.includes(f)) {
    fail(`docs/SAMPLE-SOURCES.md 未登记 ${f}`);
  }
}

const expectedMd = generateMarkdown(credits);
if (mdRaw !== expectedMd) {
  fail("docs/CREDITS.md 与 qa/generate-credits-md.js 根据 credits.json 生成的内容不一致；请运行 node qa/generate-credits-md.js，不要手改产物");
}
if (/sample_duck_01\.jpg/.test(mdRaw)) {
  fail("docs/CREDITS.md 仍含未使用的鸭子样本");
}

function finish() {
  if (errors.length) {
    console.error("qa/check-credits.js 失败：");
    for (const e of errors) console.error("- " + e);
    process.exit(1);
  }
  console.log("qa/check-credits.js 通过：19 张样本与 credits.json、SAMPLE-SOURCES.md、docs/CREDITS.md 一致。");
  process.exit(0);
}

finish();
