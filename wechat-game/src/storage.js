const M = require('./model')
const slots=['pixel.partner.wx.v1.a','pixel.partner.wx.v1.b']
const clone=o=>JSON.parse(JSON.stringify(o))
function decode(raw,slot) {
  if(!raw) return null
  try {
    const {seq,body,stamp}=JSON.parse(raw)
    if(!Number.isSafeInteger(seq)||seq<1||typeof body!=='string'||M.hash(seq+':'+body)!==stamp)return null
    const state=JSON.parse(body)
    return M.valid(state)?{slot,seq,state}:null
  } catch (_) {return null}
}
function newer(raw) {
  if(!raw)return false
  try {
    const envelope=JSON.parse(raw)
    return envelope.v>1 || JSON.parse(envelope.body).v>1
  }catch(_){return false}
}
function open(wx) {
  let source=null,warning='',blocked=false
  try {
    const raw=slots.map(k=>wx.getStorageSync(k))
    if(raw.some(newer)){
      blocked=true
      warning='存档版本较新，请使用新版打开'
    }
    const good=raw.map(decode).filter(Boolean).sort((a,b)=>b.seq-a.seq)
    source=good[0]
    if (raw.some(Boolean) && !source) throw new Error()
    if(!blocked && source && (good.length<2 || good[0].seq!==good[1].seq)) warning='已从完整存档恢复'
  } catch(_) {blocked=true;warning='无法读取存档，已停止写入。请重新打开。'}
  let state=source?source.state:M.blank()
  M.progress(state)
  function save(slot,text) {
    wx.setStorageSync(slots[slot],text)
    if(wx.getStorageSync(slots[slot])!==text) throw new Error()
  }
  function change(fn) {
    M.must(!blocked,warning)
    const candidate=clone(state)
    M.progress(candidate)
    const result=fn(candidate)
    M.must(M.valid(candidate),'记录不完整，未改动原存档')
    const seq=source?source.seq+1:1, body=JSON.stringify(candidate)
    const text=JSON.stringify({seq,body,stamp:M.hash(seq+':'+body)})
    const slot=source?1-source.slot:0
    try {save(slot,text)} catch(_) {
      // A failure after a write can be ambiguous. Reopen and select the last verified generation.
      blocked=true
      warning='保存未确认，请重新打开核对进度'
      throw new Error(warning)
    }
    source={slot,seq}
    state=candidate
    warning=''
    try {save(1-slot,text)} catch(_) {warning='已保存一份，备份未更新'}
    return result
  }
  // Persist the random salt before the first preview to keep the draw stable across cold starts.
  if (!source && !blocked) {
    try {change(()=>{})} catch(_) {blocked=true}
  }
  return {change,get value(){return state},get blocked(){return blocked},get warning(){return warning}}
}
module.exports={open,decode,slots}
