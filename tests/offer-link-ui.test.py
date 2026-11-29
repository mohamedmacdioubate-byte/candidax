# Lien de chaque offre : choix « n'expire jamais » ou « expire après N unités », étiquettes, enregistrement.
import asyncio, http.server, threading, os, functools, sys
from playwright.async_api import async_playwright
ROOT=os.path.join(os.path.dirname(os.path.abspath(__file__)),'..')
class H(http.server.SimpleHTTPRequestHandler):
    def log_message(self,*a): pass
srv=http.server.ThreadingHTTPServer(('127.0.0.1',0),functools.partial(H,directory=ROOT)); PORT=srv.server_address[1]
threading.Thread(target=srv.serve_forever,daemon=True).start()
STUB="""
var ok=function(d){return Promise.resolve(d)};
window.sb={auth:{getSession:function(){return ok({data:{session:null}})}},from:function(){var q={select:function(){return q},eq:function(){return q},order:function(){return q},limit:function(){return q},single:function(){return ok({data:null})},maybeSingle:function(){return ok({data:null})},then:function(r){return ok({data:[],error:null}).then(r)}};return q},rpc:function(){return ok({data:[],error:null})}};
window.cdxSbOk=function(){return false};
"""
async def main():
  fails=0
  def check(l,g,w):
    nonlocal fails; k=(g==w); fails+=0 if k else 1; print(('PASS' if k else 'FAIL').ljust(5),l.ljust(66),g,'' if k else '(attendu %s)'%w)
  async with async_playwright() as p:
    b=await p.chromium.launch(); errs=[]
    pg=await (await b.new_context(viewport={'width':375,'height':740},service_workers='block')).new_page(); pg.on('pageerror',lambda e:errs.append(str(e)[:140]))
    await pg.route('**/*',lambda r: r.abort() if any(k in r.request.url for k in ['supabase','googleapis','cdnjs','jsdelivr']) else r.continue_())
    await pg.goto('http://127.0.0.1:%d/app.html'%PORT); await pg.wait_for_timeout(400); await pg.evaluate(STUB)
    ev=pg.evaluate
    check('« jamais » → pas d\'échéance',await ev("expFromChoice('never',5,'days','')"),'')
    check('« conserver » → échéance inchangée',await ev("expFromChoice('keep',5,'days','2030-01-01T00:00:00.000Z')"),'2030-01-01T00:00:00.000Z')
    check('3 jours ≈ +72 h',await ev("Math.round((new Date(expFromChoice('after',3,'days',''))-Date.now())/3600e3)"),72)
    check('6 heures ≈ +6 h',await ev("Math.round((new Date(expFromChoice('after',6,'hours',''))-Date.now())/3600e3)"),6)
    check('2 semaines ≈ +14 jours',await ev("Math.round((new Date(expFromChoice('after',2,'weeks',''))-Date.now())/864e5)"),14)
    check('1 mois ≈ 28 à 31 jours',await ev("var d=Math.round((new Date(expFromChoice('after',1,'months',''))-Date.now())/864e5);d>=28&&d<=31"),True)
    check('valeur 0 ou vide → 1 unité minimum',await ev("Math.round((new Date(expFromChoice('after',0,'days',''))-Date.now())/864e5)"),1)
    check('plafond à 5 ans',await ev("(new Date(expFromChoice('after',999,'months',''))-Date.now())/864e5<=5*366"),True)
    check('étiquette sans expiration',await ev("expLabel('')"),'♾️ Lien sans expiration')
    check('étiquette expiré',await ev("expLabel('2020-01-01T00:00:00Z').indexOf('expiré')>0"),True)
    check('étiquette à venir',await ev("expLabel(new Date(Date.now()+5*864e5).toISOString()).indexOf('Expire le')>=0"),True)
    # fenêtre du lien : choix puis enregistrement
    await ev("currentUser={id:'u1',role:'entreprise',email:'e@x.com',name:'E',avatarUrl:''};offersDB=[{id:7,uid:'11111111-1111-4111-8111-111111111111',title:'Dev',company:'E',keywords:[],candidates:[],active:true,brand:{}}];window.cdxPushOffers=function(){return Promise.resolve()};window.renderQrCode=function(){};window.renderEntOffers=function(){};window.saveAll=function(){};openApplyLink(7);")
    check('fenêtre : choix par défaut = jamais',await ev("G('alMode').value"),'never')
    await ev("G('alMode').value='after';expToggle('al')")
    check('fenêtre : champ « après » visible',await ev("G('alAfter').style.display"),'flex')
    await ev("G('alN').value=3;G('alUnit').value='days';saveApplyCfg()")
    check('enregistrement : échéance ≈ +3 jours',await ev("Math.round((new Date(offersDB[0].linkExpiresAt)-Date.now())/864e5)"),3)
    await ev("window.__r=null;openApplyLink(7)")
    check('réouverture : mode « conserver »',await ev("G('alMode').value"),'keep')
    check('réouverture : date affichée',await ev("G('alInfo').textContent.indexOf('Expire le')>=0"),True)
    await ev("G('alMode').value='never';expToggle('al');saveApplyCfg()")
    check('retour à « jamais »',await ev("offersDB[0].linkExpiresAt"),'')
    # formulaire de création
    await ev("renderNewOffer()")
    check('création : sélecteur de validité présent',await ev("!!G('noMode')&&!!G('noN')&&!!G('noUnit')"),True)
    check('création : mention « créé automatiquement »',await ev("G('mainContent').textContent.indexOf('créé automatiquement')>=0"),True)
    check('création : pas de débordement (375 px)',await ev("document.documentElement.scrollWidth<=document.documentElement.clientWidth+1"),True)
    check('aucune erreur JavaScript',errs,[])
    await b.close()
  print('ECHECS:',fails); sys.exit(1 if fails else 0)
asyncio.run(main())
