/* The state graph is exported by Godot from skill_trial.gd and battle_tactics.gd.
   No stat formula, RNG, inventory write or network operation during practice. */
const M = require('./model')
const {D}=M
const own=(o,k)=>typeof k==='string' && Object.prototype.hasOwnProperty.call(o,k)
const strike=require('./strike')
const BEAT=strike.duration(true)
const landAt=b=>b.kind==='heal'?130:strike.contact(b.strong)
function lesson(store,sid,clock=Date.now) {
  M.must(own(D.drills,sid)&&own(D.LEARNABLE,sid),'未找到试技')
  const {config,states}=D.drills[sid]
  let owner=M.active(store.value), node=states[''], before=null, started=0
  let closed=false, writing=false, learned=false
  M.must(owner&&!store.blocked,'请先带一位伙伴回家')
  const current=()=>!closed&&!store.blocked&&M.active(store.value)===owner
  const busy=()=>!!before && clock()-started<node.beats.length*BEAT
  function status() {
    if(!current())return 'stale'
    if(writing||busy())return 'busy'
    if(!node.done)return 'playing'
    if(!node.won)return 'retry'
    if(learned||owner.skills.includes(sid))return 'known'
    if(owner.skills.length>=3)return 'full'
    if(!store.value.inventory.book)return 'empty'
    return 'ready'
  }
  function act(move) {
    if(status()!=='playing'||!own(node.options,move))return false
    const key=node.options[move].next
    if(!key || !own(states,key))return false
    before=node
    node=states[key]
    started=clock()
    return true
  }
  function restart() {
    if(status()!=='retry')return false
    node=states[''];before=null
    return true
  }
  function commit() {
    if(status()!=='ready')return false
    writing=true
    try {
      store.change(s=>{
        M.must(current()&&M.active(s).id===owner.id&&M.active(s).ref===owner.ref,'伙伴已切换，请重新试技')
        M.learn(s,sid)
      })
      owner=M.active(store.value)
      learned=true
      return true
    } finally {writing=false}
  }
  function frame() {
    if(!busy())return {hp:node.hp,foe:node.foe}
    const f=Math.max(0,clock()-started)/BEAT,i=Math.min(node.beats.length-1,Math.floor(f))
    const beat=node.beats[i],phase=Math.min(1,f-i)
    const bars={hp:before.hp,foe:before.foe}
    for(let j=0;j<=i;j++)if(j<i||phase*BEAT>=landAt(beat)){
      const b=node.beats[j]
      bars[b.ally?'hp':'foe']=b.hp
    }
    return {...bars,beat,phase}
  }
  return {sid,config,act,commit,restart,status,frame,busy,close(){closed=true},get node(){return node}}
}

