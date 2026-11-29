-- ⚠️ Test : base de test uniquement.
\pset tuples_only on
\set ON_ERROR_STOP off
insert into auth.users(id,email) values ('99999999-9999-4999-8999-999999999999','f@x.com') on conflict do nothing;
insert into profiles(id,email,name,role,is_founder) values ('99999999-9999-4999-8999-999999999999','f@x.com','F','candidat',true) on conflict (id) do update set is_founder=true;
\echo [1] anon / authenticated : refus
set role authenticated; select public._agent_ai_hub(); select public.ai_hub_by_feature(30); reset role;
\echo [2] etat normal (aucun bloque) : pas d alerte
delete from notifications where type='ai_hub';
select public._agent_ai_hub();
\echo [3] groq bloque + gemini a 90 pct : 2 alertes, dedupe au 2e passage
update ai_providers set blocked_until=now()+interval '1 hour', blocked_reason='quota' where id='groq';
insert into ai_provider_usage(day,provider,requests) values ((now() at time zone 'utc')::date,'gemini',190) on conflict (day,provider) do update set requests=190;
select public._agent_ai_hub(); select public._agent_ai_hub();
select message from notifications where type='ai_hub' order by message;
\echo [4] tous bloques : alerte critique
update ai_providers set blocked_until=now()+interval '1 hour', blocked_reason='x' where role<>'off';
select public._agent_ai_hub();
select count(*) from notifications where type='ai_hub' and message like '🚨%';
\echo [5] agents_daily_run integre le champ ai_hub
select (public.agents_daily_run())->'ai_hub';
\echo [6] par fonctionnalite
insert into ai_usage(feature,provider,model,input_tokens,output_tokens) values ('chatbot','gemini','m',10,20),('chatbot','gemini','m',5,5),('',  'groq','m',1,1);
select public.ai_hub_by_feature(30);
\echo nettoyage
update ai_providers set blocked_until=null, blocked_reason=''; delete from ai_provider_usage where provider='gemini' and requests=190; delete from notifications where type='ai_hub'; delete from ai_usage where model='m'; delete from profiles where id='99999999-9999-4999-8999-999999999999'; delete from auth.users where id='99999999-9999-4999-8999-999999999999';
