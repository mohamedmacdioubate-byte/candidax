import asyncio, json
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
var F=['skillTests','profileComparison','skillDetection','activityLog'],feats={};F.forEach(function(k){feats[k]={enabled:true,kind:'boolean'}});
window.sb={auth:{getSession:function(){return Promise.resolve({data:{session:{access_token:'t'}}})},signOut:function(){},refreshSession:function(){return Promise.resolve({})}},
 from:mk,rpc:function(n,a){window.__R.push([n,a]);var D=null,E=null;
  if(n==='my_entitlements')D={plan:'pro',status:'active',features:feats};
  if(n==='my_pending_tests')D=[{application_id:'ap9',title:'Test JS',time_limit_min:5,questions:2,done:false}];
  if(n==='start_skill_test')D={status:'open',title:'Test JS',time_limit_min:5,started_at:new Date().toISOString(),now:new Date().toISOString(),questions:[{question:'2+2 ?',options:['3','4'],points:2},{question:'Capitale ?',options:['Paris','Rome'],points:1}]};
  if(n==='submit_skill_test')D={status:'done',score:2,max:3,passed:true,late:false};
  if(n==='save_skill_test')D='t1';
  if(n==='founder_org_activity')D=[{at:'2026-11-18T10:00:00Z',actor_email:'x',kind:'compare',text:'Comparaison de profils'}];
  return Promise.resolve({data:D,error:E})}};
