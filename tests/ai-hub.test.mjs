import http from 'node:http'; import { execFileSync } from 'node:child_process';
process.env.NODE_ENV='test';
const psql=(sql)=>execFileSync('psql',['-p','5544','-h','/tmp','-U','postgres','cdx','-At','-v','ON_ERROR_STOP=1','-c',sql],{encoding:'utf8'}).trim();
const lit=v=>v==null?'null':"'"+String(v).replace(/'/g,"''")+"'";
psql("truncate ai_provider_usage; truncate ai_hub_events; update ai_providers set key_enc=null,key_last4=null,blocked_until=null,blocked_reason=null,mode='free',base_url='',role=case id when 'gemini' then 'primary' when 'groq' then 'secondary' when 'mistral' then 'fallback' when 'openrouter' then 'fallback' else 'off' end, daily_limit=case id when 'gemini' then 200 when 'groq' then 500 when 'mistral' then 500 when 'openrouter' then 50 else 0 end, model=case id when 'gemini' then 'gemini-2.5-flash' when 'groq' then 'llama-3.3-70b-versatile' when 'mistral' then 'mistral-small-latest' when 'openrouter' then 'meta-llama/llama-3.3-70b-instruct:free' else 'llama3.1' end");
// ---- faux fournisseurs ----
const beh={gemini:'ok',groq:'ok',mistral:'ok',openrouter:'ok',ollama:'ok'}; const seen=[];
const prov=http.createServer((q,r)=>{let b='';q.on('data',c=>b+=c);q.on('end',()=>{
  const id=q.url.split('/')[1]; seen.push(id+' '+(q.headers['x-goog-api-key']||q.headers.authorization||'')); const m=beh[id]; const send=(st,o,h={})=>{r.writeHead(st,Object.assign({'content-type':'application/json'},h));r.end(JSON.stringify(o));};
  if(m==='500')return send(500,{error:{message:'boom'}});
  if(m==='429day')return send(429,{error:{message:'You exceeded your current quota: requests per day'}});
  if(m==='429min')return send(429,{error:{message:'rate limit'}},{'retry-after':'30'});
  if(m==='401')return send(401,{error:{message:'invalid api key'}});
  if(m==='402')return send(402,{error:{message:'insufficient credits'}});
  if(q.url.startsWith('/openrouter/auth/key'))return send(200,{data:{is_free_tier:false}});
  const txt='réponse de '+id;
  if(id==='gemini')return send(200,{candidates:[{content:{parts:[{text:txt}]}}],usageMetadata:{promptTokenCount:7,candidatesTokenCount:3}});
  if(id==='ollama')return send(200,{message:{content:txt},prompt_eval_count:5,eval_count:2});
  return send(200,{choices:[{message:{content:txt}}],usage:{prompt_tokens:9,completion_tokens:4},model:id+'-m'});});});
await new Promise(r=>prov.listen(0,'127.0.0.1',r)); const P=prov.address().port;
Object.assign(process.env,{HUB_TEST_GEMINI:`http://127.0.0.1:${P}/gemini/`,HUB_TEST_GROQ:`http://127.0.0.1:${P}/groq`,HUB_TEST_MISTRAL:`http://127.0.0.1:${P}/mistral`,HUB_TEST_OPENROUTER:`http://127.0.0.1:${P}/openrouter`,HUB_TEST_OPENROUTER_KEY:`http://127.0.0.1:${P}/openrouter/auth/key`,AI_HUB_SECRET:'secret-de-test-tres-long-123',SUPABASE_SERVICE_ROLE_KEY:'svc'});
// ---- faux Supabase : auth/profil simulés ; fonctions ai_hub_* exécutées sur la VRAIE base locale ----
let role='entreprise',isFounder=false;
const sup=http.createServer((q,r)=>{let b='';q.on('data',c=>b+=c);q.on('end',()=>{const send=(o,st=200)=>{r.writeHead(st,{'content-type':'application/json'});r.end(JSON.stringify(o));};
  if(q.url.includes('/auth/v1/user'))return send({id:'11111111-1111-4111-8111-111111111111'});
  if(q.url.includes('/rest/v1/profiles'))return send([{role,is_founder:isFounder}]);
  if(q.url.includes('rpc/is_founder'))return send(isFounder);   // décision de la base (MFA aal2 incluse)
  if(q.url.includes('rpc/use_ai')||q.url.includes('rpc/log_ai_usage'))return send(null);
  const fn=q.url.split('rpc/')[1]; const a=b?JSON.parse(b):{}; let sql;
  try{
  if(fn==='ai_hub_config')sql='select public.ai_hub_config()';
  else if(fn==='ai_hub_save')sql=`select public.ai_hub_save(${lit(a.p_id)},${lit(JSON.stringify(a.p_patch))}::jsonb,${lit(a.p_user)}::uuid)`;
  else if(fn==='ai_hub_record')sql=`select public.ai_hub_record(${lit(a.p_provider)},${a.p_ok},${a.p_in||0},${a.p_out||0},${lit(a.p_error)},${lit(a.p_block_until)}::timestamptz,${lit(a.p_reason)})`;
  else if(fn==='ai_hub_event')sql=`select public.ai_hub_event(${lit(a.p_provider)},${lit(a.p_kind)},${lit(a.p_message)},${lit(a.p_user)}::uuid)`;
  else if(fn==='ai_hub_unblock')sql=`select public.ai_hub_unblock(${lit(a.p_provider)},${lit(a.p_user)}::uuid)`;
  else if(fn==='ai_hub_stats')sql=`select public.ai_hub_stats(${a.p_days||14})`;
  else return send({},404);
  const out=psql(sql); return send(out?JSON.parse(out):null);}catch(e){return send({message:String(e.stderr||e.message).slice(0,200)},400);} });});
await new Promise(r=>sup.listen(0,'127.0.0.1',r)); process.env.SUPABASE_URL=`http://127.0.0.1:${sup.address().port}`;
const realFetch=globalThis.fetch; globalThis.fetch=async(u,o)=>{ if(String(u).includes('api.anthropic.com'))return new Response(JSON.stringify({content:[{type:'text',text:'payant'}]}),{status:200}); return realFetch(u,o); };
const ai=(await import('../api/ai.js')).default; const adm=(await import('../api/ai-hub.js')).default; const hub=await import('../api/_hub.js');
const mk=()=>({code:0,body:null,headers:{},setHeader(k,v){this.headers[k]=v},status(c){this.code=c;return this},json(b){this.body=b;return this},end(){return this}});
async function chat(extra={}){hub.resetCache();const r=mk();await ai({method:'POST',headers:{authorization:'Bearer t',host:'h'},body:{messages:[{role:'user',content:'hi'}],feature:'aiAnalysis',...extra}},r);return r;}
async function admin(body,h={}){hub.resetCache();const r=mk();await adm({method:'POST',headers:Object.assign({authorization:'Bearer t',host:'h'},h),body},r);return r;}
const row=id=>JSON.parse(psql(`select to_jsonb(p) from ai_providers p where id='${id}'`));
const out=(l,v)=>console.log(l.padEnd(58),v);
// 1) entreprise ne peut pas administrer
let r=await admin({action:'status'}); out('admin par une entreprise',r.code);
isFounder=true; role='entreprise';
r=await admin({action:'status'},{origin:'https://evil.com'}); out('admin, mauvaise origine',r.code);
// 2) fondateur enregistre les cles (chiffrees)
for(const [id,k] of [['gemini','AIzaGEMINI12345678'],['groq','gsk_GROQ12345678'],['mistral','MISTRAL12345678'],['openrouter','sk-or-ROUTER12345']]){ r=await admin({action:'save',provider:id,patch:{key:k}}); if(r.code!==200)console.log('save',id,r.code,r.body); }
const g=row('gemini'); out('cle gemini stockee en clair ?',String(g.key_enc).includes('AIza')); out('cle stockee chiffree v1 / last4',(g.key_enc||'').startsWith('v1:')+' / '+g.key_last4);
r=await admin({action:'status'}); out('status : cle jamais renvoyee',!JSON.stringify(r.body).includes('AIza')&&!JSON.stringify(r.body).includes('v1:')); out('status : statuts',r.body.providers.map(p=>p.id+':'+p.status).join(' '));
// 3) appel normal => gemini
role='entreprise'; isFounder=false; r=await chat(); out('appel entreprise (gemini principal)',r.code+' '+r.body.content[0].text+' provider exposé:'+('provider' in r.body)); out('  cle decryptee recue par le fournisseur',seen.pop());
out('  usage compté gemini',psql("select requests||'/'||tokens_in||'/'||tokens_out from ai_provider_usage where provider='gemini'"));
// 4) gemini 500 => bascule groq + blocage 2 min
beh.gemini='500'; r=await chat(); out('gemini 500 => bascule',r.code+' '+r.body.content[0].text); out('  gemini bloque / evenement fallback',psql("select (blocked_until is not null)||' '||blocked_reason from ai_providers where id='gemini'")+' | '+psql("select count(*) from ai_hub_events where kind='fallback'"));
r=await chat(); out('  appel suivant : gemini saute (bloque), pas de nouvel essai',r.body.content[0].text+' gemini hits:'+seen.filter(s=>s.startsWith('gemini')).length);
// 5) gemini quota journalier => blocage jusqu'à minuit UTC
psql("update ai_providers set blocked_until=null,blocked_reason=null where id='gemini'"); beh.gemini='429day'; r=await chat(); out('gemini 429 quota/jour => groq',r.body.content[0].text);
out('  bloque jusqu a',psql("select to_char(blocked_until at time zone 'utc','HH24:MI')||' '||blocked_reason from ai_providers where id='gemini'"));
// 6) groq 401 => mistral
beh.groq='401'; r=await chat(); out('groq cle refusee => mistral',r.body.content[0].text+' | groq:'+psql("select blocked_reason from ai_providers where id='groq'"));
// 7) mistral 402 credit => openrouter ; jamais de recharge
beh.mistral='402'; r=await chat(); out('mistral 402 => openrouter (modele :free)',r.body.content[0].text+' | '+psql("select blocked_reason from ai_providers where id='mistral'"));
// 8) tout en panne => 503, details pour fondateur seulement
beh.openrouter='500'; r=await chat(); out('tout en panne (entreprise)',r.code+' '+r.body.error.message.slice(0,70)+' | details exposes: '+r.body.error.message.includes('Groq'));
isFounder=true; r=await chat({feature:''}); out('tout en panne (fondateur) details',r.code+' '+(r.body.error.message.includes('Groq')?'oui':'non')); isFounder=false;
// 9) deblocage manuel + retour
Object.keys(beh).forEach(k=>beh[k]='ok'); isFounder=true; for(const id of ['gemini','groq','mistral','openrouter']) await admin({action:'unblock',provider:id}); isFounder=false;
r=await chat(); out('apres deblocage : retour gemini',r.body.content[0].text);
// 10) plafond journalier : groq secondaire cap=2 ; gemini en panne
isFounder=true; await admin({action:'save',provider:'groq',patch:{daily_limit:2}}); isFounder=false; psql("truncate ai_provider_usage"); beh.gemini='500'; const txts=[];
for(let i=0;i<4;i++){ psql("update ai_providers set blocked_until=null where id='gemini'"); txts.push((await chat()).body.content[0].text.replace('réponse de ','')); }
out('cap groq=2/jour, gemini KO : 4 appels =>',txts.join(', ')); beh.gemini='ok';
// 11) openrouter : modele payant refuse en mode gratuit ; paid_ok exige confirmation
isFounder=true; r=await admin({action:'save',provider:'openrouter',patch:{model:'openai/gpt-4o'}}); out('openrouter modele payant (mode gratuit)',r.code+' '+r.body.error.message.slice(0,60));
r=await admin({action:'save',provider:'groq',patch:{mode:'paid_ok'}}); out('passage payant sans confirmation',r.code);
r=await admin({action:'save',provider:'groq',patch:{mode:'paid_ok'},confirm:'JE CONFIRME'}); out('passage payant avec confirmation',r.code+' '+row('groq').mode+' tracé:'+psql("select count(*) from ai_hub_events where kind='paid_authorization'"));
await admin({action:'save',provider:'groq',patch:{mode:'free'}});
// 12) cap par defaut si 0 en mode gratuit (jamais illimité)
await admin({action:'save',provider:'gemini',patch:{daily_limit:0,monthly_limit:0,minute_limit:0}}); out('plafonds par defaut si 0 (gemini)',JSON.stringify(hub.effectiveCaps(row('gemini'))));
// 13) ollama
await admin({action:'save',provider:'ollama',patch:{role:'primary',base_url:'https://ollama.exemple.com'}}); out('ollama url https valide',row('ollama').base_url);
r=await admin({action:'save',provider:'ollama',patch:{base_url:'http://x.com'}}); out('ollama url http refusee',r.code);
await admin({action:'save',provider:'ollama',patch:{base_url:`https://ollama.exemple.com`}}); psql(`update ai_providers set base_url='http://127.0.0.1:${P}/ollama' where id='ollama'`); psql("update ai_providers set role='primary' where id='ollama'"); isFounder=false; r=await chat(); out('ollama (local de test) primaire',r.body.content[0].text);
// 14) test d'un fournisseur + avertissement openrouter
isFounder=true; psql("update ai_providers set role='off' where id='ollama'"); r=await admin({action:'test',provider:'openrouter'}); out('test openrouter',JSON.stringify(r.body).slice(0,200));
r=await admin({action:'test',provider:'mistral'}); out('test mistral',r.body.ok+' '+r.body.text);
// 15) fournisseurs payants directs
isFounder=false; r=await chat({provider:'anthropic'}); out('entreprise -> anthropic direct',r.code+' '+r.body.error.message.slice(0,50));
isFounder=true; r=await chat({provider:'anthropic',feature:''}); out('fondateur anthropic sans cle',r.code);
r=await chat({provider:'anthropic',apiKey:'sk-ant-xxxxxxxxxxxx',feature:''}); out('fondateur anthropic avec sa cle explicite',r.code);
// 16) stats / evenements
r=await admin({action:'status'}); out('stats : evenements',[...new Set(r.body.events.map(e=>e.kind))].join(',')); out('stats : lignes usage',r.body.usage.length);
out('aucune cle dans les evenements',!JSON.stringify(r.body.events).match(/AIza|gsk_|MISTRAL12|sk-or/));
prov.close();sup.close();
