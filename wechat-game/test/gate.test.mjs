// Exercise the actual Worker handler offline. No developer tokens, camera or network.
import {test} from 'node:test'
import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'
import {createRequire} from 'node:module'
import {runInNewContext} from 'node:vm'
import {createHash} from 'node:crypto'
import worker,{createMemoryLimiter,GLOBAL_AI_PER_DAY,MAX_BODY_BYTES} from '../../backend/logic.js'

const require=createRequire(import.meta.url)
const M=require('../../build/wechat-game/model.js')
const storage=require('../../build/wechat-game/storage.js')
const image=readFileSync(new URL('../../game/samples/sample_cat_orange_01.jpg',import.meta.url)).toString('base64')
const endpoint='https://pixel-partner-recognize.pages.dev/wechat/recognize'
const config={WECHAT_APP_ID:'wx0123456789abcdef',WECHAT_APP_SECRET:'offline-fixture'}
const result={species:'cat',coat:'orange',features:['条纹'],confidence:.95}
const webOrigin='https://yanmeng0113-ctrl.github.io'
const session={openid:'offline-id',session_key:'offline-session'}
function post({url=endpoint,headers={},body={image}}={}) {
  return new Request(url,{method:'POST',headers:{'CF-Connecting-IP':'192.0.2.1',
    'X-WeChat-Code':'offline-code','Content-Type':'application/json',...headers},body:JSON.stringify(body)})
}
function fixture(t) {
  const calls={logins:0,budget:0,models:0}
  const limiter=createMemoryLimiter()
  const env={...config,__limiter:{checkAndCountIp:(...a)=>limiter.checkAndCountIp(...a),
    async consumeGlobalAi(...a){calls.budget++;return limiter.consumeGlobalAi(...a)}},
    AI:{async run(_,payload){calls.models++;assert.equal(payload.image,image);return {response:result}}}}
  const upstream=t.mock.method(globalThis,'fetch',async (url,opts)=>{
    calls.logins++
    assert.equal(url.origin+url.pathname,'https://api.weixin.qq.com/sns/jscode2session')
    assert.equal(url.searchParams.get('js_code'),'offline-code')
    assert.equal(url.searchParams.get('appid'),config.WECHAT_APP_ID)
    assert.equal(opts.redirect,'error')
    return Response.json(session)
  })
  return {calls,env,upstream,limiter}
}
test('unconfigured, missing code, invalid images and blocked clients cannot send or consume AI',async t=>{
  const {env,calls}=fixture(t)
  const status=async (options,extra={})=>(await worker.fetch(post(options),{...env,...extra})).status
  assert.equal(await status({}, {WECHAT_APP_SECRET:''}),404)
  assert.equal(await status({}, {WECHAT_APP_ID:'touristappid'}),404)
  assert.equal(await status({headers:{'X-WeChat-Code':'',Origin:webOrigin}}),403)
  assert.equal(await status({headers:{'CF-Connecting-IP':''}}),400)
  assert.equal(await status({headers:{'Content-Length':String(MAX_BODY_BYTES+1)}}),400)
  assert.equal(await status({body:{image:'invalid'}}),400)
  assert.equal(await status({}, {__limiter:{checkAndCountIp:async()=>({ok:false})}}),429)
  assert.deepEqual(calls,{logins:0,budget:0,models:0})
})
test('invalid sessions and login service errors fail closed, never consume model quota',async t=>{
  const {env,calls,upstream}=fixture(t)
  for(const body of [null,{}, {errcode:40029},{openid:'test'}, {...session,errcode:1}]){
    upstream.mock.mockImplementation(async()=>Response.json(body))
    const res=await worker.fetch(post(),env)
    assert.equal(res.status,403)
    assert.deepEqual(await res.json(),{ok:false,reason:'forbidden'})
  }
  upstream.mock.mockImplementation(async()=>{throw Error('offline')})
  assert.equal((await worker.fetch(post(),env)).status,403)
  assert.equal(calls.budget,0);assert.equal(calls.models,0)
})
test('Web and WeChat share the same per-IP and global limits; WX headers alone cannot authorize Web',async t=>{
  const {env,calls,limiter}=fixture(t)
  const web={url:new URL('/recognize',endpoint),headers:{Origin:webOrigin}}
  const now=Date.UTC(2026,11,12,12)
  env.__now=now
  assert.equal((await worker.fetch(post({url:web.url}),env)).status,403)
  for(let i=1;i<GLOBAL_AI_PER_DAY;i++)assert.ok((await limiter.consumeGlobalAi(now)).ok)
  assert.equal((await worker.fetch(post(web),env)).status,200)
  const over=await worker.fetch(post(),env)
  assert.equal(over.status,429)
  assert.deepEqual(await over.json(),{ok:false,reason:'budget'})
  for(let i=0;i<6;i++)await worker.fetch(post(web),env)
  assert.deepEqual(await (await worker.fetch(post(),env)).json(),{ok:false,reason:'rate_limited'})
  assert.equal(calls.logins,1);assert.equal(calls.models,1)
})
test('simulated wx request passes through Worker and saves original JPEG and partner across two restarts',async t=>{
  const {env,calls}=fixture(t)
  const mod={exports:{}}
  runInNewContext(readFileSync(new URL('../../build/wechat-game/photo.js',import.meta.url),'utf8'),
    {module:mod,require:n=>n==='./model'?M:{endpoint}})
  const photoAPI=mod.exports
  const data={preview:image},slots={}
  const wx={env:{USER_DATA_PATH:'private'},getFileSystemManager:()=>({
    readFileSync:p=>data[p],accessSync:p=>{if(!data[p])throw Error('missing')},writeFileSync:(p,v)=>{data[p]=v}}),
    getStorageSync:k=>slots[k]||'',setStorageSync:(k,v)=>{slots[k]=v},
    login:o=>o.success({code:'offline-code'}),
    request(o){
      assert.equal(o.url,endpoint)
      assert.equal(o.method,'POST')
      worker.fetch(post({url:o.url,body:o.data,headers:{...o.header,'X-WeChat-Code':o.header['X-WeChat-Code']}}),env)
        .then(async r=>{const data=await r.json();assert.deepEqual(data,{ok:true,...result})
          o.success({statusCode:r.status,data})}).catch(o.fail)
    }}
  const photo={preview:'preview',key:createHash('sha1').update(Buffer.from(image,'base64')).digest('hex')}
  Object.assign(photo,await photoAPI.recognize(wx,photo,{}))
  const store=storage.open(wx)
  const p=M.draft(store.value,M.find(photo),photo)
  photoAPI.persist(wx,photo,p)
  store.change(s=>M.adopt(s,p))
  for(let i=0;i<2;i++){
    const pet=M.active(storage.open(wx).value)
    assert.equal(pet.species,'cat');assert.equal(pet.coat,'orange')
    assert.equal(data['private/'+pet.photo],image)
  }
  assert.deepEqual(calls,{logins:1,budget:1,models:1})
})
