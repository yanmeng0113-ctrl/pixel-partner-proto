"""Drive the actual simulator touchscreen, validating the selected orange photo visually."""
import base64
import hashlib
import json
import os
import re
import subprocess
import time
import traceback
import urllib.request
from pathlib import Path
import cv2
import numpy as np

tmp=Path(os.environ["RUNNER_TEMP"])
out=tmp/"evidence"
device=json.loads((out/"device.json").read_text())
udid=device["udid"]
axe=os.environ["AXE_PATH"]
bundle="com.apple.mobilesafari"
site="https://yanmeng0113-ctrl.github.io/pixel-partner-proto/"
fixture=Path("game/samples/sample_cat_orange_01.jpg")
record={"device":device,"site":site,"pickerSelectionAttempted":False}
shots=0
def note(key,value):
    record[key]=value
    (out/"receipt.json").write_text(json.dumps(record,ensure_ascii=False,indent=2))
    print(key,str(value)[:450],flush=True)

def run(cmd,timeout=45):
    return subprocess.check_output([str(a) for a in cmd],text=True,timeout=timeout).strip()
def sim(*args,timeout=45):return run(["xcrun","simctl",*args],timeout)
def action(*args):return run([axe,*args,"--udid",udid])
def frame(name):
    file=out/(name+".png")
    sim("io",udid,"screenshot",file)
    return file
def ocr(name):
    p=frame(name)
    bitmap=cv2.imread(str(p))
    h,w=bitmap.shape[:2]
    preview=tmp/"ocr-frame.png"
    cv2.imwrite(str(preview),cv2.resize(bitmap,(650,round(h*650/w)),interpolation=cv2.INTER_AREA))
    values=json.loads(run([tmp/"ios-ocr",preview],80))
    (out/(name+".json")).write_text(json.dumps(values,ensure_ascii=False))
    return p,values
def tap(fx,fy):
    # iPhone 16 renders simulator screenshots with a 3x scale factor.
    assert device["model"]=="iPhone 16"
    h,w=cv2.imread(str(out/"screen-size.png")).shape[:2]
    action("tap","-x",round(fx*w/3),"-y",round(fy*h/3))
def normalized(s):return re.sub(r"[\s|·•]+","",s).lower()
def match(values,labels):
    for label in labels:
        for v in values:
            if normalized(label) in normalized(v["text"]):return v
    return None
def wait_text(stage,labels,max_s=85,press=False):
    end=time.monotonic()+max_s
    while time.monotonic()<end:
        p,values=ocr(stage)
        found=match(values,labels)
        if found:
            if press:tap(found["x"],found["y"]);time.sleep(1.8)
            return p
        time.sleep(3)
    raise RuntimeError(f"Missing visible {labels} on {stage}; latest labels: "+str([v['text'] for v in values])[:400])

def inspect(mode,name):
    output=out/(name+".json")
    try:
        run(["node","qa/ios_live/inspect.cjs",mode,output],33)
        return json.loads(output.read_bytes())
    except Exception as e:
        print("Inspector",mode,str(e)[:160],flush=True)
        return None

def procids():
    listing=sim("spawn",udid,"launchctl","list")
    result={}
    for row in listing.splitlines():
        bits=row.split(None,2)
        if len(bits)==3 and bits[0].isdigit() and ("UIKitApplication:"+bundle+"[" in bits[2] or bits[2]==bundle):
            result[bits[2]]=int(bits[0])
    return result
