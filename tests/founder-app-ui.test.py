# Application Founder (/founder) et refus côté Business — faux Supabase, serveur HTTP local.
import asyncio, sys, http.server, threading, os, functools
from playwright.async_api import async_playwright
ROOT=os.path.join(os.path.dirname(os.path.abspath(__file__)),'..')
class H(http.server.SimpleHTTPRequestHandler):
    def log_message(self,*a): pass
    def do_GET(self):
        if self.path.split('?')[0] in ('/founder','/founder.html'): self.path='/app.html'
        return super().do_GET()
srv=http.server.ThreadingHTTPServer(('127.0.0.1',0),functools.partial(H,directory=ROOT)); PORT=srv.server_address[1]
threading.Thread(target=srv.serve_forever,daemon=True).start()
STUB="""
window.__R=[];window.__out=0;window.__factor=null;window.__aal='aal1';window.__user='ent';window.__fails=0;
var P={ent:{id:'e1',name:'Ent',email:'e@x.com',is_founder:false},fnd:{id:'f1',name:'Fondateur',email:'f@x.com',is_founder:true}};
var ok=function(d){return Promise.resolve(d)};
window.sb={auth:{
 getSession:function(){return ok({data:{session:window.__sess||null}})},
 signOut:function(){window.__out++;return ok({})},
 signInWithPassword:function(a){ if(a.password==='bad'){window.__fails++;return ok({error:{message:'bad'}})} window.__who=(a.email==='f@x.com')?'fnd':'ent'; return ok({data:{user:{id:P[window.__who].id}},error:null}); },
 mfa:{
  getAuthenticatorAssuranceLevel:function(){return ok({data:{currentLevel:window.__aal,nextLevel:window.__factor?'aal2':'aal1'}})},
  listFactors:function(){return ok({data:{totp:window.__factor?[{id:'F1',status:'verified'}]:[],all:window.__stale?[{id:'S1',status:'unverified'}]:(window.__factor?[{id:'F1',status:'verified'}]:[])}})},
  unenroll:function(a){window.__R.push(['unenroll',a.factorId]);return ok({data:{}})},
  enroll:function(){return ok({data:{id:'NEW',totp:{qr_code:'data:image/svg+xml;utf8,<svg xmlns=%22http://www.w3.org/2000/svg%22/>',secret:'SECRET<img src=x onerror=window.__xss=1>'}},error:null})},
  challengeAndVerify:function(a){window.__R.push(['verify',a.factorId,a.code]); if(a.code==='123456'){window.__aal='aal2';window.__factor=true;return ok({data:{},error:null})} return ok({error:{message:'invalid'}});}
 }},
 from:function(t){var q={select:function(){return q},eq:function(){return q},order:function(){return q},limit:function(){return q},single:function(){return ok({data:P[window.__who||'ent'],error:null})},then:function(r){return ok({data:[],error:null}).then(r)}};return q},
 rpc:function(n,a){window.__R.push([n,a]);var D=null;
  if(n==='founder_security_state')D={is_founder:true,aal:window.__aal,mfa_enforced:!!window.__enf,server_accepts:!window.__reject,has_verified_factor:!!window.__factor};
  return ok({data:D,error:null})}};
window.confirm=function(){return true};0;
"""
async def main():
  fails=0
  def check(label,got,want):
    nonlocal fails; okk=(got==want); fails+=0 if okk else 1; print(('PASS' if okk else 'FAIL').ljust(5),label.ljust(66),got,'' if okk else '(attendu %s)'%want)
  async with async_playwright() as p:
    b=await p.chromium.launch(); errs=[]
    async def page(path):
      c=await b.new_context(viewport={'width':1200,'height':900},service_workers='block'); pg=await c.new_page()
      pg.on('pageerror',lambda e:errs.append(str(e)[:140]))
      await pg.route('**/*',lambda r: r.abort() if any(k in r.request.url for k in ['supabase','googleapis','cdnjs','jsdelivr']) else r.continue_())
      await pg.goto('http://127.0.0.1:%d%s'%(PORT,path)); await pg.wait_for_timeout(600); await pg.evaluate(STUB); return pg
    # ---------- FOUNDER ----------
    pg=await page('/founder')
    check('mode founder détecté',await pg.evaluate("CDX_MODE"),'founder')
    check('page Business masquée, écran Founder affiché',await pg.evaluate("getComputedStyle(document.getElementById('pageAuth')).display+'/'+!!document.getElementById('gEmail')"),'none/true')
    check('aucune inscription / choix de rôle sur Founder',await pg.evaluate("document.getElementById('fndGate').innerText.toLowerCase().includes('créer')||document.getElementById('fndGate').innerText.toLowerCase().includes('inscri')"),False)
    # 1) compte Business tente d'entrer
    await pg.fill('#gEmail','e@x.com'); await pg.fill('#gPass','ok'); await pg.click('#gGo'); await pg.wait_for_timeout(700)
    check('compte Business : refus avec message générique',await pg.evaluate("document.getElementById('gErr').textContent"),'Identifiants incorrects ou accès non autorisé.')
    check('compte Business : refus journalisé + déconnecté',await pg.evaluate("[window.__R.some(function(r){return r[0]==='log_founder_access'&&r[1].p_event==='founder.denied'}),window.__out>0].join()"),'true,true')
    check('compte Business : aucune console Founder ouverte',await pg.evaluate("document.getElementById('pageApp').classList.contains('hidden')"),True)
    # 2) fondateur sans facteur : enrôlement
    await pg.evaluate("window.__stale=true");
    await pg.fill('#gEmail','f@x.com'); await pg.fill('#gPass','ok'); await pg.click('#gGo'); await pg.wait_for_timeout(800)
    t=await pg.evaluate("document.getElementById('fndGate').innerText")
    check('fondateur sans MFA : écran d\'enrôlement (QR + clé)',await pg.evaluate("!!document.querySelector('#fndGate .gqr img')&&document.getElementById('fndGate').innerText.includes('Activer et continuer')"),True)
    check('enrôlement : facteur abandonné supprimé avant',await pg.evaluate("window.__R.some(function(r){return r[0]==='unenroll'&&r[1]==='S1'})"),True)
    check('enrôlement : clé affichée échappée (XSS)',await pg.evaluate("(window.__xss||0)+'/'+document.querySelector('#fndGate code').innerHTML.includes('&lt;img')"),'0/true')
    await pg.fill('#gCode','000000'); await pg.click('#gGo'); await pg.wait_for_timeout(500)
    check('code faux : refusé, reste sur l\'écran',await pg.evaluate("document.getElementById('gErr').textContent+'|'+document.getElementById('pageApp').classList.contains('hidden')"),'Code incorrect ou expiré.|true')
    await pg.fill('#gCode','123456'); await pg.click('#gGo'); await pg.wait_for_timeout(900)
    check('code bon : écran retiré, console Founder ouverte',await pg.evaluate("!document.getElementById('fndGate')&&!document.getElementById('pageApp').classList.contains('hidden')"),True)
    check('console : rôle fondateur',await pg.evaluate("currentUser.role"),'fondateur')
    check('accès journalisé (mfa_enrolled)',await pg.evaluate("window.__R.some(function(r){return r[0]==='log_founder_access'&&r[1].p_event==='founder.mfa_enrolled'})"),True)
    check('bannière « rendre la MFA obligatoire » affichée',await pg.evaluate("!!document.getElementById('fndMfaBar')"),True)
    await pg.click('#mfaEnf'); await pg.wait_for_timeout(400)
    check('MFA obligatoire demandée au serveur',await pg.evaluate("window.__R.some(function(r){return r[0]==='founder_enforce_mfa'})"),True)
    # 3) déconnexion : retour à l'écran Founder (pas à l'écran Business)
    await pg.evaluate("logoutUser()"); await pg.wait_for_timeout(500)
    check('déconnexion : retour écran Founder, pas Business',await pg.evaluate("!!document.getElementById('gEmail')&&getComputedStyle(document.getElementById('pageAuth')).display"),'none')
    # 4) fondateur avec facteur : code seul (pas de QR)
    await pg.evaluate("window.__aal='aal1';window.__factor=true;window.__R=[]")
    await pg.fill('#gEmail','f@x.com'); await pg.fill('#gPass','ok'); await pg.click('#gGo'); await pg.wait_for_timeout(700)
    check('fondateur avec MFA (aal1) : demande du code, pas de QR',await pg.evaluate("!document.querySelector('#fndGate .gqr')&&document.getElementById('fndGate').innerText.includes('Valider')"),True)
    await pg.fill('#gCode','123456'); await pg.click('#gGo'); await pg.wait_for_timeout(800)
    check('connexion suivante : console ouverte, journal founder.login',await pg.evaluate("window.__R.some(function(r){return r[0]==='log_founder_access'&&r[1].p_event==='founder.login'})&&!document.getElementById('fndGate')"),True)
    # 4b) facteurs changés depuis l'imposition : accès bloqué
    await pg.evaluate("logoutUser()"); await pg.wait_for_timeout(300)
    await pg.evaluate("window.__aal='aal1';window.__factor=true;window.__enf=true;window.__reject=true")
    await pg.fill('#gEmail','f@x.com'); await pg.fill('#gPass','ok'); await pg.click('#gGo'); await pg.wait_for_timeout(700)
    await pg.fill('#gCode','123456'); await pg.click('#gGo'); await pg.wait_for_timeout(900)
    check('facteurs MFA modifiés : accès bloqué avec explication',await pg.evaluate("document.getElementById('gErr').textContent.includes('facteurs MFA')&&document.getElementById('pageApp').classList.contains('hidden')"),True)
    await pg.evaluate("window.__enf=false;window.__reject=false")
    # 5) restauration de session (rechargement) en aal1 : le code est redemandé
    await pg.evaluate("logoutUser()"); await pg.wait_for_timeout(300)
    await pg.evaluate("window.__aal='aal1';window.__who='fnd';cdxFounderGate({id:'f1',name:'F',email:'f@x.com',is_founder:true})"); await pg.wait_for_timeout(600)
    check('session restaurée en aal1 : code MFA redemandé',await pg.evaluate("document.getElementById('fndGate').innerText.includes('Double authentification')"),True)
    # 6) anti-force brute
    await pg.evaluate("logoutUser()"); await pg.wait_for_timeout(300)
    for i in range(5):
        await pg.fill('#gEmail','f@x.com'); await pg.fill('#gPass','bad'); await pg.click('#gGo'); await pg.wait_for_timeout(250)
    await pg.fill('#gEmail','f@x.com'); await pg.fill('#gPass','ok'); await pg.click('#gGo'); await pg.wait_for_timeout(200)
    check('5 échecs : blocage temporaire (6e essai refusé)',await pg.evaluate("document.getElementById('gErr').textContent"),'Trop de tentatives. Patientez une minute.')
    # ---------- BUSINESS ----------
    pb=await page('/app.html')
    check('mode business détecté',await pb.evaluate("CDX_MODE"),'business')
    check('Business : plus de point caché ni de fenêtre fondateur',await pb.evaluate("(getComputedStyle(document.getElementById('founderTrigger')).display)+'/'+!document.getElementById('pwdOverlay')+'/'+!document.getElementById('fndGate')"),'none/true/true')
    await pb.evaluate("window.__sess={user:{id:'f1'}};window.__who='fnd';restoreSession()"); await pb.wait_for_timeout(700)
    check('Business : session fondateur refusée (déconnexion + message)',await pb.evaluate("window.__out>0&&document.getElementById('bizRefuse').textContent.includes('Founder')"),True)
    check('Business : aucune console Founder',await pb.evaluate("(window.currentUser&&currentUser.role)||'aucune'"),'aucune')
    await pb.evaluate("window.__sess=null");
    # compte Founder via le formulaire de connexion Business
    await pb.evaluate("window.__out=0;window.__who='fnd';authMode='login';document.getElementById('emailIn').value='f@x.com';document.getElementById('passIn').value='ok';document.getElementById('authSubmit').click()"); await pb.wait_for_timeout(900)
    check('Business : connexion d\'un compte Founder refusée',await pb.evaluate("window.__out>0&&document.getElementById('authErr').textContent.includes('Founder')"),True)
    check('erreurs JavaScript',errs,[])
    await b.close()
  srv.shutdown(); sys.exit(1 if fails else 0)
asyncio.run(main())
