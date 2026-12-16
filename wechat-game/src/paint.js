const M=require('./model')
const {D}=M
const C={ink:'#fff5dc',gold:'#ffda82',mint:'#8beac3',dim:'#bbcede',rose:'#ffadb6',jade:'#145653',
  navy:'#13243a',edge:'#38536d',violet:'#443a68',blue:'#264968',peach:'#ffcc91'}
function painter(wx,canvas,redraw) {
  let W,H,scale,top,left,ctx,buttons=[],pressed='',ready=false,loading=false,retryAt=0
  const images=new Map()
  const strike=require('./strike'),strikes=strike.poses(wx,redraw,D.strikeChecks)
  function size() {
    const info=wx.getWindowInfo?wx.getWindowInfo():wx.getSystemInfoSync()
    const {windowWidth:w,windowHeight:h}=info
    let capsule
    try {capsule=wx.getMenuButtonBoundingClientRect()} catch(_){}
    const safe=info.safeArea||{}
    top=Math.max(safe.top||0,info.statusBarHeight||0,(capsule&&capsule.bottom)||0)+5
    const bottom=Math.max(6,h-(safe.bottom||h)+4)
    const ratio=Math.min(info.pixelRatio||1,2.5)
    scale=Math.min(w/375,(h-top-bottom)/572)
    W=375
    H=Math.min(786,Math.floor((h-top-bottom)/scale))
    left=(w-W*scale)/2
    top+=(h-top-bottom-H*scale)/2
    canvas.width=Math.round(w*ratio)
    canvas.height=Math.round(h*ratio)
    ctx=canvas.getContext('2d')
    ctx.scale(ratio,ratio)
    ctx.translate(left,top)
    ctx.scale(scale,scale)
    redraw()
  }
  function loadEvo() {
    if(loading||ready||Date.now()<retryAt)return
    loading=true
    function fail(){loading=false;retryAt=Date.now()+30000;redraw()}
    try {wx.loadSubpackage({name:'evolution',success(){ready=true;loading=false;redraw()},fail})}
    catch(_){fail()}
  }
  function load(src) {
    const known=images.get(src)
    if(known) {
      known.used=Date.now()
      return known.ok?known.image:null
    }
    if(images.size>=32) {
      const sorted=Array.from(images.entries()).sort((a,b)=>a[1].used-b[1].used)
      images.delete(sorted[0][0])
    }
    const image=wx.createImage()
    const item={image,used:Date.now(),ok:false}
    images.set(src,item)
    image.onload=()=>{item.ok=true;redraw()}
    image.onerror=()=>{item.error=true;redraw()}
    image.src=src
    return null
  }
  function path(x,y,w,h,r) {
    r=Math.max(0,Math.min(r,h/2,w/2))
    ctx.beginPath()
    ctx.moveTo(x+r,y)
    ctx.lineTo(x+w-r,y);ctx.quadraticCurveTo(x+w,y,x+w,y+r)
    ctx.lineTo(x+w,y+h-r);ctx.quadraticCurveTo(x+w,y+h,x+w-r,y+h)
    ctx.lineTo(x+r,y+h);ctx.quadraticCurveTo(x,y+h,x,y+h-r)
    ctx.lineTo(x,y+r);ctx.quadraticCurveTo(x,y,x+r,y)
    ctx.closePath()
  }
  function box(x,y,w,h,fill=C.navy,edge='',r=11) {
    path(x,y,w,h,r)
    ctx.fillStyle=fill
    ctx.fill()
    if(edge){ctx.strokeStyle=edge;ctx.lineWidth=1.2;ctx.stroke()}
  }
  function text(value,x,y,px=16,color=C.ink,width=344,align='left',bold=false) {
    let s=String(value)
    ctx.font=(bold?'bold ':'')+px+'px sans-serif'
    ctx.textAlign=align
    ctx.textBaseline='middle'
    ctx.fillStyle=color
    if(ctx.measureText(s).width>width){
      const letters=Array.from(s)
      while(letters.length && ctx.measureText(letters.join('')+'…').width>width) letters.pop()
      s=letters.join('')+'…'
    }
    ctx.fillText(s,x,y)
  }
  function center(s,y,px=16,color=C.ink,width=342,bold=false) {
    text(s,W/2,y,px,color,width,'center',bold)
  }
  function image(src,x,y,w,h,cover=false,r=0,mirror=false,action=null) {
    const img=load(src)
    if(!img)return false
    const f=(cover?Math.max:Math.min)(w/img.width,h/img.height)
    const dw=img.width*f,dh=img.height*f
    ctx.save()
    if(cover||r){path(x,y,w,h,r);ctx.clip()}
    ctx.imageSmoothingEnabled=cover||src.includes('samples/')||src.includes('photo-')
    if(mirror){ctx.translate(2*x+w,0);ctx.scale(-1,1)}
    const sheet=action?strikes.get(action.slot,action.id,img):null
    const dx=x+(w-dw)/2,dy=y+(h-dh)/2
    if(sheet&&action.cel>0&&action.cel<=5) {
      try {ctx.drawImage(sheet,(action.cel-1)*256,0,256,256,dx,dy,dw,dh)}
      catch(_){ctx.drawImage(img,dx,dy,dw,dh)}
    }else ctx.drawImage(img,dx,dy,dw,dh)
    ctx.restore()
    return true
  }
  function pet(p,x,y,w,h,plate=true,faceRight=false,cel=null,slot=faceRight?'me':'foe') {
    const entry=M.find(p)
    if(!entry)return
    const action=id=>cel===null?null:{id,slot,cel}
    if(plate&&['black','blacklab','tortoiseshell'].includes(p.coat))box(x,y,w,h,'#9ab8ce')
    let showFallback=false
    if(p.stage===2) {
      loadEvo()
      const src='evolution/'+entry.advanced+'.png'
      if(ready && image(src,x,y,w,h,false,0,faceRight,action(entry.advanced)))return
      // Loading the original sprite below can evict this entry.
      const item=images.get(src)
      showFallback=!ready || !item || item.error
    }
    image('pets/'+entry.pack+'.png',x,y,w,h,false,0,faceRight,action(entry.pack))
    if(showFallback)
      text(loading?'加载二段…':'二段 · 暂用原形',x+w/2,y+h-6,11,C.gold,w,'center')
  }
  function prepare(p) {
    const e=M.find(p)
    if(!e)return
    if(p.stage===2)loadEvo()
    const evolved=p.stage===2&&ready,id=evolved?e.advanced:e.pack
    const base=load((evolved?'evolution/':'pets/')+id+'.png')
    if(base)strikes.get('helper',id,base)
  }
  function silhouette(p) {
    const e=M.find(p)
    return e&&D.silhouettes[p.stage===2&&ready?e.advanced:e.pack]
  }
  function advance(m,spacing,side,attacker,target){
    return strike.travel(m,spacing,side,silhouette(attacker),silhouette(target))
  }
  // Small contact accent from companion_fx.gd. Keep the limbs and face visible.
  function impact(m,x,y,side,fromLeft,guard=false){
    if(!m || m.since<0 || !m.cel || m.dodge)return
    const t=m.since/165,r=side*(m.strong?.16:.125),dir=fromLeft?1:-1
    const tint=guard?'#8de6ff':m.strong?'#ffad63':'#ffda82'
    ctx.save()
    ctx.globalAlpha=Math.max(0,1-t*t)
    ctx.translate(x,y)
    ctx.scale(dir,1)
    ctx.lineJoin='round'
    ctx.lineCap='round'
    for(let j=0;j<(m.strong&&!guard?2:1);j++){
      const u=r*(t*.45+j*.54)
      ctx.beginPath()
      if(guard){
        ctx.moveTo(0,-r*1.15);ctx.lineTo(-r*.33,0);ctx.lineTo(0,r*1.15)
      }else{
        ctx.moveTo(u-r,r*.60-j*5);ctx.lineTo(u-r*.08,r*.12-j*5);ctx.lineTo(u+r,-r*.82-j*5)
      }
      ctx.strokeStyle='#402e31';ctx.lineWidth=m.strong?5:4;ctx.stroke()
      ctx.strokeStyle=tint;ctx.lineWidth=m.strong?3:2;ctx.stroke()
    }
    const n=m.strong?7:4
    for(let i=0;i<n;i++){
      const angle=i*2*Math.PI/n+.54,dist=r*(.53+1.35*t)
      ctx.fillStyle=i%2?tint:'#fff6cf'
      ctx.fillRect(Math.round(Math.cos(angle)*dist),Math.round(Math.sin(angle)*dist),4,2)
    }
    ctx.restore()
  }
  function begin() {
    buttons=[]
    box(-880,-880,W+1760,H+1760,'#0d192b','',0)
    image('bg/BG-07.webp',-35,-90,W+70,H+176,true)
    box(-46,-94,W+92,H+187,'rgba(7,17,36,0.76)','',0)
  }
  function hit(key,x,y,w,h,run) {if(run) buttons.push({key,x,y,w,h,run})}
  function btn(key,title,x,y,w,h,run,fill=C.blue,edge='#51789b',color=C.ink,icon='',px=16) {
    const off=pressed===key?2:0
    box(x,y+3,w,h,'#091426')
    box(x,y+off,w,h,run?fill:'#243245',run?edge:'#374a5c')
    if(icon) image('icons/'+icon+'.png',x+11,y+(h-30)/2+off,30,30)
    text(title,x+w/2+(icon?16:0),y+h/2+off,px,run?color:'#a3b5bf',w-(icon?51:12),'center',true)
    hit(key,x,y,w,h,run)
  }
  function primary(key,title,y,run,icon='') {
    btn(key,title,14,y,347,49,run,C.mint,'#bcfadd','#103738',icon,18)
  }
  function bar(x,y,w,v,c) {
    box(x,y,w,7,'#0a1527','',4)
    if(v>0) box(x,y,Math.min(1,v)*w,7,c,'',4)
  }
  function at(touch) {
    if(!touch)return null
    const x=(touch.clientX-left)/scale,y=(touch.clientY-top)/scale
    return buttons.find(b=>x>=b.x && x<=b.x+b.w && y>=b.y && y<=b.y+b.h)
  }
  function input(onError) {
    wx.onTouchStart(e=>{
      const button=e.touches.length===1&&at(e.touches[0])
      pressed=button?button.key:''
      redraw()
    })
    wx.onTouchCancel(()=>{pressed='';redraw()})
    wx.onTouchEnd(e=>{
      const b=at(e.changedTouches[0]),last=pressed
      pressed=''
      if(b && b.key===last) {
        try {b.run()}catch(error){onError(error)}
      }
      redraw()
    })
  }
  function clearTouches(){pressed='';buttons=[]}
  function purgePhotos(){
    for (const key of images.keys())if(!/^(pets|evolution|samples|icons|bg)\//.test(key))images.delete(key)
  }
  size()
  return {get H(){return H},prepare,impact,advance,releasePoses:strikes.release,dropPose:strikes.drop,size,input,begin,text,box,center,btn,primary,pet,image,bar,hit,clearTouches,purgePhotos}
}
module.exports={painter,C}
