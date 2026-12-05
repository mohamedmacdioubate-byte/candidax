# Mise à jour sans réinstallation : bandeau « nouvelle version », choix de l'utilisateur, rechargement sur la nouvelle version.
import asyncio, http.server, threading, os, functools, sys, shutil, tempfile
from playwright.async_api import async_playwright
SRC=os.path.join(os.path.dirname(os.path.abspath(__file__)),'..')
TMP=tempfile.mkdtemp()
for f in ['index.html','app.html','sw.js','whatsnew.json','manifest.json','icon-192.png','icon-512.png','favicon.svg']: shutil.copy(os.path.join(SRC,f),TMP)
class H(http.server.SimpleHTTPRequestHandler):
    def log_message(self,*a): pass
    def end_headers(self): self.send_header('Cache-Control','no-store'); super().end_headers()
srv=http.server.ThreadingHTTPServer(('127.0.0.1',0),functools.partial(H,directory=TMP)); PORT=srv.server_address[1]
threading.Thread(target=srv.serve_forever,daemon=True).start()
async def main():
  fails=0
  def check(l,g,w):
    nonlocal fails; k=(g==w); fails+=0 if k else 1; print(('PASS' if k else 'FAIL').ljust(5),l.ljust(66),g,'' if k else '(attendu %s)'%w)
  async with async_playwright() as p:
    b=await p.chromium.launch(); c=await b.new_context(viewport={'width':390,'height':780}); pg=await c.new_page(); errs=[]; pg.on('pageerror',lambda e:errs.append(str(e)[:100]))
    await pg.route('**/*',lambda r: r.abort() if any(k in r.request.url for k in ['supabase','googleapis','cdnjs','jsdelivr']) else r.continue_())
    await pg.goto('http://127.0.0.1:%d/index.html'%PORT); await pg.wait_for_timeout(2500)
    check('1re installation : pas de bandeau', await pg.locator('#cdxUpd').count(),0)
    await pg.evaluate("navigator.serviceWorker.ready.then(function(){window.__rdy=1})"); await pg.wait_for_timeout(500)
    old=await pg.evaluate("caches.keys().then(function(k){return k.join(',')})")
    # publication d'une nouvelle version
    sw=open(os.path.join(TMP,'sw.js'),encoding='utf-8').read(); import re
    open(os.path.join(TMP,'sw.js'),'w',encoding='utf-8').write(re.sub(r"candidax-v\d+","candidax-v999",sw,1))
    await pg.evaluate("navigator.serviceWorker.getRegistration().then(function(r){return r.update()})"); await pg.wait_for_timeout(2500)
    check('mise à jour détectée : bandeau affiché', await pg.locator('#cdxUpd').count(),1)
    check('texte « nouvelle version »', 'nouvelle version' in (await pg.locator('#cdxUpd').inner_text()).lower(),True)
    check('liste des nouveautés chargée', await pg.locator('#cdxUpd li').count()>=1,True)
    check('la page n\'a PAS rechargé toute seule', await pg.evaluate("performance.getEntriesByType('navigation').length")>=1 and await pg.evaluate("!window.__reloaded"),True)
    await pg.evaluate("window.__marker='avant'")
    await pg.click('#cdxUpdLater'); check('« Plus tard » ferme le bandeau', await pg.locator('#cdxUpd').count(),0)
    await pg.reload(); await pg.wait_for_timeout(2500)
    check('au prochain chargement le bandeau revient', await pg.locator('#cdxUpd').count(),1)
    await pg.evaluate("window.__marker='avant'")
    async with pg.expect_navigation(timeout=15000): await pg.click('#cdxUpdGo')
    await pg.wait_for_timeout(2000)
    check('« Mettre à jour » : la page a rechargé', await pg.evaluate("window.__marker||null"),None)
    keys=await pg.evaluate("caches.keys().then(function(k){return k.join(',')})")
    check('nouvelle version active (ancien cache supprimé)', ('candidax-v999' in keys) and (old not in keys.replace('candidax-v999','')),True)
    check('plus de bandeau après la mise à jour', await pg.locator('#cdxUpd').count(),0)
    check('aucune erreur JS', errs,[])
    await b.close()
  print('\nECHECS :',fails); sys.exit(1 if fails else 0)
asyncio.run(main())
