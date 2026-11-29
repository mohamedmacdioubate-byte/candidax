import asyncio, json
from playwright.async_api import async_playwright
def prov(id,label,role,pri,**k):
    d=dict(id=id,label=label,role=role,priority=pri,model='m-'+id,base_url='',mode='free',daily_limit=200,monthly_limit=5000,minute_limit=10,caps={'day':200,'month':5000,'minute':10},has_key=True,key_source='db',key_last4='ab12',blocked_until=None,blocked_reason='',paid_authorized_at=None,today={'requests':50,'errors':1,'tokens_in':100,'tokens_out':200,'last_error':'<img src=x onerror=window.__xss=1>'},month_requests=300,status='ok',status_detail='')
    d.update(k);return d
ST={'secretConfigured':False,'providers':[prov('gemini','Google Gemini','primary',1),prov('groq','Groq','secondary',2,status='blocked',blocked_until='2030-01-01T00:00:00Z',blocked_reason='Quota <b>x</b>'),prov('mistral','Mistral','fallback',3,has_key=False,key_source='none',status='no_key',status_detail='clé manquante'),prov('openrouter','OpenRouter','fallback',4),prov('ollama','Ollama','off',5,status='off')],
 'usage':[{'day':'2026-11-17','provider':'gemini','requests':50,'errors':1,'tokens_in':100,'tokens_out':200}],'byFeature':[{'feature':'<img src=x onerror=window.__xss=3>','provider':'gemini','requests':4,'tokens_in':10,'tokens_out':20}],'events':[{'at':'2026-11-17T10:00:00Z','provider':'groq','kind':'error','message':'<script>window.__xss=2</script>'}]}
STUB="window.__calls=[];window.__prompt=null;window.prompt=function(){return window.__prompt};window.confirm=function(){return true};window.fetch=function(u,o){var b=JSON.parse(o.body);window.__calls.push(b);var r=b.action==='test'?{ok:true,ms:12,text:'ok'}:"+json.dumps(ST)+";return Promise.resolve({ok:true,status:200,json:function(){return Promise.resolve(r)}})};0;"
async def main():
  async with async_playwright() as p:
    b=await p.chromium.launch();c=await b.new_context(viewport={'width':1300,'height':900},service_workers='block');pg=await c.new_page();errs=[]
    pg.on('pageerror',lambda e:errs.append(str(e)[:150]))
    await pg.route('**/*',lambda r: r.abort() if any(k in r.request.url for k in ['supabase','googleapis','cdnjs','jsdelivr']) else r.continue_())
    await pg.goto('file:///home/claude/candidax/app.html');await pg.wait_for_timeout(500)
    await pg.evaluate("window.sb={auth:{getSession:function(){return Promise.resolve({data:{session:{access_token:'t'}}})},signOut:function(){},refreshSession:function(){return Promise.resolve({})}},from:function(){var q={select:function(){return q},eq:function(){return q},order:function(){return q},limit:function(){return q},then:function(r){return Promise.resolve({data:[],error:null}).then(r)}};return q},rpc:function(){return Promise.resolve({data:null,error:null})}};0")
    await pg.evaluate(STUB)
    await pg.evaluate("loginAs({name:'F',email:'f@f.com',role:'fondateur'})");await pg.wait_for_timeout(900)
    print('nav:',await pg.evaluate("!!document.getElementById('snFHub')"))
    await pg.evaluate("document.getElementById('snFHub').click()");await pg.wait_for_timeout(800)
    t=await pg.evaluate("document.getElementById('mainContent').innerText")
    print('cartes:',[k in t for k in ['Google Gemini','Groq','Mistral','OpenRouter','Ollama','AI_HUB_SECRET','Bloqué','Clé manquante','Consommation','Erreurs et','par fonctionnalité']])
    print('xss:',await pg.evaluate("window.__xss||0"),'| html injecte:',await pg.evaluate("!!document.querySelector('#mainContent b')&&document.getElementById('mainContent').innerHTML.includes('<b>x</b>')"))
    print('cle jamais affichee (value vide):',await pg.evaluate("document.getElementById('hk_gemini').value===''"))
    # sauvegarde avec nouvelle clé
    await pg.fill('#hk_gemini','AIzaSECRET123');await pg.click('[data-hub="save:gemini"]');await pg.wait_for_timeout(500)
    sv=await pg.evaluate("window.__calls.filter(function(c){return c.action==='save'})[0]");print('save:',json.dumps(sv))
    print('cle apres rafraichissement:',await pg.evaluate("document.getElementById('hk_gemini').value===''&&!document.getElementById('mainContent').innerText.includes('AIzaSECRET')"))
    # mode payant : annulation puis confirmation
    await pg.select_option('#hmode_openrouter','paid_ok');await pg.click('[data-hub="save:openrouter"]');await pg.wait_for_timeout(400)
    print('payant sans confirmation envoye:',await pg.evaluate("window.__calls.filter(function(c){return c.patch&&c.patch.mode==='paid_ok'}).length"),'(attendu 0)')
    await pg.evaluate("window.__prompt='JE CONFIRME'");await pg.click('[data-hub="save:openrouter"]');await pg.wait_for_timeout(400)
    print('payant avec confirmation:',await pg.evaluate("window.__calls.filter(function(c){return c.patch&&c.patch.mode==='paid_ok'}).map(function(c){return c.confirm})"))
    await pg.click('[data-hub="primary:groq"]');await pg.wait_for_timeout(300);await pg.click('[data-hub="unblock:groq"]');await pg.wait_for_timeout(300);await pg.click('[data-hub="test:gemini"]');await pg.wait_for_timeout(1200)
    print('actions:',await pg.evaluate("window.__calls.map(function(c){return c.action})"))
    print('xss final:',await pg.evaluate("window.__xss||0"),'| erreurs js:',errs)
    await pg.screenshot(path='/tmp/hub.png',full_page=True)
    await b.close()
asyncio.run(main())
