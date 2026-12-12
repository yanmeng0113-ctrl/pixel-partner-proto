"""Browser canvas smoke for the WeChat build. No remote traffic, accounts or live recognition."""
import json, sys, threading, tempfile
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from playwright.sync_api import sync_playwright

base = Path(__file__).resolve().parent
root = Path(sys.argv[1]).resolve()
out = Path(sys.argv[2]).resolve()
out.mkdir(exist_ok=True, parents=True)
assert root not in out.parents and out != root
shims = (base / 'preview.js').read_text('utf8')
modules = 'const modules={};\n' + '\n'.join(
    'modules['+json.dumps(f.stem)+']=function(require,module,exports){\n'+f.read_text('utf8')+'\n};'
    for f in root.glob('*.js'))
doc = '<!doctype html><meta charset="utf-8"><style>body{margin:0}canvas{width:100vw;height:100vh;display:block;touch-action:none}</style><body><script>'+modules+shims+'</script>'
class Handler(SimpleHTTPRequestHandler):
    def log_message(self,*args): pass
    def do_GET(self):
        if self.path=='/':
            self.send_response(200)
            self.send_header('Content-Type','text/html; charset=utf-8')
            self.end_headers()
            self.wfile.write(doc.encode())
        else:
            super().do_GET()

server=ThreadingHTTPServer(('127.0.0.1',0),partial(Handler,directory=str(root)))
origin='http://127.0.0.1:%d/' % server.server_port
threading.Thread(target=server.serve_forever,daemon=True).start()
result={'environment':'Chromium with offline wx API doubles, not WeChat','screens':[], 'errors':[]}
def run(pw):
    profiles=tempfile.TemporaryDirectory(ignore_cleanup_errors=True)
    ctx=None
    def start(w,h):
        ctx=pw.chromium.launch_persistent_context(str(Path(profiles.name)/str(w)),headless=True,
            viewport={'width':w,'height':h},has_touch=True,device_scale_factor=2,
            args=['--disable-background-networking'])
        ctx.route('**/*',lambda r:r.continue_() if r.request.url.startswith(origin) else r.abort())
        p=ctx.pages[0]
        p.set_default_timeout(6000)
        p.on('pageerror',lambda e:result['errors'].append(str(e)[:120]))
        p.on('response',lambda r: result['errors'].append('HTTP '+str(r.status)+' '+r.url[-48:]) if r.status>=400 else None)
        p.goto(origin)
        return ctx,p
    def wait(label):
        p.wait_for_function('s=>test.logs.texts.some(t=>t.s.includes(s))',arg=label)
    def tap(label):
        wait(label)
        t=p.evaluate('s=>test.logs.texts.find(t=>t.s.includes(s))',label)
        p.touchscreen.tap(t['x'],t['y'])
        p.wait_for_timeout(185)
    def shot(name):
        p.wait_for_timeout(265)
        assert not p.evaluate('test.logs.fail.length'),p.evaluate('test.logs.fail.slice(-5)')
        assert not p.evaluate('test.logs.requests')
        p.screenshot(path=str(out/(name+'.png')),scale='css')
        result['screens'].append(name)
    try:
        for w,h in [(320,568),(430,932),(390,844)]:
            ctx,p=start(w,h)
            wait('认识第一只');shot('home-'+str(w))
            tap('认识第一只');shot('choose-'+str(w))
            tap('从相册选');wait('从图鉴挑选')
            p.evaluate("test.select('fixture')")
            tap('拍一张');wait('本机预览');shot('photo-'+str(w))
            assert p.evaluate('test.logs.picks')==['album','camera']
            assert p.evaluate('test.logs.offscreen')==1
            tap('从图鉴挑选');wait('伙伴图鉴');shot('dex-'+str(w))
            tap('橘色');wait('收服，带回小屋');shot('confirm-'+str(w))
            tap('修改名字');tap('收服，带回小屋');wait('伙伴养成')
            tap('伙伴养成');wait('投喂食材');shot('care-'+str(w))
            tap('肉 ×');tap('二段进化');wait('进化时刻');shot('evolution-'+str(w))
            assert p.evaluate('test.logs.subpackages')==['evolution']
            tap('回到养成');tap('技能书 ×');wait('学习技能');shot('skills-'+str(w))
            tap('鼓舞');tap('返回');tap('去探索');wait('选择生境')
            shot('explore-'+str(w));tap('城市公园');wait('撤退');tap('暂停')
            shot('battle-'+str(w))
            assert p.evaluate("test.logs.sprites.some(v=>v.startsWith('pets/')) && test.logs.sprites.includes('evolution/PE-01.png')")
            left,right=sorted(p.evaluate('test.logs.poses'),key=lambda sprite:sprite['x'])
            assert left['mirror'] and not right['mirror'] and left['path']=='evolution/PE-01.png'
            assert abs(left['y']-right['y'])<1
            assert all(0<sprite['w']<=89.01 and 0<sprite['h']<=89.01 for sprite in [left,right])
            result.setdefault('battleLayout',{})[str(w)]=[left,right]
            p.evaluate('test.hide();test.show()')
            tap('继续');wait('暂停')
            p.wait_for_function("test.logs.texts.some(t=>t.s==='胜利！')",timeout=38000)
            shot('win-'+str(w));tap('回小屋')
            tap('今日委托');shot('quest-'+str(w));tap('返回')
            tap('图鉴 ');tap('纯黑');tap('收服，带回小屋');wait('相册 2')
            tap('相册 2');shot('album-'+str(w));tap('橘子汽水');tap('返回')
            tap('设置');tap('分享小屋');assert p.evaluate('test.logs.shared')==1
            tap('查看样本');tap('下一页');tap('上一页');tap('返回');tap('返回')
            data=p.evaluate('test.state()')
            assert len(data['pets'])==2 and data['wins']==1 and data['active']==1
            pet=data['pets'][0]
            assert pet['name']=='橘子汽水' and pet['stage']==2 and pet['skills']==['guwu'] and pet['level']==2
            assert not p.evaluate('test.logs.requests')
            ctx.close()
            for index in [1,2]:
                ctx,p=start(w,h);wait('相册 2')
                assert p.evaluate('test.state()')==data
                if index==2:shot('reopen-'+str(w))
                ctx.close()
            result[str(w)]={'partners':2,'level':2,'stage':2,'coldReopens':2,'requests':0}
            print(w,'PASS',flush=True)
    except Exception:
        try:
            p.screenshot(path=str(out/'failure.png'),scale='css',timeout=2500)
            print(p.evaluate('test.logs.texts.map(t=>t.s)'),flush=True)
        except Exception: pass
        raise
    finally:
        if ctx: ctx.close()
        profiles.cleanup()
    assert not result['errors'],result['errors']
try:
    with sync_playwright() as pw:run(pw)
finally:
    server.shutdown();server.server_close()
    (out/'canvas.json').write_text(json.dumps(result,ensure_ascii=False,indent=2),'utf8')
