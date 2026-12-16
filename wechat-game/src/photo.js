const M=require('./model')
const {endpoint}=require('./channel')
function call(obj,method,args={}) {
  return new Promise((resolve,reject)=>obj[method]({...args,success:resolve,fail:reject}))
}
const reasons={
  no_animal:'没有认出动物，请换一张照片',uncertain:'把握不大，请换张清晰的正面照',
  face:'请换一张不含人脸的动物照',budget:'今日识别次数已用完，明天再来',
  rate_limited:'请求过多，请稍后再试',forbidden:'此版本尚未获准识别',
  bad_image:'照片无法读取',bad_json:'照片格式异常',no_client_ip:'网络异常，请稍后再试'
}
function parse({data,statusCode}) {
  const failure='识别暂不可用，可先选择图鉴样本'
  M.must(statusCode===200 && data && data.ok===true,
    (data && Object.prototype.hasOwnProperty.call(reasons,data.reason) && reasons[data.reason]) ||
    (statusCode===429?reasons.rate_limited:failure))
  M.must(M.find(data) && Array.isArray(data.features) &&
    Number.isFinite(data.confidence) && data.confidence>=.7 && data.confidence<=1,reasons.uncertain)
  return {species:data.species,coat:data.coat,confidence:data.confidence}
}
async function choose(wx,source,session={}) {
  if(wx.requirePrivacyAuthorize)await call(wx,'requirePrivacyAuthorize')
  M.must(!session.cancelled,'本次选择已取消')
  const result=await call(wx,'chooseMedia',{count:1,mediaType:['image'],sourceType:[source],sizeType:['compressed']})
  M.must(!session.cancelled,'本次选择已取消')
  const file=result && Array.isArray(result.tempFiles) && result.tempFiles[0]
  const path=file && file.tempFilePath
  M.must(typeof path==='string' && path.trim(),'无法读取照片')
  const img=wx.createImage()
  await new Promise((ok,no)=>{img.onload=ok;img.onerror=no;img.src=path})
  M.must(!session.cancelled,'本次选择已取消')
  M.must(img.width>0 && img.height>0,'无法读取照片')
  const factor=Math.min(1,768/Math.max(img.width,img.height))
  const buffer=wx.createCanvas()
  buffer.width=Math.max(1,Math.floor(img.width*factor))
  buffer.height=Math.max(1,Math.floor(img.height*factor))
  const ctx=buffer.getContext('2d')
  ctx.fillStyle='#ffffff'
  ctx.fillRect(0,0,buffer.width,buffer.height)
  ctx.drawImage(img,0,0,buffer.width,buffer.height)
  const preview=buffer.toTempFilePathSync({fileType:'jpg',quality:.82,destWidth:buffer.width,destHeight:buffer.height})
  const fs=wx.getFileSystemManager()
  const meta=await call(fs,'getFileInfo',{filePath:preview,digestAlgorithm:'sha1'})
  const key=String(meta.digest).toLowerCase()
  M.must(/^[0-9a-f]{40}$/.test(key)&&meta.size>0&&meta.size<=800000,'照片无法压缩，请换一张')
  return {preview,key}
}
function read(wx,path) {
  const str=wx.getFileSystemManager().readFileSync(path,'base64')
  M.must(typeof str==='string' && str.startsWith('/9j/') && str.length<1100000,'请重新选择照片')
  return str
}
async function recognize(wx,photo,session={}) {
  M.must(/^https:\/\/[a-z0-9.-]+\/wechat\/recognize$/.test(endpoint),'测试版仅在本机预览')
  const image=read(wx,photo.preview)
  const auth=await call(wx,'login',{timeout:10000})
  M.must(auth && typeof auth.code==='string' && auth.code.trim() && session && !session.cancelled,'本次识别已取消')
  const res=await new Promise((resolve,reject)=>{
    session.task=wx.request({url:endpoint,method:'POST',timeout:105000,
      header:{'content-type':'application/json','X-WeChat-Code':auth.code},
      data:{image},success:resolve,fail:reject})
  })
  M.must(!session.cancelled,'本次识别已取消')
  return parse(res)
}
function persist(wx,photo,p) {
  M.must(p.photo==='photo-'+photo.key+'.jpg' && /^[0-9a-f]{40}$/.test(photo.key),'照片不匹配')
  const dest=wx.env.USER_DATA_PATH+'/'+p.photo, fs=wx.getFileSystemManager()
  const image=read(wx,photo.preview)
  let exists=false
  try {fs.accessSync(dest);exists=true}catch(_){}
  if(!exists) fs.writeFileSync(dest,image,'base64')
  M.must(read(wx,dest)===image,'照片未保存，请检查空间')
}
module.exports={endpoint,choose,parse,recognize,persist}
