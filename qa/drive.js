// 《像素拍档》无头实玩驱动：按步骤文件点击/等待/截图，采集控制台错误
// 用法: node drive.js <steps.json> <outPrefix>
// steps: [{act:"click",x,y},{act:"wait",ms},{act:"shot",name},{act:"key",key},{act:"type",text}]
const puppeteer = require('/home/hatch/workspace/游戏制作/赛博墓园/tests/node/node_modules/puppeteer-core');
const fs = require('fs');
const EXE = '/home/hatch/.cache/ms-playwright/chromium_headless_shell-1228/chrome-headless-shell-linux64/chrome-headless-shell';
const URL = process.env.QA_URL || 'http://localhost:8901/index.html';
const OUT = '/home/hatch/workspace/游戏制作/像素宠物原型/production/qa';

(async () => {
  const steps = JSON.parse(fs.readFileSync(process.argv[2], 'utf8'));
  const browser = await puppeteer.launch({
    executablePath: EXE,
    args: ['--no-sandbox', '--disable-gpu-sandbox', '--use-gl=swiftshader', '--enable-unsafe-swiftshader', '--window-size=1280,720'],
  });
  const page = await browser.newPage();
  await page.setViewport({ width: 1280, height: 720 });
  const errors = [];
  page.on('console', (m) => { if (true) errors.push(`[${m.type()}] ${m.text()}`); });
  page.on('pageerror', (e) => errors.push('[pageerror] ' + e.message));
  await page.goto(URL, { waitUntil: 'load', timeout: 60000 });
  // 等引擎启动（canvas 出现且开始渲染）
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
      await page.screenshot({ path: `${OUT}/${st.name}.png` });
      console.log('shot', st.name);
    } else if (st.act === 'key') {
      await page.keyboard.press(st.key);
    } else if (st.act === 'type') {
      await page.keyboard.type(st.text);
    } else if (st.act === 'dblclick') {
      await page.mouse.click(st.x, st.y, { clickCount: 2 });
    }
    await new Promise((r) => setTimeout(r, 350));
  }
  fs.writeFileSync(`${OUT}/console_${process.argv[3] || 'run'}.log`, errors.join('\n') || '(no console errors)');
  console.log('console errors:', errors.length);
  await browser.close();
})().catch((e) => { console.error('DRIVE FAIL', e.message); process.exit(1); });
