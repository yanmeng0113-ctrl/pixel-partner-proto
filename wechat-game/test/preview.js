// Offline test double, never included in the WeChat package. Load unmodified CommonJS files.
const wxEvents={}, logs={requests:0,offscreen:0,subpackages:[],picks:[],texts:[],shared:0,fail:[]}
let screenCanvas, callbacks=null, testPick='cancel'
logs.sprites=[]
logs.poses=[]
logs.strikes=[]
const sheets=new WeakMap()
const stats={logs,frames:{},phase:'trial',select:mode=>{testPick=mode}}
window.test=stats
let tempPath=''
const tempFiles={}
function canvas(){
  const c=document.createElement('canvas')
  if(!screenCanvas){
    document.body.appendChild(c)
    screenCanvas=c
    const ctx=c.getContext('2d')
    const write=ctx.fillText.bind(ctx),fill=ctx.fill.bind(ctx),draw=ctx.drawImage.bind(ctx)
    ctx.drawImage=(img,...args)=>{
      const path=(img.src||sheets.get(img)||'').replace(location.origin+'/','')
      if(!img.src&&sheets.has(img)) {
        const mirror=ctx.getTransform().a<0
        const [sx,sy,sw,sh]=args
        if(sy!==0||sw!==256||sh!==256||sx%256||sx>1024)logs.fail.push('bad strike crop')
        logs.strikes.push({path,cel:1+sx/256,mirror,time:performance.now()})
        const key=stats.phase+'-'+(mirror?'ally':'foe')
        if(sx===512&&!stats.frames[key]){
          // Capture the finished screen on a real full-extension draw.
          queueMicrotask(()=>{stats.frames[key]=c.toDataURL('image/png')})
        }
      }
      if(/^(pets|evolution)\//.test(path)){
        logs.sprites.push(path)
        const m=ctx.getTransform(),[x,y,w,h]=args.slice(-4)
        logs.poses.push({path,x:m.a*(x+w/2)+m.e,y:m.d*(y+h/2)+m.f,mirror:m.a<0,w,h})
      }
      draw(img,...args)
    }
    ctx.fillText=(s,x,y)=>{
      const m=ctx.getTransform(),w=ctx.measureText(s).width
      const left=x-(ctx.textAlign==='center'?w/2:ctx.textAlign==='right'?w:0)
      const pt=m.transformPoint(new DOMPoint(x,y))
      const pos={s,x:pt.x*innerWidth/c.width,y:pt.y*innerHeight/c.height}
      if(left*m.a+m.e<-.5 || (left+w)*m.a+m.e>c.width+.5 || pt.y>c.height || pt.y<0)
        logs.fail.push('overflow '+s)
      logs.texts.push(pos);write(s,x,y)
    }
    ctx.fill=(...params)=>{
      if(ctx.fillStyle==='#0d192b'){logs.texts=[];logs.sprites=[];logs.poses=[]}
      fill(...params)
    }
    for(const type of ['touchstart','touchend','touchcancel']){
      c.addEventListener(type,event=>{event.preventDefault();wxEvents[type](event)},{passive:false})
    }
  }else {
    logs.offscreen++
    const ctx=c.getContext('2d'),orig=ctx.drawImage.bind(ctx)
    ctx.drawImage=(img,...args)=>{
      const path=(img.src||'').replace(location.origin+'/','')
      if(/^(pets|evolution)\//.test(path))sheets.set(c,path)
      orig(img,...args)
    }
    c.toTempFilePathSync=o=>{
      tempPath=c.toDataURL('image/jpeg',o.quality)
      tempFiles[tempPath]=tempPath.split(',')[1]
      return tempPath
    }
  }
  return c
}
const wx={
  env:{USER_DATA_PATH:'wxfile://local-test'},
  getWindowInfo:()=>({windowWidth:innerWidth,windowHeight:innerHeight,pixelRatio:devicePixelRatio,
    statusBarHeight:24,safeArea:{top:24,bottom:innerHeight-(innerHeight>780?34:7)}}),
  getMenuButtonBoundingClientRect:()=>({bottom:innerHeight>780?82:56}),
  onWindowResize:fn=>{wxEvents.resize=fn},onTouchStart:fn=>{wxEvents.touchstart=fn},
  onTouchEnd:fn=>{wxEvents.touchend=fn},onTouchCancel:fn=>{wxEvents.touchcancel=fn},
  onHide:fn=>{wxEvents.hide=fn},onShow:fn=>{wxEvents.show=fn},
  createCanvas:canvas,createImage:()=>new Image(),
  loadSubpackage(o){logs.subpackages.push(o.name);setTimeout(o.success,10)},
  setStorageSync:(k,v)=>localStorage.setItem(k,v),getStorageSync:k=>localStorage.getItem(k)||'',
  getFileSystemManager:()=>({
    getFileInfo:async o=>{
      const bytes=Uint8Array.from(atob(tempFiles[o.filePath]),c=>c.charCodeAt(0))
      const digest=await crypto.subtle.digest('SHA-1',bytes)
      o.success({size:bytes.length,digest:Array.from(new Uint8Array(digest),n=>n.toString(16).padStart(2,'0')).join('')})
    },
    readFileSync:k=>tempFiles[k],writeFileSync:(k,v)=>{tempFiles[k]=v}
  }),
  requirePrivacyAuthorize:o=>o.success({}),
  chooseMedia(o) {
    logs.picks.push(o.sourceType[0])
    if(testPick==='cancel')return o.fail({errMsg:'chooseMedia:fail cancel'})
    o.success({tempFiles:[{tempFilePath:'samples/sample_cat_orange_01.jpg'}]})
  },
  request:o=>{logs.requests++;o.fail({errMsg:'Requests disabled'})},
  showShareMenu(){},onShareAppMessage:handler=>{callbacks=handler},
  shareAppMessage(o){if(JSON.stringify(o)!==JSON.stringify(callbacks())||o.imageUrl!=='icons/partner.png'||o.query)throw Error('Private share');logs.shared++},
  showModal(o){if(o.editable)o.success({confirm:true,content:'橘子汽水'});else {logs.modal=o.title;logs.body=o.content}}
}
stats.hide=()=>wxEvents.hide()
stats.show=()=>wxEvents.show()
stats.state=()=>JSON.parse(JSON.parse(localStorage.getItem('pixel.partner.wx.v1.a')).body)
const exportsCache={}
function require(name) {
  const key=name.replace(/^\.\//,'')
  if(!exportsCache[key]){
    const mod={exports:{}}
    exportsCache[key]=mod
    modules[key](require,mod,mod.exports)
  }
  return exportsCache[key].exports
}
require('game')
