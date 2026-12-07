-- Phase 4 draft planning only. No existing rows or catalogue objects changed.
-- This migration cannot activate a season, grant access or issue a jersey.
begin;
create table tm_private.season_rollover_plans (
 source_team_id text not null references tm_private.teams(team_id) on delete restrict,
 request_id text not null check (request_id ~ '^[a-f0-9]{32}$'),
 target_season_ref text not null check (target_season_ref ~ '^20[0-9]{2}$'),
 proposal jsonb not null check (jsonb_typeof(proposal)='object'),
 proposed_by uuid not null references tm_private.accounts(user_id) on delete restrict,
 proposed_at timestamptz not null default now(),
 primary key(source_team_id,request_id),
 unique(source_team_id,target_season_ref)
);
alter table tm_private.season_rollover_plans enable row level security;
alter table tm_private.season_rollover_plans force row level security;
revoke all on tm_private.season_rollover_plans from public,anon,authenticated;

-- Source-scoped draft planning. Reuse the approved registration/staff gates.
-- The caller is the existing trusted Worker; no browser execution grant.
create function public.tm_phase4_season_plan(p_actor uuid,p_team text,p_role text,p_action text,p_input jsonb)
returns jsonb language plpgsql volatile security definer set search_path='' as $$
declare
 t tm_private.teams%rowtype;
 prev tm_private.season_rollover_plans%rowtype;
 obj jsonb:=p_input;
 people jsonb; staff jsonb; seasons jsonb; defaults jsonb;
 drafts jsonb; snap jsonb; revision text; row_item jsonb; rid text;
 target text; result jsonb;
