const {D,active,stats,talent,bondIndex,xp,progress,must}=require('./model')
const {max,min,round,floor}=Math
const pick=(list,r)=>list[floor(r()*list.length)]
function fighter(p) {
  const st=stats(p)
  return {p,st,hp:st.hp,shield:talent(p)==='paodun'?round(st.hp*.2):0,cd:0,attacks:0}
}
function start(s,chapter,r=Math.random) {
  const p=active(s),base=chapter.base_lv,species=pick(chapter.wild,r)
  const level=min(30,max(base,round((base+p.level)/2))+floor(r()*2))
  const wild={species,coat:pick(D.COATS[species],r).slug,level,float:.95+r()*.10,stage:1,
    skills:[],name:'野生'+D.SPECIES[species].name}
  const me=fighter(p)
  return {chapter,me,foe:fighter(wild),round:0,log:['遇到了'+wild.name],aid:0,swap:0,
    roster:{[p.id]:me},team:s.pets,over:false}
}
const partners=b=>b.team.filter(p=>p.id!==b.me.p.id && (!b.roster[p.id] || b.roster[p.id].hp>0))
function damage(a,d,r) {
  const at=talent(a.p),dt=talent(d.p)
  let evade=max(-.05,min(.15,(d.st.agi-a.st.agi)*.004))
  evade+=({jifeng:.15,guichao:.10,jipao:.20})[dt]||0
  if(d.p.skills.includes('jifengshan'))evade+=.15
  if(r()<evade)return 0
  const boost=a.p.skills.includes('mengyao')&&a.attacks%3===0
  let n=a.st.str*(boost?1.4:1)*1.15*(.9+r()*.2)-d.st.con*.25
  if (at==='yuelang') n*=a.p.stage===2?1.16:1.10
  if (a.p.skills.includes('guwu')) n*=1.15
  if (at==='tantiao' && r()<.20) n*=1.5
  let reduction=dt==='tieqiao'?(d.p.stage===2? .32:.25):0
  if(d.p.skills.includes('tiebi'))reduction+=.15
  return max(2,round(n*(1-min(.6,reduction))))
}
function deal(d,n) {
  const shield=min(d.shield,n), lost=min(d.hp,n-shield)
  d.shield-=shield
  d.hp-=lost
  return lost
}
// Presentation data only, never stored on the battle or written to the save.
function view(b) {
  return {me:{hp:b.me.hp,shield:b.me.shield},foe:{hp:b.foe.hp,shield:b.foe.shield},log:b.log.slice(-3)}
}
function impact(b,events,actor,write,strong=false,dodge=false) {
  const before=view(b)
  b.log.push(write())
  events.push({actor,ally:actor!==b.foe.p,helper:actor!==b.foe.p&&actor!==b.me.p,
    strong,dodge,before,after:view(b)})
}
function strike(b,a,d,r,events) {
  if(!a.hp || !d.hp)return
  a.attacks++
  const n=damage(a,d,r)
  if(!n){impact(b,events,a.p,()=>d.p.name+' 闪开了！',false,true);return}
  const big=a.p.skills.includes('mengyao')&&a.attacks%3===0
  impact(b,events,a.p,()=>a.p.name+' 命中  −'+deal(d,n),big)
  if(d.hp && talent(a.p)==='lianji' && r()<(a.p.stage===2? .35:.25)){
    const second=damage(a,d,r)
    if(second)impact(b,events,a.p,()=>'连击！  −'+deal(d,round(second*.6)))
  }
}
function turn(b,r=Math.random) {
  if(b.over)return []
  const events=[]
  b.round++
  b.aid=max(0,b.aid-1)
  b.swap=max(0,b.swap-1)
  const {me,foe}=b
  for(const a of [me,foe]) {
    if(a.p.skills.includes('zhiyu') && a.hp<a.st.hp*.4 && !a.cd){
      a.hp=min(a.st.hp,a.hp+round(a.st.hp*.25))
      a.cd=4
      b.log.push(a.p.name+' 发动治愈术')
    }else a.cd=max(0,a.cd-1)
  }
  const [a,d]=me.st.agi>=foe.st.agi||talent(me.p)==='jifeng'?[me,foe]:[foe,me]
  strike(b,a,d,r,events)
  strike(b,d,a,r,events)
  if (foe.hp && me.hp) for (const p of partners(b)) {
    if(r()<.22+.08*bondIndex(p.bond)){
      impact(b,events,p,()=>p.name+' 援攻  −'+deal(foe,max(2,round(stats(p).str*.5*(.9+r()*.2)))))
      break
    }
  }
  b.over=!me.hp||!foe.hp
  b.log=b.log.slice(-5)
  return events
}
function swap(b,p) {
  must(!b.over&&!b.swap&&partners(b).includes(p),'暂时无法替换')
  b.me=b.roster[p.id]||(b.roster[p.id]=fighter(p))
  b.swap=3
  b.log.push('换上了 '+p.name)
}
function aid(b,r=Math.random) {
  if(b.over||b.aid)return
  const a=b.me,p=partners(b).sort((l,r)=>r.bond-l.bond)[0]
  if(!p&&a.hp===a.st.hp)return
  b.aid=4
  if(!p || a.hp<a.st.hp*.4) {
    let n=round(a.st.hp*(p? .25:.15))
    if(p&&talent(p)==='shouhu')n=round(n*1.5)
    n=min(n,a.st.hp-a.hp)
    a.hp+=n
    b.log.push('援护恢复  +'+n)
  }else{
    const events=[]
    impact(b,events,p,()=>p.name+' 援护  −'+deal(b.foe,max(2,round(stats(p).str*.8*(.9+r()*.2)))))
    b.over=!b.foe.hp
    return events
  }
}
function settle(s,b,r=Math.random) {
  must(b.over&&!b.settled && (b.foe.hp===0||b.me.hp===0),'战斗尚未结束或已结算')
  const p=s.pets.find(p=>p.id===b.me.p.id)
  s.battles++
  p.battles++
  if (b.foe.hp){xp(p,4);return '经验 +4，伙伴仍在身边'}
  s.wins++
  const gain=16+b.foe.p.level*2,drops=[]
  xp(p,gain)
  p.bond+=3
  p.tendency.wild++
  p.tendency.spirit++
  p.voucher=true
  progress(s).won=true
  if(r()<.55) {
    const key=pick(['meat','grass','mix'],r)
    s.inventory[key]++
    drops.push(D.FOODS[key].name)
  }
  for (const [key,miss,chance,limit,name] of [['evo_mat','mat_miss',.2,4,'材料'],['book','book_miss',.08,30,'技能书']]) {
    if(r()<chance||s.pity[miss]>=limit) {
      s.inventory[key]++
      s.pity[miss]=0
      drops.push(name)
    }else s.pity[miss]++
  }
  return ['经验 +'+gain,'亲密 +3',...drops].join('  ')
}
module.exports={start,turn,settle,swap,aid,partners}
