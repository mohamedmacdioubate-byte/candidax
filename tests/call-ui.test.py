# Appels audio/vidéo WebRTC : vrai RTCPeerConnection entre deux pages, signalisation Supabase simulée (BroadcastChannel).
import asyncio, http.server, threading, os, functools, sys
from playwright.async_api import async_playwright
ROOT=os.path.join(os.path.dirname(os.path.abspath(__file__)),'..')
class H(http.server.SimpleHTTPRequestHandler):
    def log_message(self,*a): pass
    def do_GET(self):
        if self.path.startswith('/api/ice'):
            self.send_response(200); self.send_header('Content-Type','application/json'); self.end_headers(); self.wfile.write(b'{"iceServers":[{"urls":"stun:stun.l.google.com:19302"}]}'); return
        return super().do_GET()
srv=http.server.ThreadingHTTPServer(('127.0.0.1',0),functools.partial(H,directory=ROOT)); PORT=srv.server_address[1]
threading.Thread(target=srv.serve_forever,daemon=True).start()
STUB="""
(function(){var ok=function(d){return Promise.resolve(d)};
function mkChan(name){var bc=new BroadcastChannel('rt:'+name),h={bc:[],pres:[]},me=null,state={},id=Math.random().toString(36).slice(2),self={};
 bc.onmessage=function(e){var m=e.data;
  if(m.t==='b'){(h.bc||[]).forEach(function(x){if(x.ev===m.ev)x.fn({payload:m.p})});}
  if(m.t==='p'){state[m.k]=[m.v];fire();}
  if(m.t==='ask'&&me){bc.postMessage({t:'p',k:me.k,v:me.v});}
  if(m.t==='gone'){delete state[m.k];fire();}};
 function fire(){h.pres.forEach(function(f){f()});}
 self.on=function(kind,f,fn){if(kind==='broadcast')h.bc.push({ev:f.event,fn:fn});else h.pres.push(fn);return self};
 self.presenceState=function(){return state};
 self.send=function(m){bc.postMessage({t:'b',ev:m.event,p:m.payload});return Promise.resolve('ok')};
 self.track=function(v){me={k:self._key,v:v};state[me.k]=[v];bc.postMessage({t:'p',k:me.k,v:v});fire();};
 self.subscribe=function(cb){setTimeout(function(){cb('SUBSCRIBED');setTimeout(function(){bc.postMessage({t:'ask'})},30)},20);return self};
 window.__gone=function(){if(me)bc.postMessage({t:'gone',k:me.k})};
 return self}
window.sb={auth:{getSession:function(){return ok({data:{session:null}})}},
 channel:function(n,cfg){var c=mkChan(n);c._key=cfg&&cfg.config&&cfg.config.presence&&cfg.config.presence.key;return c},
 removeChannel:function(c){window.__gone&&window.__gone()},
 from:function(){var q={select:function(){return q},eq:function(){return q},order:function(){return q},limit:function(){return q},then:function(r){return ok({data:[],error:null}).then(r)}};return q},
 rpc:function(){return ok({data:null,error:null})}};
window.cdxSbOk=function(){return true};})();
"""
async def main():
  fails=0
  def check(l,g,w):
    nonlocal fails; k=(g==w); fails+=0 if k else 1; print(('PASS' if k else 'FAIL').ljust(5),l.ljust(66),g,'' if k else '(attendu %s)'%w)
  async with async_playwright() as p:
    b=await p.chromium.launch(args=['--use-fake-device-for-media-stream','--use-fake-ui-for-media-stream'])
    c=await b.new_context(viewport={'width':1000,'height':800},service_workers='block',permissions=['camera','microphone'])
    errs=[]
    async def mk():
      pg=await c.new_page(); pg.on('pageerror',lambda e:errs.append(str(e)[:150]))
      await pg.route('**/*',lambda r: r.abort() if any(k in r.request.url for k in ['supabase','googleapis','cdnjs','jsdelivr','stun.l.google']) else r.continue_())
      await pg.goto('http://127.0.0.1:%d/app.html'%PORT); await pg.wait_for_timeout(400); await pg.evaluate(STUB); return pg
    a=await mk(); bb=await mk(); room='roomtest1234'
    await a.evaluate("joinCallRoom('%s',true,'Alice')"%room); await a.wait_for_timeout(800)
    check('A : en attente de l\'autre participant',await a.evaluate("document.getElementById('callStatus').textContent"),"En attente de l'autre participant...")
    await bb.evaluate("joinCallRoom('%s',true,'Bob')"%room); await bb.wait_for_timeout(4000)
    check('A connecté',await a.evaluate("document.getElementById('callStatus').textContent"),'Connecté')
    check('B connecté',await bb.evaluate("document.getElementById('callStatus').textContent"),'Connecté')
    check('A reçoit la vidéo distante',await a.evaluate("document.getElementById('remoteVideo').srcObject&&document.getElementById('remoteVideo').srcObject.getTracks().length"),2)
    check('nom de l\'autre affiché',await a.evaluate("document.getElementById('callOtherName').textContent"),'Bob')
    await a.evaluate("toggleMic()"); check('micro coupé (piste désactivée)',await a.evaluate("localStream.getAudioTracks()[0].enabled"),False)
    await a.evaluate("toggleCam()"); check('caméra coupée',await a.evaluate("localStream.getVideoTracks()[0].enabled"),False)
    # troisième personne
    third=await mk(); await third.evaluate("joinCallRoom('%s',true,'Eve')"%room); await third.wait_for_timeout(2500)
    print('   3e:',await third.evaluate("document.getElementById('callStatus').textContent"))
    check('3e participant refusé (salle complète)',await third.evaluate("document.getElementById('callStatus').textContent.indexOf('complète')>=0"),True)
    check('A toujours connecté après la tentative du 3e',await a.evaluate("peerConnection.connectionState"),'connected')
    # fermeture brutale de B (sans « bye »)
    await bb.close(); await a.wait_for_timeout(3500)
    check('départ brutal de B détecté par A',await a.evaluate("/quitt|perdu/i.test(document.getElementById('callStatus').textContent)||!document.getElementById('callOverlay').classList.contains('show')"),True)
    await a.evaluate("endCall(true)")
    check('fin d\'appel : micro/caméra libérés',await a.evaluate("localStream===null&&peerConnection===null"),True)
    check('aucune erreur JavaScript',errs,[])
    await b.close()
  print('ECHECS:',fails); sys.exit(1 if fails else 0)
asyncio.run(main())