function drawTrial(draw,ring,store,leave,explore) {
  const {btn,text,box,center,bar,pet,image,hit,H}=draw
  const {C}=require('./paint')
  const {sid,config,node}=ring, status=ring.status(), player=M.active(store.value)
  const label=D.LEARNABLE[sid].name
  const foe={species:config.foe,coat:D.COATS[config.foe][0].slug}
  const y=H-295, f=ring.frame(), {beat,phase}=f
  btn('lesson-back','‹ 返回',14,0,83,53,leave,C.navy,C.edge,C.dim,'',17)
  center(label+' · 试技',26,20,C.gold,174,true)
  text('书 ×'+store.value.inventory.book,356,26,17,C.mint,68,'right')
  const pane=(x,name,hp,max,color)=>{
    box(x,62,169,58,C.navy,C.edge,11)
    text(name,x+10,81,17,color,66,'left',true)
    text(hp+' / '+max,x+158,81,16,C.ink,85,'right')
    bar(x+10,100,149,hp/max,color)
  }
  pane(14,'我方',f.hp,100,C.mint)
  pane(192,D.SPECIES[config.foe].name,f.foe,config.target,C.rose)
  image('bg/'+config.area+'.webp',14,129,347,y-137,true,12)
  const side=Math.min(126,Math.floor((y-137)*.76))
  const ground=y-20
  const attack=beat&&beat.kind!=='heal'&&beat.kind!=='win'?
    strike.motion(phase*BEAT,beat.strong,beat.kind==='dodge'):null
  function fighter(p,ally,x){
    const target=beat&&beat.ally===ally
    if(attack){
      const recoil=-side*attack.recoil*(beat.kind==='guard'?.4:1)
      x+=(target?recoil:draw.advance(attack,179,side,p,ally?foe:player))*(ally?1:-1)
    }
    box(x-side*.34,ground-7,side*.68,8,'rgba(11,24,39,.4)','',5)
    const y=ground-side+(attack&&target?side*attack.lift:0)
    pet(p,x-side/2,y,side,side,false,ally,attack&&!target?attack.cel:0)
    if(target&&phase*BEAT>=landAt(beat)){
      const tint=beat.kind==='heal'?C.mint:beat.kind==='guard'?'#b5edff':C.gold
      const caption=(beat.kind==='guard'?'挡 ':beat.kind==='bite'?'咬 ':'')+beat.caption
      const ty=Math.max(132,ground-side-8-phase*14)
      box(x-40,ty,80,31,'#0b1b31',tint,10)
      text(caption,x,ty+15,18,tint,72,'center',true)
    }
  }
  fighter(player,true,98); fighter(foe,false,277)
  if(attack)draw.impact(attack,beat.ally?98+side*.39:277-side*.39,ground-side*.33,side,!beat.ally,beat.kind==='guard')
  const state=status==='busy'?'动作中':status==='stale'?'练习已结束':node.done?(node.won?'过关！':'再练一次'):'对手 · '+node.threat
  const color=status==='busy'?C.dim:node.done?(node.won?C.mint:C.rose):node.threat==='重击'?C.rose:C.gold
  box(14,y,347,46,C.navy,C.edge)
  text(state,26,y+23,18,color,144,'left',true)
  const turn=Math.min(node.turn+(node.done||beat?0:1),config.turns.length)
  text('回合 '+turn+'/'+config.turns.length,251,y+23,16,C.dim,94,'right')
  for(let i=0;i<2;i++)box(268+i*41,y+16,34,14,i<node.energy?C.mint:'#233950','#50809b',6)
  if(status==='stale'){center('伙伴已变动，请返回后重试',y+90,18,C.rose);return}
  if(!node.done||beat){
    center(config.goal,y+70,17,C.gold,344,true)
    center(node.comparison||node.learned||node.result,y+98,17,C.mint,344)
    center(beat?'正在交手…':node.turn?node.result:'对手先动。试技不扣书，过关后再选。',y+126,16,C.dim,347)
    const moves=['hit','guard','burst','heal'].filter(id=>own(node.options,id))
    for(const [i,id] of moves.entries()){
      const m=node.options[id], ok=!beat&&!!m.next
      const x=14+(i%2)*178,top=y+148+68*Math.floor(i/2)
      const effect=id==='burst'&&!m.next?'需两格':id==='heal'?(m.cooldown?'冷却中':!m.next?'需一格':'回复 '+m.heal):
        id==='guard'?'反 '+m.deal+'  受 '+m.take:(m.first?'先手 ':'打 ')+m.deal
      box(x,top,169,60,ok?id==='guard'?C.jade:id==='burst'?C.violet:C.blue:'#1a2c43',ok?C.mint:C.edge,12)
      text(m.title,x+84.5,top+18,18,ok?C.ink:C.dim,156,'center',true)
      text(effect,x+84.5,top+42,16,ok?C.mint:C.dim,156,'center')
      if(ok)hit('drill-'+id,x,top,169,60,()=>ring.act(id))
    }
    if(moves.length===3)text('守住重击 · 满两格',276,y+246,16,C.dim,166,'center')
    return
  }
  if(!node.won){
    const parts=node.reason.split('。').filter(Boolean)
    center('练习结束，未扣技能书',y+79,19,C.rose,342,true)
    center(parts[0]||'再试一回',y+119,17,C.ink,342)
    center(parts.slice(1).join('。')||config.retry,y+149,17,C.mint,342)
    btn('lesson-retry','再试一次',14,H-111,347,58,()=>ring.restart(),C.mint,C.mint,'#103738','',18)
    return
  }
  center(node.learned,y+80,19,C.gold,342,true)
  const line={ready:'试技成功。现在要用一本技能书吗？',known:'已学会「'+label+'」，可以去探索了。',empty:'技能书不足，探索胜利有机会获得。',full:'技能位已满，本次未扣书。'}
  center(status==='known'&&store.warning?store.warning:line[status]||'',y+118,17,C.mint,347)
  if(status==='ready'){
    btn('lesson-buy','学会「'+label+'」 · 技能书 ×1',14,H-157,347,58,()=>ring.commit(),C.mint,C.mint,'#103738','',18)
    btn('lesson-skip','先不学，保留技能书',14,H-83,347,56,leave,C.navy,C.edge,C.dim,'',17)
  }else{
    btn('lesson-end',status==='known'?'带它去探索':status==='empty'?'去探索':'回到技能页',14,H-93,347,60,status==='full'?leave:explore,C.mint,C.mint,'#103738','',18)
  }
}
module.exports={lesson,drawTrial}