def open_formal(cold=False):
    # Launch first. Open asynchronously so a slow LaunchServices return cannot hide the display.
    subprocess.Popen(["xcrun","simctl","launch",udid,bundle],stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)
    time.sleep(8)
    opener=subprocess.Popen(["xcrun","simctl","openurl",udid,site],stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)
    tag="cold" if cold else "first"
    start=time.monotonic()
    recent=[]
    address_attempt=False
    browser_went_away=False
    recovery_used=False
    try:
        while time.monotonic()-start<320:
            screen,values=ocr(tag+"-safari")
            texts=[v["text"] for v in values]
            if texts!=recent:
                print(tag,"SCREEN",str(texts)[:300],flush=True)
                recent=texts
            if match(values,["收服新伙伴","宠物小屋","探索战斗"]):return
            if match(values,["WebGL context lost","context lost","please reload the page"]):
                times=record.get("webglDialogs",0)+1
                note("webglDialogs",times)
                (out/(tag+"-webgl-dialog-"+str(times)+".png")).write_bytes(screen.read_bytes())
                if times>1:raise RuntimeError("Safari WebGL context lost again after reopening the production game")
                close=match(values,["Close","OK","关闭","好"])
                if close:
                    try: tap(close["x"],close["y"])
                    except Exception: print("Alert did not accept the tap; reopening Safari",flush=True)
                # Reload the foreground page after dismissing the WebGL alert.
                # If Safari still has the alert, terminate the simulator app and re-open the URL.
                try: sim("terminate",udid,bundle,timeout=30)
                except Exception: pass
                time.sleep(3)
                subprocess.Popen(["xcrun","simctl","launch",udid,bundle],stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)
                time.sleep(8)
                subprocess.Popen(["xcrun","simctl","openurl",udid,site],stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)
                time.sleep(8)
                continue
            retry=match(values,["重新加载","点此重试"])
            if retry and not recovery_used:
                recovery_used=True
                tap(retry["x"],retry["y"])
                time.sleep(3)
                continue
            intro=match(values,["Start Browsing","Continue","Not Now","Got It"])
            if intro:tap(intro["x"],intro["y"]);time.sleep(2);continue
            if not address_attempt and time.monotonic()-start>85 and match(values,["Start Page","Favorites","Search or enter website","Search or Website Name"]):
                address_attempt=True
                field=match(values,["Search or enter website","Search or Website Name","Search or enter"])
                try:
                    if field:tap(field["x"],field["y"])
                    else:tap(.5,.906)
                    time.sleep(1)
                    action("type",site)
                    action("key","40")
                except Exception:print("Address field changed while Safari was loading",flush=True)
            if match(values,["Calendar","Reminders"]) and match(values,["Messages","Maps","Settings"]):
                browser_went_away=True
                if time.monotonic()-start>30 and not recovery_used:
                    recovery_used=True
                    frame(tag+"-returned-to-springboard")
                    sim("launch",udid,bundle,timeout=70)
                    subprocess.Popen(["xcrun","simctl","openurl",udid,site],stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)
                    time.sleep(8)
                elif time.monotonic()-start>105:break
            if match(values,["缺少 WebGL","环境缺少","不支持 WebGL"]):
                raise RuntimeError("Formal Safari reports WebGL unavailable: "+str(texts))
            time.sleep(3)
    finally:
        if opener.poll() is None:opener.terminate()
    raise RuntimeError("Safari left the foreground before game home" if browser_went_away else "The game did not reach its home screen in Safari")

