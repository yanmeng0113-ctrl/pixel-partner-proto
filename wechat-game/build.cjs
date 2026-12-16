// Build an importable project from the exact Godot source tree without a Web export.
const fs = require('node:fs')
const path = require('node:path')
const assert = require('node:assert/strict')
const src = path.resolve(__dirname, '../game')
const linked = process.argv[2] === '--with-wechat-login'
assert(process.argv.length === (linked ? 3 : 2), 'Unsupported build option')
const target = linked ? 'build/wechat-game-linked' : 'build/wechat-game'
const out = path.resolve(__dirname, '..', target)
const read = p => fs.readFileSync(path.join(src, p), 'utf8')
const gd = read('scripts/gamedata.gd').replace(/\r\n/g,'\n')
const data = {}
for (const m of gd.matchAll(/^const ([A-Z0-9_]+) := (\{[\s\S]*?^\}|\[\n[\s\S]*?^\]|\[.*\]$)/gm))
  data[m[1]] = JSON.parse(m[2].replace(/,(\s*[\]}])/g, '$1'))
for (const key of ['TIER','SPECIES','COATS','COAT_STAGE2','TALENTS','LEARNABLE','CHAPTERS',
  'COMMISSIONS','BOND_STAGES','BOND_THRESHOLDS','FOODS']) assert(data[key], key)
data.drills = require('./rules/export.cjs').verify()
assert.deepEqual(Object.keys(data.drills).sort(),Object.keys(data.LEARNABLE).sort())
const samples = JSON.parse(read('samples/index.json'))
const credits = JSON.parse(read('samples/credits.json')).items
data.entries = samples.map(({species, coat, file}) => {
  const meta = data.COATS[species].find(c => c.slug === coat)
  const credit = credits.find(c => c.file === file && c.in_sample_library)
  const advanced = data.COAT_STAGE2[species + ':' + coat]
  assert(meta && credit && advanced && /^sample_[a-z0-9_]+\.jpg$/.test(file),file)
  return {species,coat,file,advanced,credit, ...meta}
})
assert.equal(new Set(data.entries.map(x=>x.pack)).size,31)
assert.equal(new Set(data.entries.map(x=>x.advanced)).size,31)
assert.equal(data.entries.length,Object.values(data.COATS).flat().length)
const rigs = require('./rules/strike-pack.cjs')
const strike = require('./src/strike')
const ids = data.entries.flatMap(e=>[e.pack,e.advanced])
rigs.verify(data,ids)
data.codeNotice=fs.readFileSync(path.resolve(__dirname,'../LICENSE'),'utf8').split('--------')[0].trim()
data.strikeChecks={}
data.silhouettes={}
const todo = new Map()
function add(dest,file) {
  assert(!todo.has(dest) && !dest.includes('..') && !path.isAbsolute(dest))
  todo.set(dest,fs.readFileSync(file))
}
function walk(dir, prefix='') {
  for (const d of fs.readdirSync(dir,{withFileTypes:true})) {
    const file = path.join(dir,d.name)
    if (d.isDirectory()) walk(file,prefix+d.name+'/')
    else if (/\.(js|json)$/.test(d.name) && d.name!=='project.private.config.json') add(prefix+d.name,file)
  }
}
walk(path.join(__dirname,'src'))
if (linked) {
  const appid = process.env.PP_WECHAT_APP_ID
  assert(/^wx[a-f0-9]{16}$/.test(appid || ''), 'Set PP_WECHAT_APP_ID to the registered game AppID')
  const cfg = JSON.parse(todo.get('project.config.json'))
  assert(cfg.setting.urlCheck === true)
  cfg.appid = appid
  todo.set('project.config.json',Buffer.from(JSON.stringify(cfg,null,2)+'\n'))
  todo.set('channel.js',Buffer.from("module.exports = { endpoint: 'https://pixel-partner-recognize.pages.dev/wechat/recognize' }\n"))
}
for (const item of data.entries) {
  add('pets/'+item.pack+'.png',path.join(src,'assets/pets',item.pack+'.png'))
  add('evolution/'+item.advanced+'.png',path.join(src,'assets/pe',item.advanced+'.png'))
  add('samples/'+item.file,path.join(src,'samples',item.file))
}
for (const id of ids) {
  const dest='strikes/'+id+'.png'
  add(dest,path.join(src,'assets/strike_uv',id+'.png'))
  const art=rigs.rgba(todo.get((id.startsWith('PE-')?'evolution/':'pets/')+id+'.png'),256)
  const lut=rigs.rgba(todo.get(dest),1280)
  data.strikeChecks[id]=strike.checksum(lut)
  strike.assemble(art,lut,data.strikeChecks[id])
  data.silhouettes[id]=[rigs.edge(art),rigs.edge(lut,1280,512)]
}
for (const folder of ['bg','icons']) {
  const root=path.join(src,'assets',folder)
  for (const file of fs.readdirSync(root)) {
    if (/^(BG-0[123567]\.webp|nav-0[1-8]\.png|ic-0[1236]\.png|partner\.png)$/.test(file))
      add(folder+'/'+file,path.join(root,file))
  }
}
todo.set('data.js',Buffer.from('module.exports = '+JSON.stringify(data)+'\n'))
const size = {main:0,evolution:0,strikes:0}
for(const [file,bytes] of todo)size[file.startsWith('evolution/')?'evolution':file.startsWith('strikes/')?'strikes':'main']+=bytes.length
assert(Object.values(size).every(n=>n>0&&n<4000000) && size.main+size.evolution+size.strikes<30000000)
for (const [file,bytes] of todo) {
  const dest = path.join(out,file)
  fs.mkdirSync(path.dirname(dest),{recursive:true})
  fs.writeFileSync(dest,bytes)
}
function check(dir) {
  for (const d of fs.readdirSync(dir,{withFileTypes:true})) {
    const file = path.join(dir,d.name)
    if(d.isDirectory()) check(file)
    else assert(todo.has(path.relative(out,file).split(path.sep).join('/')), 'Unexpected output file '+file+'; build in a clean output directory.')
  }
}
check(out)
console.log(target,todo.size,'files',size,'bytes',data.entries.length,'coats')
