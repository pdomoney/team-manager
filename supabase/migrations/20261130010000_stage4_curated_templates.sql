-- Candidate-only, additive catalogue. No existing object or live data changes.
begin;
create table tm_private.play_contributions (
 contribution_id text primary key check(contribution_id ~ '^contribution-[a-f0-9]{32}$'),
 team_id text not null references tm_private.teams(team_id) on delete restrict,
 play_id text not null,
 revision_id text not null,
 author_id uuid not null references tm_private.accounts(user_id) on delete restrict,
 author_label text not null check(length(author_label) between 1 and 80),
 policy_id text not null references tm_private.registration_policy_versions(policy_id) on delete restrict,
 consent_version text not null check(consent_version='explicit-contribution-v1'),
 sport text not null check(sport in ('oztag','rugby-league','league-tag')),
 play jsonb not null check(jsonb_typeof(play)='object' and octet_length(play::text)<=65000),
 state text not null check(state in ('submitted','withdrawn')),
 submitted_at timestamptz not null default now(),
 withdrawn_at timestamptz,
 unique(play_id,revision_id),
 foreign key(play_id,revision_id) references tm_private.play_revisions(play_id,revision_id) on delete restrict
);
create table tm_private.curated_template_revisions (
 catalogue_id text not null check(catalogue_id ~ '^catalogue-[a-f0-9]{32}$'),
 version integer not null check(version between 1 and 100),
 state text not null check(state in ('draft','free','premium','withdrawn')),
 source_type text not null check(source_type in ('owner','contribution','starter')),
 source_id text not null,
 source_version integer not null check(source_version>0),
 author_id uuid not null references tm_private.accounts(user_id) on delete restrict,
 author_label text not null check(length(author_label) between 1 and 80),
 sport text not null check(sport in ('oztag','rugby-league','league-tag')),
 play jsonb not null check(jsonb_typeof(play)='object' and octet_length(play::text)<=65000),
 tags jsonb not null check(jsonb_typeof(tags)='array' and jsonb_array_length(tags)<=12 and octet_length(tags::text)<=1000),
 shortlisted boolean not null,
 approved_by uuid not null references tm_private.accounts(user_id) on delete restrict,
 approved_at timestamptz not null default now(),
 primary key(catalogue_id,version)
);
create table tm_private.curated_template_adoptions (
 play_id text primary key references tm_private.plays(play_id) on delete restrict,
 catalogue_id text not null,
 catalogue_version integer not null,
 team_id text not null references tm_private.teams(team_id) on delete restrict,
 adopted_by uuid not null references tm_private.accounts(user_id) on delete restrict,
 mutation_id text not null,
 adopted_at timestamptz not null default now(),
 unique(adopted_by,team_id,mutation_id),
 foreign key(catalogue_id,catalogue_version) references tm_private.curated_template_revisions(catalogue_id,version) on delete restrict
);
alter table tm_private.play_contributions enable row level security;
alter table tm_private.play_contributions force row level security;
alter table tm_private.curated_template_revisions enable row level security;
alter table tm_private.curated_template_revisions force row level security;
alter table tm_private.curated_template_adoptions enable row level security;
alter table tm_private.curated_template_adoptions force row level security;
revoke all on tm_private.play_contributions,tm_private.curated_template_revisions,tm_private.curated_template_adoptions from public,anon,authenticated,service_role;

create function public.tm_stage4_curated_catalogue(p_actor uuid,p_team text,p_role text,p_action text,p_input jsonb)
returns jsonb language plpgsql volatile security definer set search_path='' as $$
declare
 gate jsonb; owner_action boolean; team_sport text; cid text; sid text; st text;
 expected integer; sv integer; target_state text; v_tags jsonb; shortlist boolean;
 latest tm_private.curated_template_revisions%rowtype;
 prior tm_private.curated_template_adoptions%rowtype;
 payload jsonb; v_author uuid; v_label text; v_sport text; result jsonb;
 records jsonb; sources jsonb; submissions jsonb; digest text; mid text;
