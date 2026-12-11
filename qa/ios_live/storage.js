const done = arguments[arguments.length - 1];
(async () => {
  const request = q => new Promise((resolve, reject) => {
    q.onsuccess=()=>resolve(q.result);
    q.onerror=()=>reject(q.error);
  });
  const db=await request(indexedDB.open("/userfs"));
  try {
    const rows=db.transaction("FILE_DATA").objectStore("FILE_DATA");
    const [keys,items]=await Promise.all([request(rows.getAllKeys()), request(rows.getAll())]);
    const k=keys.findIndex(x => x.endsWith("/save.json"));
    if(k < 0) return null;
    const s=JSON.parse(new TextDecoder().decode(items[k].contents));
    const pet=s.pets?.[0];
    if(!pet || !pet.photo?.startsWith("user://uploads/")) return null;
    const index=keys.indexOf(keys[k].slice(0,-9)+pet.photo.slice(7));
    if(index < 0) return null;
    const bytes=items[index].contents;
    const buffer=await crypto.subtle.digest("SHA-256",bytes);
    const photoSha=Array.from(new Uint8Array(buffer),v=>v.toString(16).padStart(2,"0")).join("");
    const blob=new Blob([bytes], {type:"image/jpeg"});
    const reader=new FileReader();
    const dataUrl=await new Promise((resolve,reject)=>{ reader.onload=()=>resolve(reader.result);reader.onerror=reject; reader.readAsDataURL(blob); });
    const image=new Image(); image.src=dataUrl; await image.decode();
    return {pet,petCount:s.pets.length,active:s.active_pet,captures:s.captures,dex:s.dex,
            photoSha,photoBytes:blob.size,width:image.naturalWidth,height:image.naturalHeight,photo:dataUrl.split(",")[1]};
  } finally { db.close(); }
})().then(done,e=>done({error:String(e)}));
