-- ⚠️ Test : base de test uniquement.
\pset tuples_only on
\set ON_ERROR_STOP off
\echo [1] seed : 5 fournisseurs, gemini principal
select string_agg(id||':'||role, ' ' order by priority) from ai_providers;
\echo [2] un utilisateur connecte / anon ne lit rien et n appelle rien
set role authenticated; select count(*) from ai_providers; select public.ai_hub_config(); select public.ai_hub_save('gemini','{"role":"off"}'::jsonb,null);
reset role; set role anon; select count(*) from ai_providers; select public.ai_hub_stats(7);
reset role;
\echo [3] save : cle chiffree enregistree, jamais renvoyee en clair par stats
select public.ai_hub_save('gemini','{"key_enc":"v1:abc:def:ghi","key_last4":"WXYZ","model":"gemini-2.5-flash","daily_limit":100}'::jsonb,null);
select key_last4, daily_limit from ai_providers where id='gemini';
select (public.ai_hub_stats(7))::text like '%v1:abc%';
\echo [4] validations : role, modele, url http, mode
select public.ai_hub_save('gemini','{"role":"x"}'::jsonb,null);
select public.ai_hub_save('gemini','{"model":"a b;drop"}'::jsonb,null);
select public.ai_hub_save('ollama','{"base_url":"http://x.com"}'::jsonb,null);
select public.ai_hub_save('ollama','{"base_url":"https://ollama.exemple.com"}'::jsonb,null);
select public.ai_hub_save('nope','{}'::jsonb,null);
\echo [5] record : succes, erreur 429 => blocage ; config reflète
select public.ai_hub_record('gemini',true,10,20,null,null,null);
select public.ai_hub_record('gemini',false,0,0,'429 quota',now()+interval '1 day','Quota journalier épuisé');
select (public.ai_hub_config()->0->>'id')||' bloque:'||((public.ai_hub_config()->0->>'blocked_until') is not null)||' req:'||(public.ai_hub_config()->0->'today'->>'requests') ;
\echo [6] deblocage + evenements
select public.ai_hub_unblock('gemini',null);
select blocked_until is null from ai_providers where id='gemini';
select kind,count(*) from ai_hub_events group by 1 order by 1;
\echo [7] autorisation payante tracee
select public.ai_hub_save('groq','{"mode":"paid_ok"}'::jsonb,null);
select mode, paid_authorized_at is not null from ai_providers where id='groq';
select public.ai_hub_save('groq','{"mode":"free"}'::jsonb,null);
select mode, paid_authorized_at is null from ai_providers where id='groq';