begin
 if p_actor is null or p_action is null or p_input is null or jsonb_typeof(p_input)<>'object'
 or octet_length(p_input::text)>68000 or p_action not in
 ('owner.list','owner.source','owner.read','owner.history','owner.save','owner.update',
 'team.list','team.read','team.copy','team.submit','team.withdraw')
 then return jsonb_build_object('ok',false,'code','invalid-request');end if;
 -- One serialization boundary for publication, submission and adoption.
 if p_action in ('owner.save','owner.update','team.copy','team.submit','team.withdraw')
 then perform pg_advisory_xact_lock(hashtextextended('tm-curated-catalogue-v1',0));end if;
 gate:=public.tm_stage3d3_registration(p_actor,'status',null,false,false,false);
 if gate->>'canProceed' is distinct from 'true' then return jsonb_build_object('ok',false,'code','scope-denied');end if;
 owner_action:=p_action like 'owner.%';
 if owner_action then
  if p_team is not null or p_role is not null or not tm_private.stage3d4_owner_policy_ready(p_actor)
  then return jsonb_build_object('ok',false,'code','scope-denied');end if;
 else
  if p_team is null or p_role is null or p_role not in ('team_coach','team_assistant')
  or (p_action in ('team.submit','team.withdraw') and p_role<>'team_coach')
  then return jsonb_build_object('ok',false,'code','role-denied');end if;
  select regexp_replace(lower(t.sport_ref),'[ _]+','-','g') into team_sport
  from tm_private.teams t where t.team_id=p_team and t.status='active';
  if team_sport is null or team_sport not in ('oztag','rugby-league','league-tag')
  then return jsonb_build_object('ok',false,'code','scope-denied');end if;
  perform 1 from tm_private.role_grants g where g.user_id=p_actor and g.team_id=p_team
    and g.role=p_role and g.status='active' and g.policy_version=1
    and ((g.approved_by is not null and g.approved_by<>p_actor)
      or tm_private.stage3d4_founder_coach(g.user_id,g.team_id,g.grant_id))
    and (g.valid_from is null or g.valid_from<=now()) and (g.expires_at is null or g.expires_at>now()) for share;
  if not found then return jsonb_build_object('ok',false,'code','scope-denied');end if;
 end if;

 if p_action in ('owner.list','team.list') then
  if p_input<>'{}'::jsonb then return jsonb_build_object('ok',false,'code','invalid-request');end if;
  with current_rows as (
   select distinct on(catalogue_id) * from tm_private.curated_template_revisions order by catalogue_id,version desc
  ), visible as (
   select c.*,case when c.source_type='contribution' and not exists
    (select 1 from tm_private.play_contributions s where s.contribution_id=c.source_id and s.state='submitted')
    then 'contribution-withdrawn' else 'current' end as eligibility from current_rows c
  )
  select coalesce(jsonb_agg(
   jsonb_build_object('catalogueId',c.catalogue_id,'version',c.version,'state',c.state,'sport',c.sport,
     'name',c.play->>'name','category',coalesce(c.play->>'category','Other'),'tags',c.tags,'eligibility',c.eligibility)
   ||case when owner_action then jsonb_build_object('sourceType',c.source_type,'sourceId',c.source_id,'sourceVersion',c.source_version,
      'author',c.author_label,'authorRef',c.author_id,'shortlisted',c.shortlisted) else '{}'::jsonb end
   order by c.approved_at desc,c.catalogue_id),'[]'::jsonb)
  into records from visible c
  where owner_action or (c.sport=team_sport and c.state in ('free','premium') and c.eligibility='current');
  if owner_action then
   select coalesce(jsonb_agg(entry order by entry->>'name',entry->>'sourceId'),'[]'::jsonb) into sources from (
    select jsonb_build_object('sourceType','owner','sourceId',t.template_id,'sourceVersion',t.version,
      'name',t.play->>'name','category',coalesce(t.play->>'category','Other'),'sport',coalesce(t.play->>'sport',''),
      'state',t.state,'author',coalesce(a.display_name,'Platform Owner'),'authorRef',t.owner_id) as entry
    from tm_private.owner_play_templates t left join tm_private.account_profiles a on a.user_id=t.owner_id
    where t.owner_id=p_actor
    union all
    select jsonb_build_object('sourceType','contribution','sourceId',s.contribution_id,'sourceVersion',1,
     'name',s.play->>'name','category',coalesce(s.play->>'category','Other'),'sport',s.sport,
     'state',s.state,'author',s.author_label,'authorRef',s.author_id)
    from tm_private.play_contributions s
   ) all_sources;
   return jsonb_build_object('ok',true,'code','ready','records',records,'sources',sources);
  end if;
  select coalesce(jsonb_agg(jsonb_build_object('sourceId',s.contribution_id,'name',s.play->>'name',
    'playId',s.play_id,'revisionId',s.revision_id,'state',s.state) order by s.submitted_at desc),'[]'::jsonb)
  into submissions from tm_private.play_contributions s where s.author_id=p_actor and s.team_id=p_team;
  return jsonb_build_object('ok',true,'code','ready','records',records,'submissions',submissions);
 end if;

 if p_action='team.submit' then
  if p_input-'contributionId'-'playId'-'revisionId'-'consentVersion'<>'{}'::jsonb
  or coalesce(p_input->>'contributionId','') !~ '^contribution-[a-f0-9]{32}$'
  or p_input->>'consentVersion' is distinct from 'explicit-contribution-v1'
  then return jsonb_build_object('ok',false,'code','invalid-request');end if;
  select r.e5_payload into payload from tm_private.plays p join tm_private.play_revisions r
    on r.play_id=p.play_id and r.revision_id=p.published_revision_id
    where p.team_id=p_team and p.play_id=p_input->>'playId' and p.publication_state='published'
    and r.revision_id=p_input->>'revisionId' and r.status='published' and r.created_by=p_actor
    and not exists(select 1 from tm_private.curated_template_adoptions a where a.play_id=p.play_id)
    for share of p,r;
  if not found or jsonb_typeof(payload->'players') is distinct from 'object' or jsonb_typeof(payload->'moves') is distinct from 'array'
  or octet_length(payload::text)>65000 or coalesce(payload->>'name','')=''
  or (coalesce(payload->>'sport','')<>'' and regexp_replace(lower(payload->>'sport'),'[ _]+','-','g')<>team_sport)
  then return jsonb_build_object('ok',false,'code','ineligible-source');end if;
  if exists(select 1 from tm_private.play_contributions where play_id=p_input->>'playId' and revision_id=p_input->>'revisionId')
  then return jsonb_build_object('ok',false,'code','already-submitted');end if;
  if (select count(*) from tm_private.play_contributions)>=200 then return jsonb_build_object('ok',false,'code','catalogue-full');end if;
  select coalesce((select display_name from tm_private.account_profiles where user_id=p_actor),'Coach '||left(p_actor::text,8)) into v_label;
  insert into tm_private.play_contributions(contribution_id,team_id,play_id,revision_id,author_id,author_label,policy_id,consent_version,sport,play,state)
  values(p_input->>'contributionId',p_team,p_input->>'playId',p_input->>'revisionId',p_actor,v_label,gate->>'policyId',
    'explicit-contribution-v1',team_sport,payload,'submitted');
  insert into tm_private.audit_events(user_id,team_id,action,resource_id,decision,reason_code)
    values(p_actor,p_team,'catalogue.team.submit',p_input->>'contributionId','ALLOW','explicit-authored-contribution');
  return jsonb_build_object('ok',true,'code','ready');
 end if;
 if p_action='team.withdraw' then
  if p_input-'sourceId'<>'{}'::jsonb then return jsonb_build_object('ok',false,'code','invalid-request');end if;
  update tm_private.play_contributions set state='withdrawn',withdrawn_at=now()
  where contribution_id=p_input->>'sourceId' and author_id=p_actor and team_id=p_team and state='submitted';
  if not found then return jsonb_build_object('ok',false,'code','scope-denied');end if;
  insert into tm_private.audit_events(user_id,team_id,action,resource_id,decision,reason_code)
    values(p_actor,p_team,'catalogue.team.withdraw',p_input->>'sourceId','ALLOW','future-use-withdrawn');
  return jsonb_build_object('ok',true,'code','ready');
 end if;

 if p_action in ('owner.source','owner.save') then
  st:=p_input->>'sourceType';sid:=p_input->>'sourceId';
  if st is null or st not in ('owner','contribution','starter') or sid is null
   or coalesce(p_input->>'sourceVersion','') !~ '^[1-9][0-9]{0,8}$'
  then return jsonb_build_object('ok',false,'code','invalid-request');end if;
  sv:=(p_input->>'sourceVersion')::integer;
  if st='owner' then
   select t.play,t.owner_id,coalesce(a.display_name,'Platform Owner') into payload,v_author,v_label
    from tm_private.owner_play_templates t left join tm_private.account_profiles a on a.user_id=t.owner_id
    where t.template_id=sid and t.owner_id=p_actor and t.version=sv and t.state='active' for share of t;
  elsif st='contribution' then
   select s.play,s.author_id,s.author_label,s.sport into payload,v_author,v_label,v_sport
    from tm_private.play_contributions s where s.contribution_id=sid and sv=1 and s.state='submitted' for share;
  else
   -- Starter bytes are supplied by the trusted Worker from the original source.
   payload:=p_input->'reviewedPlay';v_author:=p_actor;v_label:='Original starter library';v_sport:='oztag';
   if payload->>'id' is distinct from sid or payload->>'rev' is distinct from sv::text
    or payload->'builtin' is distinct from 'true'::jsonb then payload:=null;end if;
  end if;
  if payload is null or jsonb_typeof(payload->'players') is distinct from 'object'
  or jsonb_typeof(payload->'moves') is distinct from 'array' or octet_length(payload::text)>65000
  then return jsonb_build_object('ok',false,'code','ineligible-source');end if;
  if p_action='owner.source' then return jsonb_build_object('ok',true,'code','ready','play',payload);end if;
  if p_input->'reviewedPlay' is distinct from payload or p_input->'rightsConfirmed' is distinct from 'true'::jsonb
   then return jsonb_build_object('ok',false,'code','ineligible-source');end if;
  v_sport:=coalesce(v_sport,nullif(regexp_replace(lower(payload->>'sport'),'[ _]+','-','g'),''),p_input->>'sport');
  if v_sport is distinct from p_input->>'sport' or v_sport is null or v_sport not in ('oztag','rugby-league','league-tag')
   then return jsonb_build_object('ok',false,'code','invalid-request');end if;
 end if;

 cid:=p_input->>'catalogueId';
 if coalesce(cid,'') !~ '^catalogue-[a-f0-9]{32}$' then return jsonb_build_object('ok',false,'code','invalid-request');end if;
 if p_action='owner.history' then
  if p_input-'catalogueId'<>'{}'::jsonb then return jsonb_build_object('ok',false,'code','invalid-request');end if;
  select coalesce(jsonb_agg(jsonb_build_object('version',r.version,'state',r.state,'name',r.play->>'name',
    'sourceType',r.source_type,'sourceId',r.source_id,'sourceVersion',r.source_version,'author',r.author_label,'sport',r.sport,
    'authorRef',r.author_id,'approvedAt',r.approved_at,'tags',r.tags,'shortlisted',r.shortlisted) order by r.version desc),'[]'::jsonb)
  into records from tm_private.curated_template_revisions r where r.catalogue_id=cid;
  return jsonb_build_object('ok',true,'code','ready','records',records);
 end if;
 if coalesce(p_input->>'expectedVersion','') !~ '^(0|[1-9][0-9]{0,2})$'
  then return jsonb_build_object('ok',false,'code','invalid-request');end if;
 expected:=(p_input->>'expectedVersion')::integer;
 select * into latest from tm_private.curated_template_revisions r where r.catalogue_id=cid order by version desc limit 1;
 if p_action='owner.read' then
  select * into latest from tm_private.curated_template_revisions r where r.catalogue_id=cid and r.version=expected;
  if not found then return jsonb_build_object('ok',false,'code','stale-version');end if;
  return jsonb_build_object('ok',true,'code','ready','play',latest.play);
 end if;
 if p_action in ('team.read','team.copy') then
  if latest.catalogue_id is null or latest.version<>expected then return jsonb_build_object('ok',false,'code','stale-version');end if;
  if latest.sport<>team_sport or latest.state not in ('free','premium') or
    (latest.source_type='contribution' and not exists(select 1 from tm_private.play_contributions s where s.contribution_id=latest.source_id and s.state='submitted'))
   then return jsonb_build_object('ok',false,'code','scope-denied');end if;
  if latest.state='premium' then return jsonb_build_object('ok',false,'code','premium-locked');end if;
  if p_action='team.read' then return jsonb_build_object('ok',true,'code','ready','play',latest.play);end if;
  mid:=p_input->>'mutationId';
  if coalesce(mid,'') !~ '^[A-Za-z0-9][A-Za-z0-9_-]{15,79}$' then return jsonb_build_object('ok',false,'code','invalid-request');end if;
  select * into prior from tm_private.curated_template_adoptions a where a.adopted_by=p_actor and a.team_id=p_team and a.mutation_id=mid;
  if found then
   if prior.catalogue_id<>cid or prior.catalogue_version<>expected then return jsonb_build_object('ok',false,'code','mutation-id-reused');end if;
   return jsonb_build_object('ok',true,'code','ready','playId',prior.play_id);
  end if;
  payload:=latest.play||'{"builtin":false}'::jsonb;
  digest:=encode(sha256(convert_to(jsonb_build_array('catalogue.copy',p_actor,p_team,p_role,cid,expected,mid)::text,'UTF8')),'hex');
  result:=public.tm_stage2_play_operation(p_actor,p_team,p_role,'play.draft.edit',p_team,
   jsonb_build_object('mutationId',mid,'expectedVersion',0,'command',jsonb_build_object('op','create','play',payload)),digest);
  if result->>'code' is distinct from 'committed' then return jsonb_build_object('ok',false,'code',coalesce(result->>'code','scope-denied'));end if;
  insert into tm_private.curated_template_adoptions(play_id,catalogue_id,catalogue_version,team_id,adopted_by,mutation_id)
    values(result->>'resourceId',cid,expected,p_team,p_actor,mid);
  insert into tm_private.audit_events(user_id,team_id,action,resource_id,decision,mutation_id,reason_code)
    values(p_actor,p_team,'catalogue.team.copy',cid,'ALLOW',mid,'independent-draft');
  return jsonb_build_object('ok',true,'code','ready','playId',result->>'resourceId');
 end if;
 if p_action not in ('owner.save','owner.update') then return jsonb_build_object('ok',false,'code','invalid-request');end if;
 if coalesce(latest.version,0)<>expected then return jsonb_build_object('ok',false,'code','stale-version');end if;
 if expected>=100 or (expected=0 and (select count(distinct catalogue_id) from tm_private.curated_template_revisions)>=200)
 then return jsonb_build_object('ok',false,'code','catalogue-full');end if;
 target_state:=p_input->>'state';v_tags:=p_input->'tags';
 if target_state is null or target_state not in ('draft','free','premium','withdrawn')
  or jsonb_typeof(v_tags) is distinct from 'array' or jsonb_typeof(p_input->'shortlisted') is distinct from 'boolean'
 then return jsonb_build_object('ok',false,'code','invalid-request');end if;
 if jsonb_array_length(v_tags)>12 or octet_length(v_tags::text)>1000
  or exists(select 1 from jsonb_array_elements(v_tags) a where jsonb_typeof(a)<>'string' or length(a#>>'{}') not between 1 and 40)
 then return jsonb_build_object('ok',false,'code','invalid-request');end if;
 shortlist:=(p_input->>'shortlisted')::boolean;
 if p_action='owner.update' then
  if latest.catalogue_id is null then return jsonb_build_object('ok',false,'code','stale-version');end if;
  st:=latest.source_type;sid:=latest.source_id;sv:=latest.source_version;
  payload:=latest.play;v_author:=latest.author_id;v_label:=latest.author_label;v_sport:=latest.sport;
 elsif target_state='withdrawn' then return jsonb_build_object('ok',false,'code','invalid-request');end if;
 if st='contribution' and target_state in ('free','premium') and not exists
  (select 1 from tm_private.play_contributions s where s.contribution_id=sid and s.state='submitted')
 then return jsonb_build_object('ok',false,'code','ineligible-source');end if;
 insert into tm_private.curated_template_revisions(catalogue_id,version,state,source_type,source_id,source_version,
  author_id,author_label,sport,play,tags,shortlisted,approved_by)
 values(cid,expected+1,target_state,st,sid,sv,v_author,v_label,v_sport,payload,v_tags,shortlist,p_actor);
 insert into tm_private.audit_events(user_id,action,resource_id,decision,reason_code)
 values(p_actor,'catalogue.'||p_action,cid,'ALLOW','immutable-curation-revision');
 return jsonb_build_object('ok',true,'code','ready','version',expected+1);
end;
$$;
revoke all on function public.tm_stage4_curated_catalogue(uuid,text,text,text,jsonb) from public,anon,authenticated;
grant execute on function public.tm_stage4_curated_catalogue(uuid,text,text,text,jsonb) to service_role;
commit;
