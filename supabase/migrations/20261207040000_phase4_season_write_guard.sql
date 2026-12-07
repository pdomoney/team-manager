-- Phase 4 historical write boundary. Empty lineage at install: no legacy
-- scope becomes read-only merely because this migration is installed.
begin;
create function tm_private.phase4_archived_scope_locked(p_team text)
returns boolean language plpgsql volatile security definer set search_path='' as $$
declare s text;
begin
 -- Serialize row mutations with the future activation transaction's team
 -- row lock. A previously unlinked team can become archived during a write.
 if p_team is null then return false;end if;
 select status into s from tm_private.teams where team_id=p_team for share;
 if not found then return false;end if;
 return s='archived' and exists(select 1 from tm_private.team_season_links where season_team_id=p_team);
end;
$$;
revoke all on function tm_private.phase4_archived_scope_locked(text) from public,anon,authenticated,service_role;

create function tm_private.phase4_guard_operational_history()
returns trigger language plpgsql security definer set search_path='' as $$
declare before_row jsonb; after_row jsonb; before_team text; after_team text;
 before_locked boolean:=false; after_locked boolean:=false;
begin
 if tg_op<>'INSERT' then before_row:=to_jsonb(old);end if;
 if tg_op<>'DELETE' then after_row:=to_jsonb(new);end if;
 if tg_table_name='play_revisions' then
  select team_id into before_team from tm_private.plays where play_id=before_row->>'play_id';
  select team_id into after_team from tm_private.plays where play_id=after_row->>'play_id';
 elsif tg_table_name in ('season_rollover_plans','season_rollover_reviews') then
  before_team:=before_row->>'source_team_id';after_team:=after_row->>'source_team_id';
 else
  before_team:=before_row->>'team_id';after_team:=after_row->>'team_id';
 end if;
 -- Lock in a stable order if an existing resource attempts a scope change.
 if before_team is not null and after_team is not null and before_team<>after_team then
  if before_team<after_team then
   before_locked:=tm_private.phase4_archived_scope_locked(before_team);
   after_locked:=tm_private.phase4_archived_scope_locked(after_team);
  else
   after_locked:=tm_private.phase4_archived_scope_locked(after_team);
   before_locked:=tm_private.phase4_archived_scope_locked(before_team);
  end if;
 else
  before_locked:=tm_private.phase4_archived_scope_locked(coalesce(before_team,after_team));
  after_locked:=before_locked;
 end if;
 if before_locked or after_locked then
  -- Security exceptions do not edit sporting records or extend access.
  -- Existing future-use withdrawal and grant revocation must remain possible
  -- through separately authorised service boundaries, even after completion.
  if tg_op='UPDATE' and before_team=after_team then
   if tg_table_name='role_grants' and before_row->>'status' in ('active','proposed')
    and after_row->>'status' in ('revoked','expired')
    and before_row-'status'=after_row-'status' then return new;end if;
   if tg_table_name='team_invitations' and before_row->>'status' in ('proposed','approved','claimed','activated')
    and after_row->>'status'='revoked'
    and before_row-array['status','updated_at']=after_row-array['status','updated_at'] then return new;end if;
   if tg_table_name='play_contributions' and before_row->>'state'='submitted' and after_row->>'state'='withdrawn'
    and after_row->>'withdrawn_at' is not null
    and before_row-array['state','withdrawn_at']=after_row-array['state','withdrawn_at'] then return new;end if;
  end if;
  raise exception using errcode='55000',message='Completed season records are read-only';
 end if;
 if tg_op='DELETE' then return old;end if;
 return new;
end;
$$;
revoke all on function tm_private.phase4_guard_operational_history() from public,anon,authenticated,service_role;

-- Keep linked season identifiers immutable. The only permitted team change
-- is completion with one explicitly linked, later active successor.
create function tm_private.phase4_guard_season_identity()
returns trigger language plpgsql security definer set search_path='' as $$
declare root text; n integer;
begin
 select continuing_team_id into root from tm_private.team_season_links where season_team_id=old.team_id;
 if not found then
  if tg_op='DELETE' then return old;end if;
  return new;
 end if;
 if tg_op='UPDATE' and old.status='active' and new.status='archived'
 and to_jsonb(old)-'status'=to_jsonb(new)-'status' then
  select count(*) into n from tm_private.team_season_links l join tm_private.teams t on t.team_id=l.season_team_id
   where l.continuing_team_id=root and l.season_team_id<>old.team_id
    and t.status='active' and t.season_ref=l.season_ref and l.season_ref>old.season_ref
    and t.club_ref=old.club_ref and t.sport_ref=old.sport_ref;
  if n=1 and (select count(*) from tm_private.team_season_links l join tm_private.teams t on t.team_id=l.season_team_id
   where l.continuing_team_id=root and t.status='active')=2 then return new;end if;
 end if;
 raise exception using errcode='55000',message='Linked season identity is protected';
