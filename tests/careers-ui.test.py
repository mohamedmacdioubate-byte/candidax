# Espace de recrutement public : visiteur, candidat connecté, entreprise, retrait. Réponses RPC simulées.
import asyncio, http.server, threading, os, functools, sys
from playwright.async_api import async_playwright
ROOT=os.path.join(os.path.dirname(os.path.abspath(__file__)),'..')
class H(http.server.SimpleHTTPRequestHandler):
    def log_message(self,*a): pass
srv=http.server.ThreadingHTTPServer(('127.0.0.1',0),functools.partial(H,directory=ROOT)); PORT=srv.server_address[1]
threading.Thread(target=srv.serve_forever,daemon=True).start()
SL='abcd1234efgh'
STUB="""
window.__calls=[]; window.__session=null; var ok=function(d){return Promise.resolve(d)};
window.sb={auth:{getSession:function(){return ok({data:{session:window.__session}})},getUser:function(){return ok({data:{user:{id:'c1',email:'c@x.com'}}})}},
 from:function(){var q={select:function(){return q},eq:function(){return q},order:function(){return q},limit:function(){return q},maybeSingle:function(){return ok({data:null})},single:function(){return ok({data:null})},then:function(r){return ok({data:[],error:null}).then(r)}};return q},
 rpc:function(n,a){window.__calls.push(n+(a&&a.p_slug?':'+a.p_slug:''));
  if(n==='careers_public')return ok({data:{company:'ACME <i>SA</i>',welcome:'Bienvenue chez nous',offers:[{uid:'11111111-1111-4111-8111-111111111111',title:'Développeur',country:'Guinée',description:'Poste <b>web</b>',deadline:null}]},error:null});
  if(n==='careers_join')return ok({data:{company:'ACME'},error:null});
  if(n==='my_careers')return ok({data:{slug:'%s',enabled:true,welcome:'Hello',company:'ACME',owner:true,joined:2},error:null});
  if(n==='my_careers_candidates')return ok({data:[{name:'Cand Un',email:'c@x.com',headline:'Dev',skills:'js',city:'Conakry',country:'Guinée'}],error:null});
  if(n==='my_joined_companies')return ok({data:[{org:'a@x.com',company:'ACME',joined_at:'2026-11-26T00:00:00Z'}],error:null});
  if(n==='careers_leave'){window.__left=a.p_company_org;return ok({data:null,error:null});}
  if(n==='careers_save'){window.__saved=a;return ok({data:null,error:null});}
  return ok({data:[],error:null})}};
window.cdxSbOk=function(){return true};
""" % SL
async def main():
  fails=0
  def check(l,g,w):
    nonlocal fails; k=(g==w); fails+=0 if k else 1; print(('PASS' if k else 'FAIL').ljust(5),l.ljust(66),g,'' if k else '(attendu %s)'%w)
  async with async_playwright() as p:
    b=await p.chromium.launch(); errs=[]
    ctx=await b.new_context(viewport={'width':375,'height':740},service_workers='block')
    async def mk(url):
      pg=await ctx.new_page(); pg.on('pageerror',lambda e:errs.append(str(e)[:120]))
      await pg.route('**/*',lambda r: r.abort() if any(k in r.request.url for k in ['supabase','googleapis','cdnjs','jsdelivr']) else r.continue_())
      await pg.add_init_script("window.__stubReady=false")
      await pg.goto(url); return pg
    # --- visiteur : stub injecté après chargement, puis affichage de la page publique
    pg=await mk('http://127.0.0.1:%d/app.html'%PORT); await pg.wait_for_timeout(300)
    await pg.evaluate(STUB); await pg.evaluate("cdxShowCareers('%s')"%SL); await pg.wait_for_timeout(1200)
    t=await pg.evaluate("(document.getElementById('pageCareers')||{textContent:''}).textContent")
    check('page publique : nom de l\'entreprise',('ACME' in t),True)
    check('page publique : message d\'accueil',('Bienvenue chez nous' in t),True)
    check('page publique : offre listée',('Développeur' in t),True)
    check('HTML de l\'entreprise échappé',await pg.evaluate("document.getElementById('pageCareers').innerHTML.indexOf('<i>SA</i>')<0"),True)
    check('lien « postuler » vers la page d\'offre existante',await pg.evaluate("document.querySelector('#pageCareers a.btn').href.indexOf('?apply=11111111-1111-4111-8111-111111111111')>0"),True)
    check('pas de débordement horizontal',await pg.evaluate("document.documentElement.scrollWidth<=document.documentElement.clientWidth+1"),True)
    check('espace d\'authentification masqué',await pg.evaluate("document.getElementById('pageAuth').classList.contains('hidden')"),True)
    await pg.evaluate("document.getElementById('cpSign').click()"); await pg.wait_for_timeout(600)
    check('« Créer mon compte » mémorise le lien',await pg.evaluate("(localStorage.getItem('cdx_join_company')||'').indexOf('%s')>0"%SL),True)
    check('« Créer mon compte » ouvre l\'inscription candidat',('action=signup' in pg.url and 'role=candidat' in pg.url) or await pg.evaluate("location.search.indexOf('role=candidat')>=0||document.getElementById('authRoleTag')!=null"),True)
    # --- candidat connecté : confirmation explicite
    pg2=await mk('http://127.0.0.1:%d/app.html'%PORT); await pg2.evaluate(STUB)
    await pg2.evaluate("localStorage.setItem('cdx_join_company',JSON.stringify({slug:'%s',t:Date.now()}));currentUser={id:'c1',role:'candidat',email:'c@x.com',name:'C'};document.getElementById('pageApp').classList.remove('hidden');renderCandLayout();"%SL)
    await pg2.wait_for_timeout(1500)
    check('candidat : fenêtre de confirmation affichée',await pg2.evaluate("!!document.getElementById('cdxJoin')"),True)
    check('aucune adhésion enregistrée avant le clic',await pg2.evaluate("window.__calls.indexOf('careers_join:%s')<0"%SL),True)
    check('la fenêtre dit que le téléphone n\'est pas partagé',await pg2.evaluate("document.getElementById('cdxJoin').textContent.indexOf('Pas votre téléphone')>=0"),True)
    await pg2.evaluate("document.getElementById('cjYes').click()"); await pg2.wait_for_timeout(500)
    check('clic « Oui » : adhésion enregistrée',await pg2.evaluate("window.__calls.indexOf('careers_join:%s')>=0"%SL),True)
    check('lien mémorisé effacé après adhésion',await pg2.evaluate("localStorage.getItem('cdx_join_company')"),None)
    # refus
    pg2.on('dialog',lambda d: asyncio.ensure_future(d.accept()))
    await pg2.evaluate("localStorage.setItem('cdx_join_company',JSON.stringify({slug:'%s',t:Date.now()}));window.__calls=[];renderCandLayout();"%SL); await pg2.wait_for_timeout(1500)
    await pg2.evaluate("document.getElementById('cjNo').click()"); await pg2.wait_for_timeout(300)
    check('clic « Non merci » : rien enregistré',await pg2.evaluate("window.__calls.indexOf('careers_join:%s')<0&&localStorage.getItem('cdx_join_company')===null"%SL),True)
    # profil candidat : entreprises rejointes + retrait
    await pg2.evaluate("renderCandProfile()"); await pg2.wait_for_timeout(1800)
    check('profil : entreprise rejointe listée',await pg2.evaluate("!!document.getElementById('cdxJoined')&&document.getElementById('cdxJoined').textContent.indexOf('ACME')>=0"),True)
    await pg2.evaluate("document.querySelector('[data-leave]').click()"); await pg2.wait_for_timeout(500)
    check('« Me retirer » appelle careers_leave',await pg2.evaluate("window.__left"),'a@x.com')
    # --- entreprise
    pg3=await mk('http://127.0.0.1:%d/app.html'%PORT); await pg3.evaluate(STUB)
    await pg3.evaluate("currentUser={id:'u1',role:'entreprise',email:'e@x.com',name:'E'};document.getElementById('pageApp').classList.remove('hidden');renderEntLayout();renderEntDashboard();")
    await pg3.wait_for_timeout(1500)
    check('entreprise : tableau de bord : tuile « Espace de recrutement public » (pas de gros bloc)',(await pg3.evaluate("document.getElementById('cdxCareers')"),await pg3.evaluate("!document.getElementById('dtCar').hidden")),(None,True))
    await pg3.evaluate("entView('careers')"); await pg3.wait_for_timeout(1200)
    check('entreprise : lien public affiché',await pg3.evaluate("document.getElementById('cpUrl')&&document.getElementById('cpUrl').value"),'http://127.0.0.1:%d/app.html?c=%s'%(PORT,SL))
    await pg3.evaluate("document.getElementById('cpMore').click()"); await pg3.wait_for_timeout(600)
    check('entreprise : candidats venus par le lien',await pg3.evaluate("document.getElementById('cpList').textContent.indexOf('Cand Un')>=0"),True)
    await pg3.evaluate("document.getElementById('cpOn').checked=false;document.getElementById('cpSave').click()"); await pg3.wait_for_timeout(400)
    check('entreprise : désactivation envoyée',await pg3.evaluate("window.__saved&&window.__saved.p_enabled"),False)
    check('aucune erreur JavaScript',errs,[])
    await b.close()
  print('ECHECS:',fails); sys.exit(1 if fails else 0)
asyncio.run(main())
