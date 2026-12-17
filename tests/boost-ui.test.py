# Croissance : jauge quota, fonctions verrouillées, bilan, parrainage, badge public, radar fondateur (serveur simulé).
import asyncio, http.server, threading, os, functools, sys, json
from playwright.async_api import async_playwright
ROOT=os.path.join(os.path.dirname(os.path.abspath(__file__)),'..')
class H(http.server.SimpleHTTPRequestHandler):
    def log_message(self,*a): pass
srv=http.server.ThreadingHTTPServer(('127.0.0.1',0),functools.partial(H,directory=ROOT)); PORT=srv.server_address[1]
threading.Thread(target=srv.serve_forever,daemon=True).start()
STUB="""
window.__calls=[]; window.__badge=true; window.__badgeErr=false;
var ok=function(d){return Promise.resolve(d)};
var F=function(en,q,u,l){return {enabled:en,quota:q,used:u,kind:q===null?'boolean':'quota',label:l||'x'}};
window.__feat={offersLimit:F(true,5,4,'Offres'),cvLimit:F(true,10,10,'CV'),aiRequests:F(true,10,1,'IA'),teamMembers:F(true,3,3,'Equipe'),
 advancedStats:F(false,null,0),cvScreening:F(false,null,0),talentPool:F(false,null,0),automations:F(false,null,0),videoInterviews:F(false,null,0),aiAnalysis:F(false,null,0),removeBranding:F(false,null,0)};
window.__exp={applicable:true,days_left:3,applications:42,active_offers:2,features:[{label:'<img src=x onerror=window.__xss=1>'},{label:'Scoring'}]};
window.sb={auth:{getSession:function(){return ok({data:{session:null}})}},
 from:function(t){var q={select:function(){return q},eq:function(){return q},order:function(){return q},limit:function(){return q},maybeSingle:function(){return ok({data:null,error:null})},then:function(r){return ok({data:[],error:null}).then(r)}};return q},
 rpc:function(n,a){window.__calls.push(n);
  if(n==='my_entitlements')return ok({data:{plan:'starter',status:'active',features:window.__feat},error:null});
  if(n==='my_expiry_summary')return ok({data:window.__exp,error:null});
  if(n==='my_referral')return ok({data:{applicable:true,code:'abcdef0123',items:[{label:'Ac…',status:'signed_up'},{label:'Be…',status:'paid'},{label:'Ga…',status:'granted'}]},error:null});
  if(n==='public_badge'){ if(window.__badgeErr)return Promise.reject(new Error('net')); return ok({data:window.__badge,error:null}); }
  if(n==='founder_radar')return ok({data:{tracking_since:'2026-12-01T00:00:00Z',inactive_available:false,days:14,rows:[{org:'a@x.com',name:'<b>Acme</b>',plan:'pro',status:'active',quota_alerts:[{label:'Offres',used:4,quota:5,pct:80}],last_seen:null,inactive:false},{org:'z@x.com',name:'Zed',plan:'starter',status:'trial',quota_alerts:[],last_seen:'2026-10-01T00:00:00Z',inactive:true}]},error:null});
  if(n==='founder_referrals')return ok({data:[{referred:'b@x.com',referred_name:'Beta',referrer:'a@x.com',referrer_name:'Acme',paid_at:'2026-12-01T00:00:00Z',paid_method:'stripe',reward:'none',referrer_auto_renew:true}],error:null});
  if(n==='founder_referral_grant'){window.__grant=a;return ok({data:{ok:true},error:null});}
  return ok({data:null,error:null})}};
window.cdxSbOk=function(){return true};
"""
async def main():
  fails=0
  def check(l,g,w):
    nonlocal fails; k=(g==w); fails+=0 if k else 1; print(('PASS' if k else 'FAIL').ljust(5),l.ljust(66),g,'' if k else '(attendu %s)'%w)
  async with async_playwright() as p:
    b=await p.chromium.launch(); errs=[]
    for scheme in ['light','dark']:
      c=await b.new_context(viewport={'width':375,'height':740},service_workers='block',color_scheme=scheme); pg=await c.new_page(); pg.on('pageerror',lambda e:errs.append(str(e)[:120]))
      await pg.route('**/*',lambda r: r.abort() if any(k in r.request.url for k in ['supabase','googleapis','cdnjs','jsdelivr']) else r.continue_())
      await pg.goto('http://127.0.0.1:%d/app.html?action=signup&role=entreprise&ref=abcdef0123'%PORT); await pg.wait_for_timeout(500); await pg.evaluate(STUB)
      if scheme=='light':
        check('ref capturé depuis l\'URL', await pg.evaluate("JSON.parse(localStorage.getItem('cdx_ref')).c"),'abcdef0123')
      await pg.evaluate("currentUser={id:'u1',role:'entreprise',email:'e@x.com',name:'E'};document.getElementById('pageApp').classList.remove('hidden');renderEntLayout();renderEntDashboard();"); await pg.wait_for_timeout(700)
      check(scheme+' : tableau de bord : aucune jauge ni carte verrouillée (tuile « Mon forfait » à la place)', (await pg.locator('[data-q],.bx-lock,#bxExp').count(), 'Mon forfait' in await pg.locator('#dtPlan').inner_text()),(0,True))
      check(scheme+' : tuile forfait : bilan avant expiration', 'jour' in await pg.locator('#dtPlan').inner_text(),True)
      await pg.evaluate("entView('plan')"); await pg.wait_for_timeout(700)
      check(scheme+' : 2 bandeaux quota (offres 80 %, CV 100 %)', await pg.locator('[data-q]').count(),2)
      check(scheme+' : barre rouge à 100 %', await pg.locator('[data-q=cvLimit] .bx-fill.red').count(),1)
      check(scheme+' : message limite atteinte', 'Limite atteinte' in await pg.locator('[data-q=cvLimit]').inner_text(),True)
      check(scheme+' : « Il vous reste 1 offres »', 'Il vous reste 1' in await pg.locator('[data-q=offersLimit]').inner_text(),True)
      check(scheme+' : max 4 cartes verrouillées, marquées Exemple', await pg.locator('.bx-lock').count(),4)
      check(scheme+' : badge « Exemple » sur chaque carte', await pg.locator('.bx-lock .bx-tag').count(),4)
      check(scheme+' : bilan affiché, 42 candidatures', '42' in await pg.locator('#bxExp').inner_text(),True)
      check(scheme+' : aucune injection HTML', await pg.evaluate("window.__xss===undefined"),True)
      check(scheme+' : pas de défilement horizontal 375 px', await pg.evaluate("document.documentElement.scrollWidth<=window.innerWidth+1"),True)
      check(scheme+' : parrainage tenté une fois puis effacé', await pg.evaluate("localStorage.getItem('cdx_ref')"),None) if scheme=='light' else None
      await pg.click('#bxLater'); await pg.wait_for_timeout(400); check(scheme+' : « Plus tard » ramène au tableau de bord', await pg.locator('#dashTools').count(),1)
      await pg.evaluate("entView('abos')"); await pg.wait_for_timeout(600)
      check(scheme+' : panneau parrainage + 3 statuts', await pg.locator('#bxRef .bx-tag').count(),3)
      check(scheme+' : lien de parrainage correct', '&ref=abcdef0123' in await pg.input_value('#bxRefUrl'),True)
      # quota <80 % : aucun bandeau
      await pg.evaluate("window.__feat.offersLimit.used=3;window.__feat.cvLimit.used=3;entView('plan');"); await pg.wait_for_timeout(600)
      check(scheme+' : sous 80 % → aucun bandeau', await pg.locator('[data-q]').count(),0)
      # fonctions incluses → pas de carte
      await pg.evaluate("Object.keys(window.__feat).forEach(function(k){window.__feat[k].enabled=true});entView('plan');"); await pg.wait_for_timeout(600)
      check(scheme+' : fonctions incluses → aucune carte verrouillée', await pg.locator('.bx-lock').count(),0)
      # fondateur
      await pg.evaluate("currentUser={id:'f1',role:'fondateur',email:'f@x.com',name:'F'};renderFndLayout();fndView('radar');"); await pg.wait_for_timeout(700)
      check(scheme+' : radar : 2 lignes, nom échappé', (await pg.locator('#bxRadar tbody tr').count(), await pg.locator('#bxRadar tbody b').count()),(2,0))
      await pg.click('[data-bxf=quota]'); check(scheme+' : filtre Limite proche', await pg.locator('#bxRadar tbody tr').count(),1)
      await pg.click('[data-bxf=inactive]'); check(scheme+' : filtre Inactives', await pg.locator('#bxRadar tbody tr').count(),1)
      check(scheme+' : message « inactive » pas encore disponible', 'activera' in await pg.locator('#bxRadar').inner_text(),True)
      pg.on('dialog',lambda d: asyncio.ensure_future(d.accept()))
      await pg.click('[data-bxg="0"]'); await pg.wait_for_timeout(400)
      check(scheme+' : attribution avec confirmation d\'avoir (renouvellement auto)', await pg.evaluate("window.__grant&&window.__grant.p_credit_applied"),True)
      await c.close()
    # badge public
    for mode,exp in [('shown',1),('hidden',0),('error',1)]:
      c=await b.new_context(viewport={'width':375,'height':740},service_workers='block'); pg=await c.new_page(); pg.on('pageerror',lambda e:errs.append(str(e)[:120]))
      await pg.route('**/*',lambda r: r.abort() if any(k in r.request.url for k in ['supabase','googleapis','cdnjs','jsdelivr']) else r.continue_())
      await pg.goto('http://127.0.0.1:%d/app.html'%PORT); await pg.wait_for_timeout(400)
      await pg.evaluate(STUB+"window.__badge=%s;window.__badgeErr=%s;"%('false' if mode=='hidden' else 'true','true' if mode=='error' else 'false'))
      await pg.evaluate("pubOffer={uid:'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa1'};document.getElementById('pageApply').classList.remove('hidden');pubMsg('<div>offre</div>');"); await pg.wait_for_timeout(500)
      check('badge public, serveur : '+mode, await pg.locator('#pubApplyBody .bx-badge').count(),exp)
      await c.close()
    check('aucune erreur JS', errs,[])
    await b.close()
  print('\nECHECS :',fails); sys.exit(1 if fails else 0)
asyncio.run(main())