end;
$$;
revoke all on function tm_private.phase4_guard_season_identity() from public,anon,authenticated,service_role;
create trigger phase4_season_identity_guard before update or delete on tm_private.teams
 for each row execute function tm_private.phase4_guard_season_identity();

-- Explicit table inventory, not a wildcard policy. The disposable test
-- checks every existing team_id table is accounted for. Audit rows stay
-- append-only. Shared account, club and platform records are not season rows.
create trigger phase4_operational_history_guard before insert or update or delete on tm_private.participations
 for each row execute function tm_private.phase4_guard_operational_history();
create trigger phase4_operational_history_guard before insert or update or delete on tm_private.role_grants
 for each row execute function tm_private.phase4_guard_operational_history();
create trigger phase4_operational_history_guard before insert or update or delete on tm_private.sessions
 for each row execute function tm_private.phase4_guard_operational_history();
create trigger phase4_operational_history_guard before insert or update or delete on tm_private.plays
 for each row execute function tm_private.phase4_guard_operational_history();
create trigger phase4_operational_history_guard before insert or update or delete on tm_private.availability
 for each row execute function tm_private.phase4_guard_operational_history();
create trigger phase4_operational_history_guard before insert or update or delete on tm_private.duties
 for each row execute function tm_private.phase4_guard_operational_history();
create trigger phase4_operational_history_guard before insert or update or delete on tm_private.mutation_receipts
 for each row execute function tm_private.phase4_guard_operational_history();
create trigger phase4_operational_history_guard before insert or update or delete on tm_private.team_invitations
 for each row execute function tm_private.phase4_guard_operational_history();
create trigger phase4_operational_history_guard before insert or update or delete on tm_private.team_attendance
 for each row execute function tm_private.phase4_guard_operational_history();
create trigger phase4_operational_history_guard before insert or update or delete on tm_private.team_notices
 for each row execute function tm_private.phase4_guard_operational_history();
create trigger phase4_operational_history_guard before insert or update or delete on tm_private.team_preferences
 for each row execute function tm_private.phase4_guard_operational_history();
create trigger phase4_operational_history_guard before insert or update or delete on tm_private.team_jerseys
 for each row execute function tm_private.phase4_guard_operational_history();
create trigger phase4_operational_history_guard before insert or update or delete on tm_private.team_competitions
 for each row execute function tm_private.phase4_guard_operational_history();
create trigger phase4_operational_history_guard before insert or update or delete on tm_private.team_competition_fixtures
 for each row execute function tm_private.phase4_guard_operational_history();
create trigger phase4_operational_history_guard before insert or update or delete on tm_private.team_message_log
 for each row execute function tm_private.phase4_guard_operational_history();
create trigger phase4_operational_history_guard before insert or update or delete on tm_private.team_match_selections
 for each row execute function tm_private.phase4_guard_operational_history();
create trigger phase4_operational_history_guard before insert or update or delete on tm_private.team_branding
 for each row execute function tm_private.phase4_guard_operational_history();
create trigger phase4_operational_history_guard before insert or update or delete on tm_private.matchday_arrivals
 for each row execute function tm_private.phase4_guard_operational_history();
create trigger phase4_operational_history_guard before insert or update or delete on tm_private.matchday_arrival_events
 for each row execute function tm_private.phase4_guard_operational_history();
create trigger phase4_operational_history_guard before insert or update or delete on tm_private.matchday_rules_profiles
 for each row execute function tm_private.phase4_guard_operational_history();
create trigger phase4_operational_history_guard before insert or update or delete on tm_private.matchday_records
 for each row execute function tm_private.phase4_guard_operational_history();
create trigger phase4_operational_history_guard before insert or update or delete on tm_private.matchday_events
 for each row execute function tm_private.phase4_guard_operational_history();
create trigger phase4_operational_history_guard before insert or update or delete on tm_private.play_assignments
 for each row execute function tm_private.phase4_guard_operational_history();
create trigger phase4_operational_history_guard before insert or update or delete on tm_private.play_contributions
 for each row execute function tm_private.phase4_guard_operational_history();
create trigger phase4_operational_history_guard before insert or update or delete on tm_private.curated_template_adoptions
 for each row execute function tm_private.phase4_guard_operational_history();
create trigger phase4_operational_history_guard before insert or update or delete on tm_private.play_revisions
 for each row execute function tm_private.phase4_guard_operational_history();
create trigger phase4_operational_history_guard before insert or update or delete on tm_private.season_rollover_plans
 for each row execute function tm_private.phase4_guard_operational_history();
create trigger phase4_operational_history_guard before insert or update or delete on tm_private.season_rollover_reviews
 for each row execute function tm_private.phase4_guard_operational_history();
commit;
