// Run after node wechat-game/build.cjs. No accounts, network calls or real user data.
const test=require('node:test')
const assert=require('node:assert/strict')
const path=require('node:path')
const fs=require('node:fs')
const root=path.resolve(process.argv[2] && !process.argv[2].startsWith('--') ? process.argv[2]:path.resolve(__dirname,'../../build/wechat-game'))
const M=require(path.join(root,'model')),B=require(path.join(root,'battle'))
const {open,slots,decode}=require(path.join(root,'storage'))
const Photo=require(path.join(root,'photo'))
const cat=M.D.entries.find(e=>e.coat==='orange')
const dog=M.D.entries.find(e=>e.coat==='golden')
function memory() {
  const data={}
  return {data,getStorageSync:k=>data[k]||'',setStorageSync:(k,v)=>{data[k]=v}}
}
const add=(s,e)=>M.adopt(s,M.draft(s,e))
function newState(){
  const s=M.blank();add(s,cat);return s
}
test('portable project, both stages and all 31 credited samples',()=>{
  const cfg=require(path.join(root,'project.config.json'))
  assert.equal(cfg.compileType,'game');assert.equal(cfg.setting.urlCheck,true)
  assert.equal(cfg.appid,'touristappid')
  assert.equal(Photo.endpoint,'')
  assert.equal(M.D.entries.length,31)
  const s=M.blank()
  for(const e of M.D.entries){
    for(const f of ['samples/'+e.file,'pets/'+e.pack+'.png','evolution/'+e.advanced+'.png'])
      assert(fs.statSync(path.join(root,f)).size>0)
    assert(e.credit.source && e.credit.author && e.credit.license)
    add(s,e)
    assert(M.valid(s))
  }
  assert.equal(s.inventory.evo_mat,20);assert.equal(M.active(s).guide,false)
  assert.throws(()=>add(s,cat))
})
test('locked XP, HP, stage and skill conditions',()=>{
  const s=newState(),p=M.active(s);p.float=1;p.variant=false
  assert.equal(M.stats(p).hp,104)
  M.feed(s,'meat');M.feed(s,'grass')
  assert.deepEqual([p.xp,p.bond],[9,6])
  M.evolve(s);assert.equal(M.stats(p).hp,263)
  assert.throws(()=>M.evolve(s))
  M.learn(s,'guwu')
  assert.throws(()=>M.learn(s,'tiebi'))
  add(s,dog);s.inventory.evo_mat=20
  assert.throws(()=>M.evolve(s))
  M.xp(M.active(s),100000);assert.equal(M.active(s).level,30)
  assert.throws(()=>M.evolve(s))
  M.active(s).voucher=true;M.evolve(s);assert.equal(s.inventory.evo_mat,0)
})
test('daily match, rollover and single claim',()=>{
  const s=M.blank(),date=M.today()
  add(s,M.D.entries.find(e=>M.matches(e,date)))
  assert(s.day.done);assert.throws(()=>M.claim(s,M.today(-1)))
  M.claim(s,date);assert.throws(()=>M.claim(s,date));assert.equal(s.inventory.evo_mat,22)
  s.day.date=M.today(-1);assert(!M.progress(s).done)
})
test('battle, swaps preserve HP, one settlement and pity counters',()=>{
  const s=newState();add(s,dog);s.active=1;M.evolve(s)
  const r=()=>.5,b=B.start(s,M.D.CHAPTERS[0],r)
  b.me.hp=25;B.swap(b,s.pets[1]);assert.throws(()=>B.swap(b,s.pets[0]))
  b.swap=0;B.swap(b,s.pets[0]);assert.equal(b.me.hp,25)
  B.aid(b,r);assert.equal(b.aid,4);assert(b.me.hp>25)
  s.pity={book_miss:30,mat_miss:4}
  for(let i=0;i<60&&!b.over;i++)B.turn(b,r)
  assert(b.over);assert.equal(b.foe.hp,0)
  B.settle(s,b,()=>.95);b.settled=true;assert.throws(()=>B.settle(s,b))
  assert.deepEqual([s.wins,s.inventory.book,s.inventory.evo_mat],[1,2,1])
})
test('lost fight grants consolation only',()=>{
  const s=newState(),b=B.start(s,M.D.CHAPTERS[2])
  b.over=true;b.me.hp=0;B.settle(s,b)
  assert.deepEqual([s.battles,s.wins,M.active(s).xp],[1,0,4])
})
test('exhausted roster partners cannot aid or swap, and auto zhiyu keeps 4-turn cooldown',()=>{
  const s=newState();add(s,dog);s.active=s.pets[0].id
  s.pets[0].skills=['zhiyu']
  const b=B.start(s,M.D.CHAPTERS[0],()=>.5)
  B.swap(b,s.pets[1]);b.me.hp=0;b.swap=0;B.swap(b,s.pets[0]);b.swap=0
  assert.equal(B.partners(b).length,0)
  assert.throws(()=>B.swap(b,s.pets[1]))
  b.me.hp=b.me.st.hp;B.aid(b,()=>.5);assert.equal(b.aid,0)
  b.me.hp=Math.floor(b.me.st.hp*.3);b.foe.hp=999;b.me.cd=0
  B.turn(b,()=>.99)
  assert.equal(b.me.cd,4)
})
test('corrupt primary, backup only, double cold restart, no read writes',()=>{
  const wx=memory(),db=open(wx)
  db.change(s=>add(s,cat));db.change(s=>add(s,dog))
  for(const bad of ['{oops','',JSON.stringify({invalid:true})]){
    wx.data[slots[0]]=bad
    for(let i=0;i<2;i++){
      const next=open(wx);assert.equal(next.value.pets.length,2)
      assert.equal(wx.data[slots[0]],bad)
    }
  }
  open(wx).change(s=>M.feed(s,'mix'))
  assert.equal(open(wx).value.inventory.mix,2)
})
test('failed writes, truncation, both slots bad, read denied',()=>{
  const wx=memory();open(wx).change(s=>add(s,cat))
  const db=open(wx)
  wx.setStorageSync=(k,v)=>{wx.data[k]=v.slice(0,9)}
  assert.throws(()=>db.change(s=>add(s,dog)));assert(db.blocked)
  wx.setStorageSync=()=>{throw Error('quota')}
  for(let i=0;i<2;i++) {
    const next=open(wx);assert.equal(next.value.pets.length,1)
    assert.throws(()=>next.change(s=>M.feed(s,'meat')))
  }
  assert.equal(open(wx).value.inventory.meat,3)
  wx.data[slots[0]]=wx.data[slots[1]]='broken'
  assert(open(wx).blocked);assert.throws(()=>open(wx).change(s=>add(s,cat)))
  assert(open({getStorageSync(){throw Error('denied')}}).blocked)
})
test('rejected bad schema, no future version overwrite',()=>{
  const wx=memory(),db=open(wx);db.change(s=>add(s,cat))
  assert.throws(()=>db.change(s=>{s.pets[0].coat='missing'}))
  assert.throws(()=>db.change(s=>{s.pets[0].photo='../other.data'}))
  assert.throws(()=>db.change(s=>{s.inventory.meat=-2}))
  const raw=JSON.parse(wx.data[slots[0]]),s=JSON.parse(raw.body)
  s.v++;raw.body=JSON.stringify(s);raw.stamp=M.hash(raw.seq+':'+raw.body)
  assert(!decode(JSON.stringify(raw),0))
  wx.data[slots[0]]=JSON.stringify(raw)
  const old=open(wx);assert(old.blocked)
  assert.throws(()=>old.change(s=>add(s,dog)))
  assert.equal(wx.data[slots[0]],JSON.stringify(raw))
})
test('first draw is stable across cold starts before adoption',()=>{
  const wx=memory()
  assert.deepEqual(M.draft(open(wx).value,cat),M.draft(open(wx).value,cat))
})
test('two companions and a persistent photo reference survive repeated opens',()=>{
  const wx=memory(),db=open(wx)
  const data={tmp:'/9j/AAA='},fs={accessSync(k){if(!data[k])throw Error()},writeFileSync(k,v){data[k]=v},readFileSync(k){return data[k]}}
  wx.env={USER_DATA_PATH:'private'};wx.getFileSystemManager=()=>fs
  db.change(s=>add(s,dog))
  const ph={preview:'tmp',key:'a'.repeat(40),coat:'orange'}
  const p=M.draft(db.value,cat,ph)
  Photo.persist(wx,ph,p);db.change(s=>M.adopt(s,p))
  for(let i=0;i<2;i++){
    const s=open(wx).value;assert.equal(s.pets.length,2)
    assert.equal(data['private/'+M.active(s).photo],data.tmp)
  }
  data.tmp='/9j/BBB=';assert.throws(()=>Photo.persist(wx,ph,p))
  assert.equal(data['private/'+p.photo],'/9j/AAA=')
})
test('recognition contract and strict 0.7 cutoff; unbound build never calls login or upload',async()=>{
  const data={ok:true,species:'cat',coat:'orange',features:[],confidence:.7}
  const check=opts=>Photo.parse({statusCode:200,data:{...data,...opts}})
  assert.equal(check({}).coat,'orange')
  for(const bad of [{ok:1},{confidence:.699},{confidence:1.1},{confidence:'1'},{features:null},{species:'dog'},{coat:'unlisted'}])assert.throws(()=>check(bad))
  for(const reason of ['face','no_animal','uncertain','budget','rate_limited','forbidden'])assert.throws(()=>check({ok:false,reason}))
  await assert.rejects(Photo.recognize({}, {}, {}),/仅在本机预览/)
})
test('leaving the camera screen during a privacy prompt cannot reopen the camera',async()=>{
  const op={}
  let opened=0
  const wx={requirePrivacyAuthorize:o=>{op.cancelled=true;o.success({})},
    chooseMedia:o=>{opened++;o.fail({})}}
  await assert.rejects(Photo.choose(wx,'camera',op),/取消/)
  wx.requirePrivacyAuthorize=o=>o.fail({errMsg:'denied'})
  await assert.rejects(Photo.choose(wx,'album',{}))
  assert.equal(opened,0)
})
test('empty or malformed media selections stop before image decoding',async()=>{
  const bad=[undefined,null,{}, {tempFiles:{0:{tempFilePath:'not-an-array'}}},
    ...[[],[null],[{}],[{tempFilePath:42}],[{tempFilePath:'  '}]].map(tempFiles=>({tempFiles}))]
  for(const result of bad){
    const wx={chooseMedia:o=>o.success(result),createImage:()=>assert.fail('unexpected decode')}
    await assert.rejects(Photo.choose(wx,'album'),/无法读取照片/)
  }
})
test('simulated camera and album compress to JPEG only after approval, without logging in or sending',async()=>{
  for(const source of ['camera','album']){
    const trace=[]
    const wx={
      requirePrivacyAuthorize:o=>{trace.push('privacy');o.success({})},
      chooseMedia:o=>{
        assert.deepEqual(o.sourceType,[source]);assert.deepEqual(o.mediaType,['image'])
        trace.push(source);o.success({tempFiles:[{tempFilePath:'original'}]})
      },
      createImage:()=>({width:1200,height:1600,set src(v){assert.equal(v,'original');this.onload()}}),
      createCanvas:()=>({getContext:()=>({fillRect(){},drawImage(){trace.push('draw')}}),
        toTempFilePathSync(o){
          assert.equal(o.fileType,'jpg');assert.equal(o.destWidth,576);assert.equal(o.destHeight,768)
          return 'compressed'
        }}),
      getFileSystemManager:()=>({getFileInfo:o=>{
        assert.equal(o.filePath,'compressed');o.success({digest:'a'.repeat(40),size:30000})}})
    }
    const photo=await Photo.choose(wx,source,{})
    assert.equal(photo.preview,'compressed')
    assert.deepEqual(trace,['privacy',source,'draw'])
  }
})
function mockGateway(){
  const file=path.join(root,'photo.js')
  const stubs={exports:{}}
  require('node:vm').runInNewContext(fs.readFileSync(file,'utf8'),{
    module:stubs,require:name=>name==='./model'?M:{endpoint:'https://test.invalid/wechat/recognize'}
  })
  return stubs.exports
}
test('settings code license shows the configured edition',()=>{
  const file=path.join(root,'play.js')
  const source=fs.readFileSync(file,'utf8')
  const loadDependency=require('node:module').createRequire(file)
  const {runInNewContext}=require('node:vm')
  const noop=()=>{}
  for(const [photo,edition] of [[Photo,'游客测试版'],[mockGateway(),'微信版']]){
    let openSettings,renderFrame,licenseLabel
    const draw={
      H:667,input:noop,begin:noop,clearTouches:noop,text:noop,center:noop,box:noop,
      image:noop,pet:noop,bar:noop,primary:noop,hit:noop,purgePhotos:noop,
      btn(id,label,x,y,w,h,action){
        if(id==='settings')openSettings=action
        if(id==='license')licenseLabel=label
      }
    }
    const entry={exports:{}}
    const replacements={'./photo':photo,'./paint':{painter:()=>draw,C:{}}}
    runInNewContext(source,{module:entry,require:name=>replacements[name]??loadDependency(name),
      setTimeout:fn=>{renderFrame=fn}})
    entry.exports.start({...memory(),createCanvas:noop,onHide:noop,onShow:noop})
    openSettings()
    renderFrame()
    assert.equal(licenseLabel,'像素拍档 · '+edition+' · 代码许可')
  }
})
test('missing or malformed login responses never send the photo',async()=>{
  const adapter=mockGateway()
  let sent=0
  for(const auth of [undefined,null,{}, {code:''},{code:'  '},{code:42}]){
    const wx={getFileSystemManager:()=>({readFileSync:()=>'/9j/AAA='}),login:o=>o.success(auth),
      request(){sent++;assert.fail('unexpected request')}}
    await assert.rejects(adapter.recognize(wx,{},{}),/本次识别已取消/)
  }
  assert.equal(sent,0)
})
test('test gateway transport mocked only, cancellation never submits late login',async()=>{
  let sent=0
  const wx={getFileSystemManager:()=>({readFileSync:()=>'/9j/AAA='}),login:o=>o.success({code:'demo'}),
    request(o){sent++;assert.equal(o.header['X-WeChat-Code'],'demo');assert.equal(o.data.image,'/9j/AAA=')
      o.success({statusCode:200,data:{ok:true,species:'cat',coat:'orange',confidence:.95,features:[]}})}}
  const adapter=mockGateway()
  await assert.rejects(adapter.recognize(wx,{},{cancelled:true}),/本次识别已取消/)
  await assert.rejects(adapter.recognize(wx,{},null),/本次识别已取消/)
  assert.equal(sent,0)
  assert.equal((await adapter.recognize(wx,{},{})).coat,'orange');assert.equal(sent,1)
  assert.equal((await adapter.recognize(wx,{})).coat,'orange');assert.equal(sent,2)
})
test('evolution fallback survives eviction while loading the original sprite',t=>{
  // Tied timestamps make the failed evolution image the oldest of 32 entries.
  t.mock.method(Date,'now',()=>100)
  const loaded=[],drawn=[],labels=[]
  const ctx={scale(){},translate(){},save(){},restore(){},measureText:()=>({width:1}),
    fillText:s=>labels.push(s),drawImage:img=>drawn.push(img.src)}
  const wx={getWindowInfo:()=>({windowWidth:375,windowHeight:667}),loadSubpackage:o=>o.success(),
    createImage:()=>({width:256,height:256,get src(){return this.path},set src(src){
      this.path=src;loaded.push(src)
      if(src.startsWith('evolution/'))this.onerror()
      else this.onload()
    }})}
  const view=require(path.join(root,'paint')).painter(wx,{getContext:()=>ctx},()=>{})
  const pet={...cat,stage:2}
  view.prepare(pet)
  for(const e of M.D.entries)view.image('samples/'+e.file,0,0,40,40)
  assert.equal(loaded.length,32)
  view.pet(pet,0,0,96,96)
  assert.equal(loaded[32],'pets/'+cat.pack+'.png')
  assert.equal(labels[0],'二段 · 暂用原形')
  view.pet(pet,0,0,96,96)
  assert.equal(loaded[33],'evolution/'+cat.advanced+'.png')
  assert.deepEqual(drawn,['pets/'+cat.pack+'.png'])
})
