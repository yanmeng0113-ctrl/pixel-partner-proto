import base64
import hashlib
import json
import os
import re
import subprocess
import time
import traceback
import xml.etree.ElementTree as ET
from pathlib import Path
from urllib.error import HTTPError
from urllib.request import Request, urlopen

here = Path(__file__).resolve().parent
out = Path(os.environ["RUNNER_TEMP"]) / "evidence"
device = json.loads((out / "device.json").read_text())
udid = device["udid"]
site = "https://yanmeng0113-ctrl.github.io/pixel-partner-proto/"
release = "80fb1f0ff1da0ebc3657caf5f18f6cbc3a7f70c0"
bundle = "com.apple.mobilesafari"
sid = None
record = {"site": site, "device": device, "pickerSelectionAttempted": False}
def note(k, v):
    record[k] = v
    (out/"receipt.json").write_text(json.dumps(record, ensure_ascii=False, indent=2))
    print(k, str(v)[:400], flush=True)

def api(path, data=None, method=None, timeout=160):
    body = json.dumps(data).encode() if data is not None else None
    prefix = "/session/" + sid if sid and path not in ["/status","/session"] else ""
    req = Request("http://127.0.0.1:4723"+prefix+path, data=body,
                  headers={"Content-Type":"application/json"}, method=method)
    try:
        with urlopen(req, timeout=timeout) as response:
            return json.load(response)["value"]
    except HTTPError as e:
        raise RuntimeError(e.read().decode()[:600]) from None

def poll(f, seconds=50):
    deadline=time.monotonic()+seconds
    err=None
    while time.monotonic() < deadline:
        try:
            v=f()
            if v: return v
        except Exception as e: err=e
        time.sleep(1.5)
    raise RuntimeError(f"condition timed out ({seconds}s); last error {err}")

def sync(script, *args): return api("/execute/sync", {"script":script,"args":args})
def asyncjs(script,*args): return api("/execute/async", {"script":script,"args":args})
def mobile(name, **kw): return sync("mobile: "+name, kw)
def context(name): return api("/context",{"name":name})
def native(): context("NATIVE_APP")
def sim(*args,timeout=45):
    return subprocess.check_output(["xcrun","simctl",*args], text=True, timeout=timeout).strip()
def frame(name):
    filename=out/(name+".png")
    sim("io",udid,"screenshot",str(filename))
    return filename

def source(label):
    xml=api("/source")
    (out/(label+".xml")).write_text(xml)
    return ET.fromstring(xml)

def web():
    def attempt():
        native()
        contexts=mobile("getContexts",waitForWebviewMs=2500)
        for c in contexts:
            if not isinstance(c,dict) or not c.get("id","").startswith("WEBVIEW"): continue
            if c.get("url") and not c["url"].startswith(site): continue
            context(c["id"])
            try:
                if sync("return location.href") == site: return True
            except Exception: pass
            native()
        return False
    poll(attempt,100)

def go_site():
    native()
    mobile("deepLink",url=site,bundleId=bundle)
    time.sleep(2)
    # Some iOS versions show a one-time Safari layout introduction.
    root=source("safari-start")
    if any("Welcome to Safari" in str(e.attrib) or "Customize Safari" in str(e.attrib) for e in root.iter()):
        for e in root.iter():
            if e.get("type")=="XCUIElementTypeButton" and e.get("label") in ("Continue","Not Now","Start Browsing"):
                tap_node(e);break
    web()
    def rendered():
        s=sync("return {qa:window.__PP_QA||null,boot:document.querySelector('#pp-status')?.innerText,error:document.querySelector('#pp-fail')?.innerText}")
        if s.get("qa",{}) and s["qa"].get("screen")=="home": return s["qa"]
        if s.get("error"): print(s["error"],flush=True)
        return False
    return poll(rendered,165)

def tap_node(e):
    x=float(e.get("x"))+float(e.get("width"))/2
    y=float(e.get("y"))+float(e.get("height"))/2
    mobile("tap",x=x,y=y)

def screen_text_tap(label, needles, fallback=None):
    native()
    for i in range(4):
        screen=frame(label+"-"+str(i))
        readings=json.loads(subprocess.check_output([str(out.parent/"ios-ocr"),str(screen)],timeout=70))
        (out/(label+"-text.json")).write_text(json.dumps(readings,ensure_ascii=False))
        def clean(s): return re.sub(r"[\s·•|]+","",s)
        match=next((v for n in needles for v in readings if clean(n) in clean(v["text"])),None)
        if match:
            rect=api("/window/rect")
            mobile("tap",x=rect["width"]*match["x"],y=rect["height"]*match["y"])
            time.sleep(1)
            return
        time.sleep(1)
    if fallback and fallback(): return
    raise RuntimeError("visible control missing: "+str(needles))

