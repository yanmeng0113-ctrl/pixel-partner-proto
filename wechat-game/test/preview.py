"""Browser canvas smoke for the WeChat build. No remote traffic, accounts or live recognition."""
import base64, json, sys, threading, tempfile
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
        # Fixed inputs only in the test harness. Otherwise some draws KO the opponent
        # before it can reply and dual-sided animation is not testable in that fight.
        seed={320:8,390:5,430:2}[w]
        p.add_init_script("(()=>{let s="+str(seed)+";Math.random=()=>((s=(Math.imul(s,1664525)+1013904223)>>>0)/4294967296)})()")
        result.setdefault("seeds",{})[str(w)]=seed
        p.goto(origin)
        return ctx,p
    def wait(label):
        p.wait_for_function('s=>test.logs.texts.some(t=>t.s.includes(s))',arg=label)
    def tap(label):
        wait(label)
        t=p.evaluate('s=>test.logs.texts.find(t=>t.s.includes(s))',label)
        p.touchscreen.tap(t['x'],t['y'])
        p.wait_for_timeout(185)
    def check_poses(phase):
        frames=p.evaluate("test.logs.strikes.splice(0)")
        assert frames, phase
        data={}
        for mirror,who in ((True,'ally'),(False,'foe')):
            part=[r for r in frames if r['mirror']==mirror]
            assert part,(phase,who,frames[:10])
            paths=sorted(set(r['path'] for r in part))
            cells=sorted(set(r['cel'] for r in part))
            assert 3 in cells and any(k<3 for k in cells) and any(k>3 for k in cells),(phase,who,paths,cells)
            if mirror:assert paths==['evolution/PE-01.png'],paths
            else:assert all(path.startswith('pets/') for path in paths)
            key=phase+'-'+who
            frame=p.evaluate('k=>test.frames[k]',key)
            assert frame.startswith('data:image/png;base64,')
            shot=key+'-'+str(w)
            (out/(shot+'.png')).write_bytes(base64.b64decode(frame.split(',')[1]))
            result['screens'].append(shot)
            data[who]={'paths':paths,'cells':cells,'draws':len(part)}
        result.setdefault('strike_draws',{}).setdefault(str(w),{})[phase]=data
        assert p.evaluate('test.logs.subpackages')==['evolution','strikes']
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
            # Free practice is a real combat drill, never an immediate purchase.
            def exact(name, double=False):
                p.wait_for_function('s=>test.logs.texts.some(t=>t.s===s)',arg=name)
                t=p.evaluate('s=>test.logs.texts.find(t=>t.s===s)',name)
                p.touchscreen.tap(t['x'],t['y'])
                if double:p.touchscreen.tap(t['x'],t['y'])
                p.wait_for_timeout(185)
            def after_move():
                p.wait_for_function("test.logs.texts.every(t=>t.s!=='动作中')")
            def raw_slots():
                return p.evaluate("['a','b'].map(k=>localStorage.getItem('pixel.partner.wx.v1.'+k))")
            original=raw_slots()
            routes={'猛咬':['守反','猛咬','攻击'],'疾风闪':['守反','守反','突击'],
                    '铁壁':['守反','攻击','守反','突击'],'治愈术':['攻击','治愈术','守反','突击'],
                    '鼓舞':['攻击','突击']}
            for i,(name,route) in enumerate(routes.items()):
                exact(name);wait(name+' · 试技')
                assert raw_slots()==original
                if i==0:
                    exact('猛咬') # disabled: no energy
                    wait('回合 1/')
                    assert raw_slots()==original
                    shot('trial-'+str(w))
                    for _ in range(3):
                        exact('攻击',True);after_move()
                        if p.evaluate("test.logs.texts.some(t=>t.s==='再试一次')"):break
                    wait('再试一次');shot('trial-loss-'+str(w))
                    assert raw_slots()==original
                    exact('再试一次');wait('回合 1/')
                if name=='治愈术':shot('trial-heal-'+str(w))
                for turn,name_move in enumerate(route):
                    exact(name_move,True)
                    if turn==0 and i==0:
                        p.evaluate('test.hide();test.show()')
                    after_move()
                    if turn+1<len(route):wait('回合 '+str(turn+2)+'/')
                wait('学会「'+name+'」')
                assert raw_slots()==original
                if name!='鼓舞':
                    tap('先不学');wait('学习技能');assert raw_slots()==original
            shot('trial-ready-'+str(w))
            exact('学会「鼓舞」 · 技能书 ×1',True)
            wait('已学会「鼓舞」')
            state=p.evaluate('test.state()')
            assert state['inventory']['book']==0 and state['pets'][0]['skills']==['guwu']
            assert raw_slots()[0]==raw_slots()[1]
            shot('trial-learned-'+str(w))
            check_poses('trial')
            p.evaluate("test.phase='battle'")
            tap('返回');tap('返回');tap('去探索');wait('选择生境')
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
            check_poses('battle')
            shot('win-'+str(w));tap('回小屋')
            tap('今日委托');shot('quest-'+str(w));tap('返回')
            tap('图鉴 ');tap('纯黑');tap('收服，带回小屋');wait('相册 2')
            tap('相册 2');shot('album-'+str(w));tap('橘子汽水');tap('返回')
            tap('设置');tap('分享小屋');assert p.evaluate('test.logs.shared')==1
            tap('代码许可')
            assert 'MIT' in p.evaluate('test.logs.body') and 'Permission' in p.evaluate('test.logs.body')
            tap('查看样本')
            for i,(name,author,license_name) in enumerate([('三花','Terragio67','CC BY-SA 4.0'),('哈士奇','localpups','CC BY 2.0'),('青蛙','Ryan Hodnett','CC BY-SA 4.0')]):
                if i:tap('下一页')
                tap(name)
                note=p.evaluate('test.logs.body')
                assert all(term in note for term in (author,'改绘',license_name,'https://creativecommons.org/', 'https://commons.wikimedia.org/')),note
            tap('上一页');tap('返回');tap('返回')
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
