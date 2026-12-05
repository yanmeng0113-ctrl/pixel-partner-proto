// 《像素拍档》无头实玩驱动：按步骤文件点击/等待/截图/状态断言，采集控制台错误
// 用法: node drive.js <steps.json> <outPrefix>
// 环境变量：QA_URL、QA_OUT、CHROME_PATH、PUPPETEER_MODULE（可选）
// steps: click/wait/shot/key/type/wheel/reload/dblclick/assert_qa
// 退出码：0 通过；1 驱动/环境失败；2 断言失败；3 游戏运行时/控制台错误；4 环境缺 WebGL2（非游戏失败）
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

function isWebGlEnvError(text) {
  const t = String(text || '').toLowerCase();
  return (
    t.includes('webgl2') ||
    t.includes('webgl 2') ||
    t.includes('webgl2required') ||
    t.includes('unable to create webgl') ||
    t.includes('failed to create webgl') ||
    t.includes('getcontext("webgl2"') ||
    t.includes("getcontext('webgl2'") ||
    (t.includes('webgl') && (t.includes('not supported') || t.includes('unavailable') || t.includes('disabled')))
  );
}

function isBenignConsole(type, text) {
  const t = String(text || '');
  // Godot / Chromium noise that is not a game failure
  if (type === 'warning' || type === 'info' || type === 'log' || type === 'debug' || type === 'verbose') {
    return true;
  }
  // Some Chromium builds emit "error" for WebGL fallback noise; still classify via isWebGlEnvError later
  if (/Deprecation|AudioContext|wasMuted| favicon/i.test(t)) return true;
  return false;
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
  const runtimeErrors = [];
  page.on('console', (m) => {
    const type = m.type();
    const text = m.text();
    errors.push(`[${type}] ${text}`);
    if (!isBenignConsole(type, text) && (type === 'error' || type === 'assert')) {
      runtimeErrors.push(`[${type}] ${text}`);
    }
  });
  page.on('pageerror', (e) => {
    const msg = String(e && e.message ? e.message : e);
    errors.push('[pageerror] ' + msg);
    runtimeErrors.push('[pageerror] ' + msg);
  });

  const glProbe = await page.evaluate(() => {
    try {
      const c = document.createElement('canvas');
      const gl = c.getContext('webgl2');
      return { ok: !!gl, reason: gl ? 'ok' : 'no_webgl2_context' };
    } catch (e) {
      return { ok: false, reason: String(e && e.message ? e.message : e) };
    }
  });
  if (!glProbe.ok) {
    const line = `DRIVE ENV: missing WebGL2 (${glProbe.reason}). Not a game failure.`;
    console.error(line);
    fs.writeFileSync(path.join(OUT, `console_${process.argv[3] || 'run'}.log`), line + '\n');
    await browser.close();
    process.exit(4);
  }

  await page.goto(URL, { waitUntil: 'load', timeout: 60000 });
  await page.waitForSelector('canvas', { timeout: 30000 });
  await new Promise((r) => setTimeout(r, 12000));

  // After engine boot, re-check console for WebGL2 failure vs game errors
  const earlyGl = runtimeErrors.filter((e) => isWebGlEnvError(e));
  if (earlyGl.length && runtimeErrors.every((e) => isWebGlEnvError(e) || isBenignConsole('error', e))) {
    console.error('DRIVE ENV: WebGL2 unavailable during engine start. Not a game failure.');
    fs.writeFileSync(path.join(OUT, `console_${process.argv[3] || 'run'}.log`), errors.join('\n') || '(no console errors)');
    await browser.close();
    process.exit(4);
  }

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
  const fatal = runtimeErrors.filter((e) => !isWebGlEnvError(e));
  if (fatal.length) {
    console.error('DRIVE FAIL: runtime/console errors treated as failure:');
    for (const e of fatal) console.error(' ', e);
    await browser.close();
    process.exit(3);
  }
  if (runtimeErrors.length && runtimeErrors.every((e) => isWebGlEnvError(e))) {
    console.error('DRIVE ENV: only WebGL2-related console errors. Not a game failure.');
    await browser.close();
    process.exit(4);
  }
  console.log('console errors:', errors.length, '(fatal runtime:', fatal.length + ')');
  console.log('DRIVE PASS');
  await browser.close();
})().catch((e) => { console.error('DRIVE FAIL', e.message); process.exit(1); });
