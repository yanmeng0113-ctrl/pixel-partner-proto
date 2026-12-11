import concurrent.futures
import functools
import hashlib
import http.server
import json
import os
import re
import subprocess as sp
import threading
import time
from pathlib import Path

tmp = Path(os.environ['RUNNER_TEMP'])
out = tmp/'proof'
web = next((tmp/'candidate').rglob('build-info.json')).parent
info = json.loads((web/'build-info.json').read_bytes())
assert info['source_tree'] == 'd4f3a681dabc273d30bdb1131227814a4867ba55'
for f,s in info['files'].items():
    assert hashlib.sha256((web/f).read_bytes()).hexdigest()==s['sha256']
seen=[]
evidence={'tree':info['source_tree'],'build':info['source_sha'],'engine':'Mobile Safari / iOS Simulator','recognition_posts':0}
def note(k,v):
    evidence[k]=v
    (out/'receipt.json').write_text(json.dumps(evidence,ensure_ascii=False,indent=2))
    print(k,str(v)[:550],flush=True)
class Server(http.server.SimpleHTTPRequestHandler):
    def log_message(self,fmt,*args):
        seen.append([round(time.monotonic(),2),fmt%args])
        (out/'requests.json').write_text(json.dumps(seen))
    def end_headers(self):
        self.send_header('Cache-Control','no-store');super().end_headers()
server=http.server.ThreadingHTTPServer(('127.0.0.1',0),functools.partial(Server,directory=web))
threading.Thread(target=server.serve_forever,daemon=True).start()
url='http://127.0.0.1:'+str(server.server_port)+'/index.html'
def sim(*args, timeout=90):
    return sp.check_output(['xcrun','simctl',*map(str,args)],text=True,timeout=timeout).strip()
def nonblocking(*args):
    return sp.Popen(['xcrun','simctl',*args],stdout=sp.DEVNULL,stderr=sp.DEVNULL)
def main():
    note('candidate_url',url)
    choices=[]
    for osver,phones in json.loads(sim('list','devices','available','--json',timeout=245))['devices'].items():
        if '.iOS-' not in osver:continue
        ver=tuple(map(int,re.findall(r'\d+',osver.split('.iOS-')[-1])))
        for d in phones:
            if d['name'].startswith('iPhone'):
                preferred = 26 if os.environ.get('RUNNER_LABEL') == 'macos-15-intel' else 18
                choices.append(((ver[0]==preferred,d['name']=='iPhone 16','Pro' not in d['name'],ver),osver,d))
    _,run,phone=max(choices,key=lambda x:x[0])
    udid=phone['udid'];note('phone',[phone['name'],run,udid])
    if phone['state']!='Booted':sim('boot',udid,timeout=180)
    with (out/'boot.txt').open('w') as log:
        sp.run(['xcrun','simctl','bootstatus',udid,'-b'],stdout=log,stderr=sp.STDOUT,timeout=600,check=True)
    # This runner only observes the unmodified candidate. No picker submission.
    nonblocking('openurl',udid,url)
    started=time.monotonic()
    retried_nav=False
    last=''
    for i in range(22):
        time.sleep(8)
        if not seen and not retried_nav and time.monotonic()-started>55:
            retried_nav=True
            nonblocking('launch',udid,'com.apple.mobilesafari')
            time.sleep(6)
            nonblocking('openurl',udid,url)
        img=out/f'safari-{i:02d}.png'
        try:
            sim('io',udid,'screenshot',img,timeout=35)
            small=tmp/'preview.png'
            sp.run(['sips','-Z','1000',str(img),'--out',str(small)],capture_output=True,check=True,timeout=15)
            lines=json.loads(sp.check_output([str(tmp/'ocr'),str(small)],timeout=35,text=True))
        except (sp.SubprocessError,ValueError) as ex:
            print('Screenshot diagnostic',str(ex)[:120],flush=True);continue
        letters=' '.join(v['text'] for v in lines)
        (out/f'screen-{i:02d}.txt').write_text(letters)
        if letters!=last: print('screen',i,letters[:300],flush=True);last=letters
        compact=''.join(letters.split())
        labels=[v for v in ['宠物小屋','收服新伙伴','探索战斗','生境委托','样本伙伴'] if v in compact]
        if len(labels)>=2 and any('/index.wasm' in str(x) for x in seen) and any('/index.pck' in str(x) for x in seen):
            (out/'verified-home.png').write_bytes(img.read_bytes());note('home',labels);return
        if '游戏画面已中断' in compact:
            (out/'graphics-recovery.png').write_bytes(img.read_bytes());note('recovery_panel',letters)
        if time.monotonic()-started>280:break
    raise RuntimeError('Safari home has not been observed. Last screen: '+last[:320])
try:main()
except Exception as exc:
    note('failure',str(exc));raise
finally:
    server.shutdown()
