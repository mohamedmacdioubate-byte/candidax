# Tableau de bord entreprise : ordre, lignes cliquables, tuiles vers des pages dédiées, guide et espace public en bas.
import asyncio, http.server, threading, os, functools, json
from playwright.async_api import async_playwright
ROOT=os.path.join(os.path.dirname(os.path.abspath(__file__)),'..')
class H(http.server.SimpleHTTPRequestHandler):
    def log_message(self,*a): pass
srv=http.server.ThreadingHTTPServer(('127.0.0.1',0),functools.partial(H,directory=ROOT)); PORT=srv.server_address[1]
threading.Thread(target=srv.serve_forever,daemon=True).start()
STUB="""var ok=function(d){return Promise.resolve({data:d,error:null})};
var RPC={
 my_onboarding:{applicable:true,dismissed:false,done:2,total:6,steps:[{key:'profile',done:true,target:'settings'},{key:'offer',done:true,target:'offers'},{key:'share',done:false,target:'offers'},{key:'candidate',done:false,target:'offers'},{key:'team',done:false,target:'settings'},{key:'plan',done:false,target:'abos'}]},
 my_careers:{slug:'abcdef1234',enabled:true,joined:3,welcome:'Bienvenue'},
 my_entitlements:{features:{offersLimit:{enabled:true,quota:3,used:3,label:'Offres'},cvLimit:{enabled:true,quota:200,used:10},advancedStats:{enabled:false},talentPool:{enabled:true}}},
 my_expiry_summary:{applicable:true,days_left:5,applications:12,active_offers:2,features:[{label:'Scoring des CV'}]},
 my_referral:{applicable:false}, my_careers_candidates:[]};
window.__calls=[];
window.sb={auth:{getSession:function(){return Promise.resolve({data:{session:null}})},getUser:function(){return ok({user:null})}},
 from:function(){var q={select:function(){return q},eq:function(){return q},order:function(){return q},limit:function(){return q},maybeSingle:function(){return ok(null)},single:function(){return ok(null)},then:function(r,j){return ok([]).then(r,j)}};return q},
 rpc:function(n,a){window.__calls.push(n);return ok(RPC.hasOwnProperty(n)?RPC[n]:null)}};
window.cdxSbOk=function(){return true};
currentUser={id:'u1',role:'entreprise',email:'pro@test.com',name:'Pro'};document.getElementById('pageAuth').classList.add('hidden');document.getElementById('pageApp').classList.remove('hidden');
offersDB=[
 {id:1,uid:'o1',title:'Dev Python',orgId:'pro@test.com',companyEmail:'pro@test.com',active:true,keywords:[{word:'python',pts:3}],candidates:[{name:'Awa',email:'a@x.com',text:'python python',stage:'nouveau'},{name:'Ben',email:'b@x.com',text:'python',stage:'nouveau'}]},
 {id:2,uid:'o2',title:'Comptable',orgId:'pro@test.com',companyEmail:'pro@test.com',active:true,keywords:[{word:'excel',pts:2}],candidates:[{name:'Cara',email:'c@x.com',text:'excel',stage:'nouveau',interview:{date_iso:'2099-01-01',date:'1 janv.',time:'10:00'}}]}];
renderEntLayout();entView('dash');"""
async def main():
  fails=0
  def check(l,g,w):
    nonlocal fails; k=(g==w); fails+=0 if k else 1; print(('PASS' if k else 'FAIL').ljust(5),l.ljust(66),g,'' if k else '(attendu %s)'%w)
  async with async_playwright() as p:
    b=await p.chromium.launch(); errs=[]
    for scheme in ['light','dark']:
      c=await b.new_context(viewport={'width':375,'height':740},service_workers='block',color_scheme=scheme); pg=await c.new_page(); pg.on('pageerror',lambda e:errs.append(str(e)[:140]))
      await pg.route('**/*',lambda r: r.abort() if any(k in r.request.url for k in ['supabase','googleapis','cdnjs','jsdelivr','gstatic']) else r.continue_())
      await pg.goto('http://127.0.0.1:%d/app.html'%PORT); await pg.wait_for_timeout(400); await pg.evaluate("document.documentElement.setAttribute('data-theme','%s')"%scheme)
      await pg.evaluate(STUB); await pg.wait_for_timeout(1200)
      S=scheme+' : '
      order=await pg.evaluate("Array.from(document.querySelectorAll('#mainContent > h1, #mainContent > h3, #mainContent > .dash-cards')).map(function(e){return e.className=='dash-cards'?'STATS':e.textContent.trim().slice(0,28)})")
      check(S+'ordre des blocs',order,['Tableau de bord','STATS','Actions recommandées','Top candidats','📅 Entretiens à venir','Pour aller plus loin'])
      check(S+'rien d\'autre au-dessus des statistiques', await pg.evaluate("(function(){var m=document.getElementById('mainContent');var k=[].slice.call(m.children);var i=k.findIndex(function(e){return e.classList.contains('dash-cards')});return k.slice(0,i).map(function(e){return e.tagName+(e.className?'.'+e.className:'')}).join(',')})()"),'H1.page-title,P.page-sub')
      check(S+'pas de gros bloc injecté (guide, espace public, jauge, verrous)', await pg.evaluate("document.querySelectorAll('#cdxOnb,#cdxCareers,#bxWrap,.bx-lock,.bx-card').length"),0)
      tiles=await pg.evaluate("Array.from(document.querySelectorAll('#dashTools .dt-tile')).filter(function(t){return !t.hidden}).map(function(t){return t.id})")
      check(S+'3 tuiles visibles (guide, espace public, forfait)',tiles,['dtOnb','dtCar','dtPlan'])
      check(S+'tuile forfait : alerte d\'abonnement', 'Mon forfait' in await pg.inner_text('#dtPlan') and '5 jour' in await pg.inner_text('#dtPlan'),True)
      check(S+'tuile guide : 2 / 6', '2 / 6' in await pg.inner_text('#dtOnb'),True)
      h=await pg.evaluate("document.getElementById('mainContent').scrollHeight")
      check(S+'tout tient en moins de 1,9 écran (<= 1400 px)', h<=1400,True)
      # lignes d'actions cliquables
      rows=await pg.locator('.dash-row').count(); check(S+'lignes cliquables', rows>=6,True)
      await pg.locator('.dash-row').nth(0).click(); await pg.wait_for_timeout(300)
      check(S+'« candidats à examiner » ouvre une offre', await pg.evaluate("currentOfferId"),1)
      await pg.evaluate("entView('dash')"); await pg.wait_for_timeout(500)
      txt=await pg.locator('.dash-row').all_inner_texts()
      i=[k for k,x in enumerate(txt) if 'attente d' in x][0]
      await pg.locator('.dash-row').nth(i).click(); await pg.wait_for_timeout(300)
      check(S+'« en attente d\'analyse » (2 offres) ouvre la liste des offres', await pg.evaluate("document.querySelector('#snEOff').classList.contains('active')"),True)
      await pg.evaluate("entView('dash')"); await pg.wait_for_timeout(500)
      await pg.locator('.dash-row').filter(has_text='10:00').click(); await pg.wait_for_timeout(300)
      check(S+'entretien : ouvre l\'offre concernée', await pg.evaluate("currentOfferId"),2)
      await pg.evaluate("entView('dash')"); await pg.wait_for_timeout(600)
      # tuiles -> pages
      await pg.click('#dtOnb'); await pg.wait_for_timeout(400)
      check(S+'guide : page dédiée avec les 6 étapes', await pg.locator('#subBody #cdxOnb').count(),1)
      check(S+'guide : bouton retour', await pg.locator('.sub-back').count(),1)
      await pg.locator('#subBody button:has-text("Faire")').first.click(); await pg.wait_for_timeout(300)
      check(S+'guide : étape « Partagez le lien » ouvre les offres', await pg.evaluate("document.querySelector('#snEOff').classList.contains('active')"),True)
      await pg.evaluate("entView('guide')"); await pg.wait_for_timeout(400)
      await pg.locator('#subBody .panel button:has-text("Faire")').nth(2).click(); await pg.wait_for_timeout(300)
      check(S+'guide : étape « Invitez un collègue » ouvre l\'équipe', 'quipe' in (await pg.inner_text('#mainContent'))[:200],True)
      await pg.evaluate("entView('dash')"); await pg.wait_for_timeout(600)
      await pg.click('#dtCar'); await pg.wait_for_timeout(500)
      check(S+'espace public : page dédiée avec le lien', await pg.evaluate("(document.getElementById('cpUrl')||{}).value||''")!='',True)
      await pg.click('.sub-back'); await pg.wait_for_timeout(500)
      await pg.click('#dtPlan'); await pg.wait_for_timeout(500)
      body=await pg.inner_text('#subBody')
      check(S+'forfait : bilan, limite atteinte et fonctions verrouillées', all(x in body for x in ['5 jour','Limite atteinte','Statistiques avancées']),True)
      check(S+'pas de défilement horizontal', await pg.evaluate("document.documentElement.scrollWidth<=window.innerWidth+1"),True)
    check('aucune erreur JS', errs,[])
  print('ÉCHECS :',fails); raise SystemExit(1 if fails else 0)
asyncio.run(main())
