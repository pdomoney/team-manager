-- Synthetic only. Run after all current migrations.
begin;
-- Previous disposable first-team test left unrelated synthetic rows.
-- Clear only inside this rollback transaction, never on the real project.
truncate table tm_private.accounts,tm_private.teams,tm_private.persons cascade;
delete from auth.users;
alter table auth.users add column if not exists email text;
insert into auth.users(id,email,email_confirmed_at) values
('11111111-1111-4111-8111-111111111111','owner@fictional.test',now()),
('22222222-2222-4222-8222-222222222222','manager@fictional.test',now()),
('33333333-3333-4333-8333-333333333333','player@fictional.test',now()),
('44444444-4444-4444-8444-444444444444','outsider@fictional.test',now());
insert into tm_private.accounts(user_id,status) values
('11111111-1111-4111-8111-111111111111','active'),
('44444444-4444-4444-8444-444444444444','active');
insert into tm_private.teams(team_id,club_ref,sport_ref,season_ref,status)
values('stgeorge-mixed20','St George Oztag','oztag','2027','active'),
 ('other-team','Other Club','oztag','2027','active');
insert into tm_private.founder_bootstrap(id,user_id,evidence_ref,adult_attested,
 first_team_id,first_coach_grant_id) values
 (1,'11111111-1111-4111-8111-111111111111',
 'evidence-ref/fictional-owner-attestation',true,
 'stgeorge-mixed20','grant-founder-coach');
insert into tm_private.platform_operator_grants(user_id,status,approved_at,founder_bootstrap_id)
 values('11111111-1111-4111-8111-111111111111','active',now(),1);
insert into tm_private.role_grants(grant_id,user_id,team_id,role,status,approved_at,founder_bootstrap_id)
 values('grant-founder-coach','11111111-1111-4111-8111-111111111111',
 'stgeorge-mixed20','team_coach','active',now(),1);
insert into tm_private.registration_policy_versions(
 policy_id,terms_version,terms_sha256,terms_url,
 privacy_version,privacy_sha256,privacy_url,status,reviewed_by,
 approved_at,approval_ref) values(
 'fictional-stg3d5-policy','terms-v1',repeat('a',64),
 'https://policies.example.test/terms-v1',
 'privacy-v1',repeat('b',64),'https://policies.example.test/privacy-v1',
 'active','11111111-1111-4111-8111-111111111111',now(),
 'evidence-ref/fictional-owner-approval');
insert into tm_private.registration_acceptances(
 user_id,policy_id,terms_accepted,privacy_acknowledged,marketing_opt_in)
 values('11111111-1111-4111-8111-111111111111','fictional-stg3d5-policy',
 true,true,false);
insert into tm_private.persons(person_id,lifecycle) values('player-p','active');
insert into tm_private.participations(team_id,person_id,status,verified_by,verified_at)
 values('stgeorge-mixed20','player-p','active',
 '11111111-1111-4111-8111-111111111111',now());

insert into tm_private.accounts(user_id,status) values
 ('22222222-2222-4222-8222-222222222222','active'),('33333333-3333-4333-8333-333333333333','active');
insert into tm_private.registration_adult_reviews(user_id,reviewed_by,reviewed_at,evidence_ref,state)
 select user_id,'11111111-1111-4111-8111-111111111111',now(),'evidence-ref/synthetic-assignment-review','approved'
 from tm_private.accounts where user_id in ('22222222-2222-4222-8222-222222222222','33333333-3333-4333-8333-333333333333');
insert into tm_private.registration_acceptances(user_id,policy_id,terms_accepted,privacy_acknowledged,marketing_opt_in)
 select user_id,'fictional-stg3d5-policy',true,true,false from tm_private.accounts
 where user_id in ('22222222-2222-4222-8222-222222222222','33333333-3333-4333-8333-333333333333');
insert into tm_private.account_person_links(user_id,person_id,status,verified_by,verified_at)
 values('33333333-3333-4333-8333-333333333333','player-p','verified','11111111-1111-4111-8111-111111111111',now());
insert into tm_private.role_grants(grant_id,user_id,team_id,role,status,approved_by,approved_at)
 values('synthetic-assistant','22222222-2222-4222-8222-222222222222','stgeorge-mixed20','team_assistant','active','11111111-1111-4111-8111-111111111111',now()),
 ('synthetic-player','33333333-3333-4333-8333-333333333333','stgeorge-mixed20','team_player','active','11111111-1111-4111-8111-111111111111',now());
insert into tm_private.sessions(session_id,team_id,kind,starts_at,status)
 values('session-training','stgeorge-mixed20','training',now()+interval '1 day','planned'),
 ('session-match','stgeorge-mixed20','match',now()+interval '2 days','planned'),
 ('session-other','other-team','training',now()+interval '1 day','planned');
