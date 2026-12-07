-- Disposable PostgreSQL: synthetic explicit lineage only, never on production.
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

update tm_private.sessions set starts_at='2026-11-28T22:30:00Z',status='completed' where session_id='session-training';
insert into tm_private.team_attendance(session_id,team_id,person_id,attendance_status,recorded_by)
 values('session-training','stgeorge-mixed20','player-p','late','11111111-1111-4111-8111-111111111111');
insert into tm_private.availability(availability_id,session_id,team_id,person_id,response)
 values('report-rsvp','session-training','stgeorge-mixed20','player-p','yes');
insert into tm_private.sessions(session_id,team_id,kind,starts_at,status)
 values('session-no-roll','stgeorge-mixed20','training','2026-11-27T06:00:00Z','planned'),
 ('session-cancelled','stgeorge-mixed20','training','2026-11-26T06:00:00Z','cancelled');
do $$
declare o uuid:='11111111-1111-4111-8111-111111111111';
 reviewer uuid:='22222222-2222-4222-8222-222222222222';
 old_team text:='stgeorge-mixed20'; next_team text:='synthetic-2028';
 r jsonb; original jsonb;
begin
 if has_function_privilege('anon','public.tm_phase4_history_report(uuid,text,text,text,text)','EXECUTE')
 or has_function_privilege('authenticated','public.tm_phase4_history_report(uuid,text,text,text,text)','EXECUTE')
 or not has_function_privilege('service_role','public.tm_phase4_history_report(uuid,text,text,text,text)','EXECUTE')
 or has_function_privilege('service_role','tm_private.stage5_team_report_projection(text,text)','EXECUTE')
 then raise exception 'history ACL';end if;
 original:=public.tm_stage5_reports(o,old_team,'team_coach','team.read')->'data';
 if original->>'teamId' is distinct from old_team or original->'counts'->>'sessions' is distinct from '4'
 then raise exception 'existing report projection';end if;
 r:=public.tm_phase4_history_report(o,old_team,'team_coach','history.list',null);
 if r->'data'->'seasons' is distinct from '[]'::jsonb then raise exception 'unlinked history %',r;end if;
 insert into tm_private.teams(team_id,club_ref,sport_ref,season_ref,status)
 values(next_team,'St George Oztag','oztag','2028','active');
 insert into tm_private.role_grants(grant_id,user_id,team_id,role,status,approved_by,approved_at)
 values('synthetic-next-coach',o,next_team,'team_coach','active',reviewer,now());
 -- Even matching club, sport and explicit grants are insufficient without lineage.
 update tm_private.teams set status='archived' where team_id=old_team;
 if public.tm_phase4_history_report(o,next_team,'team_coach','history.read',old_team)->>'code' is distinct from 'scope-denied'
 then raise exception 'inferred lineage';end if;
 insert into tm_private.team_season_links(continuing_team_id,season_team_id,season_ref)
 values(old_team,old_team,'2027'),(old_team,next_team,'2028');
 r:=public.tm_phase4_history_report(o,next_team,'team_coach','history.list',null);
 if r->'data'->'seasons' is distinct from jsonb_build_array(jsonb_build_object('teamId',old_team,'season','2027','sport','oztag'))
 then raise exception 'explicit lineage %',r;end if;
 r:=public.tm_phase4_history_report(o,next_team,'team_coach','history.read',old_team);
 if r->>'code' is distinct from 'ready' or r->'data' is distinct from original
 then raise exception 'historical report differs from original %',r;end if;
 if public.tm_stage5_reports(o,old_team,'team_coach','team.read')->>'code' is distinct from 'scope-denied'
 or public.tm_phase4_history_report(o,next_team,'team_coach','history.read','other-team')->>'code' is distinct from 'scope-denied'
 or public.tm_phase4_history_report(reviewer,next_team,'team_coach','history.read',old_team)->>'code' is distinct from 'scope-denied'
 then raise exception 'history boundary';end if;
 update tm_private.teams set status='active' where team_id=old_team;
 if public.tm_phase4_history_report(o,next_team,'team_coach','history.read',old_team)->>'code' is distinct from 'scope-denied'
 then raise exception 'two active seasons';end if;
 update tm_private.teams set status='archived' where team_id=old_team;
 update tm_private.role_grants set status='revoked' where grant_id='grant-founder-coach';
 r:=public.tm_phase4_history_report(o,next_team,'team_coach','history.list',null);
 if r->'data'->'seasons' is distinct from '[]'::jsonb
 or public.tm_phase4_history_report(o,next_team,'team_coach','history.read',old_team)->>'code' is distinct from 'scope-denied'
 then raise exception 'revoked history grant';end if;
 update tm_private.role_grants set status='revoked' where grant_id='synthetic-next-coach';
 if public.tm_phase4_history_report(o,next_team,'team_coach','history.list',null)->>'code' is distinct from 'scope-denied'
 then raise exception 'revoked current grant';end if;
 raise notice 'PASS explicit historical lineage, original report equality, direct ACL and live grant revocation';
end $$;
rollback;
