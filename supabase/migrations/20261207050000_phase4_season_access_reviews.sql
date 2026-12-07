-- Phase 4 independent, per-grant rollover decisions. A decision is not a
-- role grant; activation must revalidate the exact plan and each decision.
begin;
create table tm_private.season_access_reviews (
 source_team_id text not null,
 request_id text not null,
 source_grant_id text not null references tm_private.role_grants(grant_id) on delete restrict,
 access_revision text not null check(access_revision ~ '^[a-f0-9]{64}$'),
 reviewed_by uuid not null references tm_private.accounts(user_id) on delete restrict,
 reviewer_role text not null check(reviewer_role in ('team_coach','team_manager')),
 decision text not null check(decision in ('approve','omit')),
 reviewed_at timestamptz not null default now(),
 primary key(source_team_id,request_id,source_grant_id,access_revision,reviewed_by,reviewer_role),
 foreign key(source_team_id,request_id) references tm_private.season_rollover_plans(source_team_id,request_id) on delete restrict
);
alter table tm_private.season_access_reviews enable row level security;
alter table tm_private.season_access_reviews force row level security;
revoke all on tm_private.season_access_reviews from public,anon,authenticated,service_role;
-- The history guard already handles source_team_id for plans/reviews; this
-- ledger is additionally write-protected by its own source-team lock.
create function tm_private.phase4_guard_access_history()
returns trigger language plpgsql security definer set search_path='' as $$
begin
 if tg_op<>'INSERT' then
  raise exception using errcode='55000',message='Season access review ledger is append-only';
 end if;
 if tm_private.phase4_archived_scope_locked(new.source_team_id) then
  raise exception using errcode='55000',message='Completed season records are read-only';
 end if;
 return new;
end;
$$;
revoke all on function tm_private.phase4_guard_access_history() from public,anon,authenticated,service_role;
create trigger phase4_access_history_guard before insert or update or delete on tm_private.season_access_reviews
 for each row execute function tm_private.phase4_guard_access_history();

create function public.tm_phase4_season_access(p_actor uuid,p_team text,p_role text,p_action text,p_input jsonb)
returns jsonb language plpgsql volatile security definer set search_path='' as $$
declare obj jsonb:=p_input; rid text; target_grant text; current_team text;
 plan tm_private.season_rollover_plans%rowtype; detail jsonb;
 g tm_private.role_grants%rowtype; subject_policy jsonb; person text;
 link_row jsonb; part_row jsonb; profile_name text; revision text;
 rows jsonb:='[]'::jsonb; item jsonb; state text; current_decision text;
 existing_count integer; selected_staff integer:=0; candidates integer:=0;
 target_subject uuid; target_role text; target_revision text; target_state text;
