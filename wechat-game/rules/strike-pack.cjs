// The project's source art and coordinate maps are non-interlaced, 8-bit RGBA PNGs.
// Decode for the offline build checks only. No native binaries or npm dependencies.
const assert=require('node:assert/strict')
const zlib=require('node:zlib')
function nearest(a,b,c){
  const p=a+b-c,da=Math.abs(p-a),db=Math.abs(p-b),dc=Math.abs(p-c)
  return da<=db&&da<=dc?a:db<=dc?b:c
}
function rgba(png,width) {
  const height=256, stride=4*width
  assert.equal(png.subarray(0,8).toString('hex'),'89504e470d0a1a0a')
  assert.equal(png.toString('ascii',12,16),'IHDR')
  assert.equal(png.readUInt32BE(16),width)
  assert.equal(png.readUInt32BE(20),height)
  assert.equal(png.subarray(24,29).toString('hex'),'0806000000')
  const chunks=[]
  for(let off=8;off<png.length;){
    const size=png.readUInt32BE(off)
    assert(off+size+12<=png.length)
    if(png.toString('ascii',off+4,off+8)==='IDAT')chunks.push(png.subarray(off+8,off+8+size))
    off+=size+12
  }
  const n=(stride+1)*height
  const scan=zlib.inflateSync(Buffer.concat(chunks),{maxOutputLength:n})
  assert.equal(scan.length,n)
  const out=new Uint8Array(stride*height)
  for(let row=0;row<height;row++){
    const index=(stride+1)*row, f=scan[index]
    assert(f<=4)
    for(let j=0;j<stride;j++){
      const p=row*stride+j,a=j<4?0:out[p-4],b=row?out[p-stride]:0,c=row&&j>=4?out[p-stride-4]:0
      const predict=f===0?0:f===1?a:f===2?b:f===3?(a+b)>>1:nearest(a,b,c)
      out[p]=scan[index+j+1]+predict
    }
  }
  return out
}
const verify=(data,ids)=>{
  const wanted=[
    ['BC-10','PE-18','Terragio67','CC BY-SA 4.0'],
    ['BD-06','PE-26','localpups','CC BY 2.0'],
    ['PS-03','PE-09','Ryan Hodnett','CC BY-SA 4.0']
  ]
  for(const [pack,advanced,author,license] of wanted){
    const item=data.entries.find(e=>e.pack===pack)
    assert(item.advanced===advanced&&item.credit.author===author&&item.credit.license===license)
    assert(item.credit.license_url&&item.credit.source)
  }
  data.redrawn=wanted.map(row=>row[0])
  assert.equal(new Set(ids).size,62)
}
// Left silhouette of the rest and contact frames, in 16 horizontal strips.
// The engine always mirrors an ally. Ignore shadows and translucent outlines.
function edge(pixels,stride=256,offset=0){
  const result=Array(16).fill(256)
  for(let y=0;y<256;y++)for(let x=0;x<result[y>>4];x++){
    if(pixels[(y*stride+offset+x)*4+3]>=170){result[y>>4]=x;break}
  }
  assert(result.some(x=>x<96))
  return result
}
module.exports={rgba,verify,edge}