do $$
declare
 o uuid:='11111111-1111-4111-8111-111111111111';
 a uuid:='22222222-2222-4222-8222-222222222222';
 p uuid:='33333333-3333-4333-8333-333333333333';
 t text:='stgeorge-mixed20'; cid text:='catalogue-0123456789abcdef0123456789abcdef';
 sid text:='contribution-0123456789abcdef0123456789abcdef';
 tid text:='template-0123456789abcdef0123456789abcdef';
 play jsonb:='{"id":"step","name":"Step","sport":"Oztag","players":{"LM":[24,46]},"moves":[]}'::jsonb;
 r jsonb; submit jsonb; edit jsonb; read_input jsonb; copy_input jsonb; pid text; rev text; adopted text;
begin
 if has_function_privilege('anon','public.tm_stage4_curated_catalogue(uuid,text,text,text,jsonb)','EXECUTE')
 or has_function_privilege('authenticated','public.tm_stage4_curated_catalogue(uuid,text,text,text,jsonb)','EXECUTE')
 or has_table_privilege('authenticated','tm_private.curated_template_revisions','SELECT')
 or has_table_privilege('service_role','tm_private.play_contributions','SELECT')
 then raise exception 'catalogue ACL';end if;
 r:=public.tm_stage4_curated_catalogue(a,null,null,'owner.list','{}');
 if r->>'code' is distinct from 'scope-denied' then raise exception 'non-owner %',r;end if;
 r:=public.tm_stage2_play_operation(o,t,'team_coach','play.draft.edit',t,
 jsonb_build_object('mutationId','synthetic-curate-create','expectedVersion',0,'command',jsonb_build_object('op','create','play',play)),repeat('a',64));
 if r->>'code' is distinct from 'committed' then raise exception 'create %',r;end if;
 pid:=r->>'resourceId';rev:=r->>'revisionId';
 submit:=jsonb_build_object('contributionId',sid,'playId',pid,'revisionId',rev,'consentVersion','explicit-contribution-v1');
 r:=public.tm_stage4_curated_catalogue(o,t,'team_coach','team.submit',submit);
 if r->>'code' is distinct from 'ineligible-source' then raise exception 'draft leak %',r;end if;
 r:=public.tm_stage2_play_operation(o,t,'team_coach','play.publish',pid,
 jsonb_build_object('mutationId','synthetic-curate-publish','expectedVersion',0,'revisionId',rev),repeat('b',64));
 if r->>'code' is distinct from 'committed' then raise exception 'publish %',r;end if;
 r:=public.tm_stage4_curated_catalogue(a,t,'team_assistant','team.submit',submit);
 if r->>'code' is distinct from 'role-denied' then raise exception 'assistant contribution %',r;end if;
 r:=public.tm_stage4_curated_catalogue(o,'other-team','team_coach','team.submit',submit);
 if r->>'code' is distinct from 'scope-denied' then raise exception 'cross-team contribution %',r;end if;
 r:=public.tm_stage4_curated_catalogue(o,t,'team_coach','team.submit',submit||'{"consentVersion":"missing"}');
 if r->>'code' is distinct from 'invalid-request' then raise exception 'missing consent %',r;end if;
 r:=public.tm_stage4_curated_catalogue(o,t,'team_coach','team.submit',submit);
 if r->>'code' is distinct from 'ready' then raise exception 'submit %',r;end if;
 r:=public.tm_stage4_curated_catalogue(o,null,null,'owner.list','{}');
 if jsonb_array_length(r->'sources')<>1 or r->'sources'->0->>'sourceId' is distinct from sid then raise exception 'source list %',r;end if;
 edit:=jsonb_build_object('catalogueId',cid,'expectedVersion',0,'sourceType','contribution','sourceId',sid,
 'sourceVersion',1,'sport','oztag','state','draft','tags',jsonb_build_array('ruck'),'shortlisted',true,
 'reviewedPlay',play,'rightsConfirmed',true);
 r:=public.tm_stage4_curated_catalogue(o,null,null,'owner.save',edit||'{"rightsConfirmed":false}');
 if r->>'code' is distinct from 'ineligible-source' then raise exception 'unreviewed source %',r;end if;
 r:=public.tm_stage4_curated_catalogue(o,null,null,'owner.save',edit);
 if r->>'version' is distinct from '1' then raise exception 'curate %',r;end if;
 r:=public.tm_stage4_curated_catalogue(a,t,'team_assistant','team.list','{}');
 if jsonb_array_length(r->'records')<>0 then raise exception 'draft public %',r;end if;
 edit:=jsonb_build_object('catalogueId',cid,'expectedVersion',1,'state','free','tags',jsonb_build_array('ruck'),'shortlisted',true);
 r:=public.tm_stage4_curated_catalogue(o,null,null,'owner.update',edit);
 if r->>'version' is distinct from '2' then raise exception 'free %',r;end if;
 read_input:=jsonb_build_object('catalogueId',cid,'expectedVersion',2);
 r:=public.tm_stage4_curated_catalogue(a,t,'team_assistant','team.list','{}');
 if jsonb_array_length(r->'records')<>1 or r->'records'->0 ? 'authorRef' then raise exception 'public list projection %',r;end if;
 r:=public.tm_stage4_curated_catalogue(p,t,'team_player','team.read',read_input);
 if r->>'code' is distinct from 'role-denied' then raise exception 'player access %',r;end if;
 r:=public.tm_stage4_curated_catalogue(a,t,'team_assistant','team.read',read_input);
 if r->'play' is distinct from play then raise exception 'read %',r;end if;
 copy_input:=read_input||'{"mutationId":"synthetic-template-copy-001"}';
 r:=public.tm_stage4_curated_catalogue(a,t,'team_assistant','team.copy',copy_input);
 if r->>'code' is distinct from 'ready' then raise exception 'copy %',r;end if;
 adopted:=r->>'playId';
 r:=public.tm_stage4_curated_catalogue(a,t,'team_assistant','team.copy',copy_input);
 if r->>'playId' is distinct from adopted or adopted=pid or not exists(select 1 from tm_private.plays where play_id=adopted and publication_state='draft')
 then raise exception 'independent/idempotent draft %',r;end if;
 r:=public.tm_stage4_curated_catalogue(o,null,null,'owner.update',edit);
 if r->>'code' is distinct from 'stale-version' then raise exception 'stale write %',r;end if;
 r:=public.tm_stage4_curated_catalogue(o,null,null,'owner.update',edit||'{"expectedVersion":2,"state":"premium"}');
 if r->>'version' is distinct from '3' then raise exception 'premium %',r;end if;
 r:=public.tm_stage4_curated_catalogue(a,t,'team_assistant','team.read',read_input||'{"expectedVersion":3}');
 if r->>'code' is distinct from 'premium-locked' or r ? 'play' then raise exception 'premium leak %',r;end if;
 r:=public.tm_stage4_owner_templates(o,'template.create',jsonb_build_object('templateId',tid,'ownerAuthored',true,'play',play||'{"name":"Improved Step"}'));
 if r->>'code' is distinct from 'ready' then raise exception 'owner source %',r;end if;
 edit:=jsonb_build_object('catalogueId',cid,'expectedVersion',3,'sourceType','owner','sourceId',tid,'sourceVersion',1,
 'sport','oztag','state','free','tags','[]'::jsonb,'shortlisted',false,'reviewedPlay',play||'{"name":"Improved Step"}','rightsConfirmed',true);
 r:=public.tm_stage4_curated_catalogue(o,null,null,'owner.save',edit);
 if r->>'version' is distinct from '4' then raise exception 'replacement %',r;end if;
 r:=public.tm_stage4_curated_catalogue(o,null,null,'owner.read',read_input);
 if r->'play' is distinct from play then raise exception 'history changed %',r;end if;
 r:=public.tm_stage4_curated_catalogue(o,null,null,'owner.history',jsonb_build_object('catalogueId',cid));
 if jsonb_array_length(r->'records')<>4 then raise exception 'history %',r;end if;
 r:=public.tm_stage4_curated_catalogue(o,null,null,'owner.update',jsonb_build_object('catalogueId',cid,'expectedVersion',4,'state','withdrawn','tags','[]'::jsonb,'shortlisted',false));
 if r->>'version' is distinct from '5' then raise exception 'withdraw %',r;end if;
 r:=public.tm_stage4_curated_catalogue(a,t,'team_assistant','team.read',read_input||'{"expectedVersion":5}');
 if r->>'code' is distinct from 'scope-denied' then raise exception 'withdrawn read %',r;end if;
 if not exists(select 1 from tm_private.curated_template_adoptions where play_id=adopted and catalogue_version=2)
 or not exists(select 1 from tm_private.play_revisions where play_id=adopted and e5_payload->>'name'='Step')
 then raise exception 'prior copy/provenance changed';end if;
 r:=public.tm_stage4_curated_catalogue(o,t,'team_coach','team.withdraw',jsonb_build_object('sourceId',sid));
 if r->>'code' is distinct from 'ready' then raise exception 'withdraw contribution %',r;end if;
 r:=public.tm_stage4_curated_catalogue(o,null,null,'owner.source',jsonb_build_object('sourceType','contribution','sourceId',sid,'sourceVersion',1));
 if r->>'code' is distinct from 'ineligible-source' then raise exception 'withdrawn contribution exposed %',r;end if;
 raise notice 'PASS curated catalogue exact scope, consent, free copy, premium denial, revision history and withdrawal';
end $$;
rollback;