window.fetch=function(){return Promise.resolve({ok:true,json:function(){return Promise.resolve({})}})};0;"""
async def main():
  async with async_playwright() as p:
    b=await p.chromium.launch();c=await b.new_context(viewport={'width':1300,'height':900},service_workers='block');pg=await c.new_page();errs=[]
    pg.on('pageerror',lambda e:errs.append(str(e)[:150]))
    await pg.route('**/*',lambda r: r.abort() if any(k in r.request.url for k in ['supabase','googleapis','cdnjs','jsdelivr']) else r.continue_())
    await pg.goto('file:///home/claude/candidax/app.html');await pg.wait_for_timeout(500);await pg.evaluate(STUB)
    # détection de compétences
    print('skills:',await pg.evaluate("cdxDetectSkills('Développeur Python et JavaScript, SQL, Power BI. Travail en équipe, gestion de projet, C++ et C#. Anglais courant. Javascripts? Java').map(function(s){return s.skill}).join(',')"))
    await pg.evaluate("isActive=function(){return true};var d=new Date().toISOString();offersDB=[{uid:'11111111-1111-4111-8111-111111111111',id:1,title:'Dev',companyEmail:'a@a.com',orgId:'a@a.com',keywords:[{word:'Python',pts:10},{word:'SQL',pts:5}],candidates:[{name:'Marie <b>x</b>',email:'m@x.com',text:'Python SQL Docker Git React Travail en équipe',stage:'nouveau',submittedAt:d,appId:'ap1'},{name:'Paul',email:'p@x.com',text:'Python Java Excel Management',stage:'entretien',submittedAt:d,appId:'ap2',scorecard:{}},{name:'Awa',email:'a@x.com',text:'Marketing digital SEO',stage:'nouveau',submittedAt:d,appId:'ap3'}],automationRules:[]}];loginAs({name:'E',email:'a@a.com',role:'entreprise',orgId:'a@a.com'})");await pg.wait_for_timeout(1500)
    print('nav historique:',await pg.evaluate("!!document.getElementById('snEActivity')"))
    await pg.evaluate("openOffer(1)");await pg.wait_for_timeout(1200)
    print('panneau test:',await pg.evaluate("!!document.getElementById('cdxSkillBox')"),'| bouton comparer:',await pg.evaluate("!!document.getElementById('cdxCmpBtn')"))
    await pg.evaluate("document.querySelector('#cdxSkillBox').closest('details').open=true");await pg.wait_for_timeout(300)
    t=await pg.evaluate("document.getElementById('cdxSkillBox').innerText.replace(/\\n+/g,' | ')");print('editeur:',t[:330])
    print('verrouille (resultats existent):',await pg.evaluate("document.getElementById('skT').disabled"),'| xss:',await pg.evaluate("window.__xss||0"))
    # test éditable : retirer les résultats
    await pg.evaluate("window.__ATT=[]");await pg.evaluate("openOffer(1)");await pg.wait_for_timeout(1000)
    await pg.evaluate("document.querySelector('#cdxSkillBox').closest('details').open=true")
    await pg.click('[data-sk="addq"]');await pg.fill('.skQ[data-i="1"]','Capitale ?');await pg.fill('.skO[data-i="1"]','Paris\nRome\nOslo');await pg.fill('.skC[data-i="1"]','1')
    await pg.click('[data-sk="save"]');await pg.wait_for_timeout(600)
    sv=await pg.evaluate("window.__R.filter(function(r){return r[0]==='save_skill_test'})[0]");print('save:',json.dumps(sv)[:420])
    await pg.fill('.skO[data-i="0"]','seule');await pg.click('[data-sk="save"]');print('invalide bloque:',await pg.evaluate("document.getElementById('skMsg').textContent.slice(0,40)"))
    # comparaison
    await pg.click('#cdxCmpBtn');await pg.wait_for_timeout(300)
    await pg.click('[data-cmp="go"]');print('min 2:',await pg.evaluate("document.getElementById('cmpOut').innerText"))
    cks=await pg.query_selector_all('.cmpCk');await cks[0].check();await cks[1].check();await pg.click('[data-cmp="go"]');await pg.wait_for_timeout(300)
    print('comparaison:',(await pg.evaluate("document.getElementById('cmpOut').innerText.replace(/\\n+/g,' | ')"))[:520])
    print('xss nom:',await pg.evaluate("document.getElementById('cmpOut').innerHTML.includes('<b>x</b>')"))
    await pg.click('[data-cmp="close"]')
    # anonyme
    await pg.evaluate("offersDB[0].anonymousMode=true;offersDB[0].candidates.forEach(function(c){c.revealed=false})");await pg.click('#cdxCmpBtn');print('anonyme:',await pg.evaluate("document.getElementById('cmpPick').innerText.replace(/\\n/g,'|')"));await pg.click('[data-cmp="close"]')
    # historique
    await pg.evaluate("entView('activity')");await pg.wait_for_timeout(600)
    print('historique:',(await pg.evaluate("document.getElementById('actBox').innerText.replace(/\\n+/g,' | ')"))[:140],'| xss:',await pg.evaluate("window.__xss||0"))
    # journalisation : changement d'étape
    await pg.evaluate("window.__R=[];openOffer(1);draggedCandIdx=0;dropCandidate({preventDefault:function(){}},'entretien')");await pg.wait_for_timeout(500)
    print('log stage:',await pg.evaluate("window.__R.filter(function(r){return r[0]==='log_activity'}).map(function(r){return r[1].p_kind+':'+r[1].p_text})"))
    # verrou forfait
    await pg.evaluate("hasFeature=function(k){return false};entView('activity')");await pg.wait_for_timeout(300);print('verrou historique:',await pg.evaluate("document.getElementById('mainContent').innerText.includes('pas incluse')"))
    # fondateur
    await pg.evaluate("hasFeature=function(){return true};loginAs({name:'F',email:'f@f.com',role:'fondateur'})");await pg.wait_for_timeout(900)
    await pg.evaluate("fndView('ents')");await pg.wait_for_timeout(600);print('fondateur panneau:',await pg.evaluate("!!document.getElementById('fndActBox')"))
    await pg.fill('#fndActOrg','b@x.com');await pg.click('#fndActGo');await pg.wait_for_timeout(400);print('fondateur activité:',await pg.evaluate("document.getElementById('fndActOut').innerText"))
    # candidat
    await pg.evaluate("loginAs({name:'C',email:'c@x.com',role:'candidat'})");await pg.wait_for_timeout(700)
    await pg.evaluate("candView('applications')");await pg.wait_for_timeout(700)
    print('candidat test visible:',await pg.evaluate("!!document.querySelector('[data-skt]')"))
    await pg.click('[data-skt]');await pg.wait_for_timeout(400)
    print('modal:',await pg.evaluate("document.getElementById('skTakeOverlay').innerText.replace(/\\n+/g,' | ').slice(0,150)"),'| chrono:',await pg.evaluate("document.getElementById('skClock').textContent"))
    print('reponses exposees ?',await pg.evaluate("document.getElementById('skTakeOverlay').innerHTML.indexOf('correct')>=0"))
    await pg.click('[data-skt-submit]');print('incomplet:',await pg.evaluate("document.getElementById('skErr').textContent"))
    await pg.click('input[name="skq0"][value="1"]');await pg.click('input[name="skq1"][value="0"]');await pg.click('[data-skt-submit]');await pg.wait_for_timeout(500)
    print('soumis:',await pg.evaluate("window.__R.filter(function(r){return r[0]==='submit_skill_test'}).map(function(r){return JSON.stringify(r[1])})"),'|',await pg.evaluate("window.__alerts.slice(-1)"),'| modal fermee:',await pg.evaluate("!document.getElementById('skTakeOverlay')"))
    print('erreurs js:',errs)
    await b.close()
asyncio.run(main())
