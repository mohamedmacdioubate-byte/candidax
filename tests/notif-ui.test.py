import asyncio
from playwright.async_api import async_playwright
def stub(owner): return """window.__c=[];var okp=function(d){return Promise.resolve(d)};
window.sb={auth:{getSession:function(){return okp({data:{session:null}})},signOut:function(){return okp({})}},
 from:function(){var q={select:function(){return q},eq:function(){return q},order:function(){return q},limit:function(){return q},single:function(){return okp({data:null,error:{}})},then:function(r){return okp({data:[],error:null}).then(r)}};return q},
 rpc:function(n,a){window.__c.push([n,a]);if(n==='get_notif_prefs')return okp({data:{new_applications:true,last_sent_at:'2026-11-17T07:00:00Z',is_owner:%s},error:null});return okp({data:null,error:null})}};0;""" % owner
async def run(owner):
  async with async_playwright() as p:
    b=await p.chromium.launch();c=await b.new_context(viewport={'width':1200,'height':900},service_workers='block');pg=await c.new_page();errs=[]
    pg.on('pageerror',lambda e:errs.append(str(e)[:150]))
    await pg.route('**/*',lambda r: r.abort() if any(k in r.request.url for k in ['supabase','googleapis','cdnjs','jsdelivr']) else r.continue_())
    await pg.goto('file:///home/claude/candidax/app.html');await pg.wait_for_timeout(500);await pg.evaluate(stub(owner))
    await pg.evaluate("isActive=function(){return true};loginAs({name:'E',email:'e@x.com',role:'entreprise',orgId:'e@x.com'})");await pg.wait_for_timeout(800)
    await pg.evaluate("entView('settings')");await pg.wait_for_timeout(700)
    print('owner' if owner=='true' else 'membre','| coche:',await pg.evaluate("document.getElementById('nfNew')&&document.getElementById('nfNew').checked"),'| desactive:',await pg.evaluate("document.getElementById('nfNew')&&document.getElementById('nfNew').disabled"))
    if owner=='true':
      await pg.click('#nfNew');await pg.wait_for_timeout(300)
      print('rpc:',await pg.evaluate("window.__c.filter(function(x){return x[0]==='set_notif_prefs'})"),'|',await pg.evaluate("document.getElementById('nfMsg').textContent"))
    await pg.evaluate("loginAs({name:'C',email:'c@x.com',role:'candidat'})");await pg.wait_for_timeout(600)
    await pg.evaluate("candView('settings')");await pg.wait_for_timeout(500)
    print('candidat sans panneau:',await pg.evaluate("!document.getElementById('nfBody')"),'| erreurs:',errs)
    await b.close()
async def main():
  await run('true');await run('false')
asyncio.run(main())