def find_cat(screen, square, bottom=None):
    original=cv2.imread(str(fixture))
    if square:
        h,w=original.shape[:2]
        edge=min(w,h);original=original[(h-edge)//2:(h+edge)//2+edge,(w-edge)//2:(w+edge)//2+edge]
    src=cv2.imread(str(screen))
    h,w=src.shape[:2]
    small=cv2.resize(src,(390,round(h/w*390)),interpolation=cv2.INTER_AREA)
    top=85 if square else 26
    limit=int(small.shape[0]*(bottom or .90))
    region=small[top:limit]
    best=(-1,0,0,0)
    for width in range(45,361,2):
        th=round(width*original.shape[0]/original.shape[1])
        if th>=region.shape[0]:continue
        temp=cv2.resize(original,(width,th),interpolation=cv2.INTER_AREA)
        _,corr,_,loc=cv2.minMaxLoc(cv2.matchTemplate(region,temp,cv2.TM_CCOEFF_NORMED))
        if corr>best[0]:best=(corr,(loc[0]+width/2)/390,(loc[1]+top+th/2)/small.shape[0],width)
    return best

def profile_photo():
    wait_text("open-profile",["养成","喂养/技能/进化"],press=True)
    for i in range(5):
        time.sleep(2)
        screen,values=ocr("reopened-profile-"+str(i))
        best=find_cat(screen,False)
        if best[0]>.83:
            (out/"reopened-photo-screen.png").write_bytes(screen.read_bytes())
            return {"similarity":round(best[0],4),"section":[r["text"] for r in values if "照片" in r["text"] or "档案" in r["text"]]}
        action("swipe","--start-x",195,"--start-y",650,"--end-x",195,"--end-y",300,"--duration",.5)
    raise RuntimeError("Orange encounter photo not visible on reopened partner profile")

def main():
    note("pickerSelectionAttempted",False)
    release=json.load(urllib.request.urlopen(site+"build-info.json",timeout=30))
    assert release["source_sha"]=="80fb1f0ff1da0ebc3657caf5f18f6cbc3a7f70c0"
    note("source_sha",release["source_sha"])
    frame("screen-size")
    open_formal()
    frame("official-home")
    note("homeDisplayed",True)
    arm=inspect("arm","one-post-guard")
    note("pageObserver",bool(arm and arm.get("armed")))
    wait_text("capture",["收服新伙伴"],press=True)
    wait_text("upload",["选择照片上传"],press=True)
    wait_text("system-file",["选择照片或拍照","Choose File"],press=True)
    wait_text("photo-menu",["Photo Library","照片图库","照片图书馆"],press=True)
    best=(-1,0,0,0)
    for i in range(12):
        time.sleep(2)
        screen=frame("system-photos")
        best=find_cat(screen,True)
        if best[0]>.80:break
        if i in (2,5):
            _,messages=ocr("photos-intro")
            welcome=match(messages,["Continue","Not Now","Got It"])
            if welcome:tap(welcome["x"],welcome["y"])
    assert best[0]>.80,("no matching orange cat thumbnail",best)
    note("nativePhotoMatch",list(best))
    assert not record["pickerSelectionAttempted"]
    note("pickerSelectionAttempted",True)
    tap(best[1],best[2])
    time.sleep(2)
    _,values=ocr("after-photo-tap")
    select=next((v for v in values if v["text"].strip() in ("Add","Choose","Use Photo","Use","添加","选取")),None)
    if select:tap(select["x"],select["y"])
    wait_text("recognition-confirm",["确认无误","匹配已有形象","修正花色"],max_s=150)
    data=inspect("state","raw-response")
    if data and data.get("network"):
        n=data["network"];note("recognition",n)
        assert n["posts"]==1 and n.get("http")==200 and n.get("response",{}).get("ok")
    wait_text("recognition-confirm",["确认无误","匹配已有形象"],press=True)
    wait_text("keep-pet",["收下它"],max_s=85,press=True)
    wait_text("before-quit",["探索战斗","宠物小屋","收服新伙伴"])
    time.sleep(4)
    def storage(label):
        data=inspect("storage",label)
        if not data or not data.get("photo"):return None
        jpeg=base64.b64decode(data.pop("photo"),validate=True)
        assert hashlib.sha256(jpeg).hexdigest()==data["photoSha"]
        if label=="storage-cold":(out/"reopened-photo.jpg").write_bytes(jpeg)
        (out/(label+".json")).write_text(json.dumps(data,ensure_ascii=False,indent=2))
        return data
    before=storage("storage-before")
    if before:note("beforeQuit",before)
    was=procids()
    sim("terminate",udid,bundle)
    time.sleep(1)
    stopped=procids()
    assert not stopped,stopped
    note("safariTermination",{"beforePids":was,"afterPids":stopped,"simctlExit":0,"after":1})
    open_formal(cold=True)
    frame("reopened-home")
    after=storage("storage-cold")
    if after:note("afterColdStart",after)
    if before and after:
        assert before==after and after["petCount"]==1 and after["pet"]["photo_kind"]=="upload" and not after["pet"]["manual_corrected"]
        note("matchesOrangeCat",after["pet"]["ai_species"]=="cat" and after["pet"]["ai_coat"]=="orange")
    else:
        note("reopenedProfilePhoto",profile_photo())
    note("coldRestartPassed",True)

try:main()
except Exception as e:
    note("failure",str(e))
    try:frame("failure")
    except Exception:pass
    try:
        info=inspect("state","last-page")
        if info:note("lastWebState",info)
    except Exception:pass
    try:
        crash=run(["xcrun","simctl","spawn",udid,"log","show","--last","5m","--style","compact","--predicate",'(eventMessage CONTAINS[c] "WebContent" OR eventMessage CONTAINS[c] "MobileSafari") AND (eventMessage CONTAINS[c] "termination" OR eventMessage CONTAINS[c] "jetsam" OR eventMessage CONTAINS[c] "crash")'],45)
        (out/"safari-diagnostic.txt").write_text(crash[-16000:])
    except Exception:pass
    traceback.print_exc()
    raise