begin
 if p_actor is null or p_team is null or p_role is null or p_role not in ('team_coach','team_manager')
 or p_action is null or p_action not in ('season.access.read','season.access.review')
 or jsonb_typeof(obj) is distinct from 'object' or length(obj::text)>1024
 or jsonb_typeof(obj->'requestId') is distinct from 'string'
 or coalesce(obj->>'requestId','') !~ '^[a-f0-9]{32}$'
 then return jsonb_build_object('ok',false,'code','invalid-request');end if;
 if p_action='season.access.read' then
  if obj-'requestId'<>'{}'::jsonb then return jsonb_build_object('ok',false,'code','invalid-request');end if;
 else
  if not (obj ?& array['requestId','sourceGrantId','expectedRevision','decision','confirmed'])
  or (obj-array['requestId','sourceGrantId','expectedRevision','decision','confirmed'])<>'{}'::jsonb
  or jsonb_typeof(obj->'sourceGrantId') is distinct from 'string'
  or coalesce(obj->>'sourceGrantId','') !~ '^[A-Za-z0-9][A-Za-z0-9:_-]{0,99}$'
  or jsonb_typeof(obj->'expectedRevision') is distinct from 'string'
  or coalesce(obj->>'expectedRevision','') !~ '^[a-f0-9]{64}$'
  or jsonb_typeof(obj->'decision') is distinct from 'string'
  or obj->>'decision' not in ('approve','omit')
  or obj->'confirmed' is distinct from 'true'::jsonb
  then return jsonb_build_object('ok',false,'code','invalid-request');end if;
 end if;
 if not tm_private.stage3d5_staff(p_actor,p_team,p_role)
 or (public.tm_stage3d3_registration(p_actor,'status',null,false,false,false)->>'canProceed') is distinct from 'true'
 then return jsonb_build_object('ok',false,'code','scope-denied');end if;
 if p_action='season.access.review' then
  select team_id into current_team from tm_private.teams where team_id=p_team and status='active' for update;
  if not found then return jsonb_build_object('ok',false,'code','scope-denied');end if;
 end if;
 rid:=obj->>'requestId';target_grant:=obj->>'sourceGrantId';
 detail:=public.tm_phase4_season_review(p_actor,p_team,p_role,'season.detail',jsonb_build_object('requestId',rid));
 if detail->>'code' is distinct from 'permitted' then return jsonb_build_object('ok',false,'code','scope-denied');end if;
 detail:=detail->'data';
 if detail->>'reviewState' is distinct from 'reviewed'
 then return jsonb_build_object('ok',false,'code','activation-preflight-denied');end if;
 select * into plan from tm_private.season_rollover_plans where source_team_id=p_team and request_id=rid;
 if not found then return jsonb_build_object('ok',false,'code','scope-denied');end if;

 -- Candidates are current exact source grants, never inferred from names.
 -- A verified returning person may have no account; no grant is invented.
 for g in select rg.* from tm_private.role_grants rg join tm_private.accounts a on a.user_id=rg.user_id and a.status='active'
  where rg.team_id=p_team and rg.status='active' and rg.policy_version=1 and rg.approved_at is not null
   and ((rg.approved_by is not null and rg.approved_by<>rg.user_id) or tm_private.stage3d4_founder_coach(rg.user_id,p_team,rg.grant_id))
   and (rg.valid_from is null or rg.valid_from<=now()) and (rg.expires_at is null or now()<rg.expires_at)
   and ((rg.role in ('team_coach','team_manager','team_assistant') and (plan.proposal->'staff') ? rg.grant_id)
    or (rg.role='team_player' and exists(select 1 from tm_private.account_person_links l
     join tm_private.participations p on p.person_id=l.person_id and p.team_id=p_team
     join tm_private.persons person on person.person_id=l.person_id and person.lifecycle='active'
     where l.user_id=rg.user_id and l.status='verified' and l.verified_by<>l.user_id and l.verified_at is not null
      and p.status='active' and p.verified_by is not null and p.verified_at is not null
      and exists(select 1 from jsonb_array_elements(plan.proposal->'returning') x where x->>'personId'=l.person_id))))
  order by rg.grant_id limit 601
 loop
  subject_policy:=public.tm_stage3d3_registration(g.user_id,'status',null,false,false,false);
  if subject_policy->>'canProceed' is distinct from 'true' then continue;end if;
  person:=null;link_row:=null;part_row:=null;
  if g.role='team_player' then
   -- Match the verified person and participation boundary for player access.
   select l.person_id,to_jsonb(l),to_jsonb(p) into person,link_row,part_row
   from tm_private.account_person_links l join tm_private.participations p
    on p.person_id=l.person_id and p.team_id=p_team
   where l.user_id=g.user_id and l.status='verified' and l.verified_by<>l.user_id and l.verified_at is not null
    and p.status='active' and p.verified_by is not null and p.verified_at is not null
    and exists(select 1 from jsonb_array_elements(plan.proposal->'returning') x where x->>'personId'=l.person_id);
   if person is null or not exists(select 1 from tm_private.registration_adult_reviews a where a.user_id=g.user_id
    and a.state='approved' and a.reviewed_by<>g.user_id) then continue;end if;
  else selected_staff:=selected_staff+1;
  end if;
  candidates:=candidates+1;
  if candidates>600 then return jsonb_build_object('ok',false,'code','invalid-request');end if;
  revision:=encode(sha256(convert_to(jsonb_build_object('planRevision',detail->>'reviewRevision',
   'sourceGrant',to_jsonb(g),'personLink',link_row,'participation',part_row,'policy',subject_policy->>'policyId')::text,'UTF8')),'hex');
  -- Do not revive an old decision if its reviewer lost the exact authority.
  select count(*),min(r.decision) into existing_count,current_decision
  from tm_private.season_access_reviews r where r.source_team_id=p_team and r.request_id=rid
   and r.source_grant_id=g.grant_id and r.access_revision=revision and r.reviewed_by<>g.user_id
   and tm_private.stage3d5_staff(r.reviewed_by,p_team,r.reviewer_role)
   and (public.tm_stage3d3_registration(r.reviewed_by,'status',null,false,false,false)->>'canProceed')='true';
  if existing_count>1 then return jsonb_build_object('ok',false,'code','activation-preflight-denied');end if;
  state:=case when existing_count=1 then case current_decision when 'approve' then 'approved' else 'omitted' end
   when exists(select 1 from tm_private.season_access_reviews r where r.source_team_id=p_team and r.request_id=rid and r.source_grant_id=g.grant_id) then 'stale'
   else 'pending' end;
  select coalesce((select display_name from tm_private.account_profiles where user_id=g.user_id),'') into profile_name;
  item:=jsonb_build_object('sourceGrantId',g.grant_id,'role',g.role,'name',profile_name,'personId',person,
   'accessRevision',revision,'state',state,'canReview',p_actor<>g.user_id and state in ('pending','stale'));
  rows:=rows||jsonb_build_array(item);
  if target_grant=g.grant_id then
   target_subject:=g.user_id;target_role:=g.role;target_revision:=revision;target_state:=state;
  end if;
 end loop;
 if selected_staff<>jsonb_array_length(plan.proposal->'staff') then
  return jsonb_build_object('ok',false,'code','activation-preflight-denied');end if;
 -- A person or role with multiple currently eligible account grants must be
 -- resolved in the existing intake flow before any new access is considered.
 if exists(select 1 from jsonb_array_elements(rows) x where x->>'personId' is not null
   group by x->>'personId' having count(*)>1)
 then return jsonb_build_object('ok',false,'code','activation-preflight-denied');end if;
 if p_action='season.access.read' then
  return jsonb_build_object('ok',true,'code','permitted','data',jsonb_build_object(
   'requestId',rid,'planRevision',detail->>'reviewRevision','candidates',rows,
   'returningWithoutGrant',jsonb_array_length(plan.proposal->'returning')-
    (select count(*) from jsonb_array_elements(rows) x where x->>'role'='team_player')));
 end if;
 if target_subject is null then return jsonb_build_object('ok',false,'code','scope-denied');end if;
 if target_subject=p_actor then return jsonb_build_object('ok',false,'code','role-denied');end if;
 if target_revision is distinct from obj->>'expectedRevision' then return jsonb_build_object('ok',false,'code','stale-version');end if;
 if obj->>'decision'='omit' and target_role<>'team_player' then return jsonb_build_object('ok',false,'code','invalid-request');end if;
 if target_state in ('approved','omitted') then
  if not exists(select 1 from tm_private.season_access_reviews r where r.source_team_id=p_team and r.request_id=rid
   and r.source_grant_id=target_grant and r.access_revision=target_revision and r.reviewed_by=p_actor
   and r.reviewer_role=p_role and r.decision=obj->>'decision')
  then return jsonb_build_object('ok',false,'code','already-assigned');end if;
 else
  insert into tm_private.season_access_reviews(source_team_id,request_id,source_grant_id,access_revision,reviewed_by,reviewer_role,decision)
  values(p_team,rid,target_grant,target_revision,p_actor,p_role,obj->>'decision');
  insert into tm_private.audit_events(user_id,team_id,action,resource_id,decision,reason_code)
  values(p_actor,p_team,'season.access.review',target_grant,'ALLOW','independent-next-season-access-decision');
 end if;
 return jsonb_build_object('ok',true,'code','committed','data',jsonb_build_object('requestId',rid,
 'sourceGrantId',target_grant,'accessRevision',target_revision,'state',case obj->>'decision' when 'approve' then 'approved' else 'omitted' end));
end;
$$;
revoke all on function public.tm_phase4_season_access(uuid,text,text,text,jsonb) from public,anon,authenticated;
grant execute on function public.tm_phase4_season_access(uuid,text,text,text,jsonb) to service_role;
commit;
