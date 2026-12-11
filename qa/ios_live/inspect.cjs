// Read the already open simulator tab through Apple's Web Inspector socket.
const {RemoteDebugger} = require('appium-remote-debugger');
const fs = require('node:fs');
const mod = require('node:path');
const child = require('node:child_process');
const root = mod.join(process.env.RUNNER_TEMP, 'evidence');
const udid = JSON.parse(fs.readFileSync(mod.join(root,'device.json'))).udid;
const site = 'https://yanmeng0113-ctrl.github.io/pixel-partner-proto/';
const delay = ms => new Promise(resolve => setTimeout(resolve,ms));
const read = f => fs.readFileSync(mod.join(__dirname,f),'utf8');
async function main() {
  const socket = child.execFileSync('xcrun',['simctl','spawn',udid,'launchctl','getenv','RWI_LISTEN_SOCKET'],{encoding:'utf8'}).trim();
  if (!socket) throw Error('No Web Inspector socket');
  const browser = new RemoteDebugger({bundleId:'com.apple.mobilesafari',isSafari:true,socketPath:socket});
  await browser.connect(12000);
  try {
    const pages=await browser.selectApp(site,3);
    const page=pages.find(p=>p.url===site);
    if(!page)throw Error('Expected Safari tab not found');
    await browser.selectPage(...page.id.split('.'),true);
    if(await browser.execute('location.href')!==site) throw Error('wrong origin');
    const mode=process.argv[2];
    let expression;
    if(mode==='arm') {
      const pic=fs.readFileSync('game/samples/sample_cat_orange_01.jpg').toString('base64');
      expression='(function(){'+read('once.js')+'})('+JSON.stringify(pic)+',done)';
    } else if(mode==='storage') expression='(function(){'+read('storage.js')+'})(done)';
    else expression='done({network:window.__iosReceipt||null,game:window.__PP_QA||null,url:location.href,status:document.getElementById("pp-status")?.innerText})';
    const key='__ppEvidence_'+Date.now();
    const first='(()=>{const done=v=>{window['+JSON.stringify(key)+']=JSON.stringify(v)};'+expression+';return true})()';
    await browser.execute(first);
    for(let i=0;i<30;i++){
      const val=await browser.execute('window['+JSON.stringify(key)+']||null');
      if(val){fs.writeFileSync(process.argv[3],val);return}
      await delay(250);
    }
    throw Error('No page result');
  } finally { await browser.disconnect(); }
}
main().then(()=>process.exit(0),e=>{console.error(String(e));process.exit(1)});
