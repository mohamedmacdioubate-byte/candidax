import http from 'node:http'; import crypto from 'node:crypto';
const KEY='cdx_live_'+'a'.repeat(64); const calls=[]; let recv=[];
const hook=http.createServer((q,r)=>{let b='';q.on('data',c=>b+=c);q.on('end',()=>{recv.push({h:q.headers,b});r.statusCode=q.url==='/fail'?500:200;r.end('ok');});});
await new Promise(r=>hook.listen(0,'127.0.0.1',r));const hp=hook.address().port;
let claim=[];
const srv=http.createServer((q,r)=>{let b='';q.on('data',c=>b+=c);q.on('end',()=>{calls.push(q.url+' '+b.slice(0,160));r.setHeader('content-type','application/json');
 if(q.url.includes('rpc/api_key_check')){const h=JSON.parse(b).p_hash;const ok=h===crypto.createHash('sha256').update(KEY).digest('hex');
   return r.end(JSON.stringify(ok?{ok:true,org:'b@x.com',scopes:['offers:read'],key_id:'k'}:{ok:false,error:'invalid_key'}));}
 if(q.url.includes('rpc/api_offers'))return r.end('[{"id":"o1","title":"Dev"}]');
 if(q.url.includes('rpc/webhook_claim')){const c=claim;claim=[];return r.end(JSON.stringify(c));}
 if(q.url.includes('rpc/webhook_report'))return r.end('null');
 if(q.url.startsWith('/auth/v1/user'))return r.end('{"id":"u1"}');
 if(q.url.startsWith('/rest/v1/profiles'))return r.end('[{"role":"entreprise"}]');
 if(q.url.includes('rpc/my_org'))return r.end('"b@x.com"');
 r.statusCode=404;r.end('{}');});});
await new Promise(r=>srv.listen(0,r));
Object.assign(process.env,{SUPABASE_URL:'http://127.0.0.1:'+srv.address().port,SUPABASE_SERVICE_ROLE_KEY:'svc',CRON_SECRET:'cr'});
const I=await import('../api/_integ.js');
const off=(await import('../api/_h/v1-offers.js')).default;
const app=(await import('../api/_h/v1-applications.js')).default;
const disp=(await import('../api/_h/webhook-dispatch.js')).default;
const mk=()=>({code:0,body:null,hd:{},setHeader(k,v){this.hd[k]=v},status(c){this.code=c;return this},json(b){this.body=b;return this}});
async function run(f,req){const r=mk();await f(Object.assign({method:'GET',headers:{},query:{}},req),r);return r;}
console.log('sans cle',(await run(off,{})).code,'| POST',(await run(off,{method:'POST'})).code,'| cle mal formee',(await run(off,{headers:{authorization:'Bearer abc'}})).code,'| mauvaise cle',(await run(off,{headers:{authorization:'Bearer cdx_live_'+'b'.repeat(64)}})).code);
let r=await run(off,{headers:{authorization:'Bearer '+KEY},query:{limit:'999'}});console.log('ok',r.code,JSON.stringify(r.body),calls.filter(c=>c.includes('api_offers')).map(c=>c.slice(-60)));
console.log('portee insuffisante (applications)',(await run(app,{headers:{authorization:'Bearer '+KEY}})).code);
console.log('SSRF ip privee:',[ '10.0.0.1','127.0.0.1','169.254.169.254','172.20.1.1','192.168.1.1','::1','fd00::1','::ffff:10.0.0.1','8.8.8.8','2606:4700::1'].map(i=>i+'='+I.isPrivateIp(i)).join(' '));
console.log('SSRF localhost:',JSON.stringify(await I.postWebhook('https://localhost/h','{}',{})),JSON.stringify(await I.postWebhook('http://example.com/h','{}',{})));
console.log('SSRF dns->127:',JSON.stringify(await I.postWebhook('http://127.0.0.1:'+hp+'/h','{}',{},{allowHttp:true})));
claim=[{id:7,attempts:1,type:'application.created',url:'http://127.0.0.1:'+hp+'/ok',secret:'whsec_x',payload:{name:'Marie'},created_at:'2026-01-01T00:00:00Z'},{id:8,attempts:1,type:'ping',url:'http://127.0.0.1:'+hp+'/fail',secret:'whsec_x',payload:{},created_at:'2026-01-01T00:00:00Z'}];
const out=await I.dispatchDue('b@x.com',{allowHttp:true,allowPrivate:true});console.log('dispatch',JSON.stringify(out));
recv=recv.filter(x=>x.h['x-candidax-signature']);const m=recv[0];const [t,v]=m.h['x-candidax-signature'].split(',');const exp=crypto.createHmac('sha256','whsec_x').update(t.slice(2)+'.'+m.b).digest('hex');
console.log('signature valide:',v==='v1='+exp,'| evenement:',m.h['x-candidax-event'],'| corps:',m.b);
console.log('rapports:',calls.filter(c=>c.includes('webhook_report')).map(c=>c.split(' ')[1]).join(' '));
console.log('dispatch sans auth',(await run(disp,{method:'POST'})).code,'| GET',(await run(disp,{method:'GET'})).code);
claim=[];console.log('dispatch cron',(await run(disp,{method:'POST',headers:{authorization:'Bearer cr'}})).code,'| user',(await run(disp,{method:'POST',headers:{authorization:'Bearer tok',host:'h'}})).code, '| mauvaise origine',(await run(disp,{method:'POST',headers:{authorization:'Bearer tok',host:'h',origin:'https://evil.com'}})).code);
console.log('org passee (user):',calls.filter(c=>c.includes('webhook_claim')).map(c=>c.split(' ').slice(1).join(' ')).join(' | '));
srv.close();hook.close();
