# Conditions / confidentialité versionnées (scripts 32-33) — faux Supabase.
import asyncio, http.server, threading, os, functools
from playwright.async_api import async_playwright
ROOT=os.path.join(os.path.dirname(os.path.abspath(__file__)),'..')
class H(http.server.SimpleHTTPRequestHandler):
    def log_message(self,*a): pass
srv=http.server.ThreadingHTTPServer(('127.0.0.1',0),functools.partial(H,directory=ROOT)); PORT=srv.server_address[1]
threading.Thread(target=srv.serve_forever,daemon=True).start()
STUB="""
window.__R=[];window.__fail=null;var ok=function(d){return Promise.resolve(d)};
window.__P=[{id:7,kind:'terms',version:2,title:'Conditions<b>',body:'Texte <img src=x onerror=window.__xss=1>',published_at:'2026-11-01T00:00:00Z',change_summary:'Ajout Orange Money'},{id:8,kind:'privacy',version:1,title:'Confidentialité',body:'Texte privé',published_at:'2026-10-01T00:00:00Z',change_summary:null}];
window.__DOCS=[{id:1,kind:'terms',version:1,title:'CGU',body:'x',clauses:[{title:'Objet',text:'Texte objet'},{title:'IA',text:'Texte IA'}],published:true,published_at:'2026-10-01T00:00:00Z',accepted:3},{id:2,kind:'terms',version:2,title:'CGU',body:'x',clauses:[{title:'Objet',text:'Texte objet v2'}],change_summary:'Ajout',published:false,accepted:0},{id:3,kind:'privacy',version:1,title:'Confidentialité',body:'p',clauses:[{title:'Données',text:'Priv'}],published:true,published_at:'2026-10-01T00:00:00Z',accepted:3}];
window.__REP={counts:{critique:1,eleve:0,moyen:1,faible:0},disclaimer:'Analyse automatique. Ne garantit pas la conformité.',findings:[{severity:'critique',title:'Exclusion excessive',explanation:'Expl <b>x</b>',clause:'Objet',fix:'Corriger',human_review:true},{severity:'moyen',title:'Ambigu',explanation:'e',clause:null,fix:'f'}],diff:{previous_version:1,added:['Nouveau'],removed:['IA'],modified:['Objet'],important:['Clause supprimée : IA']},human_review:['Vérifier le droit applicable']};
window.__CUR=true;
window.sb={auth:{getSession:function(){return ok({data:{session:null}})}},
 from:function(){var q={select:function(){return q},eq:function(){return q},order:function(){return q},limit:function(){return q},then:function(r){return ok({data:[],error:null}).then(r)}};return q},
 rpc:function(n,a){window.__R.push([n,a]);var D=null,E=null;
  if(n==='legal_pending')D=window.__P;else if(n==='legal_accept'||n==='legal_refuse'){ if(n==='legal_accept') window.__P=window.__P.filter(function(d){return d.id!==a.p_doc_id}); }
  else if(n==='legal_current')D=[{kind:'terms',version:2,title:'Conditions',body:'Corps des conditions',published_at:'2026-11-01T00:00:00Z'}];
  else if(n==='my_legal_history')D=[{kind:'terms',version:1,accepted_at:'2026-10-01T00:00:00Z',status:'accepted'}];
  else if(n==='founder_legal_list')D=window.__DOCS;
  else if(n==='founder_legal_dashboard')D={totals:{entreprise:4,candidat:6},docs:[{id:1,kind:'terms',version:1,title:'CGU',published_at:'2026-10-01T00:00:00Z',entreprise:{total:4,accepted:3,refused:1},candidat:{total:6,accepted:3,refused:0}}],history:[{kind:'terms',version:1,title:'CGU',published_at:'2026-10-01T00:00:00Z',summary:'Initiale'}],recent:[{email:'a@x.com',account_type:'entreprise',kind:'terms',version:1,status:'accepted',doc_ref:'terms v1 #abc',at:'2026-10-02T00:00:00Z'}]};
  else if(n==='founder_legal_reports')D=a&&a.p_doc_id?[{id:5,doc_id:2,kind:'terms',version:2,created_at:'2026-11-02T00:00:00Z',critique:1,eleve:0,moyen:1,faible:0,current:window.__CUR,report:window.__REP}]:[{id:5,doc_id:2,kind:'terms',version:2,created_at:'2026-11-02T00:00:00Z',critique:1,eleve:0,moyen:1,faible:0,current:window.__CUR}];
  else if(n==='founder_legal_save')D=2;
  else if(n==='founder_legal_analyze')D=Object.assign({report_id:5,doc_id:2},window.__REP);
  else if(n==='founder_legal_pending_accounts')D=[{email:'z@x.com',name:'Z',role:'candidat',created_at:'2026-10-01T00:00:00Z',status:'refused'}];
  else if(n==='my_notifications')D=[];
  return ok({data:D,error:E})}};
window.cdxSbOk=function(){return true};window.confirm=function(){return true};window.prompt=function(m){window.__prompt=m;return window.__promptAns||null};0;
"""
async def main():
  fails=0
  def check(l,g,w):
    nonlocal fails; k=(g==w); fails+=0 if k else 1; print(('PASS' if k else 'FAIL').ljust(5),l.ljust(68),g,'' if k else '(attendu %s)'%w)
  async with async_playwright() as p:
    b=await p.chromium.launch(); errs=[]
    c=await b.new_context(viewport={'width':1200,'height':900},service_workers='block'); pg=await c.new_page()
    pg.on('pageerror',lambda e:errs.append(str(e)[:150]))
    await pg.route('**/*',lambda r: r.abort() if any(k in r.request.url for k in ['supabase','googleapis','cdnjs','jsdelivr']) else r.continue_())
    await pg.goto('http://127.0.0.1:%d/app.html'%PORT); await pg.wait_for_timeout(600); await pg.evaluate(STUB); await pg.wait_for_timeout(5200)
    check('pas de connexion : aucun écran d\'acceptation',await pg.evaluate("!document.getElementById('lgOv')"),True)
    check('liens Conditions / Confidentialité sur l\'écran de connexion',await pg.evaluate("document.querySelectorAll('#lgLinks [data-lgo]').length"),2)
    await pg.evaluate("currentUser={id:'u1',role:'entreprise',email:'e@x.com',name:'E'}"); await pg.wait_for_timeout(4800)
    check('connecté : écran d\'acceptation bloquant affiché',await pg.evaluate("!!document.getElementById('lgOv')"),True)
    check('fenêtre : titre, version, date de publication, contenu, résumé',await pg.evaluate("var t=document.getElementById('lgOv').innerText;['Version 2','01/11/2026','Ajout Orange Money','Texte'].every(function(x){return t.includes(x)})"),True)
    check('contenu échappé (XSS)',await pg.evaluate("(window.__xss||0)+'/'+document.querySelector('.lgt').innerHTML.includes('&lt;img')"),'0/true')
    check('boutons « Accepter les nouvelles conditions » et « Refuser » présents',await pg.evaluate("document.getElementById('lgGo').innerText+'|'+document.getElementById('lgNo').innerText"),'Accepter les nouvelles conditions|Refuser')
    check('accepter désactivé tant que « lu » non coché',await pg.evaluate("document.getElementById('lgGo').disabled"),True)
    check('aucune acceptation enregistrée sans clic',await pg.evaluate("window.__R.filter(function(r){return r[0]==='legal_accept'}).length"),0)
    await pg.click('#lgNo'); await pg.wait_for_timeout(500)
    check('refus : enregistré pour les 2 documents',await pg.evaluate("JSON.stringify(window.__R.filter(function(r){return r[0]==='legal_refuse'}).map(function(r){return r[1].p_doc_id}))"),'[7,8]')
    check('refus : accès bloqué + options (export, fermeture, relire)',await pg.evaluate("var t=document.getElementById('lgOv').innerText;['Accès suspendu','bloqué','Exporter mes données','Fermer mon compte','Relire et accepter'].every(function(x){return t.includes(x)})"),True)
    await pg.click('#lgBack'); await pg.wait_for_timeout(200); await pg.click('#lgChk'); await pg.click('#lgGo'); await pg.wait_for_timeout(500)
    check('acceptation explicite : 2 documents acceptés, fenêtre fermée',await pg.evaluate("JSON.stringify(window.__R.filter(function(r){return r[0]==='legal_accept'}).map(function(r){return r[1].p_doc_id}))+'/'+!document.getElementById('lgOv')"),'[7,8]/true')
    await pg.evaluate("cdxLegalOpen('terms')"); await pg.wait_for_timeout(300)
    check('consultation des conditions en vigueur',await pg.evaluate("document.getElementById('lgOv').innerText.includes('Corps des conditions')"),True)
    await pg.click('#lgX')
    # fondateur
    await pg.evaluate("currentUser={role:'fondateur',email:'f@x.com',name:'F'};document.getElementById('pageApp').classList.remove('hidden');renderFndLayout()"); await pg.wait_for_timeout(1500)
    check('menu Founder : Conditions & confidentialité',await pg.evaluate("!!document.getElementById('snFLegal')"),True)
    await pg.evaluate("fndView('legal')"); await pg.wait_for_timeout(800)
    t=await pg.evaluate("document.getElementById('mainContent').innerText")
    check('tableau de bord : % entreprises / candidats, refus, historiques',all(x in t for x in ['75 %','50 %','1 refus','Historique des publications','Historique des rapports Conditions Guardian','Comptes en attente']),True)
    check('4 éditeurs : générales, confidentialité, entreprises, candidats',await pg.evaluate("document.querySelectorAll('[data-lgsave]').length"),4)
    check('clauses éditables, ajout, suppression, déplacement',await pg.evaluate("document.querySelectorAll('[data-lgf=ct][data-k=terms]').length+'/'+!!document.querySelector('[data-lgadd=terms]')+'/'+!!document.querySelector('[data-lgrm]')+'/'+!!document.querySelector('[data-lgmv]')"),'1/true/true/true')
    await pg.click('[data-lgadd=terms]'); await pg.wait_for_timeout(200)
    check('ajouter une clause',await pg.evaluate("document.querySelectorAll('[data-lgf=ct][data-k=terms]').length"),2)
    await pg.fill('[data-lgf=ct][data-k=terms][data-i="1"]','Remboursements'); await pg.fill('[data-lgf=cx][data-k=terms][data-i="1"]','Texte remboursements')
    await pg.click('[data-lgprev=terms]'); await pg.wait_for_timeout(200)
    check('aperçu : texte composé',await pg.evaluate("var t=document.getElementById('lgOv').innerText;t.includes('2. Remboursements')&&t.includes('Texte remboursements')"),True)
    await pg.click('#lgX'); await pg.evaluate("window.__R=[]")
    await pg.click('[data-lgana=terms]'); await pg.wait_for_timeout(700)
    sv=await pg.evaluate("window.__R.filter(function(r){return r[0]==='founder_legal_save'}).map(function(r){return r[1]})[0]")
    check('analyse : brouillon enregistré avec les clauses puis analysé',[sv['p_kind'],len(sv['p_clauses']),sv['p_clauses'][1]['title']],['terms',2,'Remboursements'])
    t=await pg.evaluate("document.getElementById('lgr-terms').innerText")
    check('rapport : avertissement critique très visible',await pg.evaluate("!!document.querySelector('#lgr-terms .lgcrit')"),True)
    check('rapport : niveaux, explication, correction, clause, vérification humaine',all(x in t for x in ['Critique','Moyen','Exclusion excessive','Correction proposée','Clause concernée : Objet','vérifier','Vérifier le droit applicable']) or all(x in t for x in ['Critique','Exclusion excessive','Correction proposée','Clause concernée : Objet','Vérifier le droit applicable']),True)
    check('rapport : comparaison de versions (ajoutées/supprimées/modifiées)',all(x in t for x in ['Nouveau','IA','Objet','Changements importants']),True)
    check('rapport : contenu échappé et jamais de promesse de conformité',await pg.evaluate("document.getElementById('lgr-terms').innerHTML.includes('&lt;b&gt;x')&&document.getElementById('lgr-terms').innerText.includes('Ne garantit pas la conformité')"),True)
    await pg.evaluate("window.__R=[];window.__promptAns=null"); await pg.click('[data-lgpub=terms]'); await pg.wait_for_timeout(700)
    check('critique : confirmation par saisie exigée, refus => rien publié',await pg.evaluate("(window.__prompt||'').includes('CRITIQUE')+'/'+window.__R.some(function(r){return r[0]==='founder_legal_publish'})"),'true/false')
    await pg.evaluate("window.__R=[];window.__promptAns='PUBLIER'"); await pg.click('[data-lgpub=terms]'); await pg.wait_for_timeout(700)
    check('critique confirmée : publication avec accusé explicite',await pg.evaluate("JSON.stringify(window.__R.filter(function(r){return r[0]==='founder_legal_publish'}).map(function(r){return r[1].p_ack_critical}))"),'[true]')
    await pg.evaluate("window.__R=[];window.__CUR=false"); await pg.evaluate("fndView('legal')"); await pg.wait_for_timeout(700)
    await pg.evaluate("window.__R=[]"); await pg.click('[data-lgpub=privacy]'); await pg.wait_for_timeout(700)
    check('texte non analysé : publication seulement avec accusé explicite',await pg.evaluate("JSON.stringify(window.__R.filter(function(r){return r[0]==='founder_legal_publish'}).map(function(r){return r[1].p_ack_critical}))"),'[true]')
    await pg.evaluate("document.querySelectorAll('details').forEach(function(d){d.open=true});window.__R=[]"); await pg.click('[data-lgrest]'); await pg.wait_for_timeout(500)
    check('restauration : copie dans le brouillon (aucune publication)',await pg.evaluate("window.__R.filter(function(r){return r[0]==='founder_legal_restore'}).length+'/'+window.__R.some(function(r){return r[0]==='founder_legal_publish'})"),'1/false')
    await pg.click('[data-lgpend]'); await pg.wait_for_timeout(500)
    check('comptes en attente consultables',await pg.evaluate("document.getElementById('lgOv').innerText.includes('z@x.com')&&document.getElementById('lgOv').innerText.includes('refusé')"),True)
    check('aucune erreur JavaScript',errs,[])
    await b.close()
  print('ECHECS:',fails); raise SystemExit(1 if fails else 0)
asyncio.run(main())
