// 《像素拍档》无头实玩驱动：按步骤文件点击/等待/截图/状态断言，采集控制台错误
// 用法: node drive.js <steps.json> <outPrefix>
// 环境变量：QA_URL、QA_OUT、CHROME_PATH、PUPPETEER_MODULE（可选）
// steps: click/wait/shot/key/type/wheel/reload/dblclick/assert_qa
const fs = require('fs');
const path = require('path');

function tryRequire(candidates) {
  for (const c of candidates) {
    try { return require(c); } catch (_) { /* continue */ }
  }
  return null;
}

const puppeteer = tryRequire([
  process.env.PUPPETEER_MODULE,
  'puppeteer-core',
  'puppeteer',
].filter(Boolean));
if (!puppeteer) {
  console.error('DRIVE FAIL: puppeteer not found. Set PUPPETEER_MODULE or install puppeteer-core.');
  process.exit(1);
}

const EXE = process.env.CHROME_PATH || '';
const URL = process.env.QA_URL || 'http://localhost:8901/index.html';
const OUT = process.env.QA_OUT || path.join(__dirname, 'out');
fs.mkdirSync(OUT, { recursive: true });

function getByPath(obj, dotted) {
  return String(dotted).split('.').reduce((acc, k) => (acc == null ? undefined : acc[k]), obj);
}

(async () => {
  const steps = JSON.parse(fs.readFileSync(process.argv[2], 'utf8'));
  const launchOpts = {
    args: ['--no-sandbox', '--disable-gpu-sandbox', '--use-gl=swiftshader', '--enable-unsafe-swiftshader', '--window-size=1280,720'],
  };
  if (EXE) launchOpts.executablePath = EXE;
  const browser = await puppeteer.launch(launchOpts);
  const page = await browser.newPage();
  await page.setViewport({ width: 1280, height: 720 });
  const errors = [];
  page.on('console', (m) => { errors.push(`[${m.type()}] ${m.text()}`); });
  page.on('pageerror', (e) => errors.push('[pageerror] ' + e.message));
  await page.goto(URL, { waitUntil: 'load', timeout: 60000 });
  await page.waitForSelector('canvas', { timeout: 30000 });
  await new Promise((r) => setTimeout(r, 12000));
  for (const st of steps) {
    if (st.act === 'click') {
      await page.mouse.click(st.x, st.y);
    } else if (st.act === 'wait') {
      await new Promise((r) => setTimeout(r, st.ms));
    } else if (st.act === 'wheel') {
      await page.mouse.move(640, 400);
      await page.mouse.wheel({ deltaY: st.dy || 600 });
      await new Promise((r) => setTimeout(r, 500));
    } else if (st.act === 'reload') {
      await page.reload({ waitUntil: 'load' });
      await new Promise((r) => setTimeout(r, 12000));
    } else if (st.act === 'shot') {
      await page.screenshot({ path: path.join(OUT, `${st.name}.png`) });
      console.log('shot', st.name);
    } else if (st.act === 'key') {
      await page.keyboard.press(st.key);
    } else if (st.act === 'type') {
      await page.keyboard.type(st.text);
    } else if (st.act === 'dblclick') {
      await page.mouse.click(st.x, st.y, { clickCount: 2 });
    } else if (st.act === 'assert_qa') {
      // 等引擎刷新 hook；失败即退出，避免截图假阳性
      const deadline = Date.now() + (st.timeout_ms || 8000);
      let last = null;
      let ok = false;
      while (Date.now() < deadline) {
        last = await page.evaluate(() => window.__PP_QA || null);
        if (last) {
          ok = true;
          if (st.equals) {
            for (const [k, v] of Object.entries(st.equals)) {
              if (JSON.stringify(getByPath(last, k)) !== JSON.stringify(v)) { ok = false; break; }
            }
          }
          if (ok && st.gte) {
            for (const [k, v] of Object.entries(st.gte)) {
              if (!(Number(getByPath(last, k)) >= Number(v))) { ok = false; break; }
            }
          }
          if (ok && st.lte) {
            for (const [k, v] of Object.entries(st.lte)) {
              if (!(Number(getByPath(last, k)) <= Number(v))) { ok = false; break; }
            }
          }
          if (ok && st.truthy) {
            for (const k of st.truthy) {
              if (!getByPath(last, k)) { ok = false; break; }
            }
          }
          if (ok && st.len_gte) {
            for (const [k, v] of Object.entries(st.len_gte)) {
              const arr = getByPath(last, k);
              if (!Array.isArray(arr) || arr.length < Number(v)) { ok = false; break; }
            }
          }
          if (ok && typeof st.foe_hp_max_when_over === 'number') {
            if (last.battle_over && !(Number(last.foe_hp) <= st.foe_hp_max_when_over)) ok = false;
          }
        } else {
          ok = false;
        }
        if (ok) break;
        await new Promise((r) => setTimeout(r, 400));
      }
      if (!ok) {
        console.error('ASSERT_QA_FAIL', st, 'last=', last);
        fs.writeFileSync(path.join(OUT, `console_${process.argv[3] || 'run'}.log`), errors.join('\n') || '(no console errors)');
        await browser.close();
        process.exit(2);
      }
      console.log('assert_qa ok', st.equals || st.gte || st.truthy || 'ok');
    } else {
      console.warn('unknown step', st);
    }
    await new Promise((r) => setTimeout(r, 350));
  }
  fs.writeFileSync(path.join(OUT, `console_${process.argv[3] || 'run'}.log`), errors.join('\n') || '(no console errors)');
  console.log('console errors:', errors.length);
  await browser.close();
})().catch((e) => { console.error('DRIVE FAIL', e.message); process.exit(1); });
