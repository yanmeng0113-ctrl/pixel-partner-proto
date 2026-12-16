// Offline, isolated tests against the actual built WeChat files.
const assert=require('node:assert/strict')
const test=require('node:test')
const fs=require('node:fs'), path=require('node:path')
const root=path.resolve(__dirname,'../../build/wechat-game')
const M=require(path.join(root,'model.js'))
const {open,slots}=require(path.join(root,'storage.js'))
const {lesson}=require(path.join(root,'trial.js'))
const {verify}=require('../rules/export.cjs')
const routes={mengyao:'GBH',tiebi:'GHGB',jifengshan:'GGB',zhiyu:'HRGB',guwu:'HB'}
const names={H:'hit',G:'guard',B:'burst',R:'heal'}
function make(sid='guwu',known=[],books=1) {
  let t=0
  const obj={}
  const wx={getStorageSync:k=>obj[k]||'', setStorageSync:(k,v)=>{obj[k]=v}}
  const store=open(wx)
  store.change(s=>{
    for(const e of M.D.entries.slice(0,2))M.adopt(s,M.draft(s,e))
    M.active(s).skills=known.slice()
    s.inventory.book=books
  })
  const ring=lesson(store,sid,()=>t)
  const before=JSON.stringify(obj)
  function actions(key){
    for(const k of key) {
      const prev=ring.node.turn
      assert.equal(ring.act(names[k]),true)
      assert.equal(ring.status(),'busy')
      assert.equal(ring.commit(),false)
      assert.equal(ring.act('hit'),false)
      assert.equal(ring.node.turn,prev+1)
      assert.equal(ring.restart(),false)
      assert.ok(ring.frame().beat)
      t+=2000
      assert.equal(ring.busy(),false)
    }
  }
  return {wx,obj,ring,store,before,actions}
}
test('build uses five Godot-generated practice tables; no other runtime learning path',()=>{
  const table=verify()
  assert.deepEqual(M.D.drills,table)
  assert.deepEqual(Object.keys(table).sort(),Object.keys(routes).sort())
  assert.deepEqual(fs.readdirSync(root).filter(f=>f.endsWith('.js')&&/M\.learn\s*\(/.test(fs.readFileSync(path.join(root,f),'utf8'))),['trial.js'])
  const store=make().store
  for(const id of ['bad','constructor','__proto__',null])assert.throws(()=>lesson(store,id))
})
for(const [id,route] of Object.entries(routes)) {
  test(id+' exhaustive route parity; no writes before confirmation',()=>{
    const states=M.D.drills[id].states
    let wins=0, losses=0,edges=0
    for(const [prefix,n] of Object.entries(states)){
      const {store,ring,actions,before,obj,wx}=make(id)
      actions(prefix)
      assert.deepEqual(ring.node,n)
      assert.equal(JSON.stringify(obj),before)
      assert.equal(ring.act('constructor'),false)
      assert.equal(ring.act('__proto__'),false)
      if(!n.done){
        assert.equal(ring.commit(),false)
        for(const [k,name] of Object.entries(names)){
          const next=n.options[name]?.next
          if(next){assert.ok(states[next]);assert.equal(next,prefix+k);edges++}
          else assert.equal(ring.act(name),false)
        }
      }else if(n.won){
        wins++
        const expected=JSON.parse(JSON.stringify(store.value))
        M.active(expected).skills.push(id);expected.inventory.book--
        assert.equal(ring.commit(),true)
        assert.equal(ring.commit(),false)
        assert.equal(ring.status(),'known')
        assert.deepEqual(store.value,expected)
        assert.equal(obj[slots[0]],obj[slots[1]])
        assert.deepEqual(open(wx).value,expected);assert.deepEqual(open(wx).value,expected)
      }else{
        losses++
        assert.equal(ring.commit(),false)
        assert.ok(n.reason)
        assert.equal(ring.restart(),true)
        assert.equal(ring.node.turn,0)
        assert.equal(JSON.stringify(obj),before)
      }
    }
    assert.equal(edges,Object.keys(states).length-1)
    assert(wins>=2&&losses>0)
    for (const k of Object.values(names)){
      const x=make(id)
      for(let j=0;j<5;j++)if(x.ring.node.options[k]?.next)x.actions(x.ring.node.options[k].next.slice(-1))
      assert.equal(x.ring.node.won,false)
    }
  })
  test(id+' cannot redeem stale, switched, already known, full, empty or closed lesson',()=>{
    for(const mode of ['closed','switched','replaced','known','full','empty']) {
      const prior=mode==='known'?[id]:mode==='full'?Object.keys(routes).filter(x=>x!==id).slice(0,3):[]
      const x=make(id,prior,mode==='empty'?0:2)
      x.actions(route)
      assert(x.ring.node.won)
      if(mode==='closed')x.ring.close()
      if(mode==='switched'){x.store.change(s=>{s.active=1});x.store.change(s=>{s.active=2})}
      if(mode==='replaced')x.store.change(()=>{})
      const old=JSON.stringify(x.obj)
      assert.equal(x.ring.commit(),false,mode)
      assert.equal(JSON.stringify(x.obj),old)
    }
  })
}
test('single failed write keeps original; ambiguous write is never blindly retried',()=>{
  for(const after of [false,true]) {
    const x=make('mengyao')
    x.actions(routes.mengyao)
    const old=x.wx.setStorageSync;let calls=0
    x.wx.setStorageSync=(k,v)=>{calls++;if(after)old(k,v);throw Error('synthetic')}
    assert.throws(()=>x.ring.commit(),/保存未确认/)
    assert.equal(x.ring.commit(),false)
    assert.equal(calls,1)
    assert.equal(x.store.blocked,true)
    assert.equal(x.store.value.inventory.book,1)
    if(!after)assert.equal(JSON.stringify(x.obj),x.before)
    const resumed=open(x.wx).value
    assert.equal(resumed.inventory.book,after?0:1)
    assert.deepEqual(M.active(resumed).skills,after?['mengyao']:[])
    assert.deepEqual(open(x.wx).value,resumed)
  }
})
test('a failed mirror commit is still single-spend and recoverable',()=>{
  const x=make('zhiyu')
  x.actions(routes.zhiyu)
  const old=x.wx.setStorageSync;let calls=0
  x.wx.setStorageSync=(k,v)=>{if(++calls===2)throw Error('synthetic');old(k,v)}
  assert(x.ring.commit())
  assert(!x.ring.commit())
  assert.match(x.store.warning,/备份未更新/)
  assert.deepEqual(open(x.wx).value,x.store.value)
})
