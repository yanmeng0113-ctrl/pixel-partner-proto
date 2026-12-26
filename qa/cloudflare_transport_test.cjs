#!/usr/bin/env node
'use strict';
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const assert = require('node:assert/strict');
const {createHash,webcrypto} = require('node:crypto');

const root=process.argv[2];
const source=process.argv[3];
if(!root || !source) throw Error('Usage: node qa/cloudflare_transport_test.cjs CANDIDATE OFFICIAL_WEB [RESULT_JSON]');
const js=fs.readFileSync(path.join(root,'index.js'),'utf8');
const start=js.indexOf('function makeSegmentLoader(manifest)');
const end=js.indexOf('const loadSegments = makeSegmentLoader(',start);
assert(start>=0 && end>start);
const manifest=JSON.parse(js.slice(end).match(/const loadSegments = makeSegmentLoader\((\{.*\})\);/)[1]);
const code=js.slice(start,end)+'\nmakeSegmentLoader('+JSON.stringify(manifest)+')';
const info=JSON.parse(fs.readFileSync(path.join(root,'build-info.json')));
const hash=b=>createHash('sha256').update(b).digest('hex');
const original=fs.readFileSync(path.join(source,'index.wasm'));
const pck=fs.readFileSync(path.join(source,'index.pck'));
const outcomes=[];
async function test(name,opts,run){
  const log=[];
  const context=vm.createContext({
    Uint8Array,ArrayBuffer,Blob,Response,ReadableStream,AbortController,
    DecompressionStream:opts.noGzip?undefined:DecompressionStream,
    crypto:webcrypto,URLSearchParams,location:{search:opts.slow?'?slow=1':''},
    setTimeout,clearTimeout,console,
    fetch:async (url, init)=>{
      log.push({url,cache:init?.cache});
      if(init?.signal?.aborted) throw new Error('aborted');
      let data;
      if(url==='index.wasm') throw Error('whole oversized WASM requested');
      if(!fs.existsSync(path.join(root,url))) return new Response('',{status:404});
      data=fs.readFileSync(path.join(root,url));
      if(opts.failParts && /^(parts|small)\//.test(url)) return new Response('',{status:503});
      if(opts.damagePrimary && url.startsWith('parts/') && manifest['index.wasm'].parts[0]===path.basename(url,'.bin')){
        data=Buffer.from(data); data[0]^=1;
      }
      if(opts.damageRaw && url.startsWith('wasm-raw/')){
        data=Buffer.from(data); data[0]^=1;
      }
      return new Response(data,{status:200});
    }
  });
  const loader=vm.runInContext(code,context);
  const progress={total:original.length,loaded:0,done:false};
  await run(loader,progress,log);
  assert(!log.some(x=>x.url==='index.wasm'));
  outcomes.push({name,pass:true,requests:log.length,primary:log.filter(x=>x.url.startsWith('parts/')).length,small:log.filter(x=>x.url.startsWith('small/')).length,raw:log.filter(x=>x.url.startsWith('wasm-raw/')).length,wholePck:log.filter(x=>x.url==='index.pck').length});
  console.log('PASS',JSON.stringify(outcomes.at(-1)));
}
async function engine(loader,progress){
  const response=await loader('index.wasm',progress,true,()=>{throw Error('unexpected original fallback')});
  assert.equal(response.headers.get('content-type'),'application/wasm');
  const actual=Buffer.from(await response.arrayBuffer());
  assert.equal(hash(actual),info.logical_wasm.sha256);
  assert.equal(actual.length,original.length);
  assert.equal(progress.done,true);
  return actual;
}
(async()=>{
  await test('normal gzip',{},async(loader,p,log)=>{
    const b=await engine(loader,p); assert(WebAssembly.validate(b)); 
    const module=await WebAssembly.compileStreaming(Promise.resolve(new Response(b,{headers:{'Content-Type':'application/wasm'}})));
    assert(WebAssembly.Module.exports(module).length>0);
    assert(!log.some(x=>x.url.startsWith('wasm-raw/')));
  });
  await test('slow 256KiB segments',{slow:true},async(l,p,log)=>{
    await engine(l,p); assert(log.some(x=>x.url.startsWith('small/'))); assert(!log.some(x=>x.url.startsWith('wasm-raw/')));
  });
  await test('corrupt primary recovers from small pieces',{damagePrimary:true},async(l,p,log)=>{
    await engine(l,p);assert(log.some(x=>x.url.startsWith('small/')));assert(!log.some(x=>x.url.startsWith('wasm-raw/')));
  });
  await test('both compressed routes fail; raw fallback',{failParts:true},async(l,p,log)=>{
    const b=await engine(l,p);assert(WebAssembly.validate(b));assert.equal(log.filter(x=>x.url.startsWith('wasm-raw/')).length,6);
    const pp={total:pck.length,loaded:0,done:false};const data=await l('index.pck',pp,false,()=>{throw Error('unexpected original fallback')});
    assert.equal(hash(Buffer.from(data)),info.logical_pck.sha256);assert(pp.done);
  });
  await test('no DecompressionStream',{noGzip:true},async(l,p,log)=>{
    const b=await engine(l,p); assert(WebAssembly.validate(b));assert.equal(log.filter(x=>x.url.startsWith('wasm-raw/')).length,6);
    const pp={total:pck.length,loaded:0,done:false}; const data=await l('index.pck',pp,false,()=>{throw Error('unexpected original fallback')});
    assert.equal(hash(Buffer.from(data)),info.logical_pck.sha256);assert(pp.done);
  });
  await test('damaged raw segment fails closed',{noGzip:true,damageRaw:true},async(l,p,log)=>{
    await assert.rejects(l('index.wasm',p,true,()=>{throw Error('original')}),/Damaged asset segment/);assert(!p.done);assert.equal(log.filter(x=>x.url.startsWith('wasm-raw/')).length,2);
  });
  await test('unrelated requests untouched',{},async(l,p,log)=>{
    assert.equal(await l('photo-upload',p,false,()=>Promise.resolve('original-path')),'original-path'); assert.equal(log.length,0);
  });
  if(process.argv[4]) fs.writeFileSync(process.argv[4],JSON.stringify(outcomes,null,2)+'\n');
  console.log('CF_TRANSPORT_PASS',outcomes.length);
})().catch(e=>{console.error(e);process.exitCode=1});
