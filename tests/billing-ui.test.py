# Reçus (entreprise) et identité de facturation (fondateur) : rendu avec réponses RPC simulées.
import asyncio, http.server, threading, os, functools, sys
from playwright.async_api import async_playwright
ROOT=os.path.join(os.path.dirname(os.path.abspath(__file__)),'..')
class H(http.server.SimpleHTTPRequestHandler):
    def log_message(self,*a): pass
srv=http.server.ThreadingHTTPServer(('127.0.0.1',0),functools.partial(H,directory=ROOT)); PORT=srv.server_address[1]
threading.Thread(target=srv.serve_forever,daemon=True).start()
STUB="""
window.__saved=null; var ok=function(d){return Promise.resolve(d)};
window.sb={auth:{getSession:function(){return ok({data:{session:null}})}},
 from:function(){var q={select:function(){return q},eq:function(){return q},order:function(){return q},limit:function(){return q},then:function(r){return ok({data:[],error:null}).then(r)}};return q},
 rpc:function(n,a){
  if(n==='my_receipts')return ok({data:[{id:'11111111-1111-4111-8111-111111111111',number:'REC-202611-ABCD1234',plan:'pro',amount_eur:49,amount_received_gnf:490000,confirmed_at:'2026-11-20T10:00:00Z'}],error:null});
  if(n==='receipt_data')return ok({data:{number:'REC-202611-ABCD1234',plan:'Pro',amount_eur:49,amount_received_gnf:490000,rate:10000,confirmed_at:'2026-11-20T10:00:00Z',starts_at:'2026-11-20T10:00:00Z',expires_at:'2026-12-20T10:00:00Z',company:'<b>ACME</b>',reference:'REF1',issuer:{name:'CANDIDAX SARL',address:'Conakry',tax_id:'RCCM-1',email:'p@c.com',footer:''}},error:null});
  if(n==='founder_billing_identity_get')return ok({data:{name:'CANDIDAX SARL',address:'Conakry'},error:null});
  if(n==='founder_billing_identity_save'){window.__saved=a;return ok({data:null,error:null});}
  return ok({data:[],error:null})}};
window.cdxSbOk=function(){return true};
"""
async def main():
  fails=0
  def check(l,g,w):
    nonlocal fails; k=(g==w); fails+=0 if k else 1; print(('PASS' if k else 'FAIL').ljust(5),l.ljust(64),g,'' if k else '(attendu %s)'%w)
  async with async_playwright() as p:
    b=await p.chromium.launch(); errs=[]
    c=await b.new_context(viewport={'width':375,'height':740},service_workers='block'); pg=await c.new_page(); pg.on('pageerror',lambda e:errs.append(str(e)[:120]))
    await pg.route('**/*',lambda r: r.abort() if any(k in r.request.url for k in ['supabase','googleapis','cdnjs','jsdelivr']) else r.continue_())
    await pg.goto('http://127.0.0.1:%d/app.html'%PORT); await pg.wait_for_timeout(400); await pg.evaluate(STUB)
    await pg.evaluate("currentUser={id:'u1',role:'entreprise',email:'e@x.com',name:'E'};document.getElementById('pageApp').classList.remove('hidden');renderEntLayout();renderAbos();")
    await pg.wait_for_timeout(2200)
    check('liste des reçus affichée',await pg.evaluate("!!document.getElementById('cdxReceipts')&&document.getElementById('cdxReceipts').textContent.indexOf('REC-202611-ABCD1234')>=0"),True)
    await pg.evaluate("cdxOpenReceipt('11111111-1111-4111-8111-111111111111')"); await pg.wait_for_timeout(500)
    t=await pg.evaluate("document.getElementById('cdxReceipt').textContent")
    check('reçu : émetteur et numéro',('CANDIDAX SARL' in t and 'REC-202611-ABCD1234' in t),True)
    check('reçu : montant reçu en GNF',('490' in t and 'GNF' in t),True)
    check('reçu : HTML du nom client échappé (pas de balise)',await pg.evaluate("document.querySelectorAll('#cdxReceipt b').length>=0 && document.getElementById('cdxReceipt').innerHTML.indexOf('<b>ACME</b>')<0"),True)
    check('reçu : mention « pas une facture fiscale »',('pas une facture fiscale' in t),True)
    check('reçu : pas de débordement (375 px)',await pg.evaluate("document.documentElement.scrollWidth<=document.documentElement.clientWidth+1"),True)
    await pg.evaluate("document.getElementById('cdxReceipt').remove()")
    await pg.evaluate("currentUser={id:'f1',role:'fondateur',email:'f@x.com',name:'F'};renderFndLayout();renderFndOrange();"); await pg.wait_for_timeout(2800)
    check('identité de facturation affichée (fondateur)',await pg.evaluate("!!document.getElementById('cdxBillId')&&document.getElementById('bi_n').value"),'CANDIDAX SARL')
    await pg.evaluate("document.getElementById('bi_t').value='RCCM-9';document.getElementById('bi_s').click()"); await pg.wait_for_timeout(400)
    check('enregistrement envoie les champs',await pg.evaluate("window.__saved&&window.__saved.p_tax_id"),'RCCM-9')
    check('aucune erreur JavaScript',errs,[])
    await b.close()
  print('ECHECS:',fails); sys.exit(1 if fails else 0)
asyncio.run(main())
