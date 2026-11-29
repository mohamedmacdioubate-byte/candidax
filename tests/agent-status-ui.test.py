import asyncio
from playwright.async_api import async_playwright
STUB="""window.__R=[];window.__alerts=[];window.alert=function(m){window.__alerts.push(m)};window.confirm=function(){return true};
window.__ATT=[{application_id:'ap1',score:2,max_score:3,passed:true,late:false,submitted_at:'2026-11-18T10:00:00Z'}];
function mk(t){var f=[];var q={select:function(){return q},eq:function(k,v){f.push([k,v]);return q},order:function(){return q},limit:function(){return q},
 then:function(res,rej){var d=[];
  if(t==='skill_tests')d=[{id:'t1',title:'JS <i>x</i>',pass_percent:60,time_limit_min:10,active:true}];
  if(t==='skill_test_questions')d=[{position:1,question:'2+2 ?',options:['3','4'],correct:1,points:2}];
  if(t==='skill_attempts')d=window.__ATT;
  if(t==='org_activity')d=[{at:'2026-11-18T10:00:00Z',actor_email:'a@a.com',kind:'candidate.stage',text:'Candidature déplacée : nouveau → entretien <img src=x onerror=window.__xss=1>'}];
  return Promise.resolve({data:d,error:null}).then(res,rej)}};return q}
var F=['skillTests','profileComparison','skillDetection','activityLog','offerReport'],feats={};F.forEach(function(k){feats[k]={enabled:true,kind:'boolean'}});
window.sb={auth:{getSession:function(){return Promise.resolve({data:{session:{access_token:'t'}}})},signOut:function(){},refreshSession:function(){return Promise.resolve({})}},
 from:mk,rpc:function(n,a){window.__R.push([n,a]);var D=null,E=null;
  if(n==='my_entitlements')D={plan:'pro',status:'active',features:feats};
  if(n==='my_pending_tests')D=[{application_id:'ap9',title:'Test JS',time_limit_min:5,questions:2,done:false}];
  if(n==='start_skill_test')D={status:'open',title:'Test JS',time_limit_min:5,started_at:new Date().toISOString(),now:new Date().toISOString(),questions:[{question:'2+2 ?',options:['3','4'],points:2},{question:'Capitale ?',options:['Paris','Rome'],points:1}]};
  if(n==='submit_skill_test')D={status:'done',score:2,max:3,passed:true,late:false};
  if(n==='save_skill_test')D='t1';
  if(n==='founder_agent_status'){var now=Date.now();D=[{agent:'billing',label:'Facturation <b>x</b>',expected_hours:26,schedule:'chaque jour à 7 h UTC',last_at:new Date(now-3600000).toISOString(),last_ok:true,last_detail:'',runs:7,fails:0},{agent:'moderation',label:'Modération',expected_hours:26,schedule:'chaque jour',last_at:new Date(now-7200000).toISOString(),last_ok:false,last_detail:'panne <img src=x onerror=window.__xss=7>',runs:7,fails:1},{agent:'webhooks',label:'Webhooks',expected_hours:26,schedule:'chaque jour',last_at:null,last_ok:null,runs:0,fails:0},{agent:'digest',label:'Résumé',expected_hours:26,schedule:'chaque jour à 7 h UTC',last_at:new Date(now-50*3600000).toISOString(),last_ok:true,last_detail:'',runs:3,fails:0}];}
  if(n==='founder_perf')D=[{id:'db',samples:3,uptime:66.7,avg_ms:433,p95_ms:900,last_ms:100},{id:'<img src=x onerror=window.__xss=9>',samples:1,uptime:100,avg_ms:5,p95_ms:5,last_ms:5}];
  if(n==='founder_org_activity')D=[{at:'2026-11-18T10:00:00Z',actor_email:'x',kind:'compare',text:'Comparaison de profils'}];
  return Promise.resolve({data:D,error:E})}};
window.fetch=function(){return Promise.resolve({ok:true,json:function(){return Promise.resolve({})}})};0;"""

async def main():
  async with async_playwright() as p:
    b=await p.chromium.launch();c=await b.new_context(viewport={'width':1300,'height':900},service_workers='block');pg=await c.new_page();errs=[]
    pg.on('pageerror',lambda e:errs.append(str(e)[:150]))
    await pg.route('**/*',lambda r: r.abort() if any(k in r.request.url for k in ['supabase','googleapis','cdnjs','jsdelivr']) else r.continue_())
    await pg.goto('file:///home/claude/candidax/app.html');await pg.wait_for_timeout(500);await pg.evaluate(STUB)
    await pg.evaluate("isActive=function(){return true};var d=new Date(Date.now()-3*86400000).toISOString();offersDB=[{uid:'11111111-1111-4111-8111-111111111111',id:1,title:'Dev <b>x</b>',companyEmail:'a@a.com',orgId:'a@a.com',keywords:[{word:'Python',pts:10},{word:'SQL',pts:5}],candidates:[{name:'Marie',email:'m@x.com',text:'Python SQL Docker',stage:'entretien',submittedAt:d,stageHistory:[{stage:'nouveau',at:d},{stage:'entretien',at:d}],appId:'ap1'},{name:'Paul',email:'p@x.com',text:'Python Java',stage:'nouveau',submittedAt:d,stageHistory:[{stage:'nouveau',at:d}],appId:'ap2'},{name:'Awa',email:'a@x.com',text:'SEO',stage:'refuse',submittedAt:d,stageHistory:[{stage:'nouveau',at:d}],appId:'ap3'}],automationRules:[]}];loginAs({name:'E',email:'a@a.com',role:'entreprise',orgId:'a@a.com'})");await pg.wait_for_timeout(1500)
    await pg.evaluate("openOffer(1)");await pg.wait_for_timeout(1200)
    print('boutons:',await pg.evaluate("!!document.getElementById('cdxRptBtn')&&!!document.getElementById('cdxCmpBtn')"))
    await pg.click('#cdxRptBtn');await pg.wait_for_timeout(800)
    print((await pg.evaluate("document.getElementById('rptBody').innerText.replace(/\\n+/g,' | ')"))[:700])
    print('xss titre:',await pg.evaluate("document.getElementById('rptBody').innerHTML.includes('<b>x</b>')"))
    await pg.click('[data-rpt="close"]')
    await pg.evaluate("var h=hasFeature;hasFeature=function(k){return k==='offerReport'?false:h(k)}");await pg.click('#cdxRptBtn');print('verrou:',await pg.evaluate("window.__alerts.slice(-1)"),'| pas de modal:',await pg.evaluate("!document.getElementById('rptOverlay')"))
    await pg.evaluate("loginAs({name:'F',email:'f@f.com',role:'fondateur'})");await pg.wait_for_timeout(900)
    await pg.evaluate("fndView('agents')");await pg.wait_for_timeout(3500)
    print('statut:',(await pg.evaluate("document.getElementById('agStatus')?document.getElementById('agStatus').innerText.replace(/\\n+/g,' | '):'absent'"))[:900])
    print('xss:',await pg.evaluate("window.__xss||0"),'| html injecte:',await pg.evaluate("document.getElementById('agStatus').innerHTML.includes('<b>x</b>')"))
    print('erreurs js:',errs)
    await b.close()
asyncio.run(main())
