const M=require('./model')
const B=require('./battle')
const strike=require('./strike')
const Photo=require('./photo')
const {painter,C}=require('./paint')
const {open}=require('./storage')
const {D}=M
const {lesson,drawTrial}=require('./trial')

function start(wx) {
  const store=open(wx)
  let dirty=true,hidden=false,screen='home',page=0,notice=store.warning,until=Date.now()+5000
  let sample=null,candidate=null,photo=null,task=null,battle=null,paused=false,lastRound=0
  let ring=null,wasAnimating=false,events=[],eventStart=0
  let H,levelBefore=0,detailReturn='dex'
  const redraw=()=>{dirty=true}
  const draw=painter(wx,wx.createCanvas(),redraw)
  const {text,center,box,btn,primary,pet,image,bar,hit}=draw
  const value=()=>store.value
  const current=()=>M.active(value())
  const speak=(message,ms=2350)=>{notice=message;until=Date.now()+ms;redraw()}
  function fail(error){
    speak(store.warning||(error instanceof Error?error.message:'操作未完成，请重试'),3600)
  }
  function go(next,n=0) {
    if(screen==='trial'||screen==='battle'){draw.releasePoses();events=[]}
    if(ring&&next!=='trial'){ring.close();ring=null}
    if(task){task.cancelled=true;if(task.task&&task.task.abort)task.task.abort();task=null}
    if(!['confirm','preview','waiting'].includes(next)){
      photo=null;candidate=null;sample=null;draw.purgePhotos()
    }
    if(!['battle','swap'].includes(next))battle=null
    screen=next
    page=n
    notice=''
    draw.clearTouches()
    redraw()
  }
  const home=()=>go('home')
  const change=fn=>{const msg=store.change(fn);if(msg)speak(msg);redraw()}
  const caught=e=>value().pets.find(p=>!p.photo&&p.ref===e.file)
  const unlocks=()=>new Set(value().pets.map(p=>M.find(p).pack))
  function header(title,back=home){
    btn('back','‹  返回',14,1,78,40,back,C.navy,C.edge,C.dim,'',15)
    center(title,22,20,C.gold,180,true)
  }
  function pages(count,size,y) {
    const total=Math.max(1,Math.ceil(count/size))
    page=Math.min(total-1,page)
    btn('prev','上一页',14,y,106,44,page>0?()=>{page--}:null)
    center((page+1)+'  /  '+total,y+22,16,C.dim)
    btn('next','下一页',255,y,106,44,page+1<total?()=>{page++}:null)
  }
  function inventory(y) {
    const v=value().inventory
    const items=[['肉',v.meat],['草',v.grass],['杂',v.mix],['书',v.book],['材料',v.evo_mat]]
    items.forEach(([label,num],i)=>{
      text(label+' '+num,47+i*68,y,14,i===4?C.gold:C.dim,76,'center')
    })
  }
  function main() {
    const s=value(),p=current(),d=M.progress(s)
    const hero=H-329
    image('icons/partner.png',12,0,43,43)
    text('像素拍档',60,21,23,C.gold,134,'left',true)
    btn('light',s.night?'白昼':'月光',220,2,66,39,()=>change(a=>{a.night=!a.night}),C.navy,C.edge,C.mint,'',15)
    btn('settings','设置',294,2,67,39,()=>go('settings'),C.navy,C.edge,C.dim,'',15)
    const note=d.claimed?'今日委托已完成':d.done?'委托完成，领取奖励':M.daily(d.date).text.split('（')[0]
    text('今日委托',16,64,15,C.gold,78,'left',true)
    text(note+'  ›',359,64,15,C.mint,254,'right')
    hit('mission',12,45,350,38,()=>go('quest'))
    box(12,86,351,hero,C.navy,'#c19b65',14)
    image('bg/'+(s.night?'BG-06':'BG-05')+'.webp',14,88,347,hero-4,true,12)
    const lift=Math.sin(Date.now()/470)*2
    const size=Math.min(124,hero*.435)
    pet(p||{species:'cat',coat:'orange'},(375-size)/2,86+hero*.78-size+lift,size,size,false)
    const y=hero+86
    box(20,y-45,335,38,'rgba(12,26,42,.90)','',9)
    if(p){
      text(p.name+'  Lv.'+p.level,31,y-25,16,C.ink,192,'left',true)
      text((p.stage===2?'二段':'初形')+'  ·  战力 '+Math.round(M.stats(p).power),344,y-25,14,C.gold,132,'right')
    }else center('从一张照片开始，认识你的第一只伙伴',y-25,15,C.ink,318)
    hit('greet',14,88,347,hero-4,()=>go(p?'care':'capture'))
    primary('capture',p?'收服新伙伴':'认识第一只伙伴',y+11,()=>go('capture'),'nav-01')
    const actions=[
      ['care','伙伴养成','03','#663d53','#b97b90'],['explore','探索战斗','02','#24496b','#5b95bc'],
      ['dex','图鉴 '+unlocks().size+'/31','04',C.violet,'#9384c1'],['album','相册 '+s.pets.length,'07','#1c4c52','#518587']
    ]
    actions.forEach(([key,label,icon,fill,edge],i)=>{
      btn(key,label,14+i%2*178,y+71+Math.floor(i/2)*59,169,49,()=>{
        if(!p && key!=='dex'){go('capture');speak('先带一只伙伴回家吧');return}
        go(key)
      },fill,edge,C.ink,'nav-'+icon)
    })
    inventory(y+206)
    if(store.warning)center(store.warning,y+231,13,C.rose)
    else center(p?'进度已存于本机  ·  点击伙伴查看养成':'图鉴提供 31 种花色，选样本无需上传',y+231,13,C.dim)
  }
  function capture(){
    header('遇见伙伴')
    const h=H-370
    image('bg/BG-01.webp',14,59,347,h,true,14)
    pet({species:'cat',coat:'orange'},136,59+h*.405,103,h*.48,false)
    const y=59+h
    primary('samples','从图鉴挑选  ·  31 种花色',y+15,()=>go('dex'),'nav-04')
    center('内置照片可直接收服，离线也能玩',y+88,14,C.dim)
    btn('camera','拍一张',14,y+112,169,49,()=>choose('camera'),C.jade,'#478e81',C.ink,'nav-01')
    btn('albumPick','从相册选',192,y+112,169,49,()=>choose('album'),C.blue,'#5b95bc',C.ink,'nav-07')
    box(14,y+181,347,115,C.navy,C.edge)
    center(Photo.endpoint?'确认后才会把压缩图发送给 Kimi':'测试版拍照与选图仅在本机预览',y+207,15,C.gold)
    center(Photo.endpoint?'由 Cloudflare 转发，请勿上传含人脸的照片':'当前未连接识别服务，不会上传照片',y+239,14,C.dim)
    center('请使用有权使用、不含人脸的动物照片',y+270,14,C.dim)
  }
  async function choose(source) {
    if(task)return
    const op={};task=op
    try{
      const result=await Photo.choose(wx,source,op)
      if(op.cancelled)return
      task=null
      const already=value().pets.find(p=>p.ref===result.key)
      if(already){select(already);return}
      photo=result
      go('preview')
    }catch(err){
      if(!op.cancelled && !/cancel/i.test(err&&err.errMsg||''))speak('未能读取照片，请检查授权或换一张',3500)
    }finally{if(task===op)task=null}
  }
  async function submit() {
    if(task||!photo||!Photo.endpoint)return
    go('waiting')
    const op={};task=op
    try{
      const result=await Photo.recognize(wx,photo,op)
      if(op.cancelled)return
      task=null
      Object.assign(photo,result)
      confirm(M.find(result),'capture')
    }catch(err){
      if(!op.cancelled){go('preview');speak(err instanceof Error?err.message:'网络暂不可用，请稍后再试',4000)}
    }finally{if(task===op)task=null}
  }
  function preview(){
    const waiting=screen==='waiting'
    header(waiting?'正在识别':'本机预览',()=>go('capture'))
    box(14,62,347,H-269,C.navy,C.edge)
    image(photo.preview,22,70,331,H-285)
    center(waiting?'正在等待识别结果…':Photo.endpoint?'压缩图将经 Cloudflare 发给 Kimi':'照片只在本机预览，没有上传',H-174,16,C.mint)
    center(Photo.endpoint?'只使用有权上传且不含人脸的照片':'接入识别服务前，可以先用图鉴收服',H-145,14,C.dim)
    primary('submit',waiting?'取消识别':Photo.endpoint?'同意并识别':'从图鉴挑选',H-115,
      waiting?()=>go('capture'):Photo.endpoint?submit:()=>go('dex'))
    btn('retry','重新选图',14,H-54,347,44,()=>go('capture'))
  }
  function select(p) {
    change(s=>{s.active=p.id})
    go('care')
  }
  function confirm(item,from) {
    const existing=!photo&&caught(item)
    if(existing){select(existing);return}
    sample=item
    candidate=M.draft(value(),item,photo)
    detailReturn=from
    go('confirm',page)
  }
  function rename() {
    const target=candidate
    wx.showModal({title:'给伙伴取名',editable:true,placeholderText:'最多 16 个字',confirmText:'取好啦',
      success(r){if(r.confirm&&candidate===target){target.name=M.nickname(r.content)||target.name;redraw()}}})
  }
  function adopt(){
    const p=candidate
    if(photo) Photo.persist(wx,photo,p)
    change(s=>M.adopt(s,p))
    home()
    speak(p.guide?'欢迎回家！已收到 20 份进化材料':'新伙伴已入住小屋')
  }
  function profile(){
    header('相遇时刻',()=>go(detailReturn,page))
    const p=candidate,h=H-390,y=64+h
    image(photo?photo.preview:'samples/'+sample.file,14,64,164,h,true,13)
    box(196,64,165,h,'#2c4356','#6a97a3')
    pet(p,202,72,153,h-16)
    const source=photo?(photo.coat===p.coat?'识别 '+Math.round(photo.confidence*100)+'%':'已调整花色'):'图鉴样本'
    text(source,97,y+21,14,C.dim,158,'center')
    text('伙伴形象',277,y+21,14,C.dim,155,'center')
    center(D.SPECIES[p.species].name+'  ·  '+sample.name,y+62,20,C.gold,334,true)
    center(sample.features.slice(0,2).join('  /  '),y+93,15,C.dim)
    if(photo){
      const entries=D.entries.filter(e=>e.species===p.species)
      btn('correct','调整花色',14,y+114,347,42,entries.length>1?()=>{
        const name=candidate.name,auto=D.SPECIES[p.species].name+'·'+sample.name.slice(0,2)
        confirm(entries[(entries.indexOf(sample)+1)%entries.length],'capture')
        if(name!==auto)candidate.name=name
      }:null)
    }else{
      center(sample.credit.author+'  ·  '+sample.credit.license,y+136,13,C.dim,330)
      hit('source',14,y+114,347,42,()=>credit(sample))
    }
    btn('name',p.name+'    修改名字',14,y+168,347,46,rename,C.violet,'#8376ad')
    center((p.variant?'奇遇伙伴  ·  ':'')+'天赋  '+D.TALENTS[M.talent(p)].name+'    战力  '+Math.round(M.stats(p).power),y+244,15,C.mint)
    primary('adopt','收服，带回小屋',H-61,adopt,'nav-03')
  }
  function credit(e){
    const a=e.credit
    wx.showModal({title:'样本致谢',content:[a.label,a.author,a.license,a.source,a.license_url||'','样本来源 Wikimedia Commons，照片等比缩放',
      D.redrawn.includes(e.pack)?'伙伴 '+e.pack+' / '+e.advanced+' 基于此照改绘并制作动作，沿用上述许可。':''].join('\n'),showCancel:false})
  }
  function gallery(kind) {
    const dex=kind==='dex',swapping=kind==='swap'
    const list=dex?D.entries:swapping?B.partners(battle):value().pets
    header(dex?'伙伴图鉴':swapping?'选择出战':'伙伴相册',swapping?()=>{go('battle');lastRound=Date.now()}:home)
    center(dex?'点选一种花色  ·  已收集 '+unlocks().size+' / 31':swapping?'每只伙伴会保留本场体力':'点选伙伴即可设为出战并查看养成',67,14,C.dim)
    const per=dex?9:6,cols=dex?3:2,w=(347-(cols-1)*9)/cols,h=(H-167)/3
    pages(list.length,per,H-55)
    const owned=unlocks()
    list.slice(page*per,page*per+per).forEach((item,i)=>{
      const x=14+(i%cols)*(w+9),y=88+Math.floor(i/cols)*(h+8)
      const on=dex?owned.has(item.pack):value().active===item.id
      box(x,y,w,h,on?'#204c4d':C.navy,on?'#77dfb9':C.edge)
      if(!dex&&!swapping) {
        image(item.photo?wx.env.USER_DATA_PATH+'/'+item.photo:'samples/'+item.ref,x+5,y+5,w-10,h-48,true,8)
        pet(item,x+w-50,y+h-81,44,44)
      }else pet(item,x+9,y+6,w-18,h-50)
      const title=dex && item.name.length>7?item.name.split('（')[0]:item.name
      text(title,x+w/2,y+h-31,14,C.ink,w-8,'center',true)
      text(dex?D.SPECIES[item.species].name+(on?' · 已收服':''):'Lv.'+item.level+'  '+(item.stage===2?'二段':'初形'),x+w/2,y+h-13,12,on?C.mint:C.dim,w-6,'center')
      hit('tile'+i,x,y,w,h,()=>{
        if(dex)confirm(item,'dex')
        else if(swapping){B.swap(battle,item);go('battle');lastRound=Date.now()}
        else select(item)
      })
    })
  }
  function care(){
    const p=current(),s=value(),sp=D.SPECIES[p.species],v=s.inventory,st=M.stats(p)
    header('伙伴养成')
    const h=H-423,y=h+53
    box(14,53,347,h,C.navy,C.edge)
    pet(p,32,65+(h-24)*.08,104,(h-24)*.84)
    text(p.name,156,79,18,C.gold,193,'left',true)
    text('Lv.'+p.level+'  ·  '+(p.stage===2?'二段':'初形')+'   战力 '+Math.round(st.power),156,108,15,C.ink,194)
    text(D.BOND_STAGES[M.bondIndex(p.bond)]+'  '+p.bond+'  ·  爱吃'+sp.diet+'系',156,137,14,C.mint,192)
    const need=M.levelCost(p.level)
    bar(156,y-41,185,p.level===30?1:p.xp/need,C.gold)
    text(p.level===30?'已满级':'经验 '+p.xp+' / '+need,156,y-18,13,C.dim,192)
    text('投喂食材',16,y+27,17,C.ink,152,'left',true)
    text('合口味  经验 +6',359,y+27,14,C.dim,176,'right')
    Object.keys(D.FOODS).forEach((f,i)=>{
      const food=D.FOODS[f],fav=food.diet===sp.diet
      btn(f,food.diet+' ×'+v[f],14+i*119,y+48,109,50,v[f]?()=>change(a=>M.feed(a,f)):null,
        fav?C.jade:C.blue,fav?C.mint:C.edge,C.ink,food.icon.toLowerCase(),15)
    })
    const talent=D.TALENTS[sp.talent].name
    btn('skills','天赋 · '+talent+'      技能书 ×'+v.book+'  ›',14,y+115,347,47,()=>go('skills'),C.violet,'#7268a0')
    const level=D.TIER[sp.tier].evo_lv
    box(14,y+178,347,115,'#273346',C.edge)
    const ok=p.stage===1&&v.evo_mat>=20&&(p.guide||(p.voucher&&p.level>=level))
    center(p.stage===2?'已进化为成熟形态':p.guide?'首位伙伴可直接进化':'Lv.'+level+'  ·  胜利凭证'+(p.voucher?'已获得':'未获得'),y+201,15,C.gold)
    btn('evolve',p.stage===2?'材料库存  '+v.evo_mat:'二段进化    材料 '+v.evo_mat+'/20',26,y+228,323,48,
      ok?()=>{levelBefore=Math.round(st.power);change(M.evolve);go('evolved')}:null,C.jade,C.mint)
    btn('myalbum','切换伙伴',14,H-60,166,48,()=>go('album'))
    btn('explore','去探索',190,H-60,171,48,()=>go('explore'),C.mint,C.mint,'#123537')
  }
  function evolved() {
    header('进化时刻',()=>go('care'))
    const p=current(),st=M.stats(p),h=H-310
    box(14,69,347,h,'#203653','#d9b26d')
    pet({...p,stage:1},34,99+(h-60)*.08,100,(h-60)*.84)
    center('›',69+h/2,40,C.gold)
    pet(p,216,84+(h-30)*.08,125,(h-30)*.84)
    center(p.name+'  ·  成熟形态',H-197,21,C.mint,345,true)
    center('战力  '+levelBefore+'   →   '+Math.round(st.power)+'     生命  '+st.hp,H-147,17,C.gold)
    center('初遇照片、名字和花色都保留了',H-108,15,C.dim)
    primary('care','回到养成',H-62,()=>go('care'))
  }
  function skills() {
    header('学习技能',()=>go('care'))
    const p=current(),t=D.TALENTS[M.talent(p)]
    text('天赋 · '+t.name,14,70,17,C.gold,190)
    text('技能书 ×'+value().inventory.book,360,70,15,C.mint,150,'right')
    const desc={
      lianji:'攻击时有 '+(p.stage===2?'35%':'25%')+' 概率追加 60% 伤害',
      tieqiao:'受到的伤害降低 '+(p.stage===2?'32%':'25%'),
      yuelang:'攻击伤害增加 '+(p.stage===2?'16%':'10%')
    }
    center(desc[M.talent(p)]||t.desc,103,14,C.dim)
    const effects={
      mengyao:'探索中每出手 3 次，第 3 次力量 ×1.4',
      jifengshan:'探索中闪避率增加 15 个百分点',
      zhiyu:'生命低于 40% 时恢复 25%，冷却 4 回合',
      guwu:'探索中攻击伤害增加 15%',
      tiebi:'探索中减伤增加 15 个百分点，最多 60%'
    }
    const gap=(H-146)/5
    Object.entries(D.LEARNABLE).forEach(([id,s],i)=>{
      const y=130+gap*i,known=p.skills.includes(id)
      box(14,y,347,gap-9,C.navy,C.edge)
      text(s.name,28,y+22,16,C.ink,150,'left',true)
      text(effects[id],28,y+gap-29,15,C.dim,319)
      text(known?'已学 · 练习':'试技  ›',343,y+22,16,known?C.dim:C.mint,126,'right')
      hit(id,14,y,347,gap-9,()=>{ring=lesson(store,id);go('trial')})
    })
  }
  function quest(){
    header('生境委托')
    const d=M.progress(value()),task=M.daily(d.date),h=H-383
    image('bg/BG-03.webp',14,60,347,h,true,13)
    const item=D.entries.find(e=>M.matches(e,d.date)&&!caught(e))
    if(item)pet(item,124,60+h*.38,128,h*.54,false)
    center(task.text.split('（')[0],H-287,21,C.gold,340,true)
    center((d.fed?'已喂养':'未喂养')+'     /     '+(d.won?'已胜利':'未胜利'),H-248,15,C.dim)
    center('奖励   进化材料 ×2  ·  当前伙伴亲密度 +10',H-212,15,C.mint)
    primary('claim',d.claimed?'今日奖励已领取':d.done?'领取奖励':item?'去见合适的小伙伴':'去拍照',H-175,
      d.claimed?null:d.done?()=>{change(s=>M.claim(s,d.date));speak('奖励已放入背包')}:item?()=>confirm(item,'quest'):()=>go('capture'))
    box(14,H-104,347,85,C.navy,C.edge)
    center('明日约定',H-79,14,C.dim)
    center(M.daily(M.today(1)).text.split('（')[0],H-45,16,C.gold)
  }
  function explore() {
    header('选择生境')
    center('战斗自动进行，随时可以援护或撤退',73,15,C.dim)
    const gap=(H-113)/3
    D.CHAPTERS.forEach((chapter,i)=>{
      const y=99+gap*i
      image('bg/'+chapter.bg+'.webp',14,y,347,gap-13,true,12)
      box(14,y+gap-80,347,67,'rgba(8,24,43,.89)','',10)
      text(chapter.name,28,y+gap-60,19,C.gold,209,'left',true)
      text('基础 Lv.'+chapter.base_lv+'    '+chapter.wild.map(k=>D.SPECIES[k].name).join(' · '),28,y+gap-32,14,C.ink,251)
      text('出发  ›',348,y+gap-47,16,C.mint,70,'right',true)
      hit(chapter.id,14,y,347,gap-13,()=>{
        battle=B.start(value(),chapter)
        paused=false;lastRound=Date.now();go('battle')
      })
    })
  }
  function finish(){
    if(!battle.over||battle.settled)return
    try{
      const msg=store.change(s=>B.settle(s,battle))
      battle.settled=true
      battle.result=msg
    }catch(e){battle.result='结算未确认，请重开核对';fail(e)}
  }
  function showHits(list){
    events=list||[]
    eventStart=Date.now()
    const helper=events.find(e=>e.helper)
    if(helper)draw.prepare(helper.actor)
  }
  function fight(){
    const b=battle,won=b.foe.hp===0,h=H-300
    center(b.chapter.name+'   ·   '+(b.round?'第 '+b.round+' 回合':'准备出发'),26,20,C.gold,325,true)
    image('bg/'+b.chapter.bg+'.webp',14,56,347,h,true,13)
    // Art faces left in all 62 source files. Keep both feet on one line, even during a swap.
    const unit=(a,x,color)=>{
      box(x,64,161,76,'rgba(11,27,48,.93)')
      text(a.p.name,x+10,82,15,color,101,'left',true)
      text('Lv.'+a.p.level,x+151,82,13,C.ink,45,'right')
      bar(x+10,100,141,a.hp/a.st.hp,color)
      text(a.hp+' / '+a.st.hp+(a.shield?'   盾 '+a.shield:''),x+10,122,13,C.ink,141)
    }
    const clip=strike.take(events,Date.now()-eventStart)
    const now=clip?clip.view:b
    unit({...b.me,hp:now.me.hp,shield:now.me.shield},22,C.mint)
    unit({...b.foe,hp:now.foe.hp,shield:now.foe.shield},192,C.rose)
    const side=Math.min(89,Math.floor((h-92)*.53))
    const ground=56+Math.round(h*.81)
    const participant=(p,ally,base)=>{
      const target=clip&&clip.ally!==ally
      const attacking=clip&&!target&&!clip.helper
      const step=attacking?draw.advance(clip,169,side,p,ally?b.foe.p:b.me.p):target?-side*clip.recoil:0
      const x=base+step*(ally?1:-1)
      box(x-34,ground-8,68,9,'rgba(16,37,37,.32)','',5)
      box(x-24,ground-6,48,6,'rgba(16,37,37,.23)','',3)
      pet(p,x-side/2,ground-side+(target?side*clip.lift:0),side,side,false,ally,attacking?clip.cel:0)
      if(target&&clip.landed){
        const key=ally?'me':'foe',was=clip.before[key],current=clip.after[key]
        const hp=was.hp-current.hp,shield=was.shield-current.shield
        const caption=clip.dodge?'闪避':hp?'−'+hp:'盾 −'+shield
        const y=Math.max(156,ground-side-16)
        box(x-30,y-13,60,26,'#101e33',clip.dodge?C.mint:C.gold,9)
        text(caption,x,y,16,clip.dodge?C.mint:C.gold,58,'center',true)
      }
    }
    participant(b.me.p,true,103)
    participant(b.foe.p,false,272)
    if(clip&&clip.helper){
      const sz=side*.77
      pet(clip.actor,142+sz*clip.reach,ground-sz+6,sz,sz,false,true,clip.cel,'helper')
    }
    if(clip)draw.impact(clip,clip.ally?272-side*.39:103+side*.39,ground-side*.33,side,clip.ally)
    const y=56+h
    box(14,y+12,347,107,C.navy,C.edge)
    if(b.over&&!clip){
      center(won?'胜利！':'伙伴休息一下',y+43,22,won?C.gold:C.rose,326,true)
      center(b.result,y+84,15,C.mint,326)
      primary('again','返回探索',y+135,()=>go('explore'))
      btn('home','回小屋',14,y+194,347,42,home)
    }else{
      now.log.slice(-3).forEach((s,i)=>text(s,30,y+35+i*29,15,i===2?C.mint:C.ink,309))
      if(b.over)return
      btn('aid',b.aid?'援护 '+b.aid:'援护',14,y+134,110,46,b.aid?null:()=>{showHits(B.aid(b));finish()},C.jade,'#478e81')
      btn('swap',b.swap?'替换 '+b.swap:'换伙伴',133,y+134,109,46,!b.swap&&B.partners(b).length?()=>go('swap'):null)
      btn('pause',paused?'继续':'暂停',251,y+134,110,46,()=>{paused=!paused;events=[];lastRound=Date.now()})
      btn('leave','撤退，不扣物品',14,y+192,347,44,()=>go('explore'),C.navy,C.edge,C.dim)
    }
  }
  function settings() {
    header('设置与存档')
    box(14,66,347,167,C.navy,C.edge)
    center('这台设备的小屋',99,20,C.gold,325,true)
    center('伙伴 '+value().pets.length+'    探索胜利 '+value().wins+' 次',137,16,C.mint)
    center(store.warning||'操作后自动保存，两份记录轮流写入',176,14,C.ink)
    center('与网页版独立，清除微信数据可能丢失进度',209,14,C.dim)
    btn('creditList','查看样本照片与署名',14,257,347,49,()=>go('credits'),C.violet,'#8376ad',C.ink,'nav-07')
    btn('privacy','照片与隐私说明',14,322,347,49,()=>wx.showModal({
      title:'照片与隐私',showCancel:false,content:'图鉴样本来自 Wikimedia Commons。'+(Photo.endpoint?
        '只有点击同意并识别后才会经 Cloudflare 向 Kimi 发送压缩图。照片和进度在本机保存。':'当前测试版仅在本机压缩预览，不上传照片。')+
        '分享只包含游戏标题，不包含伙伴照片。'}))
    btn('share','分享小屋',14,387,347,49,()=>wx.shareAppMessage(share()),C.jade,'#478e81')
    const edition=Photo.endpoint?'微信版':'游客测试版'
    btn('license','像素拍档 · '+edition+' · 代码许可',14,H-115,347,47,
      ()=>wx.showModal({title:'代码许可',content:D.codeNotice,showCancel:false}),C.navy,C.edge,C.gold,'',15)
    center(Photo.endpoint?'请勿上传含人脸的照片':'本机样本可玩  ·  未连接线上识别',H-46,14,C.dim)
  }
  function credits(){
    header('样本致谢',()=>go('settings'))
    center('Wikimedia Commons  ·  点选查看来源及许可',68,14,C.dim)
    pages(D.entries.length,6,H-55)
    const gap=(H-153)/6
    D.entries.slice(page*6,page*6+6).forEach((e,i)=>{
      const y=87+gap*i
      box(14,y,347,gap-7,C.navy,C.edge)
      image('samples/'+e.file,20,y+4,gap-15,gap-15,true,6)
      text(e.credit.label+(D.redrawn.includes(e.pack)?' · 含角色改绘':''),gap+18,y+18,15,C.gold,325-gap)
      text(e.credit.author+' · '+e.credit.license,gap+18,y+gap-24,13,C.dim,325-gap)
      hit('source'+i,14,y,347,gap-7,()=>credit(e))
    })
  }
  // Never let WeChat derive the share image from a private photo or album screen.
  function share(){return {title:'像素拍档 · 来月光小屋，遇见第一只伙伴吧',imageUrl:'icons/partner.png'}}
  if(wx.showShareMenu)wx.showShareMenu({menus:['shareAppMessage']})
  if(wx.onShareAppMessage)wx.onShareAppMessage(share)
  const screens={home:main,capture,preview,waiting:preview,confirm:profile,care,skills,evolved,
    trial:()=>drawTrial(draw,ring,store,()=>go('skills'),()=>go('explore')),
    dex:()=>gallery('dex'),album:()=>gallery('album'),swap:()=>gallery('swap'),quest,explore,battle:fight,settings,credits}
  function render(){
    dirty=false
    H=draw.H
    draw.begin()
    if(store.blocked){
      center('存档保护中',H/2-53,23,C.gold)
      center(store.warning,H/2,15,C.ink)
      center('没有清空进度，请检查剩余空间后重开',H/2+42,14,C.dim)
      return
    }
    screens[screen]()
    if(notice && Date.now()<until){
      box(15,48,345,43,'#192335',C.gold)
      center(notice,69,15,C.gold,327)
    }else notice=''
  }
  function tick(){
    if(hidden)return
    const now=Date.now()
    if(battle&&screen==='battle'&&!paused&&!battle.over&&now-lastRound>=1450){
      showHits(B.turn(battle))
      lastRound=now
      finish()
      dirty=true
    }
    // The playback state is ephemeral. Final damage and settlement never wait on a sprite.
    if(events.length&&!strike.take(events,Date.now()-eventStart)){
      events=[]
      draw.dropPose('helper')
    }
    const animating=(screen==='trial'&&ring.busy())||events.length>0
    if(animating||wasAnimating||screen==='home'||(notice&&now>=until))dirty=true
    wasAnimating=animating
    if(dirty)render()
  }
  draw.input(fail)
  wx.onHide(()=>{hidden=true;events=[];draw.clearTouches()})
  wx.onShow(()=>{hidden=false;lastRound=Date.now();draw.size();render()})
  if(wx.onWindowResize)wx.onWindowResize(()=>{draw.clearTouches();draw.size();render()})
  function pulse(){
    tick()
    const active=!hidden&&((screen==='trial'&&ring.busy())||events.length>0)
    setTimeout(pulse,active?16:!hidden&&(screen==='trial'||screen==='battle')?32:90)
  }
  pulse()
}
module.exports={start}
