const calls=[]; let role='entreprise', founderFlag=false, useAi='ok';
const J=(o,st=200)=>({ok:st<400,status:st,json:async()=>o,text:async()=>typeof o==='string'?o:JSON.stringify(o)});
globalThis.fetch=async(u,o={})=>{u=String(u);calls.push(u.replace(/^https?:\/\/[^/]+/,'')+' '+(o.body||'').slice(0,80));
 if(u.includes('/auth/v1/user'))return J({id:'u1'});
 if(u.includes('/rest/v1/profiles'))return J([{role,is_founder:founderFlag}]);
 if(u.includes('rpc/is_founder'))return J(founderFlag);
 if(u.includes('rpc/use_ai')){ if(useAi==='ok')return J(null); return J('{"message":"'+useAi+'"}',400);}
 if(u.includes('rpc/log_ai_usage'))return J(null);
 if(u.includes('api.anthropic.com'))return J({content:[{type:'text',text:'ok'}],usage:{input_tokens:12,output_tokens:5},model:'claude-x'});
 return J({},404);};
Object.assign(process.env,{ANTHROPIC_API_KEY:'k',SUPABASE_SERVICE_ROLE_KEY:'svc'});
const h=(await import('../api/ai.js')).default;
const mk=()=>({code:0,body:null,headers:{},setHeader(k,v){this.headers[k]=v},status(c){this.code=c;return this},json(b){this.body=b;return this},end(){return this}});
let n=0;
async function go(label,feature,extra={}){const r=mk();await h({method:'POST',headers:{authorization:'Bearer t',host:'h'},body:{messages:[{role:'user',content:'hi'}],feature,...extra}},r);console.log(label.padEnd(44),r.code,r.body&&r.body.error?r.body.error.message.slice(0,60):'OK');return r}
await go('entreprise, aiAnalysis, droit ok','aiAnalysis');
console.log('  usage logge :',calls.filter(c=>c.includes('log_ai_usage')).pop());
await go('entreprise, SANS feature (contournement)','');
await go('entreprise, feature inventee','hack');
useAi='feature_locked:aiChatbot'; await go('entreprise, chatbot non inclus','aiChatbot');
useAi='quota_exceeded:aiRequests'; await go('entreprise, quota atteint','aiAnalysis');
useAi='ok'; await go('entreprise, cvParsing (hors forfait)','cvParsing');
role='candidat'; await go('candidat, cvParsing','cvParsing'); await go('candidat, aiAnalysis','aiAnalysis');
role='entreprise'; founderFlag=true; await go('fondateur, sans feature','');
