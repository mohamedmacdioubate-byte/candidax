# Paiement manuel Orange Money : écrans entreprise et fondateur — faux Supabase, serveur HTTP local.
import asyncio, http.server, threading, os, functools, json
from playwright.async_api import async_playwright
ROOT=os.path.join(os.path.dirname(os.path.abspath(__file__)),'..')
class H(http.server.SimpleHTTPRequestHandler):
    def log_message(self,*a): pass
    def do_GET(self):
        if self.path.split('?')[0] in ('/founder',): self.path='/app.html'
        return super().do_GET()
srv=http.server.ThreadingHTTPServer(('127.0.0.1',0),functools.partial(H,directory=ROOT)); PORT=srv.server_address[1]
threading.Thread(target=srv.serve_forever,daemon=True).start()
STUB="""
window.__R=[];window.__up=[];window.__fail={};window.__copied=null;
window.__M={stripe:{enabled:true},paypal:{enabled:true},orange_money_manual:{enabled:true,number:'+224 622 00 00 00',beneficiary:'Candidax SARL',instructions:'Envoyez via *144#<img src=x onerror=window.__xss=1>',currency:'GNF',rate:10000,delay:'24 h'}};
window.__LIST=[{id:'p1',kind:'new',plan:'pro',status:'under_review',amount_eur:150,rate:10000,amount_expected_gnf:1500000,amount_declared_gnf:1500000,reference:'OM123456',info_request:'Envoyez la capture complète',created_at:'2026-11-01T10:00:00Z'},
 {id:'p2',kind:'new',plan:'pro',status:'activated',amount_eur:150,rate:10000,amount_expected_gnf:1500000,reference:'OM1',starts_at:'2026-10-01T00:00:00Z',expires_at:'2026-10-31T00:00:00Z',created_at:'2026-10-01T10:00:00Z'},
 {id:'p3',kind:'new',plan:'starter',status:'awaiting_payment',amount_eur:50,rate:10000,amount_expected_gnf:500000,created_at:'2026-11-02T10:00:00Z'}];
window.__FL=[{id:'f1',org:'acme@x.com',company_name:'Acme<b>',kind:'new',plan:'pro',status:'declared',amount_eur:150,rate:10000,amount_expected_gnf:1500000,amount_declared_gnf:1400000,amount_mismatch:true,dup_reference:true,reference:'OM9',proof_path:'f1/a.png',declared_at:'2026-11-03T10:00:00Z',created_at:'2026-11-03T09:00:00Z'}];
var ok=function(d){return Promise.resolve(d)};
window.sb={auth:{getSession:function(){return ok({data:{session:null}})}},
 storage:{from:function(b){return {upload:function(p,f,o){window.__up.push([b,p,f.type]);return ok({error:null})},createSignedUrl:function(p){window.__R.push(['sign',p]);return ok({data:{signedUrl:'https://x.supabase.co/signed/'+p}})}}}},
 from:function(){var q={select:function(){return q},eq:function(){return q},order:function(){return q},limit:function(){return q},single:function(){return ok({data:null})},then:function(r){return ok({data:[],error:null}).then(r)}};return q},
 rpc:function(n,a){window.__R.push([n,a]);var D=null,E=null;
  if(window.__fail[n]) return ok({data:null,error:{message:window.__fail[n]}});
  if(n==='payment_methods_public')D=window.__M;
  else if(n==='my_manual_payments')D=window.__LIST;
  else if(n==='get_catalog')D={plans:[{id:'starter',name:'Starter',price:50,active:true,quote_only:false},{id:'pro',name:'Pro',price:150,active:true,quote_only:false},{id:'premium',name:'Premium',price:null,active:true,quote_only:true}]};
  else if(n==='payment_request')D={id:'p9',kind:a.p_kind,plan:a.p_plan,period_days:30,amount_eur:150,rate:10000,amount_expected_gnf:1500000,status:'awaiting_payment'};
  else if(n==='founder_payment_methods')D=[{id:'orange_money_manual',enabled:true,config:window.__M.orange_money_manual},{id:'stripe',enabled:true,config:{}},{id:'paypal',enabled:true,config:{}},{id:'orange_money_api',enabled:false,config:{}}];
  else if(n==='founder_payments_summary')D={pending:1,confirmed_count:3,confirmed_gnf:4500000,month_gnf:1500000,by_status:{declared:1}};
  else if(n==='founder_payments_list')D=window.__FL;
  else if(n==='founder_payment_events')D=[{at:'2026-11-03T10:00:00Z',role:'entreprise',action:'declared',to:'declared',note:'OM9'}];
  else if(n==='my_notifications')D=[];
  else D={};
  return ok({data:D,error:null})}};
window.cdxSbOk=function(){return true};
Object.defineProperty(navigator,'clipboard',{value:{writeText:function(t){window.__copied=t;return Promise.resolve()}},configurable:true});
window.confirm=function(){return true};window.alert=function(m){window.__alert=m};0;
"""
async def main():
  fails=0
  def check(label,got,want):
    nonlocal fails; okk=(got==want); fails+=0 if okk else 1; print(('PASS' if okk else 'FAIL').ljust(5),label.ljust(72),got,'' if okk else '(attendu %s)'%want)
  async with async_playwright() as p:
    b=await p.chromium.launch(); errs=[]
    async def page(path):
      c=await b.new_context(viewport={'width':1200,'height':1000},service_workers='block'); pg=await c.new_page()
      pg.on('pageerror',lambda e:errs.append(str(e)[:160]))
      await pg.route('**/*',lambda r: r.abort() if any(k in r.request.url for k in ['supabase','googleapis','cdnjs','jsdelivr']) else r.continue_())
      await pg.goto('http://127.0.0.1:%d%s'%(PORT,path)); await pg.wait_for_timeout(600); await pg.evaluate(STUB); return pg
    # ------------ ENTREPRISE ------------
    pg=await page('/app.html')
    await pg.evaluate("currentUser={role:'entreprise',email:'e@x.com',name:'Ent',company:'Ent SARL'};document.getElementById('pageApp').classList.remove('hidden');renderAbos()"); await pg.wait_for_timeout(1000)
    check('panneau Orange Money affiché quand activé',await pg.evaluate("!!document.getElementById('omPanel')&&document.getElementById('omPanel').style.display!=='none'"),True)
    check('boutons forfaits payants seulement (pas Premium sur devis)',await pg.evaluate("Array.from(document.querySelectorAll('[data-omplan]')).map(function(b){return b.dataset.omplan}).join()"),'starter,pro')
    check('historique : statuts en français + info demandée',await pg.evaluate("var t=document.getElementById('omPanel').innerText;[t.includes('Vérification en cours'),t.includes('Abonnement activé'),t.includes('En attente de paiement'),t.includes('Envoyez la capture complète')].join()"),'true,true,true,true')
    check('historique : montant GNF et taux de la demande',await pg.evaluate("document.getElementById('omPanel').innerText.includes('1 500 000 GNF')&&document.getElementById('omPanel').innerText.includes('taux 10')"),True)
    await pg.click('[data-omplan=pro]'); await pg.wait_for_timeout(500)
    check('demande créée côté serveur (forfait + type)',await pg.evaluate("JSON.stringify(window.__R.filter(function(r){return r[0]==='payment_request'}).map(function(r){return r[1]}))"),'[{"p_plan":"pro","p_kind":"new"}]')
    t=await pg.evaluate("document.getElementById('omOv').innerText")
    check('instructions : forfait, prix €, GNF, numéro, bénéficiaire, délai',all(x in t for x in ['Pro','150 €','1 500 000 GNF','+224 622 00 00 00','Candidax SARL','24 h']),True)
    check('instructions du fondateur échappées (XSS)',await pg.evaluate("(window.__xss||0)+'/'+document.querySelector('#omOv .omnote').innerHTML.includes('&lt;img')"),'0/true')
    check('montant à transférer en GNF clairement indiqué',('Montant exact à transférer' in t),True)
    await pg.click('#omOv [data-n]'); await pg.wait_for_timeout(200)
    check('bouton copier : numéro dans le presse-papiers',await pg.evaluate("window.__copied"),'+224 622 00 00 00')
    await pg.click('#omNext'); await pg.wait_for_timeout(200)
    check('formulaire : champs requis présents',await pg.evaluate("['omCo','omAc','omAm','omSn','omRf','omDt','omFl'].every(function(i){return !!document.getElementById(i)})"),True)
    check('formulaire : identifiant de compte en lecture seule, montant prérempli',await pg.evaluate("document.getElementById('omAc').readOnly+'/'+document.getElementById('omAm').value"),'true/1500000')
    await pg.click('#omGo'); await pg.wait_for_timeout(200)
    check('référence vide : refus côté écran, aucun envoi serveur',await pg.evaluate("document.getElementById('omEr').textContent.includes('Référence invalide')&&!window.__R.some(function(r){return r[0]==='payment_declare'})"),True)
    await pg.fill('#omRf','OM777777'); await pg.fill('#omSn','+224 611 11 11 11')
    await pg.set_input_files('#omFl',{'name':'preuve.png','mimeType':'image/png','buffer':b'\x89PNG\r\n'})
    await pg.click('#omGo'); await pg.wait_for_timeout(600)
    check('preuve téléversée dans le dossier de la demande (bucket privé)',await pg.evaluate("JSON.stringify(window.__up.map(function(u){return [u[0],u[1].split('/')[0],u[2]]}))"),'[["payment-proofs","p9","image/png"]]')
    d=await pg.evaluate("window.__R.filter(function(r){return r[0]==='payment_declare'}).map(function(r){return r[1]})[0]")
    check('déclaration envoyée (référence, montant, preuve)',[d['p_reference'],d['p_amount_gnf'],d['p_proof_path'].startswith('p9/')],['OM777777',1500000,True])
    check('message de confirmation : pas d\'activation promise',await pg.evaluate("document.getElementById('omOv').innerText.includes('Déclaration envoyée')&&document.getElementById('omOv').innerText.includes('activé automatiquement')"),True)
    # erreur serveur : référence déjà utilisée
    await pg.evaluate("cdxOmClose();window.__fail={payment_declare:'reference_deja_utilisee'};cdxOmResume('p3')"); await pg.wait_for_timeout(500)
    await pg.click('#omNext'); await pg.fill('#omRf','OM123456'); await pg.click('#omGo'); await pg.wait_for_timeout(400)
    check('référence déjà utilisée : message clair',await pg.evaluate("document.getElementById('omEr').textContent"),'Cette référence de transaction a déjà été utilisée. Vérifiez-la ou contactez-nous.')
    # désactivé : rien n'est affiché
    pg2=await page('/app.html')
    await pg2.evaluate("window.__M.orange_money_manual={enabled:false};currentUser={role:'entreprise',email:'e@x.com',name:'Ent'};window.__LIST=[];document.getElementById('pageApp').classList.remove('hidden');renderAbos()"); await pg2.wait_for_timeout(900)
    check('Orange Money désactivé : aucune information de paiement affichée',await pg2.evaluate("var o=document.getElementById('omPanel');!o||o.style.display==='none'||o.innerText.trim()===''"),True)
    check('désactivé : numéro absent de la page',await pg2.evaluate("!document.body.innerText.includes('622 00 00 00')"),True)
    # ------------ FONDATEUR ------------
    pf=await page('/founder')
    await pf.evaluate("currentUser={role:'fondateur',email:'f@x.com',name:'F'};document.getElementById('fndGate')&&document.getElementById('fndGate').remove();document.getElementById('pageApp').classList.remove('hidden');renderFndLayout()"); await pf.wait_for_timeout(1500)
    check('menu Founder : rubrique Paiements Orange Money',await pf.evaluate("!!document.getElementById('snFOm')"),True)
    await pf.evaluate("fndView('orangepay')"); await pf.wait_for_timeout(700)
    t=await pf.evaluate("document.getElementById('mainContent').innerText")
    check('tableau de bord : à vérifier, confirmés, total GNF',all(x in t for x in ['À vérifier','Paiements confirmés','4 500 000 GNF']),True)
    check('configuration : numéro, bénéficiaire, taux, délai, instructions éditables',await pf.evaluate("[fmNum,fmBen,fmRate,fmDelay,fmIns].map(function(e){return e.value}).join('|').includes('Candidax SARL|10000|24 h')"),True)
    check('liste : entreprise échappée, alertes montant/doublon',await pf.evaluate("var h=document.getElementById('mainContent').innerHTML;[h.includes('Acme&lt;b&gt;'),h.includes('doublon'),h.includes('⚠️')].join()"),'true,true,true')
    await pf.click('[data-fproof]'); await pf.wait_for_timeout(200)
    check('preuve : URL signée courte demandée',await pf.evaluate("window.__R.some(function(r){return r[0]==='sign'&&r[1]==='f1/a.png'})"),True)
    await pf.click('[data-fopen=f1]'); await pf.wait_for_timeout(500)
    check('détails : montant attendu / déclaré / référence / historique',await pf.evaluate("var t=document.getElementById('omOv').innerText;['1 500 000 GNF','1 400 000 GNF','OM9','Historique','application Orange Money'].every(function(x){return t.includes(x)})"),True)
    await pf.click('[data-dp=refuse]'); await pf.wait_for_timeout(200)
    check('refus sans motif : bloqué côté écran',await pf.evaluate("document.getElementById('dpEr').textContent+'|'+window.__R.some(function(r){return r[0]==='founder_payment_action'})"),'Un motif est obligatoire.|false')
    await pf.fill('#dpAmt','1500000'); await pf.click('[data-dp=confirm]'); await pf.wait_for_timeout(600)
    a=await pf.evaluate("window.__R.filter(function(r){return r[0]==='founder_payment_action'}).map(function(r){return r[1]})[0]")
    check('confirmation : montant reçu saisi par le fondateur envoyé au serveur',[a['p_action'],a['p_received_gnf']],['confirm',1500000])
    await pf.evaluate("window.__R=[]"); await pf.fill('#fmRate','12000'); await pf.click('#fmSave'); await pf.wait_for_timeout(500)
    s=await pf.evaluate("window.__R.filter(function(r){return r[0]==='founder_payment_method_save'}).map(function(r){return r[1]})[0]")
    check('configuration enregistrée (taux, activation)',[s['p_id'],s['p_enabled'],s['p_config']['rate']],['orange_money_manual',True,'12000'])
    await pf.evaluate("window.__R=[]"); await pf.click('[data-pm=stripe]'); await pf.wait_for_timeout(300)
    check('interrupteur Stripe envoyé au serveur',await pf.evaluate("JSON.stringify(window.__R.filter(function(r){return r[0]==='founder_payment_method_save'}).map(function(r){return [r[1].p_id,r[1].p_enabled]}))"),'[["stripe",false]]')
    check('Orange Money API : interrupteur bloqué (aucune API)',await pf.evaluate("document.querySelector('[data-pm=orange_money_api]').disabled"),True)
    await pf.screenshot(path='/tmp/claude-0/shots/om_founder.png',full_page=False)
    check('aucune erreur JavaScript',errs,[])
    await b.close()
  print('\nECHECS:',fails); raise SystemExit(1 if fails else 0)
asyncio.run(main())
