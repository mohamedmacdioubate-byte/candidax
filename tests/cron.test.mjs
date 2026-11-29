process.env.SUPABASE_URL='https://x.supabase.co';process.env.SUPABASE_SERVICE_ROLE_KEY='srv';process.env.SUPABASE_ANON_KEY='anon';process.env.CRON_SECRET='cs';
let fail=process.argv[2]||'';const logs=[];
globalThis.fetch=async(u,o)=>{u=String(u);const b=o&&o.body?JSON.parse(o.body):{};
 if(u.includes('/rpc/agent_log')){logs.push(b.p_agent+':'+(b.p_ok?'ok':'FAIL')+(b.p_detail?':'+b.p_detail.slice(0,50):''));return new Response('null',{status:200,headers:{'content-type':'application/json'}});}
 if(u.includes('/rpc/agents_daily_run')) return fail==='sql'?new Response('{"message":"function not found"}',{status:404,headers:{'content-type':'application/json'}}):new Response('{"billing":{}}',{status:200,headers:{'content-type':'application/json'}});
 if(u.includes('/rpc/notif_digest_claim')) return new Response('[]',{status:200,headers:{'content-type':'application/json'}});
 if(u.includes('/rpc/') ) return new Response('[]',{status:200,headers:{'content-type':'application/json'}});
 return new Response('{}',{status:200,headers:{'content-type':'application/json'}});};
const h=(await import('/home/claude/candidax/api/agents-cron.js')).default;
const res={s:0,setHeader(){},status(c){this.s=c;return this},json(j){this.b=j;return this}};
await h({headers:{authorization:'Bearer cs'}},res);console.log('cas normal:',res.s,logs.join(' | '));
logs.length=0;fail='sql';const r2={s:0,setHeader(){},status(c){this.s=c;return this},json(j){this.b=j;return this}};await h({headers:{authorization:'Bearer cs'}},r2);console.log('SQL non a jour:',r2.s,logs.join(' | '));
const r3={s:0,setHeader(){},status(c){this.s=c;return this},json(j){this.b=j;return this}};await h({headers:{authorization:'Bearer nope'}},r3);console.log('sans secret:',r3.s);
