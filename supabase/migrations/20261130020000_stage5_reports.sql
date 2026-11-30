-- Additive read-only reporting boundary. Existing data and RPCs are unchanged.
begin;
create function public.tm_stage5_reports(p_actor uuid,p_team text,p_role text,p_action text)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare gate jsonb; result jsonb; season text; sport text; members jsonb; sessions jsonb;
 attendance jsonb; availability jsonb; duties jsonb; competitions jsonb; fixtures jsonb;
 matches jsonb; selections jsonb; jerseys jsonb; plays jsonb; assignments jsonb; adoptions jsonb;
 messages jsonb; counts jsonb; n bigint;
begin
 if p_actor is null or p_action is null or p_action not in ('team.read','owner.read')
 then return jsonb_build_object('ok',false,'code','invalid-request');end if;
 gate:=public.tm_stage3d3_registration(p_actor,'status',null,false,false,false);
 if gate->>'canProceed' is distinct from 'true' then return jsonb_build_object('ok',false,'code','scope-denied');end if;
 if p_action='owner.read' then
  if p_team is not null or p_role is not null or not tm_private.stage3d4_owner_policy_ready(p_actor)
  then return jsonb_build_object('ok',false,'code','scope-denied');end if;
  -- Operational counts only: no player identities, attendance, scores, private plays
  -- or team-level breakdowns. Public/commercial catalogue metadata is separate.
  select jsonb_build_object(
   'activeAccounts',(select count(*) from tm_private.accounts where status='active'),
   'activeTeams',(select count(*) from tm_private.teams where status='active'),
   'invitations',(select count(*) from tm_private.team_invitations),
   'pendingInvitations',(select count(*) from tm_private.team_invitations where status in ('proposed','approved','claimed') and expires_at>now()),
   'activatedInvitations',(select count(*) from tm_private.team_invitations where status='activated'),
   'ownerTemplates',(select count(*) from tm_private.owner_play_templates where owner_id=p_actor and state='active'),
   'submittedContributions',(select count(*) from tm_private.play_contributions where state='submitted'),
   'withdrawnContributions',(select count(*) from tm_private.play_contributions where state='withdrawn'),
   'freeTemplates',(select count(*) from (select distinct on(catalogue_id) * from tm_private.curated_template_revisions order by catalogue_id,version desc) c
      where c.state='free' and (c.source_type<>'contribution' or exists(select 1 from tm_private.play_contributions s where s.contribution_id=c.source_id and s.state='submitted'))),
   'premiumTemplates',(select count(*) from (select distinct on(catalogue_id) * from tm_private.curated_template_revisions order by catalogue_id,version desc) c
      where c.state='premium' and (c.source_type<>'contribution' or exists(select 1 from tm_private.play_contributions s where s.contribution_id=c.source_id and s.state='submitted'))),
   'templateAdoptions',(select count(*) from tm_private.curated_template_adoptions)
  ) into result;
  return jsonb_build_object('ok',true,'code','ready','data',jsonb_build_object('scope','platform','asOf',now(),'metrics',result));
 end if;
 if p_team is null or p_role is null or p_role not in ('team_coach','team_manager')
 or not tm_private.stage3d5_staff(p_actor,p_team,p_role)
 then return jsonb_build_object('ok',false,'code','scope-denied');end if;
 select t.season_ref,t.sport_ref into season,sport from tm_private.teams t where t.team_id=p_team and t.status='active';
 if not found then return jsonb_build_object('ok',false,'code','scope-denied');end if;
 -- Refuse a partial report rather than silently truncating any source.
 select jsonb_build_object(
  'members',(select count(*) from tm_private.participations where team_id=p_team),
  'sessions',(select count(*) from tm_private.sessions where team_id=p_team),
  'attendance',(select count(*) from tm_private.team_attendance where team_id=p_team),
  'availability',(select count(*) from tm_private.availability where team_id=p_team),
  'duties',(select count(*) from tm_private.duties where team_id=p_team),
  'competitions',(select count(*) from tm_private.team_competitions where team_id=p_team),
  'fixtures',(select count(*) from tm_private.team_competition_fixtures where team_id=p_team),
  'selections',(select count(*) from tm_private.team_match_selections where team_id=p_team),
  'jerseys',(select count(*) from tm_private.team_jerseys where team_id=p_team),
  'plays',(select count(*) from tm_private.plays where team_id=p_team and (p_role='team_coach' or publication_state='published')),
  'assignments',(select count(*) from tm_private.play_assignments a where a.team_id=p_team),
  'adoptions',(select count(*) from tm_private.curated_template_adoptions a where a.team_id=p_team and (p_role='team_coach' or exists(select 1 from tm_private.plays p where p.team_id=p_team and p.play_id=a.play_id and p.publication_state='published'))),
  'messages',(select count(*) from tm_private.team_message_log where team_id=p_team)
 ) into counts;
 if (counts->>'sessions')::bigint>1000 or (counts->>'members')::bigint>500
 or exists(select 1 from jsonb_each_text(counts) k where k.value::bigint>20000)
 then return jsonb_build_object('ok',false,'code','report-capacity');end if;
 -- One row per person; ambiguity is reason-coded, never guessed by name.
 select coalesce(jsonb_agg(jsonb_build_object('personId',p.person_id,'status',p.status,
  'name',case when names.n=1 then names.name else '' end,
  'nameReason',case when names.n=1 then 'verified' when names.n=0 then 'unverified' else 'ambiguous' end)
  order by p.person_id),'[]'::jsonb) into members
 from tm_private.participations p left join lateral (
  select count(*) n,min(a.display_name) name from tm_private.account_person_links l
  join tm_private.account_profiles a on a.user_id=l.user_id
  where l.person_id=p.person_id and l.status='verified' and l.verified_by<>l.user_id and length(trim(a.display_name))>0
 ) names on true where p.team_id=p_team;
 select coalesce(jsonb_agg(jsonb_build_object('id',s.session_id,'kind',s.kind,'date',
  case when s.starts_at is null then null else (s.starts_at at time zone 'Australia/Sydney')::date end,
  'title',s.title,'status',s.status,'version',s.resource_version) order by s.starts_at,s.session_id),'[]'::jsonb)
 into sessions from tm_private.sessions s where s.team_id=p_team;
 select coalesce(jsonb_agg(jsonb_build_object('sessionId',a.session_id,'personId',a.person_id,'status',a.attendance_status)
  order by a.session_id,a.person_id),'[]'::jsonb) into attendance from tm_private.team_attendance a where a.team_id=p_team;
 select coalesce(jsonb_agg(jsonb_build_object('sessionId',a.session_id,'personId',a.person_id,'response',a.response)
  order by a.session_id,a.person_id),'[]'::jsonb) into availability from tm_private.availability a where a.team_id=p_team;
 select coalesce(jsonb_agg(jsonb_build_object('id',d.duty_id,'sessionId',d.session_id,'personId',d.person_id,
  'name',case when names.n=1 then names.name else '' end,'status',d.status,'response',d.response,'type',d.duty_type)
  order by d.duty_id),'[]'::jsonb) into duties
 from tm_private.duties d left join lateral (
  select count(*) n,min(a.display_name) name from tm_private.account_person_links l
  join tm_private.account_profiles a on a.user_id=l.user_id
  where l.person_id=d.person_id and l.status='verified' and l.verified_by<>l.user_id and length(trim(a.display_name))>0
 ) names on true where d.team_id=p_team;
 select coalesce(jsonb_agg(jsonb_build_object('id',c.competition_id,'name',c.name,'format',c.format,
  'season',c.season_ref,'division',c.division,'status',c.entry_status,'start',c.begins_on,'end',c.ends_on)
  order by c.competition_id),'[]'::jsonb) into competitions from tm_private.team_competitions c where c.team_id=p_team;
 select coalesce(jsonb_agg(jsonb_build_object('competitionId',f.competition_id,'sessionId',f.session_id)
  order by f.competition_id,f.session_id),'[]'::jsonb) into fixtures
 from tm_private.team_competition_fixtures f where f.team_id=p_team;
 -- Reuse the published-match authority: current fixture, unambiguous exact
 -- competition link, exact approved rules profile/version/season/division/date.
 -- Historical published score is not invalidated merely by later roster changes.
 with candidates as (
  select s.session_id,s.status,s.resource_version,s.starts_at,m.state,m.home_score,m.away_score,
   m.starting_ids,m.played_ms,m.rule_id,m.squad_version,
   (select count(*) from tm_private.team_competition_fixtures f where f.team_id=p_team and f.session_id=s.session_id) links,
   (select count(*) from tm_private.team_competition_fixtures f
    join tm_private.team_competitions c on c.competition_id=f.competition_id and c.team_id=p_team
    join tm_private.matchday_rules_profiles r on r.team_id=p_team and r.competition_id=c.competition_id
      and r.competition_version=c.version and r.sport_ref=sport and r.season_ref=season
      and r.season_ref=c.season_ref and r.division=c.division
    where f.team_id=p_team and f.session_id=s.session_id and r.rule_id=m.rule_id
      and c.entry_status in ('entered','completed') and s.starts_at is not null
      and (c.begins_on is null or (s.starts_at at time zone 'Australia/Sydney')::date>=c.begins_on)
      and (c.ends_on is null or (s.starts_at at time zone 'Australia/Sydney')::date<=c.ends_on)) valid_rules,
   exists(select 1 from tm_private.matchday_records old where old.team_id=p_team and old.session_id=s.session_id and old.fixture_version<>s.resource_version) old_record
  from tm_private.sessions s left join tm_private.matchday_records m on m.team_id=s.team_id and m.session_id=s.session_id and m.fixture_version=s.resource_version
  where s.team_id=p_team and s.kind='match'
 ), classified as (
  select c.*,case when c.status='cancelled' then 'cancelled'
   when c.links>1 then 'ambiguous-link' when c.links=0 then 'unlinked'
   when c.state is null and c.old_record then 'fixture-changed'
   when c.state is distinct from 'published' then 'not-published'
   when c.valid_rules<>1 then 'rules-unapproved-or-changed'
   else 'published' end reason from candidates c
 )
 select coalesce(jsonb_agg(jsonb_build_object('sessionId',c.session_id,'reason',c.reason,
  'homeScore',case when c.reason='published' then c.home_score end,'awayScore',case when c.reason='published' then c.away_score end,
  'startingIds',case when c.reason='published' then to_jsonb(c.starting_ids) else '[]'::jsonb end,
  'playedMs',case when c.reason='published' then c.played_ms else '{}'::jsonb end)
  order by c.session_id),'[]'::jsonb) into matches from classified c;
 select coalesce(jsonb_agg(jsonb_build_object('sessionId',m.session_id,
  'reason',case when s.status='cancelled' then 'cancelled' when m.fixture_version<>s.resource_version then 'fixture-changed'
   when m.state='published' then 'published' else m.state end,
  'personIds',case when s.status<>'cancelled' and m.fixture_version=s.resource_version and m.state='published' then to_jsonb(m.person_ids) else '[]'::jsonb end)
  order by m.session_id),'[]'::jsonb) into selections
 from tm_private.team_match_selections m join tm_private.sessions s on s.session_id=m.session_id and s.team_id=m.team_id where m.team_id=p_team;
 select coalesce(jsonb_agg(jsonb_build_object('issueId',j.issue_id,'personId',j.person_id,'season',j.season_ref,
  'jerseyNo',j.jersey_no,'issuedAt',j.issued_at,'returnedAt',j.returned_at) order by j.issue_id),'[]'::jsonb)
 into jerseys from tm_private.team_jerseys j where j.team_id=p_team;
 select coalesce(jsonb_agg(jsonb_build_object('id',p.play_id,'state',p.publication_state,
  'name',case when p.publication_state='published' and r.status='published' then left(r.e5_payload->>'name',120) end)
  order by p.play_id),'[]'::jsonb) into plays from tm_private.plays p
 left join tm_private.play_revisions r on r.play_id=p.play_id and r.revision_id=p.published_revision_id
 where p.team_id=p_team and (p_role='team_coach' or p.publication_state='published');
 select coalesce(jsonb_agg(jsonb_build_object('sessionId',a.session_id,'playId',case when p_role='team_coach' or (a.state='approved' and s.status<>'cancelled' and a.session_version=s.resource_version and p.published_revision_id=a.revision_id and p.publication_state='published' and r.status='published') then a.play_id end,
  'reason',case when a.state='withdrawn' then 'withdrawn' when s.status='cancelled' then 'session-cancelled'
   when a.session_version<>s.resource_version then 'session-changed'
   when p.published_revision_id is distinct from a.revision_id or p.publication_state<>'published' or r.status<>'published' then 'revision-changed'
   when a.state='proposed' then 'awaiting-coach' else 'current' end)
  order by a.session_id,a.play_id),'[]'::jsonb) into assignments
 from tm_private.play_assignments a join tm_private.sessions s on s.team_id=a.team_id and s.session_id=a.session_id
 join tm_private.plays p on p.team_id=a.team_id and p.play_id=a.play_id
 join tm_private.play_revisions r on r.play_id=a.play_id and r.revision_id=a.revision_id
 where a.team_id=p_team;
 select coalesce(jsonb_agg(jsonb_build_object('playId',a.play_id,'catalogueVersion',a.catalogue_version,
  'date',(a.adopted_at at time zone 'Australia/Sydney')::date) order by a.play_id),'[]'::jsonb)
 into adoptions from tm_private.curated_template_adoptions a where a.team_id=p_team and (p_role='team_coach' or exists(select 1 from tm_private.plays p where p.team_id=p_team and p.play_id=a.play_id and p.publication_state='published'));
 select coalesce(jsonb_agg(jsonb_build_object('id',m.message_id,'date',(m.created_at at time zone 'Australia/Sydney')::date,
  'status',m.status,'channel',m.channel,'historyState',m.history_state) order by m.message_id),'[]'::jsonb)
 into messages from tm_private.team_message_log m where m.team_id=p_team;
 result:=jsonb_build_object('scope','team','teamId',p_team,'season',season,'sport',sport,'asOf',now(),
  'today',(now() at time zone 'Australia/Sydney')::date,'counts',counts,'members',members,'sessions',sessions,
  'attendance',attendance,'availability',availability,'duties',duties,'competitions',competitions,'fixtures',fixtures,
  'matches',matches,'selections',selections,'jerseys',jerseys,'plays',plays,'assignments',assignments,'adoptions',adoptions,'messages',messages);
 if octet_length(result::text)>4000000 then return jsonb_build_object('ok',false,'code','report-capacity');end if;
 return jsonb_build_object('ok',true,'code','ready','data',result);
end;
$$;
revoke all on function public.tm_stage5_reports(uuid,text,text,text) from public,anon,authenticated;
grant execute on function public.tm_stage5_reports(uuid,text,text,text) to service_role;
commit;
