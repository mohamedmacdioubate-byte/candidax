-- ⚠️ Test : base de test uniquement.
\pset tuples_only on
\set ON_ERROR_STOP off
delete from agent_runs; delete from notifications where type='agent_status';
insert into auth.users(id,email) values ('99999999-9999-4999-8999-999999999999','f@x.com') on conflict do nothing;
insert into profiles(id,email,name,role,is_founder) values ('99999999-9999-4999-8999-999999999999','f@x.com','F','candidat',true) on conflict (id) do update set is_founder=true;
\echo [1] anon/authenticated : aucun acces direct
set role authenticated; select public.agent_log('x',true,1,''); select count(*) from agent_runs; reset role;
\echo [2] non fondateur refuse
select set_config('request.jwt.claim.sub','22222222-2222-4222-8222-222222222222',false); set role authenticated; select public.founder_agent_status(); reset role;
\echo [3] execution : 4 agents SQL enregistres OK
select public.agents_daily_run() ? 'ai_hub';
select agent, ok from agent_runs order by agent;
\echo [4] un agent qui plante est isole et enregistre en echec + alerte fondateur
create or replace function public._agent_scan() returns jsonb language plpgsql as $$ begin raise exception 'panne simulee'; end $$;
select public.agents_daily_run() ? 'billing';
select agent, ok, detail from agent_runs order by id desc limit 5;
select message from notifications where type='agent_status';
\echo [5] statut fondateur : jamais execute / ok / echec
select public.agent_log('weekly', true, 12, 'rapport enregistré');
select set_config('request.jwt.claim.sub','99999999-9999-4999-8999-999999999999',false); set role authenticated;
select (x->>'agent')||' ok='||coalesce(x->>'last_ok','jamais')||' runs='||(x->>'runs')||' fails='||(x->>'fails') from jsonb_array_elements(public.founder_agent_status()) x;
reset role;
\echo nettoyage (restaure le vrai _agent_scan en relancant le script 16 si besoin)
delete from agent_runs; delete from notifications where type='agent_status'; delete from profiles where id='99999999-9999-4999-8999-999999999999'; delete from auth.users where id='99999999-9999-4999-8999-999999999999'; select set_config('request.jwt.claim.sub','',false);
