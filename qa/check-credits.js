// 核对样本致谢：credits.json、index.json、SAMPLE-SOURCES.md、docs/CREDITS.md。
// 用法（仓库根目录）：node qa/check-credits.js
const fs = require("fs");
const path = require("path");
const { generateMarkdown, CREDITS_JSON, OUT, ROOT } = require("./generate-credits-md.js");

const EXPECTED_REPO_URL = "https://github.com/yanmeng0113-ctrl/pixel-partner-proto";
const EXPECTED_CREDITS_DOC_URL = "https://github.com/yanmeng0113-ctrl/pixel-partner-proto/blob/main/docs/CREDITS.md";

const LICENSE_URLS = {
  "CC BY 2.0": "https://creativecommons.org/licenses/by/2.0/",
  "CC BY 4.0": "https://creativecommons.org/licenses/by/4.0/",
  "CC BY-SA 3.0": "https://creativecommons.org/licenses/by-sa/3.0/",
  "CC BY-SA 4.0": "https://creativecommons.org/licenses/by-sa/4.0/",
};

// 与 game/scripts/main.gd 中 _is_safe_credit_url 同一套规则：
// https，且主机为 commons.wikimedia.org、creativecommons.org，
// 或 github.com 且路径以 /yanmeng0113-ctrl/ 开头。
function isSafeCreditUrl(url) {
  if (typeof url !== "string") return false;
  const s = url.trim();
  if (!s) return false;
  if (s.slice(0, 8).toLowerCase() !== "https://") return false;
  for (let i = 0; i < s.length; i++) {
    const code = s.charCodeAt(i);
    if (code <= 32 || code === 92 || code === 127) return false;
  }
  if (s.includes("@")) return false;
  const rest = s.slice(8);
  if (!rest || rest.startsWith("/") || rest.startsWith("[")) return false;
  const slash = rest.indexOf("/");
  const hostport = slash < 0 ? rest : rest.slice(0, slash);
  const pathAndMore = slash < 0 ? "/" : rest.slice(slash);
  if (!hostport) return false;
  let host = hostport;
  const colon = hostport.indexOf(":");
  if (colon >= 0) {
    const port = hostport.slice(colon + 1);
    host = hostport.slice(0, colon);
    if (port !== "443") return false;
  }
  host = host.toLowerCase();
  if (host !== "commons.wikimedia.org" && host !== "creativecommons.org" && host !== "github.com") {
    return false;
  }
  if (host === "github.com") {
    let pathOnly = pathAndMore;
    const q = pathOnly.indexOf("?");
    if (q >= 0) pathOnly = pathOnly.slice(0, q);
    const h = pathOnly.indexOf("#");
    if (h >= 0) pathOnly = pathOnly.slice(0, h);
    return pathOnly.startsWith("/yanmeng0113-ctrl/");
  }
  return true;
}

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

if (typeof credits.repo_url !== "string" || credits.repo_url.trim() === "") {
  fail("credits.json 缺少顶层 repo_url");
} else if (credits.repo_url !== EXPECTED_REPO_URL) {
  fail(`credits.json 的 repo_url 应为 ${EXPECTED_REPO_URL}，实际是 ${credits.repo_url}`);
} else if (!isSafeCreditUrl(credits.repo_url)) {
  fail(`credits.json 的 repo_url 未通过白名单：${credits.repo_url}`);
}

if (typeof credits.credits_doc_url !== "string" || credits.credits_doc_url.trim() === "") {
  fail("credits.json 缺少顶层 credits_doc_url");
} else if (credits.credits_doc_url !== EXPECTED_CREDITS_DOC_URL) {
  fail(`credits.json 的 credits_doc_url 应为 ${EXPECTED_CREDITS_DOC_URL}，实际是 ${credits.credits_doc_url}`);
} else if (!isSafeCreditUrl(credits.credits_doc_url)) {
  fail(`credits.json 的 credits_doc_url 未通过白名单：${credits.credits_doc_url}`);
}

const items = credits.items;
const creditFiles = items.map((it) => String(it.file || ""));
const indexFiles = index.map((it) => String(it.file || ""));

if (items.length !== 31) {
  fail(`credits.json 应为 31 条，实际 ${items.length}`);
}
if (index.length !== 31) {
  fail(`index.json 应为 31 条，实际 ${index.length}`);
}

const coats = new Set(index.map(sample => sample.species + ":" + sample.coat));
if (coats.size !== index.length) fail("同一物种花色重复登记");
const hashes = new Set();
for (const file of indexFiles) {
  if (!/^sample_[a-z_0-9]+\.jpg$/.test(file)) fail("非法样本路径 " + file);
  else {
    const bytes = fs.readFileSync(path.join(ROOT, "game", "samples", file));
    if (bytes.readUInt16BE(0) !== 0xffd8) fail("非 JPEG 样本 " + file);
    const hash = require("node:crypto").createHash("sha256").update(bytes).digest("hex");
    if (hashes.has(hash)) fail("重复样本内容 " + file);
    hashes.add(hash);
  }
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
  const licenseUrl = typeof it.license_url === "string" ? it.license_url : "";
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
  else if (!isSafeCreditUrl(source) || !/commons\.wikimedia\.org/i.test(source)) {
    fail(`${file} 的 source 不是通过白名单的 Wikimedia Commons URL：${source}`);
  }
  if (typeof it.license_url !== "string" || licenseUrl.trim() === "") {
    fail(`${file} 缺少 license_url`);
  } else if (!isSafeCreditUrl(licenseUrl)) {
    fail(`${file} 的 license_url 未通过白名单：${licenseUrl}`);
  } else if (license === "Public domain") {
    if (licenseUrl !== source) {
      fail(`${file} 为 Public domain，license_url 应使用其 Commons 来源页，实际是 ${licenseUrl}`);
    }
  } else if (!LICENSE_URLS[license]) {
    fail(`${file} 的 license 无对应许可证链接映射：${license}`);
  } else if (licenseUrl !== LICENSE_URLS[license]) {
    fail(`${file} 的 license_url 应与许可 ${license} 一致（${LICENSE_URLS[license]}），实际是 ${licenseUrl}`);
  }
});

if (!sourcesRaw.includes("共 31 张")) {
  fail("docs/SAMPLE-SOURCES.md 应写明「共 31 张」");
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
if (mdRaw.replace(/\r\n/g, "\n") !== expectedMd) {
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
  console.log("qa/check-credits.js 通过：31 张样本与 credits.json、SAMPLE-SOURCES.md、docs/CREDITS.md 一致。");
  process.exit(0);
}

finish();

module.exports = { isSafeCreditUrl };
