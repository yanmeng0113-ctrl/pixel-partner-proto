const D = require('./data')
const {floor,round,min,max} = Math
const find = p => p && D.entries.find(e=>e.species===p.species && e.coat===p.coat)
const active = state => state.pets.find(p=>p.id===state.active)
const levelCost = lv => 20+6*(lv-1)
const bondIndex = n => D.BOND_THRESHOLDS.filter(t=>n>=t).length-1
const talent = p => D.SPECIES[p.species].talent
function stats(p) {
  const {w,tier}=D.SPECIES[p.species], t=D.TIER[tier]
  const power=t.base*t.mult*p.float*(1+.02*(p.level-1))*(p.stage===2?t.evo_mult:1)
  const [str,agi,con,spr]=w.map(v=>v*power)
  return {power,str,agi,con,spr,hp:round(con*12)}
}
function today(offset=0) {
  const d=new Date()
  d.setDate(d.getDate()+offset)
  return [d.getFullYear(),('0'+(d.getMonth()+1)).slice(-2),('0'+d.getDate()).slice(-2)].join('-')
}
function daily(date) {
  let h=0
  for (const c of date) h=(h*31+c.charCodeAt(0))&0x7fffffff
  return D.COMMISSIONS[h%D.COMMISSIONS.length]
}
function matches(item,date) {
  const c=daily(date)
  if (c.kind==='eco') return D.SPECIES[item.species].eco===c.eco
  return c.kind==='pattern'?item.pattern:c.species===item.species
}
function progress(s) {
  if(s.day.date!==today()) s.day={date:today(),done:false,claimed:false,fed:false,won:false}
  return s.day
}
function blank() {
  return {v:1,pets:[],active:0,inventory:{meat:3,grass:3,mix:3,book:1,evo_mat:0},
    pity:{book_miss:0,mat_miss:0},battles:0,wins:0,day:{},night:false,salt:Math.floor(Math.random()*2147483647)}
}
function hash(str) {
  let h=2166136261
  for(let i=0;i<str.length;i++) h=Math.imul(h^str.charCodeAt(i),16777619)
  return (h>>>0).toString(16)
}
function must(ok,message) { if(!ok) throw new Error(message) }
function nickname(name) {
  return Array.from(String(name||'').replace(/[\x00-\x1f\x7f\u200b-\u200f\u202a-\u202e\u2066-\u2069]/g,'').trim()).slice(0,16).join('')
}
function draft(s,item,photo) {
  // Keep the draw stable across previews. Use the original three-draw, truncated distribution.
  const ref=photo?photo.key:item.file
  let seed=parseInt(hash(s.salt+':'+ref),16)
  const next=()=>((seed=(Math.imul(seed,1664525)+1013904223)>>>0)/4294967296)
  const variant=next()<.08
  const factor=variant?1.30:max(.85,min(1.15,1+((next()+next()+next())*2-3)/3*.13))
  return {id:s.pets.length+1,species:item.species,coat:item.coat,name:D.SPECIES[item.species].name+'·'+item.name.slice(0,2),
    level:1,xp:0,bond:0,float:factor,variant,skills:[],stage:1,met:today(),ref,
    photo:photo?'photo-'+photo.key+'.jpg':'',aiCoat:photo?photo.coat:'',battles:0,
    tendency:{bond:0,spirit:0,wild:0},guide:!s.pets.length,voucher:false}
}
function adopt(s,p) {
  must(find(p)&&p.id===s.pets.length+1&&!s.pets.some(x=>x.ref===p.ref),'这张照片已收服')
  if(!s.pets.length) s.inventory.evo_mat+=20
  s.pets.push(p)
  s.active=p.id
  const d=progress(s)
  if(matches(find(p),d.date)) d.done=true
}
function xp(p,n) {
  p.xp+=n
  while(p.level<30 && p.xp>=levelCost(p.level)) p.xp-=levelCost(p.level++)
}
function feed(s,key) {
  const p=active(s)
  must(p && D.FOODS[key] && s.inventory[key]>0,'食材不足，去探索吧')
  const good=D.SPECIES[p.species].diet===D.FOODS[key].diet
  s.inventory[key]--
  p.bond+=good?4:2
  p.tendency.bond++
  xp(p,good?6:3)
  progress(s).fed=true
  return good?'吃得真香！亲密 +4  经验 +6':'亲密 +2  经验 +3'
}
function evolve(s) {
  const p=active(s)
  must(p && p.stage===1 && s.inventory.evo_mat>=20,'需要 20 份进化材料')
  must(p.guide || (p.voucher&&p.level>=D.TIER[D.SPECIES[p.species].tier].evo_lv),'还需等级和探索胜利凭证')
  s.inventory.evo_mat-=20
  p.guide=false
  p.stage=2
}
function learn(s,key) {
  const p=active(s)
  must(p && D.LEARNABLE[key] && !p.skills.includes(key),'已经学会了')
  must(p.skills.length<3 && s.inventory.book>0,'技能位已满或技能书不足')
  p.skills.push(key)
  s.inventory.book--
}
function claim(s,date) {
  const d=progress(s),p=active(s)
  must(p && date===d.date && d.done && !d.claimed,'当前没有可领取的奖励')
  d.claimed=true
  s.inventory.evo_mat+=2
  p.bond+=10
  p.tendency.spirit++
}
function valid(s) {
  const nat=n=>Number.isSafeInteger(n)&&n>=0
  const bool=n=>typeof n==='boolean'
  if(!s || s.v!==1 || !Array.isArray(s.pets) || !nat(s.salt) || !nat(s.wins) ||
    !nat(s.battles) || s.wins>s.battles || !bool(s.night) || !s.inventory || !s.pity ||
    !['meat','grass','mix','book','evo_mat'].every(k=>nat(s.inventory[k])) ||
    !nat(s.pity.book_miss) || !nat(s.pity.mat_miss) || !s.day ||
    !['claimed','done','fed','won'].every(k=>bool(s.day[k])) || typeof s.day.date!=='string' ||
    (s.day.claimed&&!s.day.done) || (s.pets.length?!active(s):s.active!==0))return false
  const refs=new Set()
  for (const [i,p] of s.pets.entries()) {
    const entry=find(p)
    if (!entry || p.id!==i+1 || !p.name || nickname(p.name)!==p.name ||
      !nat(p.level) || p.level<1 || p.level>30 || !nat(p.xp) || !nat(p.bond) || !nat(p.battles) ||
      ![1,2].includes(p.stage) || !Number.isFinite(p.float) || !bool(p.variant) ||
      (p.variant?p.float!==1.3:p.float<.85||p.float>1.15) || !bool(p.guide)||!bool(p.voucher)||
      !p.tendency || !['bond','wild','spirit'].every(k=>nat(p.tendency[k])) ||
      !Array.isArray(p.skills) || p.skills.length>3 || new Set(p.skills).size!==p.skills.length ||
      !p.skills.every(k=>Object.keys(D.LEARNABLE).includes(k)) || refs.has(p.ref) ||
      (p.photo===''?entry.file!==p.ref:(!/^[0-9a-f]{40}$/.test(p.ref)||p.photo!=='photo-'+p.ref+'.jpg'))) return false
    refs.add(p.ref)
  }
  return true
}
module.exports={D,find,active,stats,talent,levelCost,bondIndex,today,daily,matches,progress,blank,hash,must,nickname,
  draft,adopt,xp,feed,evolve,learn,claim,valid}
