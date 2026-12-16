// UV data is the exact stage-specific 5 x 256 x 256 table used by pet_look.gdshader.
// Reconstruct once for a participant, never on every tick. Never edit a pet or the RNG.
const CELL=256, WIDTH=CELL*5
// Protect data textures against unintended channel conversion by an image optimizer.
function checksum(table){
  let h=2166136261
  for(let k=0;k<table.length;k+=4){
    const b=table[k+2]
    if(table[k+3]!==255 || b>2 || (b===1&&(table[k]||table[k+1])))throw Error('Changed UV lookup')
    h=Math.imul(h^(table[k]+(table[k+1]<<8)+(b<<16)),16777619)
  }
  return h>>>0
}
function assemble(art,table,expected) {
  if(art.length!==CELL*CELL*4 || table.length!==WIDTH*CELL*4) throw Error('Invalid strike geometry')
  if(expected!==undefined && checksum(table)!==expected)throw Error('Unexpected UV checksum')
  const base=new Uint32Array(art.buffer,art.byteOffset,CELL*CELL)
  const dest=new Uint32Array(table.buffer,table.byteOffset,WIDTH*CELL)
  for(let i=0,k=0;i<dest.length;i++,k+=4) {
    const b=table[k+2]
    if(table[k+3]!==255 || b>2 || (b===1&&(table[k]||table[k+1]))) throw Error('Changed UV lookup')
    const src=b===1?Math.floor(i/WIDTH)*CELL+(i&255):table[k]+CELL*table[k+1]
    dest[i]=b===2?0:base[src]
  }
}
// battle_feedback.gd: wind up 75/120, reach 95, extended 100, recover 33 + 32.
const contact=strong=>(strong?120:75)+95
const duration=strong=>contact(strong)+165
function frame(ms,strong=false) {
  if(!Number.isFinite(ms)||ms<0)return 0
  const dt=ms-contact(strong)
  return dt< -95?1:dt<0?2:dt<100?3:dt<133?4:dt<165?5:0
}
function compile(wx,source,lookup,expected) {
  if(source.width!==CELL||source.height!==CELL||lookup.width!==WIDTH||lookup.height!==CELL)
    throw Error('Unexpected sprite or UV dimensions')
  const sheet=wx.createCanvas()
  sheet.width=WIDTH
  sheet.height=CELL
  const context=sheet.getContext('2d')
  context.imageSmoothingEnabled=false
  context.drawImage(source,0,0)
  const art=context.getImageData(0,0,CELL,CELL)
  context.drawImage(lookup,0,0)
  const table=context.getImageData(0,0,WIDTH,CELL)
  assemble(art.data,table.data,expected)
  context.putImageData(table,0,0)
  return sheet
}
// Call after the screen canvas is initialized. Only two fighters and a temporary aid
// can hold decoded sheets. Leaving a fight drops the sheets and fences pending callbacks.
function poses(wx,redraw,checks) {
  let loading=false,ready=false,retryAt=0
  const slots=new Map()
  function ensure(){
    if(loading||ready||Date.now()<retryAt)return
    loading=true
    const fail=()=>{loading=false;retryAt=Date.now()+30000;redraw()}
    try{wx.loadSubpackage({name:'strikes',success(){ready=true;loading=false;redraw()},fail})}
    catch(_){fail()}
  }
  function drop(slot) {
    const obj=slots.get(slot)
    if(!obj)return
    slots.delete(slot)
    if(obj.sheet)try{obj.sheet.width=1;obj.sheet.height=1}catch(_){}
    obj.sheet=null
    if(obj.map){obj.map.onload=obj.map.onerror=null;obj.map=null}
  }
  function get(slot,id,img) {
    if(!img || !checks || !Number.isInteger(checks[id]) || !/^(BC|BD|PE|PS)-[0-9]{2}$/.test(id))return null
    if(!ready){ensure();return null}
    const prior=slots.get(slot)
    if(prior&&prior.id===id)return prior.sheet
    drop(slot)
    const item={id,sheet:null,map:null}
    slots.set(slot,item)
    try {
      const lookup=item.map=wx.createImage()
      const clear=()=>{item.map=null;lookup.onload=lookup.onerror=null}
      lookup.onload=()=>{
        if(slots.get(slot)!==item)return
        try{item.sheet=compile(wx,img,lookup,checks[id])}catch(_){item.sheet=null}
        clear()
        redraw()
      }
      lookup.onerror=()=>{if(slots.get(slot)===item)clear()}
      lookup.src='strikes/'+id+'.png'
    }catch(_){item.map=null}
    return null
  }
  function release(){for(const key of slots.keys())drop(key)}
  return {get,release,drop}
}
module.exports={checksum,assemble,compile,frame,contact,duration,poses}

// Travel and recoil supplement the stage-specific cel; never select the other actor's art.
function motion(ms,strong=false,dodge=false){
  const lead=strong?120:75,flight=strong?.34:.24,dt=ms-contact(strong)
  if(ms<0||dt>=165)return {cel:0,reach:0,recoil:0,lift:0}
  const back=ms<lead ? -.23*(1-(1-ms/lead)**2) : -.23+1.23*((ms-lead)/95)**2
  const rest=dt<=55?1:Math.max(0,(165-dt)/110)
  const reach=flight*(dt<0?back:1-(1-rest)**2)
  const reaction=dt<0?0:dt<55?dt/55:rest*rest
  return {cel:frame(ms,strong),reach,approach:Math.max(0,reach/flight),since:dt,strong,dodge,recoil:(strong?.15:.08)*reaction,lift:dodge?-.09*reaction:0}
}
function take(events,elapsed){
  if(!events||!events.length||elapsed<0)return null
  // Two combo fighters and an ally can exceed the fixed 1450 ms round.
  // Fit playback only, never change turn timing, hit count or settlement.
  let ms=elapsed*Math.max(1,events.reduce((n,e)=>n+duration(e.strong),0)/1350)
  for(const e of events){
    if(ms<duration(e.strong)){
      const landed=ms>=contact(e.strong)
      return {...e,...motion(ms,e.strong,e.dodge),landed,view:landed?e.after:e.before}
    }
    ms-=duration(e.strong)
  }
  return null
}
module.exports.motion=motion
module.exports.take=take

// The two mobile arenas are wider than the Godot stage in sprite units. Keep the
// original anticipation/phase clocks, but put the extended limb next to the target.
// All offsets are visual only. An evaded action deliberately falls short.
function travel(m,spacing,side,actor,target) {
  if(!m.approach||!actor||!target)return m.reach*side
  let inset=256
  for(let i=0;i<16;i++)inset=Math.min(inset,actor[1][i]+target[0][i])
  const distance=spacing-side+(inset/256)*side
  const clearance=m.dodge?side*.21:1
  return Math.max(0,distance-clearance)*m.approach
}
module.exports.travel=travel
