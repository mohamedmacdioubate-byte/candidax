import asyncio
from playwright.async_api import async_playwright
STUB="""window.__c=[];window.__alert=null;window.alert=function(m){window.__alert=m};
var okp=function(d){return Promise.resolve(d)};
window.sb={auth:{getSession:function(){return okp({data:{session:null}})},signOut:function(){return okp({})},
 resetPasswordForEmail:function(e,o){window.__c.push(['reset',e,o.redirectTo]);return okp({error:null})},
 signInWithPassword:function(a){window.__c.push(['signin',a.email,a.password]);return okp(a.password==='Ancien123'?{data:{user:{id:'u'}},error:null}:{error:{message:'bad'}})},
 updateUser:function(a){window.__c.push(['update',a.password]);return okp({error:null})}},
 from:function(){var q={select:function(){return q},eq:function(){return q},order:function(){return q},limit:function(){return q},single:function(){return okp({data:null,error:{}})},then:function(r){return okp({data:[],error:null}).then(r)}};return q},rpc:function(){return okp({data:null,error:null})}};0;"""
async def main():
  async with async_playwright() as p:
    b=await p.chromium.launch();c=await b.new_context(viewport={'width':1200,'height':900},service_workers='block');pg=await c.new_page();errs=[]
    pg.on('pageerror',lambda e:errs.append(str(e)[:150]))
    await pg.route('**/*',lambda r: r.abort() if any(k in r.request.url for k in ['supabase','googleapis','cdnjs','jsdelivr']) else r.continue_())
    await pg.goto('file:///home/claude/candidax/app.html');await pg.wait_for_timeout(500);await pg.evaluate(STUB)
    await pg.evaluate("document.querySelectorAll('#authFormStep').forEach(function(e){e.classList.remove('hidden')});setAuthMode('login')")
    print('lien login visible:',await pg.evaluate("document.getElementById('forgotLine').style.display!=='none'"))
    await pg.evaluate("setAuthMode('signup')");print('cache en inscription:',await pg.evaluate("document.getElementById('forgotLine').style.display==='none'"))
    await pg.evaluate("setAuthMode('login')")
    await pg.evaluate("cdxForgot()");print('sans email:',await pg.evaluate("document.getElementById('authErr').textContent"))
    await pg.evaluate("document.getElementById('emailIn').value='A@x.com'");await pg.evaluate("cdxForgot()");await pg.wait_for_timeout(300)
    print('reset:',await pg.evaluate("window.__c"),'|',await pg.evaluate("document.getElementById('authErr').textContent.slice(0,40)"))
    await pg.evaluate("cdxShowRecovery()")
    await pg.fill('#rcP1','court');await pg.fill('#rcP2','court');await pg.click('#rcOk');print('faible:',await pg.evaluate("document.getElementById('rcErr').textContent.slice(0,30)"))
    await pg.fill('#rcP1','Nouveau123');await pg.fill('#rcP2','Autre1234');await pg.click('#rcOk');print('different:',await pg.evaluate("document.getElementById('rcErr').textContent"))
    await pg.fill('#rcP2','Nouveau123');await pg.click('#rcOk');await pg.wait_for_timeout(300)
    print('modal fermee:',await pg.evaluate("!document.getElementById('pwdRecovery')"),'|',await pg.evaluate("window.__alert"),'| update:',await pg.evaluate("window.__c.filter(function(x){return x[0]==='update'})"))
    await pg.evaluate("window.__c=[];loginAs({name:'C',email:'c@x.com',role:'candidat'})");await pg.wait_for_timeout(700)
    await pg.evaluate("document.getElementById('snSettings')?document.getElementById('snSettings').click():(typeof candView==='function'&&candView('settings'))");await pg.wait_for_timeout(500)
    print('panneau:',await pg.evaluate("!!document.getElementById('pwSave')"))
    await pg.fill('#pwOld','Mauvais1');await pg.fill('#pwNew','Nouveau123');await pg.fill('#pwNew2','Nouveau123');await pg.click('#pwSave');await pg.wait_for_timeout(300)
    print('ancien faux:',await pg.evaluate("document.getElementById('pwMsg').textContent"),'| update:',await pg.evaluate("window.__c.some(function(x){return x[0]==='update'})"))
    await pg.fill('#pwOld','Ancien123');await pg.fill('#pwNew','Ancien123');await pg.fill('#pwNew2','Ancien123');await pg.click('#pwSave');print('identique:',await pg.evaluate("document.getElementById('pwMsg').textContent"))
    await pg.fill('#pwNew','Nouveau123');await pg.fill('#pwNew2','Nouveau123');await pg.click('#pwSave');await pg.wait_for_timeout(400)
    print('ok:',await pg.evaluate("document.getElementById('pwMsg').textContent"),'| champs vides:',await pg.evaluate("document.getElementById('pwOld').value===''"),'| update:',await pg.evaluate("window.__c.filter(function(x){return x[0]==='update'})"))
    print('erreurs js:',errs)
    await b.close()
asyncio.run(main())
