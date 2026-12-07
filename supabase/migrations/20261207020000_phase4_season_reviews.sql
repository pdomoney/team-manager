-- Phase 4: independent review of a saved rollover plan, NOT role approval
-- or season activation. All existing operational rows and objects remain intact.
begin;
create table tm_private.season_rollover_reviews (
 source_team_id text not null,
 request_id text not null,
 review_revision text not null check(review_revision ~ '^[a-f0-9]{64}$'),
 reviewed_by uuid not null references tm_private.accounts(user_id) on delete restrict,
 reviewer_role text not null check(reviewer_role in ('team_coach','team_manager')),
 reviewed_at timestamptz not null default now(),
 primary key(source_team_id,request_id,review_revision,reviewed_by),
 foreign key(source_team_id,request_id) references tm_private.season_rollover_plans(source_team_id,request_id) on delete restrict
);
alter table tm_private.season_rollover_reviews enable row level security;
alter table tm_private.season_rollover_reviews force row level security;
revoke all on tm_private.season_rollover_reviews from public,anon,authenticated;

create function public.tm_phase4_season_review(p_actor uuid,p_team text,p_role text,p_action text,p_input jsonb)
returns jsonb language plpgsql volatile security definer set search_path='' as $$
declare
 obj jsonb:=p_input;
 plan tm_private.season_rollover_plans%rowtype;
 source jsonb; payload jsonb; members jsonb; staff jsonb; defaults jsonb;
 revision text; review_state text; available boolean; proposer_ok boolean;
 reviewed boolean; prior_review boolean; rid text; current_team text;