begin
 if p_actor is null or p_team is null or p_role is null
 or p_role not in ('team_coach','team_manager')
 or p_action is null or p_action not in ('season.read','season.plan')
 or jsonb_typeof(obj) is distinct from 'object' or length(obj::text)>52000
 then return jsonb_build_object('ok',false,'code','invalid-request'); end if;
 if not tm_private.stage3d5_staff(p_actor,p_team,p_role)
 or (public.tm_stage3d3_registration(p_actor,'status',null,false,false,false)->>'canProceed') is distinct from 'true'
 then return jsonb_build_object('ok',false,'code','scope-denied'); end if;

 if p_action='season.read' then
  if obj<>'{}'::jsonb then return jsonb_build_object('ok',false,'code','invalid-request'); end if;
  select * into t from tm_private.teams where team_id=p_team and status='active';
 else
  -- Serialize same-team proposals using the existing team lock.
  select * into t from tm_private.teams where team_id=p_team and status='active' for update;
 end if;
 if not found or not tm_private.stage3d5_staff(p_actor,p_team,p_role)
 or (public.tm_stage3d3_registration(p_actor,'status',null,false,false,false)->>'canProceed') is distinct from 'true'
 then return jsonb_build_object('ok',false,'code','scope-denied'); end if;
 if t.season_ref !~ '^20[0-9]{2}$' then
  return jsonb_build_object('ok',false,'code','invalid-request'); end if;

 if p_action='season.plan' then
  if not (obj ?& array['sourceTeamId','sourceSeasonRef','targetSeasonRef','start','end','expectedRevision','requestId','returning','staff','keepTrainingDefaults'])
  or (obj-array['sourceTeamId','sourceSeasonRef','targetSeasonRef','start','end','expectedRevision','requestId','returning','staff','keepTrainingDefaults'])<>'{}'::jsonb
  or jsonb_typeof(obj->'sourceTeamId') is distinct from 'string'
  or jsonb_typeof(obj->'sourceSeasonRef') is distinct from 'string'
  or jsonb_typeof(obj->'targetSeasonRef') is distinct from 'string'
  or jsonb_typeof(obj->'requestId') is distinct from 'string'
  or jsonb_typeof(obj->'expectedRevision') is distinct from 'string'
  or jsonb_typeof(obj->'start') is distinct from 'string'
  or jsonb_typeof(obj->'end') is distinct from 'string'
  or jsonb_typeof(obj->'returning') is distinct from 'array'
  or jsonb_typeof(obj->'staff') is distinct from 'array'
  or jsonb_typeof(obj->'keepTrainingDefaults') is distinct from 'boolean'
  or obj->>'sourceTeamId' is distinct from p_team
  or obj->>'sourceSeasonRef' is distinct from t.season_ref
  or coalesce(obj->>'targetSeasonRef','') !~ '^20[0-9]{2}$'
  or (obj->>'targetSeasonRef')<=t.season_ref
  or coalesce(obj->>'requestId','') !~ '^[a-f0-9]{32}$'
  or coalesce(obj->>'expectedRevision','') !~ '^[a-f0-9]{64}$'
  then return jsonb_build_object('ok',false,'code','invalid-request'); end if;
  if jsonb_array_length(obj->'returning')>500 or jsonb_array_length(obj->'staff')>100
  then return jsonb_build_object('ok',false,'code','invalid-request'); end if;
  begin
   if (obj->>'start'<>'' and (obj->>'start' !~ '^20[0-9]{2}-[0-9]{2}-[0-9]{2}$' or to_char((obj->>'start')::date,'YYYY-MM-DD')<>obj->>'start'))
   or (obj->>'end'<>'' and (obj->>'end' !~ '^20[0-9]{2}-[0-9]{2}-[0-9]{2}$' or to_char((obj->>'end')::date,'YYYY-MM-DD')<>obj->>'end'))
   or (obj->>'start'<>'' and obj->>'end'<>'' and obj->>'end'<obj->>'start')
   then return jsonb_build_object('ok',false,'code','invalid-request'); end if;
  exception when invalid_datetime_format or datetime_field_overflow then
   return jsonb_build_object('ok',false,'code','invalid-request');
  end;
  for row_item in select value from jsonb_array_elements(obj->'returning') loop
   if jsonb_typeof(row_item) is distinct from 'object' then return jsonb_build_object('ok',false,'code','invalid-request'); end if;
   if not (row_item ?& array['personId','jerseyNo']) or (row_item-array['personId','jerseyNo'])<>'{}'::jsonb
   or jsonb_typeof(row_item->'personId') is distinct from 'string'
   or jsonb_typeof(row_item->'jerseyNo') is distinct from 'string'
   or coalesce(row_item->>'personId','') !~ '^[A-Za-z0-9][A-Za-z0-9:_-]{0,99}$'
   or coalesce(row_item->>'jerseyNo','!') !~ '^(|0|[1-9][0-9]{0,2})$'
   then return jsonb_build_object('ok',false,'code','invalid-request'); end if;
  end loop;
  if exists(select 1 from jsonb_array_elements(obj->'staff') x where jsonb_typeof(x) is distinct from 'string' or (x#>>'{}') !~ '^[A-Za-z0-9][A-Za-z0-9:_-]{0,99}$')
  or exists(select 1 from jsonb_array_elements(obj->'returning') x group by x->>'personId' having count(*)>1)
  or exists(select 1 from jsonb_array_elements(obj->'returning') x where x->>'jerseyNo'<>'' group by x->>'jerseyNo' having count(*)>1)
  or exists(select 1 from jsonb_array_elements(obj->'staff') x group by x having count(*)>1)
  then return jsonb_build_object('ok',false,'code','invalid-request'); end if;
  rid:=obj->>'requestId'; target:=obj->>'targetSeasonRef';
  select * into prev from tm_private.season_rollover_plans where source_team_id=p_team and request_id=rid;
  if found then
   if prev.proposed_by<>p_actor or prev.proposal<>obj then return jsonb_build_object('ok',false,'code','already-assigned'); end if;
   return jsonb_build_object('ok',true,'code','committed','data',jsonb_build_object('requestId',rid,'targetSeasonRef',target,'status','planned'));
  end if;
 end if;

 -- Single statement snapshot: explicit verified roster IDs, eligible staff grant
 -- references and existing drafts. Do not expose contact information or account IDs.
 select
  coalesce((select jsonb_agg(to_jsonb(q) order by q."personId") from (
   select p.person_id as "personId",coalesce(n.display_name,'') as name
   from tm_private.participations p join tm_private.persons person on person.person_id=p.person_id and person.lifecycle='active'
   left join lateral (select case when count(*)=1 then min(ap.display_name) else '' end as display_name
    from tm_private.account_person_links l join tm_private.accounts ac on ac.user_id=l.user_id and ac.status='active'
    left join tm_private.account_profiles ap on ap.user_id=l.user_id
    where l.person_id=p.person_id and l.status='verified' and l.verified_by<>l.user_id and l.verified_at is not null) n on true
   where p.team_id=p_team and p.status='active' and p.verified_by is not null and p.verified_at is not null
   order by p.person_id limit 501) q),'[]'::jsonb),
  coalesce((select jsonb_agg(to_jsonb(q) order by q."staffId") from (
   select g.grant_id as "staffId",g.role,coalesce(ap.display_name,'') as name
   from tm_private.role_grants g join tm_private.accounts ac on ac.user_id=g.user_id and ac.status='active'
   left join tm_private.account_profiles ap on ap.user_id=g.user_id
   where g.team_id=p_team and g.role in ('team_coach','team_manager','team_assistant')
   and g.status='active' and g.policy_version=1 and g.approved_at is not null
   and ((g.approved_by is not null and g.approved_by<>g.user_id) or tm_private.stage3d4_founder_coach(g.user_id,p_team,g.grant_id))
   and (g.valid_from is null or g.valid_from<=now()) and (g.expires_at is null or now()<g.expires_at)
   and exists(select 1 from tm_private.registration_acceptances x join tm_private.registration_policy_versions v on v.policy_id=x.policy_id
    where x.user_id=g.user_id and v.status='active' and x.terms_accepted and x.privacy_acknowledged)
   order by g.grant_id limit 101) q),'[]'::jsonb),
  coalesce((select jsonb_agg(to_jsonb(q) order by q."targetSeasonRef") from (
   select request_id as "requestId",target_season_ref as "targetSeasonRef",
    jsonb_array_length(proposal->'returning') as "returningPlayers",
    jsonb_array_length(proposal->'staff') as "selectedAppointments"
   from tm_private.season_rollover_plans where source_team_id=p_team order by target_season_ref limit 100) q),'[]'::jsonb),
  coalesce((select jsonb_build_object('venue',training_venue,'start',training_start,'end',training_end,'version',version)
    from tm_private.team_preferences where team_id=p_team),jsonb_build_object('venue','','start','','end','','version',0))
 into people,staff,drafts,defaults;
 if jsonb_array_length(people)>500 or jsonb_array_length(staff)>100 or jsonb_array_length(drafts)>99
 then return jsonb_build_object('ok',false,'code','invalid-request');end if;
 select jsonb_build_array(t.season_ref)||coalesce(jsonb_agg(x->>'targetSeasonRef' order by x->>'targetSeasonRef'),'[]'::jsonb)
 into seasons from jsonb_array_elements(drafts) x;
 snap:=jsonb_build_object('teamId',p_team,'seasonRef',t.season_ref,'seasonRefs',seasons,
  'personIds',(select coalesce(jsonb_agg(x->>'personId' order by x->>'personId'),'[]'::jsonb) from jsonb_array_elements(people) x),
  'staffIds',(select coalesce(jsonb_agg(x->>'staffId' order by x->>'staffId'),'[]'::jsonb) from jsonb_array_elements(staff) x));
 revision:=encode(sha256(convert_to((snap||jsonb_build_object('trainingDefaults',defaults))::text,'UTF8')),'hex');
 snap:=snap||jsonb_build_object('revision',revision);
 if p_action='season.read' then
  result:=jsonb_build_object('snapshot',snap,'players',people,'staff',staff,'drafts',drafts,'trainingDefaults',defaults);
  return jsonb_build_object('ok',true,'code','permitted','data',result);
 end if;
 if obj->>'expectedRevision' is distinct from revision then return jsonb_build_object('ok',false,'code','stale-version'); end if;
 if seasons ? target then return jsonb_build_object('ok',false,'code','already-assigned'); end if;
 if exists(select 1 from jsonb_array_elements(obj->'returning') x where not ((snap->'personIds') ? (x->>'personId')))
 or exists(select 1 from jsonb_array_elements(obj->'staff') x where not ((snap->'staffIds') ? (x#>>'{}')))
 then return jsonb_build_object('ok',false,'code','scope-denied');end if;
 insert into tm_private.season_rollover_plans(source_team_id,request_id,target_season_ref,proposal,proposed_by)
 values(p_team,rid,target,obj,p_actor);
 insert into tm_private.audit_events(user_id,team_id,action,resource_id,decision,reason_code)
 values(p_actor,p_team,'season.plan',rid,'ALLOW','exact-team-season-draft');
 return jsonb_build_object('ok',true,'code','committed','data',jsonb_build_object('requestId',rid,'targetSeasonRef',target,'status','planned'));
end;
$$;
revoke all on function public.tm_phase4_season_plan(uuid,text,text,text,jsonb) from public,anon,authenticated;
grant execute on function public.tm_phase4_season_plan(uuid,text,text,text,jsonb) to service_role;
commit;