def choose_photo():
    native()
    def library():
        root=source("photo-menu")
        for e in root.iter():
            if e.get("label") in ("Photo Library","Choose from Library","照片图库","照片图书馆","照片图库…"):
                if float(e.get("width","0"))>0:
                    tap_node(e)
                    return True
        return any(e.get("label") in ("Photos","Albums","最近项目") for e in root.iter()) and "XCUIElementTypeCollectionView" in ET.tostring(root,encoding="unicode")
    poll(library,24)
    def first():
        root=source("native-photos")
        candidates=[]
        for e in root.iter():
            if e.get("visible")=="false" or e.get("type") not in ("XCUIElementTypeCell","XCUIElementTypeImage","XCUIElementTypeButton"): continue
            s=(e.get("label","")+" "+e.get("name","")).lower()
            if not re.search(r"photo[, ]|image[, ]|照片[,， ]|橘猫|sample_cat_orange",s): continue
            w,h=float(e.get("width",0)),float(e.get("height",0))
            if 40 < w < 250 and 40 < h < 250: candidates.append(e)
        if not candidates:
            for e in root.iter():
                if e.get("type")!="XCUIElementTypeCell" or e.get("visible")=="false": continue
                w,h=float(e.get("width",0)),float(e.get("height",0))
                if 65<w<175 and .80<w/max(1,h)<1.25:candidates.append(e)
        if not candidates: return False
        frame("system-photos")
        note("pickerSelectionAttempted",True)
        tap_node(candidates[0])
        return True
    poll(first,28)
    time.sleep(2)
    root=source("after-photo-tap")
    for e in root.iter():
        if e.get("type")=="XCUIElementTypeButton" and e.get("label") in ("Add","Choose","Use Photo","Use","添加","选取") and e.get("enabled")!="false":
            tap_node(e); break
    web()

def storage():
    v=asyncjs((here/"storage.js").read_text())
    if not v or v.get("error"):return None
    data=base64.b64decode(v.pop("photo"),validate=True)
    assert hashlib.sha256(data).hexdigest()==v["photoSha"] and v["width"]>0
    return v,data

def main():
    global sid
    subprocess.run(["xcrun","swiftc",str(here/"ocr.swift"),"-o",str(out.parent/"ios-ocr")],check=True,timeout=140)
    poll(lambda:api("/status",timeout=10),35)
    caps={"platformName":"iOS","appium:automationName":"XCUITest","appium:udid":udid,
          "appium:deviceName":device["model"],"appium:bundleId":bundle,"appium:noReset":True,
          "appium:autoLaunch":False,"appium:includeSafariInWebviews":True,
          "appium:waitForIdleTimeout":1,"appium:newCommandTimeout":240,
          "appium:wdaLaunchTimeout":160000,"appium:wdaStartupRetries":1,
          "appium:webviewConnectTimeout":10000,"appium:safariAllowPopups":True}
    sid=api("/session",{"capabilities":{"alwaysMatch":caps}},timeout=520)["sessionId"]
    api("/timeouts",{"script":20000})
    home=go_site()
    assert home["pets"]==0,home
    note("firstHome",home)
    version=asyncjs("const d=arguments[arguments.length-1]; fetch('build-info.json',{cache:'no-store'}).then(r=>r.json()).then(d,e=>d({error:String(e)}))")
    assert version["source_sha"]==release
    note("source_sha",version["source_sha"])
    frame("official-home")
    sample=base64.b64encode(Path("game/samples/sample_cat_orange_01.jpg").read_bytes()).decode()
    assert asyncjs((here/"once.js").read_text(),sample)=={"armed":True}
    screen_text_tap("capture",["收服新伙伴"])
    screen_text_tap("upload",["选择照片上传"])
    screen_text_tap("system-file",["选择照片或拍照","Choose File"])
    choose_photo()
    def response():
        s=sync("return window.__iosReceipt")
        if s and (s.get("response") or s.get("error") or s.get("blocked")):return s
        return False
    live=poll(response,115)
    note("recognition",live)
    assert live["posts"]==1 and live["http"]==200 and not live.get("blocked") and live["response"]["ok"],live
    screen_text_tap("recognition-confirm",["确认无误","匹配已有形象"])
    screen_text_tap("keep-pet",["收下它"])
    web()
    poll(lambda:sync("return window.__PP_QA?.pets===1 && window.__PP_QA?.screen==='home'"))
    before,_=poll(storage)
    note("beforeQuit",before)
    pet=before["pet"]
    assert pet["photo_kind"]=="upload" and not pet["manual_corrected"] and not pet["unverified"]
    assert (pet["ai_species"],pet["ai_coat"])==(live["response"]["species"],live["response"]["coat"])
    frame("before-quit")
    native()
    state1=mobile("queryAppState",bundleId=bundle)
    sim("terminate",udid,bundle)
    state2=poll(lambda: ({"state":v} if (v:=mobile("queryAppState",bundleId=bundle))==1 else None),25)
    note("safariTermination",{"before":state1,"after":state2["state"]})
    again=go_site()
    assert again["pets"]==1
    frame("reopened-home")
    after,jpeg=poll(storage)
    note("afterColdStart",after)
    assert after==before and again["active_id"]==pet["id"]
    (out/"reopened-photo.jpg").write_bytes(jpeg)
    note("matchesOrangeCat",pet["ai_species"]=="cat" and pet["ai_coat"]=="orange")
    note("coldRestartPassed",True)

try:
    main()
except Exception as e:
    note("failure",str(e))
    try:frame("failure")
    except Exception:pass
    if sid:
        try:
            web()
            note("lastWebState",sync("return {qa:window.__PP_QA,network:window.__iosReceipt||null,boot:document.querySelector('#pp-status')?.innerText,error:document.querySelector('#pp-fail')?.innerText,url:location.href}"))
        except Exception:pass
    traceback.print_exc()
    raise
