// 从 game/samples/credits.json 生成 docs/CREDITS.md。不要手改生成结果。
// 用法（仓库根目录）：node qa/generate-credits-md.js
const fs = require("fs");
const path = require("path");

const ROOT = path.resolve(__dirname, "..");
const CREDITS_JSON = path.join(ROOT, "game/samples/credits.json");
const OUT = path.join(ROOT, "docs/CREDITS.md");

function authorCell(author) {
  if (author === null || author === undefined) {
    return "作者未从来源页取到";
  }
  if (typeof author === "string" && author.trim() !== "") {
    return author.trim();
  }
  return "作者未从来源页取到";
}

function mdLink(url) {
  if (!url) return "";
  return `[${url}](${url})`;
}

function generateMarkdown(credits) {
  const items = Array.isArray(credits.items) ? credits.items : [];
  const intro = typeof credits.intro === "string" ? credits.intro.trim() : "";
  const repoUrl = typeof credits.repo_url === "string" ? credits.repo_url.trim() : "";
  const creditsDocUrl = typeof credits.credits_doc_url === "string" ? credits.credits_doc_url.trim() : "";
  const lines = [];
  lines.push("<!-- 本文件由 qa/generate-credits-md.js 从 game/samples/credits.json 生成，请勿手改。 -->");
  lines.push("");
  lines.push("# 《像素拍档》样本照片致谢");
  lines.push("");
  if (intro) {
    lines.push(intro);
    lines.push("");
  }
  if (repoUrl) {
    lines.push(`仓库：${mdLink(repoUrl)}`);
    lines.push("");
  }
  if (creditsDocUrl) {
    lines.push(`完整致谢清单：${mdLink(creditsDocUrl)}`);
    lines.push("");
  }
  lines.push(`共 ${items.length} 张，与试玩样本库 \`game/samples/index.json\` 一致。`);
  lines.push("");
  lines.push("| 文件名 | 说明 | 作者 | 许可 | 许可证链接 | 来源页面 |");
  lines.push("|---|---|---|---|---|---|");
  for (const it of items) {
    const file = String(it.file || "");
    const label = String(it.label || "");
    const author = authorCell(it.author);
    const license = String(it.license || "");
    const licenseUrl = String(it.license_url || "");
    const source = String(it.source || "");
    lines.push(`| ${file} | ${label} | ${author} | ${license} | ${mdLink(licenseUrl)} | ${mdLink(source)} |`);
  }
  lines.push("");
  return lines.join("\n");
}

function main() {
  const credits = JSON.parse(fs.readFileSync(CREDITS_JSON, "utf8"));
  const md = generateMarkdown(credits);
  if (process.argv.includes("--stdout")) {
    process.stdout.write(md);
    return;
  }
  fs.mkdirSync(path.dirname(OUT), { recursive: true });
  fs.writeFileSync(OUT, md);
  console.log("wrote", path.relative(ROOT, OUT), "items", (credits.items || []).length);
}

if (require.main === module) {
  main();
}

module.exports = { generateMarkdown, CREDITS_JSON, OUT, ROOT };
