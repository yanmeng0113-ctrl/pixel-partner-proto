// Exercise the actual packaged code, art and lookup PNGs. No network or WeChat account.
const path=require('node:path'),fs=require('node:fs'),test=require('node:test'),assert=require('node:assert/strict')
const dir=path.resolve(__dirname,'../../build/wechat-game')
const S=require(dir+'/strike.js'),D=require(dir+'/data.js')
const raw=(f,w)=>rgba(fs.readFileSync(path.join(dir,f)),w)
const {rgba,edge}=require('../rules/strike-pack.cjs')
const ids=D.entries.flatMap(e=>[e.pack,e.advanced])
const lut=id=>raw('strikes/'+id+'.png',1280)
const art=id=>raw((id.startsWith('PE-')?'evolution/':'pets/')+id+'.png',256)
test('62 forms use lossless source maps, 310 moving cels reference the correct stage, no global translation',()=>{
  assert.equal(new Set(ids).size,62)
  assert.deepEqual(Object.keys(D.strikeChecks),ids)
  const game=require(dir+'/game.json')
  assert.deepEqual(game.subpackages.map(s=>s.name),['evolution','strikes'])
  for(const id of ids){
    const input=art(id),table=lut(id),out=table.slice()
    const source=path.resolve(__dirname,'../../game/assets/strike_uv/'+id+'.png')
    assert.deepEqual(fs.readFileSync(source),fs.readFileSync(dir+'/strikes/'+id+'.png'))
    S.assemble(input,out,D.strikeChecks[id])
    assert.deepEqual(D.silhouettes[id],[edge(input),edge(out,1280,512)])
    const src32=new Uint32Array(input.buffer),dest32=new Uint32Array(out.buffer)
    for(let f=0;f<5;f++){
      let altered=0,visible=0
      const offsets=new Set()
      for(let i=0;i<65536;i++){
        const j=(i>>>8)*1280+f*256+(i&255),k=j*4
        const b=table[k+2],src=b===1?i:table[k]+table[k+1]*256
        const ref=b===2?0:src32[src]
        if(dest32[j]!==ref)assert.fail(id+' map mismatch at '+i)
        if(dest32[j]!==src32[i])altered++
        if(b!==2&&input[4*src+3]>128){visible++;offsets.add(i-src)}
      }
      assert(visible>1000&&altered>20&&offsets.size>1,id+' cel '+f)
    }
  }
})
test('authorship, adaptation notice and source links cover all derivative pairs',()=>{
  assert.deepEqual(D.redrawn,['BC-10','BD-06','PS-03'])
  assert.match(D.codeNotice,/MIT License/);assert.match(D.codeNotice,/Permission is hereby granted/)
  for(const e of D.entries.filter(e=>D.redrawn.includes(e.pack))){
    assert(e.credit.author);assert(e.credit.license)
    assert(e.credit.source.startsWith('https://commons.wikimedia.org/'))
    assert(e.credit.license_url.startsWith('https://creativecommons.org/'))
  }
})
test('regular and strong timings, strike hold, defense and dodge',()=>{
  for(const strong of [true,false]){
    const t=strong?215:170
    for(const [ms,k] of [[-1,0],[0,1],[t-96,1],[t-95,2],[t-1,2],[t,3],[t+99,3],[t+100,4],[t+132,4],[t+133,5],[t+164,5],[t+165,0]])
      assert.equal(S.frame(ms,strong),k)
    assert.equal(S.contact(strong),t);assert.equal(S.duration(strong),t+165)
    assert(S.motion(t+55,strong,true).lift<0)
    assert.equal(S.motion(t-1,strong).recoil,0)
    assert.equal(S.motion(t+55,strong).recoil,strong?.15:.08)
    assert.equal(S.motion(t+165,strong).reach,0)
  }
})
test('contact distance fits both arenas in either direction for every silhouette pair, dodge remains clear',()=>{
  for(const from of ids)for(const to of ids)for(const [span,side] of [[169,89],[179,126],[179,106]]){
    const src=D.silhouettes[from],dst=D.silhouettes[to]
    const at=S.travel(S.motion(170),span,side,src,dst)
    const gap=span-at-side+Math.min(...src[1].map((v,i)=>v+dst[0][i]))/256*side
    assert(Math.abs(gap-1)<.0001)
    assert(at>0&&at<span-side*.5)
    assert(S.travel(S.motion(170,false,true),span,side,src,dst)<at)
  }
})
test('overlapping combo attacks finish presentation inside one turn; HP changes on its own contact',()=>{
  const list=Array.from({length:5},(_,i)=>({strong:true,actor:i,before:i,after:i+1}))
  for(let i=0;i<5;i++){
    const scale=1350/1900
    const prev=S.take(list,(380*i+214)*scale),hit=S.take(list,(380*i+216)*scale)
    assert.equal(prev.actor,i);assert.equal(prev.view,i);assert(!prev.landed)
    assert.equal(hit.actor,i);assert.equal(hit.view,i+1);assert(hit.landed)
  }
  assert.equal(S.take(list,1351),null)
})
test('lossy maps and malformed data are rejected rather than deforming a pet',()=>{
  const a=art('BC-04'),map=lut('BC-04')
  const h=S.checksum(map)
  map[0]^=1
  assert.throws(()=>S.assemble(a,map,h))
  map[3]=240
  assert.throws(()=>S.checksum(map))
  assert.throws(()=>S.assemble(a,map.subarray(0,8)))
})
function fake({badCanvas=false,badData=false}={}){
  const loads=[],images=[],sheets=[]
  const wx={loadSubpackage:o=>loads.push(o),createImage:()=>{
    const img={width:1280,height:256};images.push(img);return img
  },createCanvas:()=>{
    const cnv={getContext:()=>({drawImage(){},getImageData(x,y,w){
      if(badCanvas)throw Error('No pixel access')
      if(w===256)return {data:art('BC-04')}
      const data=lut('BC-04')
      if(badData)data[7]=0
      return {data}
    },putImageData(img){cnv.didDraw=img.data.length>0}})}
    sheets.push(cnv);return cnv
  }}
  const poses=S.poses(wx,()=>{},D.strikeChecks),src={width:256,height:256}
  const get=(slot='me',id='BC-04')=>poses.get(slot,id,src)
  return {loads,images,sheets,poses,get}
}
test('one load only, errors do not loop; missing IDs, unsupported Canvas or corrupt data remain playable',()=>{
  const a=fake()
  assert.equal(a.get('me','PE-88'),null);assert.equal(a.loads.length,0)
  a.get();a.get('foe');assert.equal(a.loads.length,1)
  a.loads[0].fail()
  for(let i=0;i<100;i++)assert.equal(a.get(),null)
  assert.equal(a.loads.length,1)
  for(const opts of [{badCanvas:true},{badData:true}]){
    const b=fake(opts);b.get();b.loads[0].success();b.get();b.images[0].onload()
    assert.equal(b.get(),null);assert(!b.sheets[0].didDraw);assert.equal(b.images.length,1)
  }
})
test('late callback after swap cannot replace a new fighter, role release drops buffers',()=>{
  const x=fake()
  x.get();x.loads[0].success();x.get('me','BD-01')
  const stale=x.images[0].onload
  x.get();stale()
  assert.equal(x.sheets.length,0)
  x.images[1].onload();assert(x.get().didDraw)
  x.get('foe');x.images[2].onload();x.get('helper');x.images[3].onload()
  assert.equal(x.sheets.length,3);assert(x.sheets.every(c=>c.width===1280))
  x.poses.drop('helper')
  assert.deepEqual(x.sheets.map(c=>c.width),[1280,1280,1])
  x.poses.release()
  assert(x.sheets.every(c=>c.width===1&&c.height===1))
  x.get('foe');const stale2=x.images[4].onload;x.poses.release();stale2()
  assert.equal(x.sheets.length,3)
})
