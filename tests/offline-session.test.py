# Session permanente + mode hors ligne : ouverture depuis le cache, aucune déconnexion sur erreur réseau, déconnexion volontaire.
import asyncio, http.server, threading, os, functools, json
from playwright.async_api import async_playwright
ROOT=os.path.join(os.path.dirname(os.path.abspath(__file__)),'..')
class H(http.server.SimpleHTTPRequestHandler):
    def log_message(self,*a): pass
srv=http.server.ThreadingHTTPServer(('127.0.0.1',0),functools.partial(H,directory=ROOT)); PORT=srv.server_address[1]
threading.Thread(target=srv.serve_forever,daemon=True).start()
PROF={'id':'u1','email':'pro@test.com','name':'Pro','role':'candidat','is_founder':False}
FAKE="""window.supabase={createClient:function(){
 var ok=function(d,e){return Promise.resolve({data:d,error:e||null})};
 function q(){var o={select:function(){return o},eq:function(){return o},order:function(){return o},limit:function(){return o},maybeSingle:function(){return ok(null)},
  single:function(){var m=window.__mode;if(m==='net')return ok(null,{message:'TypeError: Failed to fetch'});if(m==='gone')return ok(null,{code:'PGRST116',message:'no rows'});return ok(%s)},
  then:function(r,j){return ok([]).then(r,j)}};return o}
 return {auth:{getSession:function(){var k=null;for(var i=0;i<localStorage.length;i++){if(/^sb-.*-auth-token$/.test(localStorage.key(i)))k=JSON.parse(localStorage.getItem(localStorage.key(i)))}
   if(window.__mode==='invalid')return ok({session:null});return ok({session:k});},getUser:function(){return ok({user:null})},signOut:function(){window.__out=1;localStorage.removeItem('sb-x-auth-token');return ok({})},onAuthStateChange:function(){return {data:{subscription:{unsubscribe:function(){}}}}}},
  from:function(){return q()},rpc:function(){return ok(null)}};}};""" % json.dumps(PROF)
async def main():
  fails=0
  def check(l,g,w):
    nonlocal fails; k=(g==w); fails+=0 if k else 1; print(('PASS' if k else 'FAIL').ljust(5),l.ljust(70),g,'' if k else '(attendu %s)'%w)
  async with async_playwright() as p:
    b=await p.chromium.launch(); errs=[]
    async def page(mode,seed_cache=True,seed_session=True):
      c=await b.new_context(viewport={'width':390,'height':760},service_workers='block'); pg=await c.new_page(); pg.on('pageerror',lambda e:errs.append(str(e)[:140]))
      async def route(r):
        u=r.request.url
        if 'jsdelivr' in u and 'supabase' in u: await r.fulfill(body=FAKE,content_type='application/javascript')
        elif any(k in u for k in ['googleapis','gstatic','cdnjs','jsdelivr']): await r.abort()
        else: await r.continue_()
      await pg.route('**/*',route)
      seed="window.__mode=%s;"%json.dumps(mode)
      if seed_session: seed+="localStorage.setItem('sb-x-auth-token',JSON.stringify({access_token:'a',refresh_token:'r',user:{id:'u1'}}));"
      if seed_cache: seed+="localStorage.setItem('cdx_prof_u1',%s);"%json.dumps(json.dumps(PROF))
      await pg.add_init_script(seed)
      await pg.goto('http://127.0.0.1:%d/app.html'%PORT); await pg.wait_for_timeout(1500)
      return c,pg
    vis="!document.getElementById('pageApp').classList.contains('hidden')"
    # 1 réseau coupé (erreurs réseau) + cache profil : l'app s'ouvre et reste ouverte
    c,pg=await page('net'); check('réseau en panne : application ouverte directement',await pg.evaluate(vis),True)
    check('réseau en panne : pas de déconnexion',await pg.evaluate("window.__out||0"),0)
    check('réseau en panne : bandeau hors ligne visible',await pg.evaluate("getComputedStyle(document.getElementById('cdxOff')).display"),'block')
    check('réseau en panne : écran de connexion masqué',await pg.evaluate("document.getElementById('pageAuth').classList.contains('hidden')"),True)
    await pg.evaluate("window.__mode='ok'; window.dispatchEvent(new Event('online'))"); await pg.wait_for_timeout(600)
    check('retour du réseau : bandeau retiré',await pg.evaluate("getComputedStyle(document.getElementById('cdxOff')).display"),'none')
    await c.close()
    # 2 en ligne : ouverture + mise en cache du profil
    c,pg=await page('ok',seed_cache=False); check('en ligne, sans cache : application ouverte',await pg.evaluate(vis),True)
    check('en ligne : profil mis en cache',await pg.evaluate("!!localStorage.getItem('cdx_prof_u1')"),True)
    check('en ligne : pas de bandeau',await pg.evaluate("getComputedStyle(document.getElementById('cdxOff')).display"),'none')
    # 3 déconnexion volontaire : efface le cache
    await pg.evaluate("logoutUser()"); await pg.wait_for_timeout(300)
    check('déconnexion : cache profil effacé',await pg.evaluate("!localStorage.getItem('cdx_prof_u1')"),True)
    check('déconnexion : écran de connexion',await pg.evaluate("!document.getElementById('pageAuth').classList.contains('hidden')"),True)
    await c.close()
    # 4 session vraiment invalide (en ligne) : retour à la connexion
    c,pg=await page('invalid'); check('session invalide en ligne : retour à la connexion',await pg.evaluate("!document.getElementById('pageAuth').classList.contains('hidden')"),True)
    await c.close()
    # 5 profil supprimé : retour à la connexion
    c,pg=await page('gone'); check('profil supprimé : retour à la connexion',await pg.evaluate("!document.getElementById('pageAuth').classList.contains('hidden')"),True)
    await c.close()
    # 6 aucune session : connexion
    c,pg=await page('ok',seed_cache=False,seed_session=False); check('sans session : écran de connexion',await pg.evaluate("!document.getElementById('pageAuth').classList.contains('hidden')"),True)
    await c.close()
    check('aucune erreur JS',[e for e in errs if 'single' not in e],[])
    await b.close()
  print('FAILS:',fails); raise SystemExit(1 if fails else 0)
asyncio.run(main())
