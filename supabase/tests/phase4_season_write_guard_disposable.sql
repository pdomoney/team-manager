-- Disposable PostgreSQL: explicit synthetic linked scopes, no live data.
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
declare
 actor uuid:='11111111-1111-4111-8111-111111111111';
 reviewer uuid:='22222222-2222-4222-8222-222222222222';
 old_team text:='stgeorge-mixed20'; next_team text:='synthetic-2028';
 r jsonb; cmd text; missing text;
begin
 select string_agg(c.table_name,', ' order by c.table_name) into missing
 from information_schema.columns c
 where c.table_schema='tm_private' and c.column_name='team_id' and c.table_name not in ('teams','audit_events')
 and not exists(select 1 from pg_trigger t join pg_class cl on cl.oid=t.tgrelid
  join pg_namespace ns on ns.oid=cl.relnamespace where ns.nspname='tm_private'
   and cl.relname=c.table_name and t.tgname='phase4_operational_history_guard' and not t.tgisinternal);
 if missing is not null then raise exception 'unprotected team tables %',missing;end if;
 if has_function_privilege('service_role','tm_private.phase4_archived_scope_locked(text)','EXECUTE')
 or has_function_privilege('authenticated','tm_private.phase4_guard_operational_history()','EXECUTE')
 then raise exception 'history guard ACL';end if;
 -- Before linkage, existing behaviour stays unchanged.
 update tm_private.sessions set title='Before rollover' where session_id='session-training';
 insert into tm_private.plays(play_id,team_id,publication_state,published_revision_id)
 values('fictional-play',old_team,'published','fictional-revision');
 insert into tm_private.play_revisions(revision_id,play_id,revision_number,status,e5_payload,created_by)
 values('fictional-revision','fictional-play',1,'published','{"name":"Example"}',actor);
 insert into tm_private.play_contributions(contribution_id,team_id,play_id,revision_id,author_id,author_label,
  policy_id,consent_version,sport,play,state)
 values('contribution-'||repeat('a',32),old_team,'fictional-play','fictional-revision',actor,'Fictional Coach',
  'fictional-stg3d5-policy','explicit-contribution-v1','oztag','{"name":"Example"}','submitted');
 insert into tm_private.team_jerseys(issue_id,team_id,person_id,season_ref,jersey_no,recorded_by)
 values('jersey-'||repeat('a',32),old_team,'player-p','2027','7',actor);
 insert into tm_private.teams(team_id,club_ref,sport_ref,season_ref,status)
 values(next_team,'St George Oztag','oztag','2028','active');
 insert into tm_private.role_grants(grant_id,user_id,team_id,role,status,approved_by,approved_at)
 values('new-coach',actor,next_team,'team_coach','active',reviewer,now());
 insert into tm_private.team_season_links values(old_team,old_team,'2027'),(old_team,next_team,'2028');
 update tm_private.teams set status='archived' where team_id=old_team;
 -- Older Worker/RPC writes and direct scoped table writes must not change
 -- history. A failed statement rolls back in its subtransaction.
 foreach cmd in array array[
  'update tm_private.sessions set title=''Changed'' where session_id=''session-training''',
  'update tm_private.sessions set team_id=''synthetic-2028'' where session_id=''session-training''',
  'delete from tm_private.sessions where session_id=''session-no-roll''',
  'insert into tm_private.sessions(session_id,team_id,kind) values(''late-old'',''stgeorge-mixed20'',''training'')',
  'update tm_private.play_revisions set e5_payload=''{}'' where revision_id=''fictional-revision''',
  'update tm_private.plays set publication_state=''draft'' where play_id=''fictional-play''',
  'update tm_private.team_jerseys set jersey_no=''99'' where team_id=''stgeorge-mixed20''',
  'update tm_private.teams set status=''active'' where team_id=''stgeorge-mixed20''',
  'update tm_private.teams set season_ref=''2029'' where team_id=''synthetic-2028''',
  'update tm_private.role_grants set role=''team_manager'' where grant_id=''synthetic-assistant''',
  'update tm_private.play_contributions set author_label=''Changed'' where play_id=''fictional-play'''
 ] loop
  begin
   execute cmd;
   raise exception 'history write unexpectedly permitted: %',cmd;
  exception when sqlstate '55000' then null;
  end;
 end loop;
 r:=public.tm_stage3d5_team(actor,old_team,'team_coach','settings.read','{}');
 if r->>'code' is distinct from 'scope-denied' then raise exception 'old RPC accepted archived context %',r;end if;
 -- New season and unrelated unlinked team remain writable.
 insert into tm_private.sessions(session_id,team_id,kind) values('new-training',next_team,'training');
 update tm_private.sessions set title='Unrelated active scope' where session_id='session-other';
 -- Keep privacy/security withdrawal possible but no mutation of the original
 -- contribution payload or historic grant's authority.
 update tm_private.play_contributions set state='withdrawn',withdrawn_at=now() where play_id='fictional-play';
 update tm_private.role_grants set status='revoked' where grant_id='synthetic-assistant';
 if (select state from tm_private.play_contributions where play_id='fictional-play')<>'withdrawn'
 or (select status from tm_private.role_grants where grant_id='synthetic-assistant')<>'revoked'
 or (select title from tm_private.sessions where session_id='session-training')<>'Before rollover'
 or (select jersey_no from tm_private.team_jerseys where team_id=old_team)<>'7'
 then raise exception 'guard or withdrawal mismatch';end if;
 begin
  update tm_private.role_grants set status='active' where grant_id='synthetic-assistant';
  raise exception 'old grant reactivation permitted';
 exception when sqlstate '55000' then null;
 end;
 raise notice 'PASS complete team_id inventory, old RPC denial, direct and indirect write protection, immutable identifiers and security exceptions';
end $$;
rollback;