begin
 if p_actor is null or p_team is null or p_role is null or p_role not in ('team_coach','team_manager')
 or p_action is null or p_action not in ('season.detail','season.review')
 or jsonb_typeof(obj) is distinct from 'object' or length(obj::text)>512
 or jsonb_typeof(obj->'requestId') is distinct from 'string'
 or coalesce(obj->>'requestId','') !~ '^[a-f0-9]{32}$'
 then return jsonb_build_object('ok',false,'code','invalid-request'); end if;
 if p_action='season.detail' then
  if (obj-'requestId')<>'{}'::jsonb then return jsonb_build_object('ok',false,'code','invalid-request');end if;
 else
  if not (obj ?& array['requestId','expectedRevision','confirmed'])
  or (obj-array['requestId','expectedRevision','confirmed'])<>'{}'::jsonb
  or jsonb_typeof(obj->'expectedRevision') is distinct from 'string'
  or coalesce(obj->>'expectedRevision','') !~ '^[a-f0-9]{64}$'
  or obj->'confirmed' is distinct from 'true'::jsonb
  then return jsonb_build_object('ok',false,'code','invalid-request');end if;
 end if;
 if not tm_private.stage3d5_staff(p_actor,p_team,p_role)
 or (public.tm_stage3d3_registration(p_actor,'status',null,false,false,false)->>'canProceed') is distinct from 'true'
 then return jsonb_build_object('ok',false,'code','scope-denied');end if;
 if p_action='season.review' then
  select team_id into current_team from tm_private.teams where team_id=p_team and status='active' for update;
  if not found then return jsonb_build_object('ok',false,'code','scope-denied');end if;
 end if;
 -- Reuse the same current eligible roster, staff, defaults and policy boundary
 -- as draft planning. Do not trust names, grant IDs or review flags from the browser.
 source:=public.tm_phase4_season_plan(p_actor,p_team,p_role,'season.read','{}'::jsonb);
 if source->>'code' is distinct from 'permitted' then
  return jsonb_build_object('ok',false,'code','scope-denied');end if;
 payload:=source->'data';
 rid:=obj->>'requestId';
 select * into plan from tm_private.season_rollover_plans where source_team_id=p_team and request_id=rid;
 if not found then return jsonb_build_object('ok',false,'code','scope-denied');end if;
 if plan.proposal->>'sourceSeasonRef' is distinct from payload->'snapshot'->>'seasonRef'
 then return jsonb_build_object('ok',false,'code','stale-version');end if;

 -- Preserve omitted selections explicitly. Never silently replace a missing person.
 select coalesce(jsonb_agg(jsonb_build_object('personId',x->>'personId','jerseyNo',x->>'jerseyNo',
 'name',coalesce(p->>'name',''),'available',p is not null) order by x->>'personId'),'[]'::jsonb)
 into members from jsonb_array_elements(plan.proposal->'returning') x
 left join lateral (select v from jsonb_array_elements(payload->'players') v where v->>'personId'=x->>'personId') q(p) on true;
 select coalesce(jsonb_agg(jsonb_build_object('staffId',x#>>'{}','role',coalesce(p->>'role',''),
 'name',coalesce(p->>'name',''),'available',p is not null) order by x#>>'{}'),'[]'::jsonb)
 into staff from jsonb_array_elements(plan.proposal->'staff') x
 left join lateral (select v from jsonb_array_elements(payload->'staff') v where v->>'staffId'=x#>>'{}') q(p) on true;
 defaults:=case when plan.proposal->'keepTrainingDefaults'='true'::jsonb then payload->'trainingDefaults'
 else jsonb_build_object('venue','','start','','end','','version',0) end;
 available:=not exists(select 1 from jsonb_array_elements(members||staff) x where x->'available' is distinct from 'true'::jsonb);
 proposer_ok:=(tm_private.stage3d5_staff(plan.proposed_by,p_team,'team_coach') or
 tm_private.stage3d5_staff(plan.proposed_by,p_team,'team_manager')) and
 (public.tm_stage3d3_registration(plan.proposed_by,'status',null,false,false,false)->>'canProceed')='true';

 -- A new review is required if selected candidates, draft, or relevant
 -- training defaults change. The plan does not promise a future grant.
 revision:=encode(sha256(convert_to(jsonb_build_object('proposal',plan.proposal,'members',members,
 'staff',staff,'trainingDefaults',defaults,'proposerEligible',proposer_ok)::text,'UTF8')),'hex');
 select exists(select 1 from tm_private.season_rollover_reviews r
  where r.source_team_id=p_team and r.request_id=rid and r.review_revision=revision
  and r.reviewed_by<>plan.proposed_by and tm_private.stage3d5_staff(r.reviewed_by,p_team,r.reviewer_role)
  and (public.tm_stage3d3_registration(r.reviewed_by,'status',null,false,false,false)->>'canProceed')='true'),
  exists(select 1 from tm_private.season_rollover_reviews r where r.source_team_id=p_team and r.request_id=rid)
 into reviewed,prior_review;
 review_state:=case when not available then 'selection-unavailable'
 when proposer_ok is not true then 'proposer-unavailable'
 when reviewed then 'reviewed' when prior_review then 'stale' else 'pending' end;
 if p_action='season.detail' then
  return jsonb_build_object('ok',true,'code','permitted','data',jsonb_build_object(
   'requestId',rid,'targetSeasonRef',plan.target_season_ref,'start',plan.proposal->>'start','end',plan.proposal->>'end',
   'returning',members,'staff',staff,'trainingDefaults',defaults,'keepTrainingDefaults',plan.proposal->'keepTrainingDefaults',
   'reviewRevision',revision,'reviewState',review_state,'proposedByMe',plan.proposed_by=p_actor,
   'canReview',review_state in ('pending','stale') and plan.proposed_by<>p_actor));
 end if;
 if plan.proposed_by=p_actor then return jsonb_build_object('ok',false,'code','role-denied');end if;
 if revision is distinct from obj->>'expectedRevision' then return jsonb_build_object('ok',false,'code','stale-version');end if;
 if review_state in ('selection-unavailable','proposer-unavailable') then
  return jsonb_build_object('ok',false,'code','activation-preflight-denied');end if;
 if reviewed then
  if not exists(select 1 from tm_private.season_rollover_reviews r where r.source_team_id=p_team
    and r.request_id=rid and r.review_revision=revision and r.reviewed_by=p_actor and r.reviewer_role=p_role)
  then return jsonb_build_object('ok',false,'code','already-assigned');end if;
 else
  insert into tm_private.season_rollover_reviews(source_team_id,request_id,review_revision,reviewed_by,reviewer_role)
  values(p_team,rid,revision,p_actor,p_role);
  insert into tm_private.audit_events(user_id,team_id,action,resource_id,decision,reason_code)
  values(p_actor,p_team,'season.review',rid,'ALLOW','independent-season-plan-review');
 end if;
 return jsonb_build_object('ok',true,'code','committed','data',jsonb_build_object(
 'requestId',rid,'reviewRevision',revision,'reviewState','reviewed'));
end;
$$;
revoke all on function public.tm_phase4_season_review(uuid,text,text,text,jsonb) from public,anon,authenticated;
grant execute on function public.tm_phase4_season_review(uuid,text,text,text,jsonb) to service_role;
commit;
