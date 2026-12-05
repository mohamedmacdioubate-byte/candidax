# Logo 3D + lumière orbitale (souris/tactile), nom animé, défilement vers les erreurs, police Sora.
import asyncio, http.server, threading, os, functools, sys
from playwright.async_api import async_playwright
ROOT=os.path.join(os.path.dirname(os.path.abspath(__file__)),'..')
class H(http.server.SimpleHTTPRequestHandler):
    def log_message(self,*a): pass
srv=http.server.ThreadingHTTPServer(('127.0.0.1',0),functools.partial(H,directory=ROOT)); PORT=srv.server_address[1]
threading.Thread(target=srv.serve_forever,daemon=True).start()
async def main():
  fails=0
  def check(l,g,w):
    nonlocal fails; k=(g==w); fails+=0 if k else 1; print(('PASS' if k else 'FAIL').ljust(5),l.ljust(62),g,'' if k else '(attendu %s)'%w)
  async with async_playwright() as p:
    b=await p.chromium.launch(); errs=[]
    route=lambda r: r.abort() if any(k in r.request.url for k in ['supabase','googleapis','cdnjs','jsdelivr']) else r.continue_()
    # --- souris sur la landing
    c=await b.new_context(viewport={'width':1280,'height':780},service_workers='block'); pg=await c.new_page(); pg.on('pageerror',lambda e:errs.append(str(e)[:100])); await pg.route('**/*',route)
    await pg.goto('http://127.0.0.1:%d/index.html'%PORT); await pg.wait_for_timeout(500)
    check('police Sora appliquée', 'Sora' in await pg.evaluate("getComputedStyle(document.body).fontFamily"),True)
    box=await pg.locator('.logo-sq').first.bounding_box(); await pg.mouse.move(box['x']+box['width']/2+8,box['y']+box['height']/2-6); await pg.wait_for_timeout(200)
    check('survol : lumière orbitale active', await pg.evaluate("document.querySelector('.logo-sq').classList.contains('orbit')"),True)
    check('survol : inclinaison 3D', 'perspective' in await pg.evaluate("document.querySelector('.logo-sq').style.transform"),True)
    check('survol : anneau de lumière visible', await pg.evaluate("getComputedStyle(document.querySelector('.logo-sq'),'::after').opacity"),'1')
    await pg.mouse.move(5,400); await pg.wait_for_timeout(200)
    check('sortie : lumière arrêtée', await pg.evaluate("document.querySelector('.logo-sq').classList.contains('orbit')"),False)
    check('nom du logo animé (dégradé)', await pg.evaluate("getComputedStyle(document.querySelector('.logo-name')).animationName"),'cdxShine')
    await c.close()
    # --- tactile
    c=await b.new_context(viewport={'width':390,'height':844},has_touch=True,is_mobile=True,service_workers='block'); pg=await c.new_page(); pg.on('pageerror',lambda e:errs.append(str(e)[:100])); await pg.route('**/*',route)
    await pg.goto('http://127.0.0.1:%d/index.html'%PORT); await pg.wait_for_timeout(500)
    await pg.locator('.logo-sq').first.tap(); await pg.wait_for_timeout(300)
    check('toucher : lumière lancée (2 tours)', await pg.evaluate("document.querySelector('.logo-sq').classList.contains('spin2')"),True)
    check('toucher : animation de 2 tours (720°)', await pg.evaluate("getComputedStyle(document.querySelector('.logo-sq'),'::after').animationName"),'cdxOrbit2')
    await pg.wait_for_timeout(3000)
    check('toucher : la lumière disparaît à la fin', await pg.evaluate("document.querySelector('.logo-sq').classList.contains('spin2')"),False)
    check('pas de défilement horizontal (mobile)', await pg.evaluate("document.documentElement.scrollWidth<=innerWidth+1"),True)
    await c.close()
    # --- défilement vers l'erreur (page de connexion)
    c=await b.new_context(viewport={'width':390,'height':500},service_workers='block'); pg=await c.new_page(); pg.on('pageerror',lambda e:errs.append(str(e)[:100])); await pg.route('**/*',route)
    await pg.goto('http://127.0.0.1:%d/app.html'%PORT); await pg.wait_for_timeout(500)
    await pg.evaluate("""document.body.insertAdjacentHTML('beforeend','<div id="tall" style="height:1800px"></div><div id="zErr" class="err-msg" style="display:none">Mot de passe incorrect</div><div style="height:1500px"></div>');""")
    await pg.evaluate("window.scrollTo(0,0)"); await pg.wait_for_timeout(100)
    await pg.evaluate("document.getElementById('zErr').style.display='block'"); await pg.wait_for_timeout(1200)
    y=await pg.evaluate("Math.round(document.getElementById('zErr').getBoundingClientRect().top)")
    check('erreur : la page défile jusqu\'au message', 0<=y<=500,True)
    await pg.evaluate("window.scrollTo(0,0)"); await pg.evaluate("document.getElementById('zErr').textContent='Autre erreur'"); await pg.wait_for_timeout(1200)
    y=await pg.evaluate("Math.round(document.getElementById('zErr').getBoundingClientRect().top)")
    check('nouvelle erreur : défilement à nouveau', 0<=y<=500,True)
    check('aucune erreur JS', errs,[])
    await c.close(); await b.close()
  print('\nECHECS :',fails); sys.exit(1 if fails else 0)
asyncio.run(main())
