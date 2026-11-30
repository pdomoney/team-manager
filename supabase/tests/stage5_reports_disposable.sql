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
 a uuid:='22222222-2222-4222-8222-222222222222';
 p uuid:='33333333-3333-4333-8333-333333333333';
 r jsonb; d jsonb;
begin
 if has_function_privilege('anon','public.tm_stage5_reports(uuid,text,text,text)','EXECUTE')
 or has_function_privilege('authenticated','public.tm_stage5_reports(uuid,text,text,text)','EXECUTE')
 or not has_function_privilege('service_role','public.tm_stage5_reports(uuid,text,text,text)','EXECUTE')
 then raise exception 'report RPC ACL';end if;
 r:=public.tm_stage5_reports(o,'stgeorge-mixed20','team_coach','team.read');
 if r->>'code' is distinct from 'ready' then raise exception 'staff scope %',r;end if;
 d:=r->'data';
 if d->>'teamId' is distinct from 'stgeorge-mixed20' or d->'counts'->>'sessions' is distinct from '4'
 or jsonb_array_length(d->'sessions')<>4 or d->'counts'->>'attendance' is distinct from '1'
 or d->'attendance'->0->>'status' is distinct from 'late'
 or d->'availability'->0->>'response' is distinct from 'yes'
 or not exists(select 1 from jsonb_array_elements(d->'sessions') s where s->>'id'='session-training' and s->>'date'='2026-11-29')
 or exists(select 1 from jsonb_array_elements(d->'sessions') s where s->>'id'='session-other')
 then raise exception 'source reconciliation %',d;end if;
 if d->'matches'->0->>'reason' is distinct from 'unlinked' or d->'matches'->0->'homeScore' is distinct from 'null'::jsonb
 then raise exception 'unverified score %',d->'matches';end if;
 r:=public.tm_stage5_reports(o,'other-team','team_coach','team.read');
 if r->>'code' is distinct from 'scope-denied' then raise exception 'cross-team %',r;end if;
 r:=public.tm_stage5_reports(a,'stgeorge-mixed20','team_assistant','team.read');
 if r->>'code' is distinct from 'scope-denied' then raise exception 'assistant %',r;end if;
 r:=public.tm_stage5_reports(p,'stgeorge-mixed20','team_player','team.read');
 if r->>'code' is distinct from 'scope-denied' then raise exception 'player %',r;end if;
 r:=public.tm_stage5_reports(a,null,null,'owner.read');
 if r->>'code' is distinct from 'scope-denied' then raise exception 'non-owner %',r;end if;
 r:=public.tm_stage5_reports(o,null,null,'owner.read');
 if r->>'code' is distinct from 'ready' or r->'data'->>'scope' is distinct from 'platform'
 or r->'data' ? 'members' or r->'data' ? 'attendance' or r->'data' ? 'sessions' or r->'data' ? 'teamId'
 then raise exception 'owner privacy %',r;end if;
 r:=public.tm_stage5_reports(o,'stgeorge-mixed20','team_coach','owner.read');
 if r->>'code' is distinct from 'scope-denied' then raise exception 'mixed scope %',r;end if;
 raise notice 'PASS exact-team reporting, date, missing scores, source counts, role and platform privacy';
end $$;
rollback;
