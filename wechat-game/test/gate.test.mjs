import {test} from 'node:test'
import assert from 'node:assert/strict'
import {wechatRoute} from '../server/gate.mjs'

const request=(code='offline-fixture')=>new Request('https://test.invalid/wechat/recognize',{
  method:'POST',body:'{"image":"local-sample"}',headers:{'X-WeChat-Code':code}
})
const config={appId:'wx0123456789abcdef',appSecret:'offline-only'}
test('unconfigured or invalid sessions never reach recognition',async()=>{
  let seen=0
  const recognize=()=>{seen++}
  const exchange=()=>{throw Error('network unavailable')}
  const run=async(opts,code)=>assert.equal((await wechatRoute(opts)(request(code))).status,403)
  await run({recognize,exchange})
  await run({...config,recognize,exchange},'')
  await run({...config,recognize,exchange})
  for(const body of [null,{}, {errcode:40029},{openid:'test'}, {openid:'test',session_key:'test',errcode:1}]){
    await run({...config,recognize,exchange:async()=>Response.json(body)})
  }
  assert.equal(seen,0)
})
test('valid simulated session forwards only the image body once, without exposing session fields',async()=>{
  let seen=0
  const route=wechatRoute({...config,exchange:async(url,opts)=>{
    assert.equal(url.origin,'https://api.weixin.qq.com')
    assert.equal(url.searchParams.get('js_code'),'offline-fixture')
    assert.equal(opts.redirect,'error')
    return Response.json({openid:'fixture',session_key:'only-in-test'})
  },recognize:async stream=>{
    seen++
    assert.deepEqual(await new Response(stream).json(),{image:'local-sample'})
    return Response.json({ok:false,reason:'budget'},{status:429})
  }})
  const result=await route(request())
  assert.equal(seen,1)
  assert.equal(result.status,429)
  assert.deepEqual(await result.json(),{ok:false,reason:'budget'})
})
