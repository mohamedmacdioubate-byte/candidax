// Routes serveur Founder : la décision vient de la base (is_founder, aal2 inclus). Faux Supabase, aucune clé réelle.
process.env.NODE_ENV='test'; process.env.SUPABASE_URL='https://x.supabase.co'; process.env.SUPABASE_ANON_KEY='anon'; process.env.SUPABASE_SERVICE_ROLE_KEY='svc'; process.env.CRON_SECRET='cs';
const tokens={ expired:{user:null}, business:{user:'u1',founder:false}, founder_aal1:{user:'u2',founder:false}, founder_aal2:{user:'u3',founder:true} };
globalThis.fetch=async(u,o={})=>{u=String(u);const tok=((o.headers||{}).Authorization||'').replace('Bearer ','');const t=tokens[tok];
 const J=(b,s=200)=>new Response(JSON.stringify(b),{status:s,headers:{'content-type':'application/json'}});
 if(u.includes('/auth/v1/user')) return t&&t.user?J({id:t.user}):J({message:'jwt expired'},401);
 if(u.includes('/rpc/is_founder')) return J(!!(t&&t.founder));
 if(u.includes('/rest/v1/profiles')) return J([{role:'entreprise',is_founder:tok.startsWith('founder')}]);   // le profil dit « fondateur » même en aal1
 if(u.includes('/rpc/')) return J([]);
 return J({});};
const mk=()=>({s:0,b:null,setHeader(){},status(c){this.s=c;return this},json(j){this.b=j;return this},end(){return this}});
const run=async(h,req)=>{const r=mk();await h(req,r);return r;};
const hdr=(tok,extra={})=>({authorization:'Bearer '+tok,host:'h',...extra});
const health=(await import('../api/_h/health.js')).default, hub=(await import('../api/ai-hub.js')).default, weekly=(await import('../api/weekly-report.js')).default;
let fails=0; const check=(label,got,want)=>{const ok=got===want;if(!ok)fails++;console.log((ok?'PASS':'FAIL').padEnd(5),label.padEnd(62),got,ok?'':'(attendu '+want+')');};
for(const [name,h,method,body] of [['health',health,'GET',undefined],['ai-hub',hub,'POST',{action:'status'}],['weekly-report',weekly,'POST',{}]]){
  check(name+' : sans jeton',(await run(h,{method,headers:{host:'h'},body})).s,name==='weekly-report'?401:(name==='health'?401:403));
  check(name+' : jeton expiré',(await run(h,{method,headers:hdr('expired'),body})).s,name==='weekly-report'?401:(name==='health'?401:403));
  check(name+' : compte Business (non fondateur)',(await run(h,{method,headers:hdr('business'),body})).s,name==='weekly-report'?401:403);
  check(name+' : fondateur SANS MFA (aal1, MFA imposée)',(await run(h,{method,headers:hdr('founder_aal1'),body})).s,name==='weekly-report'?401:403);
}
check('ai-hub : mauvaise origine (même avec MFA)',(await run(hub,{method:'POST',headers:hdr('founder_aal2',{origin:'https://evil.com'}),body:{action:'status'}})).s,403);
const okHub=await run(hub,{method:'POST',headers:hdr('founder_aal2'),body:{action:'status'}});
check('ai-hub : fondateur AVEC MFA (aal2) passe le contrôle d\'accès',okHub.s===403||okHub.s===401?'refusé':'accepté','accepté');
const okH=await run(health,{method:'GET',headers:hdr('founder_aal2')});
check('health : fondateur AVEC MFA',okH.s,200);
process.exit(fails?1:0);
