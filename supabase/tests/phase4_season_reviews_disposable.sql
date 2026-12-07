-- Synthetic only. Run in disposable PostgreSQL; roll back fixtures.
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
insert into tm_private.role_grants(grant_id,user_id,team_id,role,status,approved_by,approved_at)
 values('review-manager','22222222-2222-4222-8222-222222222222','stgeorge-mixed20','team_manager','active','11111111-1111-4111-8111-111111111111',now());
do $$
declare
 proposer uuid:='11111111-1111-4111-8111-111111111111';
 reviewer uuid:='22222222-2222-4222-8222-222222222222';
 outsider uuid:='44444444-4444-4444-8444-444444444444';
 team text:='stgeorge-mixed20'; rid text:=repeat('d',32);
 r jsonb; proposal jsonb; detail jsonb; confirmation jsonb; original jsonb;
begin
 if has_function_privilege('anon','public.tm_phase4_season_review(uuid,text,text,text,jsonb)','EXECUTE')
 or has_function_privilege('authenticated','public.tm_phase4_season_review(uuid,text,text,text,jsonb)','EXECUTE')
 or not has_function_privilege('service_role','public.tm_phase4_season_review(uuid,text,text,text,jsonb)','EXECUTE')
 then raise exception 'review ACL';end if;
 r:=public.tm_phase4_season_plan(proposer,team,'team_coach','season.read','{}');
 proposal:=jsonb_build_object('sourceTeamId',team,'sourceSeasonRef','2027','targetSeasonRef','2028',
 'start','2028-01-01','end','2028-11-30','expectedRevision',r->'data'->'snapshot'->>'revision',
 'requestId',rid,'returning','[{"personId":"player-p","jerseyNo":"7"}]'::jsonb,
 'staff','["grant-founder-coach","review-manager"]'::jsonb,'keepTrainingDefaults',true);
 r:=public.tm_phase4_season_plan(proposer,team,'team_coach','season.plan',proposal);
 if r->>'code' is distinct from 'committed' then raise exception 'plan seed %',r;end if;
 original:=jsonb_build_array((select jsonb_agg(to_jsonb(t) order by team_id) from tm_private.teams t),
 (select jsonb_agg(to_jsonb(g) order by grant_id) from tm_private.role_grants g),
 (select jsonb_agg(to_jsonb(p) order by team_id,person_id) from tm_private.participations p),
 (select jsonb_agg(to_jsonb(s) order by session_id) from tm_private.sessions s));
 detail:=jsonb_build_object('requestId',rid);
 r:=public.tm_phase4_season_review(proposer,team,'team_coach','season.detail',detail);
 if r->'data'->>'canReview' is distinct from 'false' or r->'data'->>'proposedByMe' is distinct from 'true'
 then raise exception 'self review UI boundary %',r;end if;
 r:=public.tm_phase4_season_review(reviewer,team,'team_manager','season.detail',detail);
 if r->'data'->>'canReview' is distinct from 'true' or r->'data'->'returning'->0->>'jerseyNo' is distinct from '7'
 or jsonb_array_length(r->'data'->'staff')<>2 then raise exception 'review detail %',r;end if;
 confirmation:=detail||jsonb_build_object('expectedRevision',r->'data'->>'reviewRevision','confirmed',true);
 if public.tm_phase4_season_review(proposer,team,'team_coach','season.review',confirmation)->>'code' is distinct from 'role-denied'
 or public.tm_phase4_season_review(outsider,team,'team_manager','season.detail',detail)->>'code' is distinct from 'scope-denied'
 or public.tm_phase4_season_review(reviewer,'other-team','team_manager','season.detail',detail)->>'code' is distinct from 'scope-denied'
 or public.tm_phase4_season_review(reviewer,team,'team_manager','season.review',confirmation||'{"activate":true}')->>'code' is distinct from 'invalid-request'
 or public.tm_phase4_season_review(reviewer,team,'team_manager','season.review',confirmation||jsonb_build_object('expectedRevision',repeat('e',64)))->>'code' is distinct from 'stale-version'
 then raise exception 'review negative cases';end if;
 r:=public.tm_phase4_season_review(reviewer,team,'team_manager','season.review',confirmation);
 if r->>'code' is distinct from 'committed' or r->'data'->>'reviewState' is distinct from 'reviewed'
 or public.tm_phase4_season_review(reviewer,team,'team_manager','season.review',confirmation) is distinct from r
 or (select count(*) from tm_private.season_rollover_reviews)<>1
 then raise exception 'review receipt %',r;end if;
 if original is distinct from jsonb_build_array((select jsonb_agg(to_jsonb(t) order by team_id) from tm_private.teams t),
 (select jsonb_agg(to_jsonb(g) order by grant_id) from tm_private.role_grants g),
 (select jsonb_agg(to_jsonb(p) order by team_id,person_id) from tm_private.participations p),
 (select jsonb_agg(to_jsonb(s) order by session_id) from tm_private.sessions s))
 then raise exception 'review changed operational state';end if;
 insert into tm_private.team_preferences(team_id,training_venue,version) values(team,'Changed venue',1);
 r:=public.tm_phase4_season_review(reviewer,team,'team_manager','season.detail',detail);
 if r->'data'->>'reviewState' is distinct from 'stale'
 or r->'data'->>'canReview' is distinct from 'true'
 or public.tm_phase4_season_review(reviewer,team,'team_manager','season.review',confirmation)->>'code' is distinct from 'stale-version'
 then raise exception 'training change does not invalidate review %',r;end if;
 confirmation:=detail||jsonb_build_object('expectedRevision',r->'data'->>'reviewRevision','confirmed',true);
 r:=public.tm_phase4_season_review(reviewer,team,'team_manager','season.review',confirmation);
 if r->>'code' is distinct from 'committed' then raise exception 're-review %',r;end if;
 update tm_private.role_grants set status='revoked' where grant_id='review-manager';
 r:=public.tm_phase4_season_review(proposer,team,'team_coach','season.detail',detail);
 if r->'data'->>'reviewState' is distinct from 'selection-unavailable' or r->'data'->>'canReview' is distinct from 'false'
 or public.tm_phase4_season_review(reviewer,team,'team_manager','season.review',confirmation)->>'code' is distinct from 'scope-denied'
 then raise exception 'revoked selected reviewer %',r;end if;
 raise notice 'PASS independent review, no grants, exact scope, stale review, revocation, replay and unchanged operational rows';
end $$;
rollback;
