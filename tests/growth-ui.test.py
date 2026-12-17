# Parcours de démarrage (entreprise) + panneau fondateur : rendu à partir de réponses RPC simulées.
import asyncio, http.server, threading, os, functools, sys, json
from playwright.async_api import async_playwright
ROOT=os.path.join(os.path.dirname(os.path.abspath(__file__)),'..')
class H(http.server.SimpleHTTPRequestHandler):
    def log_message(self,*a): pass
srv=http.server.ThreadingHTTPServer(('127.0.0.1',0),functools.partial(H,directory=ROOT)); PORT=srv.server_address[1]
threading.Thread(target=srv.serve_forever,daemon=True).start()
STUB="""
window.__calls=[];
var ok=function(d){return Promise.resolve(d)};
window.__onb={applicable:true,dismissed:false,done:2,total:6,steps:[{key:'profile',done:true,target:'settings'},{key:'offer',done:true,target:'offers'},{key:'share',done:false,target:'offers'},{key:'candidate',done:false,target:'offers'},{key:'team',done:false,target:'settings'},{key:'plan',done:false,target:'abos'}]};
window.sb={auth:{getSession:function(){return ok({data:{session:null}})}},
 from:function(){var q={select:function(){return q},eq:function(){return q},order:function(){return q},limit:function(){return q},then:function(r){return ok({data:[],error:null}).then(r)}};return q},
 rpc:function(n,a){window.__calls.push(n+(a&&a.p_name?':'+a.p_name:''));
  if(n==='my_onboarding')return ok({data:window.__onb,error:null});
  if(n==='founder_growth')return ok({data:{days:30,signups:10,with_offer:6,with_application:3,paying:1,stalled:2,weekly_active:4,prev_weekly_active:2,monthly_active:7,trials_ending:1,expired_unpaid:0,stalled_list:[{org:'x@y.com',created:'2026-11-01T00:00:00Z'}],tracking_since:'2026-11-20T00:00:00Z'},error:null});
  return ok({data:[],error:null})}};
window.cdxSbOk=function(){return true};
"""
async def main():
  fails=0
  def check(l,g,w):
    nonlocal fails; k=(g==w); fails+=0 if k else 1; print(('PASS' if k else 'FAIL').ljust(5),l.ljust(64),g,'' if k else '(attendu %s)'%w)
  async with async_playwright() as p:
    b=await p.chromium.launch(); errs=[]
    c=await b.new_context(viewport={'width':375,'height':740},service_workers='block'); pg=await c.new_page(); pg.on('pageerror',lambda e:errs.append(str(e)[:120]))
    await pg.route('**/*',lambda r: r.abort() if any(k in r.request.url for k in ['supabase','googleapis','cdnjs','jsdelivr']) else r.continue_())
    await pg.goto('http://127.0.0.1:%d/app.html'%PORT); await pg.wait_for_timeout(400); await pg.evaluate(STUB)
    await pg.evaluate("currentUser={id:'u1',role:'entreprise',email:'e@x.com',name:'E'};document.getElementById('pageApp').classList.remove('hidden');renderEntLayout();renderEntDashboard();")
    await pg.wait_for_timeout(900); await pg.evaluate("entView('guide')"); await pg.wait_for_timeout(500)
    check('carte de démarrage affichée',await pg.evaluate("!!document.getElementById('cdxOnb')"),True)
    check('2 / 6 étapes',await pg.evaluate("document.getElementById('cdxOnb').textContent.indexOf('2 / 6')>=0"),True)
    check('4 boutons « Faire » (étapes restantes)',await pg.evaluate("document.querySelectorAll('#cdxOnb button[onclick]').length"),4)
    check('ouverture mesurée (app_open)',await pg.evaluate("window.__calls.indexOf('track_event:app_open')>=0"),True)
    check('pas de débordement horizontal (375 px)',await pg.evaluate("document.documentElement.scrollWidth<=document.documentElement.clientWidth+1"),True)
    await pg.evaluate("document.getElementById('cdxOnbHide').click()")
    check('masquer enregistre onboarding_dismissed',await pg.evaluate("window.__calls.indexOf('track_event:onboarding_dismissed')>=0"),True)
    check('carte retirée',await pg.evaluate("!document.getElementById('cdxOnb')"),True)
    await pg.evaluate("window.__onb.dismissed=true;entView('dash');entView('guide');"); await pg.wait_for_timeout(600)
    check('déjà masquée : ne revient pas',await pg.evaluate("!document.getElementById('cdxOnb')"),True)
    await pg.evaluate("window.__onb.dismissed=false;window.__onb.done=6;window.__onb.steps.forEach(function(s){s.done=true});entView('dash');entView('guide');"); await pg.wait_for_timeout(600)
    check('6/6 : message de félicitations',await pg.evaluate("document.getElementById('cdxOnb')&&document.getElementById('cdxOnb').textContent.indexOf('Bravo')>=0"),True)
    # fondateur
    await pg.evaluate("currentUser={id:'f1',role:'fondateur',email:'f@x.com',name:'F'};renderFndLayout();renderFndStats();"); await pg.wait_for_timeout(1200)
    txt=await pg.evaluate("document.getElementById('cdxGrowth')?document.getElementById('cdxGrowth').textContent:''")
    check('panneau Activation & rétention affiché',('Activation' in txt),True)
    check('entonnoir : 60 % ont créé une offre',('60 %' in txt),True)
    check('entreprises à relancer listées',('x@y.com' in txt),True)
    check('aucune erreur JavaScript',errs,[])
    await b.close()
  print('ECHECS:',fails); sys.exit(1 if fails else 0)
asyncio.run(main())
