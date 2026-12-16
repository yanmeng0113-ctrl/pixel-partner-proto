// Usage: node wechat-game/rules/export.cjs /path/to/Godot-4.4.1 [--check]
// Neither a real project nor any existing saves are opened.
const fs = require('node:fs'), path = require('node:path'), os = require('node:os')
const {execFileSync}=require('node:child_process')
const assert=require('node:assert/strict')
const {createHash}=require('node:crypto')
const from = path.resolve(__dirname, '../../game/scripts')
const output = path.resolve(__dirname, 'trials.json')
const files = ['skill_trial.gd','battle_tactics.gd']
const sha256 = b=>createHash('sha256').update(b).digest('hex')
const normalized = f=>fs.readFileSync(f,'utf8').replace(/\r\n/g,'\n')
const inputs = ()=>Object.fromEntries(files.map(f=>[f,sha256(normalized(path.join(from,f)))]))
function verify() {
  const rules=JSON.parse(fs.readFileSync(output,'utf8'))
  assert.deepEqual(rules.inputs,inputs(),'Godot trial rules have changed. Regenerate with export.cjs first.')
  assert.equal(sha256(JSON.stringify(rules.drills)),rules.digest,'Trial data has been modified.')
  return rules.drills
}
module.exports={verify}
if(require.main===module){
  assert(process.argv.length===3 || (process.argv.length===4 && process.argv[3]==='--check'),'Pass an explicit Godot 4.4.1 path.')
  const exe=path.resolve(process.argv[2])
  const dir=fs.mkdtempSync(path.join(os.tmpdir(),'pp-wx-rules-'))
  const env={...process.env,HOME:dir,USERPROFILE:dir,APPDATA:dir,LOCALAPPDATA:dir,XDG_CONFIG_HOME:dir,XDG_DATA_HOME:dir,XDG_CACHE_HOME:dir}
  const run=args=>execFileSync(exe,args,{cwd:dir,encoding:'utf8',env,timeout:60000})
  try {
    const engine=run(['--version']).trim()
    assert.equal(engine,'4.4.1.stable.official.49a5bc7b6')
    fs.mkdirSync(path.join(dir,'scripts'))
    for(const name of files)fs.writeFileSync(path.join(dir,'scripts',name),normalized(path.join(from,name)))
    fs.copyFileSync(path.join(__dirname,'export.gd'),path.join(dir,'export.gd'))
    fs.writeFileSync(path.join(dir,'project.godot'),'config_version=5\n[application]\nconfig/name="PixelPartnerOfflineRules"\n')
    run(['--headless','--path',dir,'--script','res://export.gd'])
    const drills=JSON.parse(fs.readFileSync(path.join(dir,'output.json'),'utf8'))
    assert.equal(Object.keys(drills).length,5)
    for(const d of Object.values(drills)){
      const list=Object.values(d.states)
      assert(list.filter(n=>n.won).length>=2 && list.some(n=>n.done&&!n.won))
    }
    const json=JSON.stringify({engine,inputs:inputs(),digest:sha256(JSON.stringify(drills)),drills})+'\n'
    if(process.argv[3]==='--check') assert.equal(normalized(output),json,'Stale trial export')
    else fs.writeFileSync(output,json)
    console.log(engine,sha256(json),Buffer.byteLength(json),'bytes')
    for (const [name,{states}] of Object.entries(verify())){
      const all=Object.values(states)
      console.log(name,'states',all.length,'wins',all.filter(n=>n.won).length,'losses',all.filter(n=>n.done&&!n.won).length)
    }
  } finally {
    // This randomly generated temp directory belongs exclusively to this export.
    fs.rmSync(dir,{recursive:true,force:true})
  }
}
