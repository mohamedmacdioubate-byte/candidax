# Pays puis villes (script 31) — faux Supabase.
import asyncio, http.server, threading, os, functools
from playwright.async_api import async_playwright
ROOT=os.path.join(os.path.dirname(os.path.abspath(__file__)),'..')
class H(http.server.SimpleHTTPRequestHandler):
    def log_message(self,*a): pass
srv=http.server.ThreadingHTTPServer(('127.0.0.1',0),functools.partial(H,directory=ROOT)); PORT=srv.server_address[1]
threading.Thread(target=srv.serve_forever,daemon=True).start()
STUB="""
window.__R=[];var ok=function(d){return Promise.resolve(d)};
var C=[{code:'GN',name:'Guinée',lang:'fr'},{code:'TG',name:'Togo',lang:'fr'}];var V={'Guinée':['Conakry','Kankan'],'Togo':['Lomé<b>']};
window.sb={auth:{getSession:function(){return ok({data:{session:null}})},signUp:function(a){window.__R.push(['signUp',a]);return ok({data:{},error:{message:'stop'}})}},
 from:function(){var q={select:function(){return q},eq:function(){return q},order:function(){return q},limit:function(){return q},then:function(r){return ok({data:[],error:null}).then(r)}};return q},
 rpc:function(n,a){window.__R.push([n,a]);var D=null;if(n==='geo_countries')D=C;else if(n==='geo_cities')D=V[a.p_country]||[];else if(n==='founder_geo_list')D=[{code:'GN',name:'Guinée',lang:'fr',active:true,cities:[{id:1,name:'Conakry',active:true}]}];else if(n==='my_notifications')D=[];return ok({data:D,error:null})}};
window.cdxSbOk=function(){return true};0;
"""
async def main():
  fails=0
  def check(l,g,w):
    nonlocal fails; k=(g==w); fails+=0 if k else 1; print(('PASS' if k else 'FAIL').ljust(5),l.ljust(66),g,'' if k else '(attendu %s)'%w)
  async with async_playwright() as p:
    b=await p.chromium.launch(); errs=[]
    c=await b.new_context(viewport={'width':1200,'height':900},service_workers='block'); pg=await c.new_page()
    pg.on('pageerror',lambda e:errs.append(str(e)[:150]))
    await pg.route('**/*',lambda r: r.abort() if any(k in r.request.url for k in ['supabase','googleapis','cdnjs','jsdelivr']) else r.continue_())
    await pg.goto('http://127.0.0.1:%d/app.html'%PORT); await pg.wait_for_timeout(600); await pg.evaluate(STUB)
    await pg.evaluate("document.getElementById('locFields').classList.remove('hidden');document.getElementById('pageAuth').classList.remove('hidden');['authFormStep','authRoleStep'].forEach(function(i){var e=document.getElementById(i);if(e)e.classList.remove('hidden')});document.getElementById('authRoleStep').classList.add('hidden')")
    await pg.evaluate("cdxGeoInit()"); await pg.wait_for_timeout(400)
    await pg.evaluate("document.getElementById('countryIn').dispatchEvent(new Event('change'))"); await pg.wait_for_timeout(300)
    check('ville désactivée tant que le pays est vide',await pg.evaluate("document.getElementById('cityIn').disabled"),True)
    # recharger la liste des pays depuis la base
    await pg.evaluate("document.getElementById('cityIn').dataset.geo=''; document.getElementById('geoReset')&&document.getElementById('geoReset').remove()")
    await pg.select_option('#countryIn','Guinée'); await pg.wait_for_timeout(500)
    check('villes demandées pour le pays choisi',await pg.evaluate("JSON.stringify(window.__R.filter(function(r){return r[0]==='geo_cities'}).map(function(r){return r[1].p_country}))"),'["Guinée"]')
    check('ville activée, liste de suggestions = villes du pays',await pg.evaluate("!document.getElementById('cityIn').disabled+'/'+Array.from(document.querySelectorAll('#cityList option')).map(function(o){return o.value}).join()"),'true/Conakry,Kankan')
    await pg.evaluate("authMode='signup';cityIn.value='Paris';emailIn.value='a@x.com';passIn.value='Abcdefg1';nameIn.value='A'")
    await pg.evaluate("handleAuth()"); await pg.wait_for_timeout(300)
    check('ville hors pays : refus avant envoi',await pg.evaluate("document.getElementById('authErr').textContent+'|'+window.__R.some(function(r){return r[0]==='signUp'})"),'Choisissez une ville de la liste proposée pour ce pays.|false')
    await pg.select_option('#countryIn','Togo'); await pg.wait_for_timeout(500)
    check('changer de pays : ville vidée et liste remplacée (échappée)',await pg.evaluate("document.getElementById('cityIn').value+'/'+document.querySelector('#cityList option').value"),'/Lomé<b>')
    await pg.click('#geoReset')
    check('réinitialiser : pays et ville vides, ville désactivée',await pg.evaluate("[countryIn.value,cityIn.value,cityIn.disabled].join()"),',,true')
    # fondateur
    await pg.evaluate("currentUser={role:'fondateur',email:'f@x.com',name:'F'};document.getElementById('pageApp').classList.remove('hidden');renderFndLayout()"); await pg.wait_for_timeout(1500)
    check('menu Founder : Pays & villes',await pg.evaluate("!!document.getElementById('snFGeo')"),True)
    await pg.evaluate("fndView('geo')"); await pg.wait_for_timeout(600)
    check('page Founder : pays et villes affichés',await pg.evaluate("var t=document.getElementById('mainContent').innerText;t.includes('Guinée')&&t.includes('Conakry')"),True)
    await pg.evaluate("window.__R=[]"); await pg.fill('[data-gnew=GN]','Pita'); await pg.click('[data-gadd=GN]'); await pg.wait_for_timeout(400)
    check('ajout de ville envoyé au serveur',await pg.evaluate("JSON.stringify(window.__R.filter(function(r){return r[0]==='founder_geo_city_save'}).map(function(r){return [r[1].p_country,r[1].p_name]}))"),'[["GN","Pita"]]')
    check('aucune erreur JavaScript',errs,[])
    await b.close()
  print('ECHECS:',fails); raise SystemExit(1 if fails else 0)
asyncio.run(main())
