// Server-only login check. No production route or credentials are provisioned by the test build.
// Run after the host's request-size and rate checks, before calling the shared quota-bound recognizer.
const denied=()=>Response.json({ok:false,reason:'forbidden'}, {status:403})
export function wechatRoute({appId,appSecret,exchange=fetch,recognize}) {
  return async function handle(request) {
    if(request.method!=='POST' || new URL(request.url).pathname!=='/wechat/recognize')
      return Response.json({ok:false,reason:'not_found'},{status:404})
    const code=request.headers.get('X-WeChat-Code')
    if(!/^wx[a-f0-9]{16}$/.test(appId||'') || !appSecret || typeof recognize!=='function'
       || !code || code.length>256 || /\s/.test(code))return denied()
    try {
      const url=new URL('https://api.weixin.qq.com/sns/jscode2session')
      url.search=new URLSearchParams({appid:appId,secret:appSecret,js_code:code,grant_type:'authorization_code'})
      const res=await exchange(url,{redirect:'error',signal:AbortSignal.timeout(6000)})
      if(!res.ok)return denied()
      const body=await res.json()
      if(!body || (body.errcode!==undefined && body.errcode!==0) ||
         typeof body.openid!=='string'||!body.openid||
         typeof body.session_key!=='string'||!body.session_key)return denied()
    } catch(_) {return denied()}
    // Pass only the body. No session identifiers, client headers or credentials reach the photo processor.
    return recognize(request.body)
  }
}
