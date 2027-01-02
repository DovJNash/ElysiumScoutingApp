create table if not exists public.app_users (
  id text primary key,
  name text not null unique,
  password text not null,
  role text not null check (role in ('Scouter', 'Strategy', 'Leader')),
  team_number integer not null default 1937,
  team_name text not null default '',
  created_at timestamptz not null default now()
);

alter table public.app_users
  add column if not exists team_number integer not null default 1937;
alter table public.app_users
  add column if not exists team_name text not null default '';

-- Login compares names case-insensitively, so "Dov" and "dov" must not be two
-- different accounts. (If old duplicates exist this only prints a notice;
-- delete the duplicate from app_users and run the script again.)
do $$
begin
  create unique index if not exists app_users_name_lower_key
    on public.app_users (lower(name));
exception when unique_violation then
  raise notice 'app_users has names that differ only by upper/lower case - fix them and run this script again to enforce unique names.';
end $$;

-- V1.2 Google sign-in. A Google account is linked to one app account; after
-- a Google sign-in the app gets a session token that works wherever the
-- password does (app_secret_ok).
alter table public.app_users add column if not exists google_sub text;
create unique index if not exists app_users_google_sub_key
  on public.app_users (google_sub) where google_sub is not null;

create table if not exists public.app_sessions (
  token text primary key,
  user_id text not null references public.app_users(id) on delete cascade,
  created_at timestamptz not null default now()
);
revoke all on public.app_sessions from anon, authenticated;

-- True when p_secret is the account's password or one of its session tokens.
create or replace function public.app_secret_ok(p_user_id text, p_secret text)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select coalesce(p_secret, '') <> '' and (
    exists (
      select 1 from public.app_users
      where id = p_user_id and password = p_secret
    )
    or exists (
      select 1 from public.app_sessions
      where user_id = p_user_id and token = p_secret
    )
  );
$$;
revoke all on function public.app_secret_ok(text, text) from public, anon, authenticated;

-- V3.1: when an account is deleted its forms stay with the team. They no
-- longer hold the person's name or id: "scouterId" becomes 'deleted:<team>'.
create or replace function public.deleted_team(p_scouter_id text)
returns integer
language sql
immutable
as $$
  select substring(p_scouter_id from '^deleted:([0-9]{1,6})$')::integer
$$;

-- Nobody can sign up with an id that means "deleted account of a team".
do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'app_users_id_not_reserved') then
    alter table public.app_users add constraint app_users_id_not_reserved
      check (id !~ '^(deleted|team):');
  end if;
end $$;

create table if not exists public.team_catalog (
  team_number integer primary key,
  team_name text not null
);
alter table public.team_catalog drop column if exists access_code;

create table if not exists public.team_role_codes (
  team_number integer primary key references public.team_catalog(team_number)
    on delete cascade,
  strategy_code text not null,
  leader_code text not null
);
-- V1.2: Scouters also need their team's code, so nobody can sign up as a
-- Scouter of another team. Until the Leader sets it, Scouters can't sign up.
alter table public.team_role_codes add column if not exists scouter_code text;
revoke all on public.team_role_codes from anon, authenticated;

insert into public.team_catalog(team_number, team_name)
values (1937, 'Elysium')
on conflict (team_number) do update
set team_name = excluded.team_name;

create table if not exists public.competitions (
  id text primary key,
  name text not null,
  tba_event_key text,
  team_numbers integer[] not null default '{}',
  created_by text,
  created_at timestamptz not null default now()
);

create table if not exists public.match_schedules (
  id text primary key,
  competition_id text not null references public.competitions(id) on delete cascade,
  match_number integer not null,
  match_level text not null default 'qm',
  set_number integer not null default 1,
  red_team_numbers integer[] not null default '{}',
  blue_team_numbers integer[] not null default '{}',
  scheduled_at timestamptz,
  red_score integer,
  blue_score integer,
  updated_at timestamptz not null default now(),
  unique (competition_id, match_level, set_number, match_number)
);
-- Quals: robots that only fill an empty slot in a generated qualification
-- match (their result does not count for them).
alter table public.match_schedules
  add column if not exists surrogate_team_numbers integer[] not null default '{}';

create table if not exists public."Scouting" (
  "ID" text primary key,
  "uniqueKey" text not null unique,
  competition text not null,
  "scouterId" text not null,
  "scouterName" text not null,
  "teamNum" integer not null,
  "matchNum" integer not null,
  "matchLevel" text not null default 'qm',
  "matchSet" integer not null default 1,
  "startPos" text not null,
  "exitPos" text not null,
  "autoShoot" integer not null,
  "autoIntake" integer not null,
  "allianceCount" integer not null,
  "neutralCount" integer not null,
  "opponentCount" integer not null,
  "teleopShoot" integer not null,
  "teleopIntake" integer not null,
  "robotShowed" boolean not null default true,
  "fuelCountsAreRanges" boolean not null default false,
  "autoCycles" integer not null default 0,
  "autoFuelsDelivered" integer not null default 0,
  "autoIntakeSpeed" integer not null default 0,
  "autoPerformance" integer not null default 0,
  "teleopCanShootMoving" boolean not null default false,
  "teleopCycles" integer not null default 0,
  "teleopFuelsDelivered" integer not null default 0,
  "teleopIntakeSpeed" integer not null default 0,
  "teleopAccuracy" integer not null default 0,
  "teleopPerformance" integer not null default 0,
  "playedDefense" boolean not null default false,
  "defenseRating" integer not null default 0,
  "dealtWithDefense" boolean not null default false,
  "defenseResilience" integer not null default 0,
  climbed boolean not null default false,
  "climbLevel" text not null default '',
  "climbTimeSeconds" integer not null default 0,
  "doingDefence" integer not null,
  "standDefence" integer not null,
  "driverSkill" integer not null,
  notes text not null,
  "durationSeconds" integer not null,
  "createdAt" text not null
);
alter table public."Scouting"
  add column if not exists "matchNum" integer not null default 1,
  add column if not exists "matchLevel" text not null default 'qm',
  add column if not exists "matchSet" integer not null default 1;
alter table public."Scouting"
  add column if not exists "robotShowed" boolean not null default true,
  add column if not exists "fuelCountsAreRanges" boolean not null default false,
  add column if not exists "autoCycles" integer not null default 0,
  add column if not exists "autoFuelsDelivered" integer not null default 0,
  add column if not exists "autoIntakeSpeed" integer not null default 0,
  add column if not exists "autoPerformance" integer not null default 0,
  add column if not exists "teleopCanShootMoving" boolean not null default false,
  add column if not exists "teleopCycles" integer not null default 0,
  add column if not exists "teleopFuelsDelivered" integer not null default 0,
  add column if not exists "teleopIntakeSpeed" integer not null default 0,
  add column if not exists "teleopAccuracy" integer not null default 0,
  add column if not exists "teleopPerformance" integer not null default 0,
  add column if not exists "playedDefense" boolean not null default false,
  add column if not exists "defenseRating" integer not null default 0,
  add column if not exists "dealtWithDefense" boolean not null default false,
  add column if not exists "defenseResilience" integer not null default 0,
  add column if not exists climbed boolean not null default false,
  add column if not exists "climbLevel" text not null default '',
  add column if not exists "climbTimeSeconds" integer not null default 0;

create table if not exists public."SuperScouting" (
  "ID" text primary key,
  "uniqueKey" text not null unique,
  competition text not null,
  "scouterId" text not null,
  "scouterName" text not null,
  "teamNum" integer not null,
  auto text not null,
  "autoExitPath" text not null default '',
  bps text not null,
  "shootingLimits" text not null,
  "missPercent" text not null,
  "intakeSpeed" text not null,
  "RobotCap" text not null,
  "robotLimits" text not null,
  "driverSkills" text not null,
  penalties text not null,
  "bumpSpeed" text not null,
  "DriverTechnique" text not null,
  "defenceStyle" text not null,
  "shootingWhileMoving" text not null default '',
  "climbCapability" text not null default '',
  "durationSeconds" integer not null,
  "createdAt" text not null
);
alter table public."SuperScouting"
  add column if not exists "autoExitPath" text not null default '',
  add column if not exists "shootingWhileMoving" text not null default '',
  add column if not exists "climbCapability" text not null default '',
  add column if not exists "v5Data" text not null default '';

create table if not exists public.pit_scouting (
  id text primary key,
  "uniqueKey" text not null unique,
  competition text not null,
  "scouterId" text not null,
  "scouterName" text not null,
  "teamNum" integer not null,
  autonomous_types text not null default '',
  strengths text not null default '',
  difficulties text not null default '',
  defense text not null default '',
  other_notes text not null default '',
  "durationSeconds" integer not null default 60,
  "createdAt" text not null,
  "isSynced" boolean not null default true
);
-- Pit form V5 (balls in container, BPS, accuracy, climbing, bump/trench,
-- autonomous) as one JSON document.
alter table public.pit_scouting
  add column if not exists "v5Data" text not null default '';
-- Match form V4 (Pre-Match / Autonomous / Teleop + Endgame) as one JSON document.
alter table public."Scouting"
  add column if not exists "v4Data" text not null default '';

create table if not exists public.match_assignments (
  id bigint generated always as identity primary key,
  assigned_to text not null references public.app_users(id) on delete cascade,
  competition_id text not null,
  match_level text not null default 'qm',
  set_number integer not null default 1 check (set_number > 0),
  match_number integer not null check (match_number > 0),
  assigned_by text not null,
  assigned_at timestamptz not null default now(),
  unique (assigned_to, competition_id, match_level, set_number, match_number)
);
-- V5: the robot (team) the scouter watches in that match. 0 = older
-- assignments that only named the match, and Super Scouts who watch the
-- whole match.
alter table public.match_assignments
  add column if not exists team_number integer not null default 0;
-- What the person does in that match: 'scouting' (the match form) or
-- 'super' (Super Scouting). Strategy accounts can get either.
alter table public.match_assignments
  add column if not exists kind text not null default 'scouting';
do $$
begin
  alter table public.match_assignments
    add constraint match_assignments_kind_check
    check (kind in ('scouting', 'super'));
exception when duplicate_object then null;
end $$;

grant select on public.team_catalog, public.competitions, public.match_schedules
  to anon, authenticated;
-- Competitions and schedules change only through the leader_* functions.
revoke insert, update, delete on public.competitions, public.match_schedules,
  public.team_catalog from anon, authenticated;

-- Scouting data is private to each team. Nobody can read or write the form
-- tables with the public key: the app goes through the team_* / submit_* /
-- delete_* functions below, which check the account's password and only
-- show forms written by members of the same team.
revoke all on public."Scouting", public."SuperScouting", public.pit_scouting
  from anon, authenticated;
revoke all on public.app_users from anon, authenticated;
revoke all on public.match_assignments from anon, authenticated;

drop function if exists public.app_login(text, text);
drop function if exists public.app_signup(text, text, text, text, text);
drop function if exists public.app_signup(text, text, text, text, text, integer);
drop function if exists public.app_signup(text, text, text, text, text, integer, text);

create function public.app_login(p_name text, p_password text)
returns table(
  user_id text,
  user_name text,
  user_role text,
  team_number integer,
  team_name text
)
language sql
security definer
set search_path = public
as $$
  select u.id, u.name, u.role, u.team_number, coalesce(u.team_name, '')
  from app_users u
  where lower(u.name) = lower(p_name)
    and public.app_secret_ok(u.id, p_password)
  limit 1;
$$;

create function public.app_signup(
  p_id text,
  p_name text,
  p_password text,
  p_role text,
  p_code text default '',
  p_team_number integer default 0,
  p_team_name text default ''
)
returns table(
  user_id text,
  user_name text,
  user_role text,
  team_number integer,
  team_name text
)
language plpgsql
security definer
set search_path = public
as $$
declare
  v_role text;
  v_team_role_codes public.team_role_codes%rowtype;
begin
  v_role := case lower(p_role)
    when 'leader' then 'Leader'
    when 'lead' then 'Leader'
    when 'strategy' then 'Strategy'
    else 'Scouter'
  end;

  if p_team_number <= 0 or trim(p_team_name) = '' then
    raise exception 'Select a valid team before registering';
  end if;

  -- V1.2 password rules.
  if length(coalesce(p_password, '')) < 5 or p_password ~ '\s' then
    raise exception 'The password must be at least 5 characters, with no spaces';
  end if;

  select * into v_team_role_codes
  from public.team_role_codes
  where team_role_codes.team_number = p_team_number;
  if v_role = 'Scouter' then
    if not found or coalesce(v_team_role_codes.scouter_code, '') = '' then
      raise exception 'This team has not set a Scouter access code yet. Ask your team Leader';
    end if;
    if trim(coalesce(p_code, '')) <> v_team_role_codes.scouter_code then
      raise exception 'Invalid team-specific role access code';
    end if;
  else
    if not found then
      raise exception 'This team has not configured Strategy/Leader registration codes';
    end if;
    -- A missing or empty code is a wrong one (V3).
    if coalesce(p_code, '') = ''
      or (v_role = 'Strategy' and p_code is distinct from v_team_role_codes.strategy_code)
      or (v_role = 'Leader' and p_code is distinct from v_team_role_codes.leader_code) then
      raise exception 'Invalid team-specific role access code';
    end if;
  end if;

  if exists (
    select 1 from public.app_users where lower(name) = lower(trim(p_name))
  ) then
    raise exception 'This name is already taken. Choose another name, or log in.';
  end if;

  insert into public.app_users(id, name, password, role, team_number, team_name)
  values(p_id, trim(p_name), p_password, v_role, p_team_number, trim(p_team_name));

  return query
  select p_id, trim(p_name), v_role, p_team_number, trim(p_team_name);
end;
$$;

-- Who may delete a form:
--   * the account that submitted it (any role - a Strategy account can also
--     submit match forms), or
--   * a Leader, for forms submitted by an account of the Leader's own team.
-- (This used to compare the SCOUTED robot's number with the leader's team,
-- so a leader could only delete forms about their own robot.)
drop function if exists public.delete_scouting_record(text, text);
create or replace function public.delete_scouting_record(
  p_record_id text, p_requester_id text, p_password text
)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user public.app_users%rowtype;
  v_owner text;
  v_owner_team integer;
begin
  select * into v_user from public.app_users
  where id = p_requester_id and public.app_secret_ok(id, p_password);
  if not found then
    return false;
  end if;
  select "scouterId" into v_owner from public."Scouting" where "ID" = p_record_id;
  if not found then
    return true;
  end if;
  if v_owner = p_requester_id then
    delete from public."Scouting" where "ID" = p_record_id;
    return true;
  end if;
  if v_user.role = 'Leader' then
    select team_number into v_owner_team from public.app_users where id = v_owner;
    v_owner_team := coalesce(v_owner_team, public.deleted_team(v_owner));
    if v_owner_team is not null and v_owner_team = v_user.team_number then
      delete from public."Scouting" where "ID" = p_record_id;
      return true;
    end if;
  end if;
  return false;
end;
$$;

drop function if exists public.delete_super_scouting_record(text, text);
create or replace function public.delete_super_scouting_record(
  p_record_id text, p_requester_id text, p_password text
)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user public.app_users%rowtype;
  v_owner text;
  v_owner_team integer;
begin
  select * into v_user from public.app_users
  where id = p_requester_id and public.app_secret_ok(id, p_password);
  if not found then
    return false;
  end if;
  select "scouterId" into v_owner
  from public."SuperScouting" where "ID" = p_record_id;
  if not found then
    return true;
  end if;
  if v_owner = p_requester_id then
    delete from public."SuperScouting" where "ID" = p_record_id;
    return true;
  end if;
  if v_user.role = 'Leader' then
    select team_number into v_owner_team from public.app_users where id = v_owner;
    v_owner_team := coalesce(v_owner_team, public.deleted_team(v_owner));
    if v_owner_team is not null and v_owner_team = v_user.team_number then
      delete from public."SuperScouting" where "ID" = p_record_id;
      return true;
    end if;
  end if;
  return false;
end;
$$;

drop function if exists public.create_competition(text, text, text, integer[]);
create or replace function public.create_competition(
  p_requester_id text,
  p_password text,
  p_id text,
  p_name text,
  p_team_numbers integer[]
)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user public.app_users%rowtype;
  v_teams integer[];
begin
  select * into v_user
  from public.app_users
  where id = p_requester_id and public.app_secret_ok(id, p_password);
  if not found then
    raise exception 'Your sign-in has expired. Log out and log in again' using errcode = '28000';
  end if;
  if v_user.role <> 'Leader' then
    raise exception 'Only a Leader can create a competition';
  end if;
  v_teams := array(
    select distinct n from unnest(coalesce(p_team_numbers, '{}')) n order by n
  );
  if trim(coalesce(p_id, '')) = ''
     or trim(coalesce(p_name, '')) = ''
     or exists (select 1 from unnest(v_teams) n where n <= 0) then
    raise exception 'Enter a competition ID, name, and valid team numbers';
  end if;
  -- Quals: every competition needs at least 12 teams.
  if coalesce(array_length(v_teams, 1), 0) < 12 then
    raise exception 'A competition needs at least 12 teams';
  end if;
  insert into public.competitions(id, name, team_numbers, created_by)
  values (trim(p_id), trim(p_name), v_teams, p_requester_id);
  return true;
end;
$$;

revoke all on function public.app_login(text, text) from public;
revoke all on function public.app_signup(text, text, text, text, text, integer, text)
  from public;
grant execute on function public.app_login(text, text) to anon, authenticated;
grant execute on function public.app_signup(text, text, text, text, text, integer, text)
  to anon, authenticated;
revoke all on function public.delete_scouting_record(text, text, text)
  from public;
revoke all on function public.delete_super_scouting_record(text, text, text)
  from public;
grant execute on function public.delete_scouting_record(text, text, text)
  to anon, authenticated;
grant execute on function public.delete_super_scouting_record(text, text, text)
  to anon, authenticated;
revoke all on function public.create_competition(text, text, text, text, integer[])
  from public;
grant execute on function public.create_competition(text, text, text, text, integer[])
  to anon, authenticated;

-- Quals: the app generates the random qualification schedule (every team
-- plays 10 counted matches) and saves it here. Replaces the competition's
-- earlier quals and clears the quals assignments of the Leader's team, since
-- they pointed at the old schedule.
-- p_matches: [{"match_number":1,"red":[..3],"blue":[..3],"surrogates":[..]}]
drop function if exists public.leader_save_quals(text, text, text, jsonb);
create or replace function public.leader_save_quals(
  p_requester_id text,
  p_password text,
  p_competition_id text,
  p_matches jsonb
)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user public.app_users%rowtype;
  v_comp public.competitions%rowtype;
  v_match jsonb;
  v_number integer;
  v_red integer[];
  v_blue integer[];
  v_surrogates integer[];
  v_count integer := 0;
begin
  select * into v_user
  from public.app_users
  where id = p_requester_id and public.app_secret_ok(id, p_password);
  if not found then
    raise exception 'Your sign-in has expired. Log out and log in again' using errcode = '28000';
  end if;
  if v_user.role <> 'Leader' then
    raise exception 'Only a Leader can generate qualification matches';
  end if;
  select * into v_comp from public.competitions where id = p_competition_id;
  if not found then
    raise exception 'Competition not found';
  end if;
  if coalesce(v_comp.created_by, '') = '' or not exists (
    select 1 from public.app_users c
    where c.id = v_comp.created_by and c.team_number = v_user.team_number
  ) then
    raise exception 'Only a Leader of the team that created this competition can generate its quals';
  end if;
  if coalesce(array_length(v_comp.team_numbers, 1), 0) < 12 then
    raise exception 'A competition needs at least 12 teams';
  end if;
  if jsonb_typeof(p_matches) is distinct from 'array'
     or jsonb_array_length(p_matches) = 0 then
    raise exception 'No qualification matches to save';
  end if;

  delete from public.match_schedules
  where competition_id = p_competition_id and match_level = 'qm';
  delete from public.match_assignments a
  where a.competition_id = p_competition_id
    and a.match_level = 'qm'
    and exists (
      select 1 from public.app_users u
      where u.id = a.assigned_to and u.team_number = v_user.team_number
    );

  for v_match in select value from jsonb_array_elements(p_matches) loop
    v_number := (v_match->>'match_number')::integer;
    v_red := array(select x::integer from jsonb_array_elements_text(v_match->'red') x);
    v_blue := array(select x::integer from jsonb_array_elements_text(v_match->'blue') x);
    v_surrogates := array(
      select x::integer
      from jsonb_array_elements_text(coalesce(v_match->'surrogates', '[]'::jsonb)) x
    );
    if v_number is null or v_number <= 0
       or coalesce(array_length(v_red, 1), 0) <> 3
       or coalesce(array_length(v_blue, 1), 0) <> 3
       or not ((v_red || v_blue) <@ v_comp.team_numbers)
       or not (v_surrogates <@ (v_red || v_blue)) then
      raise exception 'Invalid qualification match %', coalesce(v_number::text, '?');
    end if;
    insert into public.match_schedules(
      id, competition_id, match_number, match_level, set_number,
      red_team_numbers, blue_team_numbers, surrogate_team_numbers, updated_at
    ) values (
      p_competition_id || '_qm' || v_number, p_competition_id, v_number, 'qm', 1,
      v_red, v_blue, v_surrogates, now()
    );
    v_count := v_count + 1;
  end loop;
  return v_count;
end;
$$;

revoke all on function public.leader_save_quals(text, text, text, jsonb) from public;
grant execute on function public.leader_save_quals(text, text, text, jsonb)
  to anon, authenticated;

drop function if exists public.leader_update_team_role_codes(text, text, text, text);
-- An empty code keeps the current one. All codes of a team must differ.
create or replace function public.leader_update_team_role_codes(
  p_requester_id text,
  p_password text,
  p_strategy_code text,
  p_leader_code text,
  p_scouter_code text default ''
)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user public.app_users%rowtype;
  v_codes public.team_role_codes%rowtype;
  v_strategy text := nullif(trim(coalesce(p_strategy_code, '')), '');
  v_leader text := nullif(trim(coalesce(p_leader_code, '')), '');
  v_scouter text := nullif(trim(coalesce(p_scouter_code, '')), '');
begin
  select * into v_user
  from public.app_users
  where id = p_requester_id and public.app_secret_ok(id, p_password);
  if not found then
    raise exception 'Your sign-in has expired. Log out and log in again' using errcode = '28000';
  end if;
  if v_user.role <> 'Leader' then
    raise exception 'Only a Leader can change team access codes';
  end if;
  if v_strategy is null and v_leader is null and v_scouter is null then
    raise exception 'Enter at least one new access code';
  end if;
  select * into v_codes
  from public.team_role_codes where team_number = v_user.team_number;
  if not found then
    raise exception 'This team has not configured role access codes';
  end if;
  v_strategy := coalesce(v_strategy, v_codes.strategy_code);
  v_leader := coalesce(v_leader, v_codes.leader_code);
  v_scouter := coalesce(v_scouter, v_codes.scouter_code);
  if v_strategy = v_leader
     or v_scouter = v_strategy
     or v_scouter = v_leader then
    raise exception 'The Scouter, Strategy and Leader codes must all be different';
  end if;
  update public.team_role_codes
  set strategy_code = v_strategy,
      leader_code = v_leader,
      scouter_code = v_scouter
  where team_number = v_user.team_number;
  return true;
end;
$$;

create or replace function public.leader_team_members(
  p_requester_id text,
  p_password text
)
returns table(user_id text, user_name text, user_role text)
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user public.app_users%rowtype;
begin
  select * into v_user
  from public.app_users
  where id = p_requester_id and public.app_secret_ok(id, p_password);
  if not found then
    raise exception 'Your sign-in has expired. Log out and log in again' using errcode = '28000';
  end if;
  if v_user.role <> 'Leader' then
    raise exception 'Only a Leader can view team members';
  end if;
  return query
  select u.id, u.name, u.role
  from public.app_users u
  where u.team_number = v_user.team_number
  order by u.name;
end;
$$;

drop function if exists public.leader_set_match_assignment(text, text, text, text, text, integer, integer, boolean);
drop function if exists public.leader_set_match_assignment(text, text, text, text, text, integer, integer, boolean, integer);
drop function if exists public.my_match_assignments(text, text);
drop function if exists public.leader_member_match_assignments(text, text, text);

create or replace function public.leader_set_match_assignment(
  p_requester_id text,
  p_password text,
  p_assigned_to text,
  p_competition_id text,
  p_match_level text,
  p_set_number integer,
  p_match_number integer,
  p_assigned boolean,
  p_team_number integer default 0,
  p_kind text default 'scouting'
)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  v_leader public.app_users%rowtype;
  v_assignee public.app_users%rowtype;
begin
  select * into v_leader
  from public.app_users
  where id = p_requester_id and public.app_secret_ok(id, p_password);
  if not found then
    raise exception 'Your sign-in has expired. Log out and log in again' using errcode = '28000';
  end if;
  if v_leader.role <> 'Leader' then
    raise exception 'Only a Leader can assign matches';
  end if;
  select * into v_assignee
  from public.app_users
  where id = p_assigned_to and team_number = v_leader.team_number;
  if not found or v_assignee.role not in ('Scouter', 'Strategy', 'Leader') then
    raise exception 'Choose someone from your team';
  end if;
  if trim(coalesce(p_competition_id, '')) = ''
     or p_match_number <= 0
     or p_set_number <= 0
     or coalesce(p_team_number, 0) < 0
     or coalesce(p_kind, 'scouting') not in ('scouting', 'super')
     or p_match_level not in ('pm', 'qm', 'ef', 'qf', 'sf', 'f') then
    raise exception 'Invalid match assignment';
  end if;
  if coalesce(p_kind, 'scouting') = 'super'
     and (v_assignee.role not in ('Strategy', 'Leader') or coalesce(p_team_number, 0) <= 0) then
    raise exception 'Super Scouting is assigned to a Strategy member or a Leader, for one robot';
  end if;
  if p_assigned then
    insert into public.match_assignments(
      assigned_to, competition_id, match_level, set_number, match_number,
      assigned_by, team_number, kind
    ) values (
      p_assigned_to, p_competition_id, p_match_level, p_set_number, p_match_number,
      p_requester_id, coalesce(p_team_number, 0), coalesce(p_kind, 'scouting')
    )
    on conflict (assigned_to, competition_id, match_level, set_number, match_number)
    do update set assigned_by = excluded.assigned_by,
                  team_number = excluded.team_number,
                  kind = excluded.kind,
                  shared = false, -- V3.3
                  assigned_at = now();
  else
    delete from public.match_assignments a
    where a.assigned_to = p_assigned_to
      and a.competition_id = p_competition_id
      and a.match_level = p_match_level
      and a.set_number = p_set_number
      and a.match_number = p_match_number
      and exists (
        select 1 from public.app_users u
        where u.id = a.assigned_to and u.team_number = v_leader.team_number
      );
  end if;
  return true;
end;
$$;

create or replace function public.my_match_assignments(
  p_user_id text,
  p_password text
)
returns table(
  competition_id text,
  match_level text,
  set_number integer,
  match_number integer,
  team_number integer,
  kind text
)
language plpgsql
security definer
set search_path = public
as $$
begin
  if not exists (
    select 1 from public.app_users u
    where u.id = p_user_id and public.app_secret_ok(u.id, p_password)
  ) then
    raise exception 'Invalid account credentials';
  end if;
  return query
  select a.competition_id, a.match_level, a.set_number, a.match_number,
         a.team_number, a.kind
  from public.match_assignments a
  where a.assigned_to = p_user_id
  order by a.competition_id, a.match_level, a.set_number, a.match_number;
end;
$$;

create or replace function public.leader_member_match_assignments(
  p_requester_id text,
  p_password text,
  p_assigned_to text
)
returns table(
  competition_id text,
  match_level text,
  set_number integer,
  match_number integer,
  team_number integer,
  kind text
)
language plpgsql
security definer
set search_path = public
as $$
declare
  v_leader public.app_users%rowtype;
begin
  select * into v_leader
  from public.app_users
  where id = p_requester_id and public.app_secret_ok(id, p_password);
  if not found then
    raise exception 'Your sign-in has expired. Log out and log in again' using errcode = '28000';
  end if;
  if v_leader.role <> 'Leader' then
    raise exception 'Only a Leader can view team assignments';
  end if;
  if not exists (
    select 1 from public.app_users u
    where u.id = p_assigned_to and u.team_number = v_leader.team_number
  ) then
    raise exception 'The selected user is not a member of your team';
  end if;
  return query
  select a.competition_id, a.match_level, a.set_number, a.match_number,
         a.team_number, a.kind
  from public.match_assignments a
  where a.assigned_to = p_assigned_to
  order by a.competition_id, a.match_level, a.set_number, a.match_number;
end;
$$;

create or replace function public.profile_update(
  p_user_id text,
  p_current_password text,
  p_new_name text,
  p_new_password text
)
returns table(user_id text, user_name text, user_role text, team_number integer, team_name text)
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user public.app_users%rowtype;
  v_name text := trim(coalesce(p_new_name, ''));
begin
  select * into v_user
  from public.app_users
  where id = p_user_id and public.app_secret_ok(id, p_current_password);
  if not found then
    raise exception 'Current password is incorrect';
  end if;
  if v_name = '' or trim(coalesce(p_new_password, '')) = '' then
    raise exception 'Name and password cannot be empty';
  end if;
  if p_new_password <> p_current_password
     and (length(p_new_password) < 5 or p_new_password ~ '\s') then
    raise exception 'The password must be at least 5 characters, with no spaces';
  end if;
  update public.app_users
  set name = v_name,
      password = case
        when p_new_password = p_current_password then password
        else p_new_password
      end
  where id = p_user_id;
  return query
  select u.id, u.name, u.role, u.team_number, coalesce(u.team_name, '')
  from public.app_users u where u.id = p_user_id;
exception
  when unique_violation then
    raise exception 'This name is already taken. Choose another name.';
end;
$$;

create or replace function public.profile_delete_account(
  p_user_id text,
  p_password text
)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user public.app_users%rowtype;
  v_kept text;
begin
  select * into v_user from public.app_users u
  where u.id = p_user_id and public.app_secret_ok(u.id, p_password);
  if not found then
    raise exception 'Current password is incorrect';
  end if;
  -- V3.1: the forms stay with the team, without the person's name or id.
  v_kept := 'deleted:' || v_user.team_number;
  update public."Scouting"
  set "uniqueKey" = 'deleted:' || "ID", "scouterName" = 'Deleted account',
      "scouterId" = v_kept
  where "scouterId" = p_user_id;
  update public."SuperScouting"
  set "uniqueKey" = 'deleted:' || "ID", "scouterName" = 'Deleted account',
      "scouterId" = v_kept
  where "scouterId" = p_user_id;
  update public.pit_scouting
  set "uniqueKey" = 'deleted:' || id, "scouterName" = 'Deleted account',
      "scouterId" = v_kept
  where "scouterId" = p_user_id;
  update public.deleted_forms set scouter_id = null where scouter_id = p_user_id;
  update public.form_images set uploaded_by = null where uploaded_by = p_user_id;
  update public.robot_photos set uploaded_by_name = null
  where uploaded_by_team = v_user.team_number and uploaded_by_name = v_user.name;
  delete from public.match_assignments where assigned_by = p_user_id;
  delete from public.app_users where id = p_user_id;
  return true;
end;
$$;

revoke all on function public.leader_update_team_role_codes(text, text, text, text, text)
  from public;
revoke all on function public.leader_team_members(text, text) from public;
revoke all on function public.leader_set_match_assignment(text, text, text, text, text, integer, integer, boolean, integer, text)
  from public;
revoke all on function public.my_match_assignments(text, text) from public;
revoke all on function public.leader_member_match_assignments(text, text, text)
  from public;
revoke all on function public.profile_update(text, text, text, text) from public;
revoke all on function public.profile_delete_account(text, text) from public;
grant execute on function public.leader_update_team_role_codes(text, text, text, text, text)
  to anon, authenticated;
grant execute on function public.leader_team_members(text, text)
  to anon, authenticated;
grant execute on function public.leader_set_match_assignment(text, text, text, text, text, integer, integer, boolean, integer, text)
  to anon, authenticated;
grant execute on function public.my_match_assignments(text, text)
  to anon, authenticated;
grant execute on function public.leader_member_match_assignments(text, text, text)
  to anon, authenticated;
grant execute on function public.profile_update(text, text, text, text)
  to anon, authenticated;
grant execute on function public.profile_delete_account(text, text)
  to anon, authenticated;

-- ------------------------------------------------------------------------
-- Scouting data lockdown: read and write forms only through these functions.
-- ------------------------------------------------------------------------

-- The verified account (id + password), or an error.
create or replace function public.app_verified_user(
  p_user_id text,
  p_password text
)
returns public.app_users
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user public.app_users%rowtype;
begin
  select * into v_user
  from public.app_users
  where id = p_user_id and public.app_secret_ok(id, p_password);
  if not found then
    raise exception 'Invalid account credentials' using errcode = '28000';
  end if;
  return v_user;
end;
$$;
revoke all on function public.app_verified_user(text, text) from public, anon, authenticated;

-- Forms written by members of the requester's team.
create or replace function public.team_scouting(p_user_id text, p_password text)
returns setof public."Scouting"
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user public.app_users;
begin
  v_user := public.app_verified_user(p_user_id, p_password);
  return query
  select s.* from public."Scouting" s
  cross join lateral (
    select coalesce(
      (select a.team_number from public.app_users a where a.id = s."scouterId"),
      public.deleted_team(s."scouterId")
    ) as team_number
  ) u
  where u.team_number = v_user.team_number;
end;
$$;

-- V1.3: match forms of every team at one event, for the "All teams" data
-- view. Scouter names and ids of other teams are not sent: each form only
-- says which team scouted it. Super Scouting and pit forms stay private.
create or replace function public.all_teams_scouting(
  p_user_id text,
  p_password text,
  p_competition text
)
returns setof jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user public.app_users;
begin
  v_user := public.app_verified_user(p_user_id, p_password);
  return query
  select to_jsonb(s) || jsonb_build_object(
    'scouterId', 'team:' || u.team_number,
    'scouterName', 'Team ' || u.team_number,
    'scoutingTeam', u.team_number,
    -- V3.1: the key has the scout's id in it, so other teams get the form's
    -- own id instead. A team knows its own keys, and the app needs them to
    -- count its forms once.
    'uniqueKey', case when u.team_number = v_user.team_number
      then s."uniqueKey" else s."ID" end
  )
  from public."Scouting" s
  cross join lateral (
    select coalesce(
      (select a.team_number from public.app_users a where a.id = s."scouterId"),
      public.deleted_team(s."scouterId")
    ) as team_number
  ) u
  where u.team_number is not null
    and s.competition = p_competition;
end;
$$;

create or replace function public.team_super_scouting(p_user_id text, p_password text)
returns setof public."SuperScouting"
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user public.app_users;
begin
  v_user := public.app_verified_user(p_user_id, p_password);
  return query
  select s.* from public."SuperScouting" s
  cross join lateral (
    select coalesce(
      (select a.team_number from public.app_users a where a.id = s."scouterId"),
      public.deleted_team(s."scouterId")
    ) as team_number
  ) u
  where u.team_number = v_user.team_number;
end;
$$;

create or replace function public.team_pit_scouting(p_user_id text, p_password text)
returns setof public.pit_scouting
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user public.app_users;
begin
  v_user := public.app_verified_user(p_user_id, p_password);
  return query
  select s.* from public.pit_scouting s
  cross join lateral (
    select coalesce(
      (select a.team_number from public.app_users a where a.id = s."scouterId"),
      public.deleted_team(s."scouterId")
    ) as team_number
  ) u
  where u.team_number = v_user.team_number;
end;
$$;

-- Saves one of your own forms. A newer form for the same team/match (same
-- uniqueKey) replaces your earlier one; resending the same form is harmless.
create or replace function public.submit_scouting(
  p_user_id text, p_password text, p_row jsonb
)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  v_row public."Scouting";
begin
  perform public.app_verified_user(p_user_id, p_password);
  v_row := jsonb_populate_record(null::public."Scouting", p_row);
  if v_row."scouterId" is distinct from p_user_id then
    raise exception 'You can only submit your own forms' using errcode = '42501';
  end if;
  delete from public."Scouting"
  where "scouterId" = p_user_id
    and ("ID" = v_row."ID" or "uniqueKey" = v_row."uniqueKey");
  insert into public."Scouting" select (v_row).*;
  return true;
end;
$$;

create or replace function public.submit_super_scouting(
  p_user_id text, p_password text, p_row jsonb
)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  v_row public."SuperScouting";
begin
  perform public.app_verified_user(p_user_id, p_password);
  v_row := jsonb_populate_record(null::public."SuperScouting", p_row);
  if v_row."scouterId" is distinct from p_user_id then
    raise exception 'You can only submit your own forms' using errcode = '42501';
  end if;
  delete from public."SuperScouting"
  where "scouterId" = p_user_id
    and ("ID" = v_row."ID" or "uniqueKey" = v_row."uniqueKey");
  insert into public."SuperScouting" select (v_row).*;
  return true;
end;
$$;

create or replace function public.submit_pit_scouting(
  p_user_id text, p_password text, p_row jsonb
)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  v_row public.pit_scouting;
begin
  perform public.app_verified_user(p_user_id, p_password);
  v_row := jsonb_populate_record(null::public.pit_scouting, p_row);
  if v_row."scouterId" is distinct from p_user_id then
    raise exception 'You can only submit your own forms' using errcode = '42501';
  end if;
  delete from public.pit_scouting
  where "scouterId" = p_user_id
    and (id = v_row.id or "uniqueKey" = v_row."uniqueKey");
  insert into public.pit_scouting select (v_row).*;
  return true;
end;
$$;

revoke all on function public.team_scouting(text, text) from public;
revoke all on function public.all_teams_scouting(text, text, text) from public;
revoke all on function public.team_super_scouting(text, text) from public;
revoke all on function public.team_pit_scouting(text, text) from public;
revoke all on function public.submit_scouting(text, text, jsonb) from public;
revoke all on function public.submit_super_scouting(text, text, jsonb) from public;
revoke all on function public.submit_pit_scouting(text, text, jsonb) from public;
grant execute on function public.team_scouting(text, text) to anon, authenticated;
grant execute on function public.all_teams_scouting(text, text, text) to anon, authenticated;
grant execute on function public.team_super_scouting(text, text) to anon, authenticated;
grant execute on function public.team_pit_scouting(text, text) to anon, authenticated;
grant execute on function public.submit_scouting(text, text, jsonb) to anon, authenticated;
grant execute on function public.submit_super_scouting(text, text, jsonb) to anon, authenticated;
grant execute on function public.submit_pit_scouting(text, text, jsonb) to anon, authenticated;

-- Realtime used to broadcast every new form to anyone listening. The app
-- now refreshes on its regular sync instead.
do $$
declare
  v_table text;
begin
  foreach v_table in array array['Scouting', 'SuperScouting', 'pit_scouting'] loop
    if exists (
      select 1 from pg_publication_tables
      where pubname = 'supabase_realtime'
        and schemaname = 'public'
        and tablename = v_table
    ) then
      execute format('alter publication supabase_realtime drop table public.%I', v_table);
    end if;
  end loop;
end $$;

-- ------------------------------------------------------------------------
-- V1.2: edit / delete a competition your team created.
-- ------------------------------------------------------------------------
create or replace function public.leader_update_competition(
  p_requester_id text,
  p_password text,
  p_id text,
  p_name text,
  p_team_numbers integer[]
)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user public.app_users%rowtype;
  v_comp public.competitions%rowtype;
  v_teams integer[];
begin
  select * into v_user
  from public.app_users
  where id = p_requester_id and public.app_secret_ok(id, p_password);
  if not found then
    raise exception 'Your sign-in has expired. Log out and log in again' using errcode = '28000';
  end if;
  if v_user.role <> 'Leader' then
    raise exception 'Only a Leader can change a competition';
  end if;
  select * into v_comp from public.competitions where id = p_id;
  if not found then
    raise exception 'Competition not found';
  end if;
  if coalesce(v_comp.created_by, '') = '' or not exists (
    select 1 from public.app_users c
    where c.id = v_comp.created_by and c.team_number = v_user.team_number
  ) then
    raise exception 'Only a Leader of the team that created this competition can change it';
  end if;
  v_teams := array(
    select distinct n from unnest(coalesce(p_team_numbers, '{}')) n order by n
  );
  if trim(coalesce(p_name, '')) = ''
     or exists (select 1 from unnest(v_teams) n where n <= 0) then
    raise exception 'Enter a competition name and valid team numbers';
  end if;
  if coalesce(array_length(v_teams, 1), 0) < 12 then
    raise exception 'A competition needs at least 12 teams';
  end if;
  update public.competitions
  set name = trim(p_name), team_numbers = v_teams
  where id = p_id;
  return true;
end;
$$;

-- Deletes the competition, its quals and every assignment for it. Submitted
-- forms are kept: creating a competition with the same ID shows them again.
create or replace function public.leader_delete_competition(
  p_requester_id text,
  p_password text,
  p_id text
)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user public.app_users%rowtype;
  v_comp public.competitions%rowtype;
begin
  select * into v_user
  from public.app_users
  where id = p_requester_id and public.app_secret_ok(id, p_password);
  if not found then
    raise exception 'Your sign-in has expired. Log out and log in again' using errcode = '28000';
  end if;
  if v_user.role <> 'Leader' then
    raise exception 'Only a Leader can delete a competition';
  end if;
  select * into v_comp from public.competitions where id = p_id;
  if not found then
    return true;
  end if;
  if coalesce(v_comp.created_by, '') = '' or not exists (
    select 1 from public.app_users c
    where c.id = v_comp.created_by and c.team_number = v_user.team_number
  ) then
    raise exception 'Only a Leader of the team that created this competition can delete it';
  end if;
  delete from public.match_assignments where competition_id = p_id;
  delete from public.competitions where id = p_id;
  return true;
end;
$$;

revoke all on function public.leader_update_competition(text, text, text, text, integer[]) from public;
revoke all on function public.leader_delete_competition(text, text, text) from public;
grant execute on function public.leader_update_competition(text, text, text, text, integer[])
  to anon, authenticated;
grant execute on function public.leader_delete_competition(text, text, text)
  to anon, authenticated;

-- ------------------------------------------------------------------------
-- V1.2: Google sign-in. These run with the Google sign-in of the device
-- (auth.uid()); each successful sign-in returns a new session token.
-- ------------------------------------------------------------------------
create or replace function public.app_google_login()
returns table(
  user_id text,
  user_name text,
  user_role text,
  team_number integer,
  team_name text,
  session_token text
)
language plpgsql
security definer
set search_path = public
as $$
declare
  v_sub text := auth.uid()::text;
  v_user public.app_users%rowtype;
  v_token text;
begin
  if v_sub is null then
    raise exception 'Sign in with Google first' using errcode = '28000';
  end if;
  select * into v_user from public.app_users u where u.google_sub = v_sub;
  if not found then
    return; -- no app account linked to this Google account yet
  end if;
  v_token := replace(gen_random_uuid()::text, '-', '')
          || replace(gen_random_uuid()::text, '-', '');
  insert into public.app_sessions(token, user_id) values (v_token, v_user.id);
  return query
  select v_user.id, v_user.name, v_user.role, v_user.team_number,
         coalesce(v_user.team_name, ''), v_token;
end;
$$;

-- V1.2.1: no sign-up with Google (link it after creating the account).
drop function if exists public.app_google_signup(text, text, text, integer, text);

-- Link the Google account of this device to an existing app account.
create or replace function public.app_link_google(p_user_id text, p_password text)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  v_sub text := auth.uid()::text;
begin
  if v_sub is null then
    raise exception 'Sign in with Google first' using errcode = '28000';
  end if;
  if not exists (
    select 1 from public.app_users
    where id = p_user_id and public.app_secret_ok(id, p_password)
  ) then
    raise exception 'Invalid account credentials' using errcode = '28000';
  end if;
  if exists (
    select 1 from public.app_users u
    where u.google_sub = v_sub and u.id <> p_user_id
  ) then
    raise exception 'This Google account is already linked to another app account';
  end if;
  update public.app_users set google_sub = v_sub where id = p_user_id;
  return true;
end;
$$;

-- Log out: the session token stops working.
create or replace function public.app_end_session(p_user_id text, p_token text)
returns boolean
language sql
security definer
set search_path = public
as $$
  delete from public.app_sessions where user_id = p_user_id and token = p_token
  returning true;
$$;

revoke all on function public.app_google_login() from public, anon;
revoke all on function public.app_link_google(text, text) from public, anon;
revoke all on function public.app_end_session(text, text) from public;
grant execute on function public.app_google_login() to authenticated;
grant execute on function public.app_link_google(text, text) to authenticated;
grant execute on function public.app_end_session(text, text) to anon, authenticated;

select routine_name
from information_schema.routines
where routine_schema = 'public'
  and routine_name in (
    'app_login',
    'app_signup',
    'delete_scouting_record',
    'delete_super_scouting_record',
    'team_scouting',
    'team_super_scouting',
    'team_pit_scouting',
    'submit_scouting',
    'submit_super_scouting',
    'submit_pit_scouting',
    'create_competition',
    'leader_update_competition',
    'leader_delete_competition',
    'app_google_login',
    'app_link_google',
    'app_end_session',
    'leader_save_quals',
    'leader_update_team_role_codes',
    'leader_team_members',
    'leader_set_match_assignment',
    'my_match_assignments',
    'leader_member_match_assignments',
    'profile_update',
    'profile_delete_account'
  )
order by routine_name;

-- V1.3.1: Form Customization. Each team can remove questions from its forms;
-- the list of removed questions applies to every member of the team.
create table if not exists public.team_form_settings (
  team_number integer primary key,
  hidden jsonb not null default '[]'::jsonb,
  updated_by text,
  updated_at timestamptz not null default now()
);
alter table public.team_form_settings enable row level security;
revoke all on public.team_form_settings from anon, authenticated;

-- The removed questions of the account's team (any member).
create or replace function public.team_form_settings_get(
  p_user_id text,
  p_password text
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user public.app_users;
begin
  v_user := public.app_verified_user(p_user_id, p_password);
  return coalesce(
    (select hidden from public.team_form_settings
     where team_number = v_user.team_number),
    '[]'::jsonb
  );
end;
$$;

-- Leader only: save the removed questions for the whole team.
create or replace function public.leader_save_form_settings(
  p_user_id text,
  p_password text,
  p_hidden jsonb
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user public.app_users;
begin
  v_user := public.app_verified_user(p_user_id, p_password);
  if v_user.role <> 'Leader' then
    raise exception 'Only a Leader can change the team forms';
  end if;
  if jsonb_typeof(p_hidden) <> 'array' or jsonb_array_length(p_hidden) > 200 then
    raise exception 'Invalid form settings';
  end if;
  insert into public.team_form_settings (team_number, hidden, updated_by, updated_at)
  values (v_user.team_number, p_hidden, v_user.id, now())
  on conflict (team_number) do update
    set hidden = excluded.hidden,
        updated_by = excluded.updated_by,
        updated_at = excluded.updated_at;
end;
$$;

revoke all on function public.team_form_settings_get(text, text) from public;
revoke all on function public.leader_save_form_settings(text, text, jsonb) from public;
grant execute on function public.team_form_settings_get(text, text) to anon, authenticated;
grant execute on function public.leader_save_form_settings(text, text, jsonb) to anon, authenticated;

-- V1.4: a Leader corrects a form of a member of the same team. The form
-- keeps its scouter (id and name); only the answers change.
create or replace function public.leader_edit_form(
  p_user_id text,
  p_password text,
  p_kind text,
  p_row jsonb
)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user public.app_users;
  v_id text;
  v_owner text;
  v_owner_name text;
  v_owner_team integer;
  v_scouting public."Scouting";
  v_super public."SuperScouting";
  v_pit public.pit_scouting;
begin
  v_user := public.app_verified_user(p_user_id, p_password);
  if v_user.role <> 'Leader' then
    raise exception 'Only a Leader can edit forms' using errcode = '42501';
  end if;
  if p_kind = 'match' then
    v_id := p_row->>'ID';
    select "scouterId", "scouterName" into v_owner, v_owner_name
    from public."Scouting" where "ID" = v_id;
  elsif p_kind = 'super' then
    v_id := p_row->>'ID';
    select "scouterId", "scouterName" into v_owner, v_owner_name
    from public."SuperScouting" where "ID" = v_id;
  elsif p_kind = 'pit' then
    v_id := p_row->>'id';
    select "scouterId", "scouterName" into v_owner, v_owner_name
    from public.pit_scouting where id = v_id;
  else
    raise exception 'Unknown form kind';
  end if;
  if v_owner is null then
    raise exception 'The form was not found' using errcode = 'P0002';
  end if;
  select team_number into v_owner_team from public.app_users where id = v_owner;
  v_owner_team := coalesce(v_owner_team, public.deleted_team(v_owner));
  if v_owner_team is distinct from v_user.team_number then
    raise exception 'You can only edit forms of your own team' using errcode = '42501';
  end if;
  -- The scouter and the form id never change.
  p_row := p_row || jsonb_build_object('scouterId', v_owner, 'scouterName', v_owner_name);
  if p_kind = 'match' then
    v_scouting := jsonb_populate_record(null::public."Scouting", p_row);
    delete from public."Scouting" where "ID" = v_id;
    insert into public."Scouting" select (v_scouting).*;
  elsif p_kind = 'super' then
    v_super := jsonb_populate_record(null::public."SuperScouting", p_row);
    delete from public."SuperScouting" where "ID" = v_id;
    insert into public."SuperScouting" select (v_super).*;
  else
    v_pit := jsonb_populate_record(null::public.pit_scouting, p_row);
    delete from public.pit_scouting where id = v_id;
    insert into public.pit_scouting select (v_pit).*;
  end if;
  return true;
end;
$$;

revoke all on function public.leader_edit_form(text, text, text, jsonb) from public;
grant execute on function public.leader_edit_form(text, text, text, jsonb) to anon, authenticated;

-- V1.4: match13 (ratings and predictions). The match13-proxy edge function
-- keeps one shared copy of each answer here, so every phone reads the same
-- copy and match13 is asked at most once a minute per event and question.
create table if not exists public.match13_cache (
  path text primary key,
  status integer not null default 0,
  body text not null default '',
  fetched_at timestamptz,
  refreshing_at timestamptz
);
alter table public.match13_cache enable row level security;
revoke all on public.match13_cache from anon, authenticated;

-- Only the edge function (service role): may this request ask match13 now?
-- True for exactly one caller once the copy is a minute old, and never more
-- than 30 times a minute in total (match13 allows 60).
create or replace function public.match13_claim_refresh(p_path text)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  v_claimed text;
begin
  if (select count(*) from public.match13_cache
      where refreshing_at > now() - interval '1 minute') >= 30 then
    return false;
  end if;
  insert into public.match13_cache (path) values (p_path)
  on conflict (path) do nothing;
  update public.match13_cache
  set refreshing_at = now()
  where path = p_path
    and (fetched_at is null or fetched_at < now() - interval '1 minute')
    and (refreshing_at is null or refreshing_at < now() - interval '20 seconds')
  returning path into v_claimed;
  return v_claimed is not null;
end;
$$;

revoke all on function public.match13_claim_refresh(text) from public, anon, authenticated;
grant execute on function public.match13_claim_refresh(text) to service_role;

-- V1.4.1: every assignment of one event, for the Leader's assignment screen
-- and the automatic assignment. Rows of the Leader's own team name the
-- person; rows of other teams only count (assigned_to is null).
create or replace function public.leader_event_assignments(
  p_requester_id text,
  p_password text,
  p_competition_id text
)
returns table(
  assigned_to text,
  own_team boolean,
  match_level text,
  set_number integer,
  match_number integer,
  team_number integer,
  kind text
)
language plpgsql
security definer
set search_path = public
as $$
declare
  v_leader public.app_users%rowtype;
begin
  select * into v_leader
  from public.app_users
  where id = p_requester_id and public.app_secret_ok(id, p_password);
  if not found then
    raise exception 'Your sign-in has expired. Log out and log in again' using errcode = '28000';
  end if;
  if v_leader.role <> 'Leader' then
    raise exception 'Only a Leader can view team assignments';
  end if;
  return query
  select case when u.team_number = v_leader.team_number then a.assigned_to end,
         u.team_number = v_leader.team_number,
         a.match_level, a.set_number, a.match_number, a.team_number, a.kind
  from public.match_assignments a
  join public.app_users u on u.id = a.assigned_to
  where a.competition_id = p_competition_id
    and (u.team_number = v_leader.team_number
         or not (public.team_is_private(v_leader.team_number)
                 or public.team_is_private(u.team_number)));
end;
$$;

-- V1.4.1: save many assignments at once (automatic assignment). Each row:
-- {assigned_to, match_level, set_number, match_number, team_number, kind}.
-- The same checks as leader_set_match_assignment; all rows or none.
create or replace function public.leader_set_match_assignments(
  p_requester_id text,
  p_password text,
  p_competition_id text,
  p_rows jsonb
)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_leader public.app_users%rowtype;
  v_row jsonb;
  v_role text;
  v_kind text;
  v_level text;
  v_set integer;
  v_match integer;
  v_team integer;
  v_count integer := 0;
begin
  select * into v_leader
  from public.app_users
  where id = p_requester_id and public.app_secret_ok(id, p_password);
  if not found then
    raise exception 'Your sign-in has expired. Log out and log in again' using errcode = '28000';
  end if;
  if v_leader.role <> 'Leader' then
    raise exception 'Only a Leader can assign matches';
  end if;
  if trim(coalesce(p_competition_id, '')) = ''
     or jsonb_typeof(p_rows) <> 'array'
     or jsonb_array_length(p_rows) > 3000 then
    raise exception 'Invalid match assignment';
  end if;
  for v_row in select * from jsonb_array_elements(p_rows) loop
    select u.role into v_role
    from public.app_users u
    where u.id = v_row->>'assigned_to' and u.team_number = v_leader.team_number;
    if v_role is null or v_role not in ('Scouter', 'Strategy', 'Leader') then
      raise exception 'Choose someone from your team';
    end if;
    v_kind := coalesce(v_row->>'kind', 'scouting');
    v_level := coalesce(v_row->>'match_level', 'qm');
    v_set := coalesce((v_row->>'set_number')::integer, 1);
    v_match := coalesce((v_row->>'match_number')::integer, 0);
    v_team := coalesce((v_row->>'team_number')::integer, 0);
    if v_match <= 0 or v_set <= 0 or v_team < 0
       or v_kind not in ('scouting', 'super')
       or v_level not in ('pm', 'qm', 'ef', 'qf', 'sf', 'f') then
      raise exception 'Invalid match assignment';
    end if;
    if v_kind = 'super' and (v_role not in ('Strategy', 'Leader') or v_team <= 0) then
      raise exception 'Super Scouting is assigned to a Strategy member or a Leader, for one robot';
    end if;
    insert into public.match_assignments(
      assigned_to, competition_id, match_level, set_number, match_number,
      assigned_by, team_number, kind
    ) values (
      v_row->>'assigned_to', p_competition_id, v_level, v_set, v_match,
      p_requester_id, v_team, v_kind
    )
    on conflict (assigned_to, competition_id, match_level, set_number, match_number)
    do update set assigned_by = excluded.assigned_by,
                  team_number = excluded.team_number,
                  kind = excluded.kind,
                  shared = false, -- V3.3
                  assigned_at = now();
    v_count := v_count + 1;
  end loop;
  return v_count;
end;
$$;

revoke all on function public.leader_event_assignments(text, text, text) from public;
grant execute on function public.leader_event_assignments(text, text, text) to anon, authenticated;
revoke all on function public.leader_set_match_assignments(text, text, text, jsonb) from public;
grant execute on function public.leader_set_match_assignments(text, text, text, jsonb) to anon, authenticated;

-- V1.4.4: Leaders can be assigned too (match scouting and Super Scouting),
-- and a Leader can clear the team's assignments in chosen matches of an
-- event (the matches that have not started yet), of everyone or of chosen
-- people.
create or replace function public.leader_clear_match_assignments(
  p_requester_id text,
  p_password text,
  p_competition_id text,
  p_matches jsonb,
  p_member_ids text[] default null
)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_leader public.app_users%rowtype;
  v_count integer;
begin
  select * into v_leader
  from public.app_users
  where id = p_requester_id and public.app_secret_ok(id, p_password);
  if not found then
    raise exception 'Your sign-in has expired. Log out and log in again' using errcode = '28000';
  end if;
  if v_leader.role <> 'Leader' then
    raise exception 'Only a Leader can assign matches';
  end if;
  if trim(coalesce(p_competition_id, '')) = ''
     or jsonb_typeof(coalesce(p_matches, 'null'::jsonb)) <> 'array' then
    raise exception 'Invalid match assignment';
  end if;
  delete from public.match_assignments a
  using jsonb_array_elements(p_matches) m
  where a.competition_id = p_competition_id
    and a.match_level = m->>'match_level'
    and a.set_number = (m->>'set_number')::integer
    and a.match_number = (m->>'match_number')::integer
    and (p_member_ids is null or a.assigned_to = any(p_member_ids))
    and exists (
      select 1 from public.app_users u
      where u.id = a.assigned_to and u.team_number = v_leader.team_number
    );
  get diagnostics v_count = row_count;
  return v_count;
end;
$$;

revoke all on function public.leader_clear_match_assignments(text, text, text, jsonb, text[]) from public;
grant execute on function public.leader_clear_match_assignments(text, text, text, jsonb, text[]) to anon, authenticated;
-- V1.4.5: phones download only the forms that changed since their last
-- download (and the ids of forms that were deleted), not every form of the
-- team every 15 seconds. Keeps the free plan's data allowance safe.
alter table public."Scouting" add column if not exists updated_at timestamptz not null default now();
alter table public."SuperScouting" add column if not exists updated_at timestamptz not null default now();
create index if not exists scouting_updated_at_idx on public."Scouting"(updated_at);
create index if not exists super_scouting_updated_at_idx on public."SuperScouting"(updated_at);

create or replace function public.form_touch_updated_at()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  new.updated_at := clock_timestamp();
  return new;
end;
$$;

drop trigger if exists scouting_touch_updated_at on public."Scouting";
create trigger scouting_touch_updated_at
before insert or update on public."Scouting"
for each row execute function public.form_touch_updated_at();

drop trigger if exists super_scouting_touch_updated_at on public."SuperScouting";
create trigger super_scouting_touch_updated_at
before insert or update on public."SuperScouting"
for each row execute function public.form_touch_updated_at();

-- Forms that were deleted, so other phones remove them too.
create table if not exists public.deleted_forms (
  id bigserial primary key,
  kind text not null,
  record_id text not null,
  scouter_id text,
  team_number integer,
  deleted_at timestamptz not null default clock_timestamp()
);
create index if not exists deleted_forms_team_time_idx on public.deleted_forms(team_number, deleted_at);
create index if not exists deleted_forms_time_idx on public.deleted_forms(deleted_at);
alter table public.deleted_forms enable row level security;
revoke all on public.deleted_forms from anon, authenticated;

create or replace function public.form_record_deletion()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  insert into public.deleted_forms(kind, record_id, scouter_id, team_number)
  values (
    case when tg_table_name = 'SuperScouting' then 'super' else 'scouting' end,
    old."ID",
    old."scouterId",
    coalesce((select u.team_number from public.app_users u where u.id = old."scouterId"),
      public.deleted_team(old."scouterId"))
  );
  -- Every phone downloads everything at least every 12 hours, so entries
  -- older than 3 days are no longer needed.
  delete from public.deleted_forms
  where deleted_at < clock_timestamp() - interval '3 days';
  return old;
end;
$$;

drop trigger if exists scouting_record_deletion on public."Scouting";
create trigger scouting_record_deletion
after delete on public."Scouting"
for each row execute function public.form_record_deletion();

drop trigger if exists super_scouting_record_deletion on public."SuperScouting";
create trigger super_scouting_record_deletion
after delete on public."SuperScouting"
for each row execute function public.form_record_deletion();

create or replace function public.team_scouting_since(
  p_user_id text,
  p_password text,
  p_since timestamptz,
  p_after_at timestamptz default null,
  p_after_id text default null
)
returns setof public."Scouting"
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user public.app_users;
begin
  v_user := public.app_verified_user(p_user_id, p_password);
  return query
  select s.* from public."Scouting" s
  cross join lateral (
    select coalesce(
      (select a.team_number from public.app_users a where a.id = s."scouterId"),
      public.deleted_team(s."scouterId")
    ) as team_number
  ) u
  where u.team_number = v_user.team_number
    and (p_since is null or s.updated_at > p_since)
    and (p_after_at is null or (s.updated_at, s."ID") > (p_after_at, coalesce(p_after_id, '')))
  order by s.updated_at, s."ID";
end;
$$;

create or replace function public.team_super_scouting_since(
  p_user_id text,
  p_password text,
  p_since timestamptz,
  p_after_at timestamptz default null,
  p_after_id text default null
)
returns setof public."SuperScouting"
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user public.app_users;
begin
  v_user := public.app_verified_user(p_user_id, p_password);
  return query
  select s.* from public."SuperScouting" s
  cross join lateral (
    select coalesce(
      (select a.team_number from public.app_users a where a.id = s."scouterId"),
      public.deleted_team(s."scouterId")
    ) as team_number
  ) u
  where u.team_number = v_user.team_number
    and (p_since is null or s.updated_at > p_since)
    and (p_after_at is null or (s.updated_at, s."ID") > (p_after_at, coalesce(p_after_id, '')))
  order by s.updated_at, s."ID";
end;
$$;

create or replace function public.team_deleted_forms_since(
  p_user_id text,
  p_password text,
  p_since timestamptz
)
returns table(kind text, record_id text, deleted_at timestamptz)
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user public.app_users;
begin
  v_user := public.app_verified_user(p_user_id, p_password);
  return query
  select d.kind, d.record_id, d.deleted_at from public.deleted_forms d
  where d.team_number = v_user.team_number
    and d.deleted_at > p_since
  order by d.deleted_at, d.id;
end;
$$;

revoke all on function public.team_scouting_since(text, text, timestamptz, timestamptz, text) from public;
revoke all on function public.team_super_scouting_since(text, text, timestamptz, timestamptz, text) from public;
revoke all on function public.team_deleted_forms_since(text, text, timestamptz) from public;
grant execute on function public.team_scouting_since(text, text, timestamptz, timestamptz, text) to anon, authenticated;
grant execute on function public.team_super_scouting_since(text, text, timestamptz, timestamptz, text) to anon, authenticated;
grant execute on function public.team_deleted_forms_since(text, text, timestamptz) to anon, authenticated;
revoke all on function public.form_touch_updated_at() from public, anon, authenticated;
revoke all on function public.form_record_deletion() from public, anon, authenticated;

-- V1.5: "Send to Pit Scouting". A scout who saw something unusual about a
-- robot during a match asks the team's Strategy members and Leaders to visit
-- that robot's pit. The first one who takes it claims the alert, and the
-- other devices close it.
create table if not exists public.pit_alerts (
  id uuid primary key default gen_random_uuid(),
  team_number integer not null,
  team_name text not null default '',
  competition_id text not null,
  match_level text not null default 'qm',
  set_number integer not null default 1,
  match_number integer not null,
  reported_team integer not null,
  reporter_id text not null,
  reporter_name text not null,
  created_at timestamptz not null default now(),
  claimed_by text,
  claimed_by_name text,
  claimed_at timestamptz
);
create index if not exists pit_alerts_team_time_idx
  on public.pit_alerts(team_number, created_at);
alter table public.pit_alerts enable row level security;
revoke all on public.pit_alerts from anon, authenticated;

create or replace function public.send_pit_alert(
  p_user_id text,
  p_password text,
  p_competition_id text,
  p_match_level text,
  p_set_number integer,
  p_match_number integer,
  p_reported_team integer
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user public.app_users;
  v_id uuid;
begin
  v_user := public.app_verified_user(p_user_id, p_password);
  if trim(coalesce(p_competition_id, '')) = ''
     or coalesce(p_match_number, 0) <= 0
     or coalesce(p_set_number, 0) <= 0
     or coalesce(p_reported_team, 0) <= 0
     or p_match_level not in ('pm', 'qm', 'ef', 'qf', 'sf', 'f') then
    raise exception 'Invalid pit alert';
  end if;
  -- Alerts older than two days are no longer needed.
  delete from public.pit_alerts where created_at < now() - interval '2 days';
  -- Two scouts reporting the same robot in the same match: one alert.
  select a.id into v_id
  from public.pit_alerts a
  where a.team_number = v_user.team_number
    and a.competition_id = p_competition_id
    and a.match_level = p_match_level
    and a.set_number = p_set_number
    and a.match_number = p_match_number
    and a.reported_team = p_reported_team
    and a.created_at > now() - interval '3 hours';
  if found then
    return v_id;
  end if;
  insert into public.pit_alerts(
    team_number, team_name, competition_id, match_level, set_number,
    match_number, reported_team, reporter_id, reporter_name
  ) values (
    v_user.team_number, v_user.team_name, p_competition_id, p_match_level,
    p_set_number, p_match_number, p_reported_team, v_user.id, v_user.name
  )
  returning id into v_id;
  return v_id;
end;
$$;

-- The team's alerts of the last 3 hours, for Strategy members and Leaders
-- (other accounts get none).
create or replace function public.team_pit_alerts(
  p_user_id text,
  p_password text
)
returns table(
  id uuid,
  team_number integer,
  team_name text,
  competition_id text,
  match_level text,
  set_number integer,
  match_number integer,
  reported_team integer,
  reporter_id text,
  reporter_name text,
  created_at timestamptz,
  claimed_by text,
  claimed_by_name text
)
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user public.app_users;
begin
  v_user := public.app_verified_user(p_user_id, p_password);
  if v_user.role not in ('Strategy', 'Leader') then
    return;
  end if;
  return query
  select a.id, a.team_number, a.team_name, a.competition_id, a.match_level,
         a.set_number, a.match_number, a.reported_team, a.reporter_id,
         a.reporter_name, a.created_at, a.claimed_by, a.claimed_by_name
  from public.pit_alerts a
  where a.team_number = v_user.team_number
    and a.created_at > now() - interval '3 hours'
  order by a.created_at;
end;
$$;

-- Takes an alert. Returns who has it: true when it is now this account's
-- (or already was), false with the name of the person who took it first.
create or replace function public.claim_pit_alert(
  p_user_id text,
  p_password text,
  p_alert_id uuid
)
returns table(claimed boolean, claimed_by_name text)
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user public.app_users;
  v_by text;
  v_by_name text;
begin
  v_user := public.app_verified_user(p_user_id, p_password);
  if v_user.role not in ('Strategy', 'Leader') then
    raise exception 'Only Strategy members and Leaders do pit visits';
  end if;
  update public.pit_alerts a
  set claimed_by = v_user.id,
      claimed_by_name = v_user.name,
      claimed_at = now()
  where a.id = p_alert_id
    and a.team_number = v_user.team_number
    and a.claimed_by is null;
  if found then
    return query select true, v_user.name;
    return;
  end if;
  select a.claimed_by, a.claimed_by_name into v_by, v_by_name
  from public.pit_alerts a
  where a.id = p_alert_id and a.team_number = v_user.team_number;
  if not found then
    raise exception 'This alert is no longer available';
  end if;
  return query select v_by = v_user.id, v_by_name;
end;
$$;

revoke all on function public.send_pit_alert(text, text, text, text, integer, integer, integer) from public;
revoke all on function public.team_pit_alerts(text, text) from public;
revoke all on function public.claim_pit_alert(text, text, uuid) from public;
grant execute on function public.send_pit_alert(text, text, text, text, integer, integer, integer) to anon, authenticated;
grant execute on function public.team_pit_alerts(text, text) to anon, authenticated;
grant execute on function public.claim_pit_alert(text, text, uuid) to anon, authenticated;

-- V1.5: the assignments overview. Everyone in a team sees who of the team
-- scouts which robot in each match of an event (match scouting or Super
-- Scouting), with names, to see the shifts. Team 1937's Leaders see the
-- assignments of every team's scouts (scout_team: the scout's team).
drop function if exists public.team_assignment_overview(text, text, text);
create function public.team_assignment_overview(
  p_user_id text,
  p_password text,
  p_competition_id text
)
returns table(
  assigned_to text,
  user_name text,
  scout_team integer,
  match_level text,
  set_number integer,
  match_number integer,
  team_number integer,
  kind text
)
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user public.app_users;
  v_all boolean;
begin
  v_user := public.app_verified_user(p_user_id, p_password);
  v_all := v_user.team_number = 1937 and v_user.role = 'Leader';
  return query
  select a.assigned_to, u.name, u.team_number, a.match_level, a.set_number,
         a.match_number, a.team_number, a.kind
  from public.match_assignments a
  join public.app_users u on u.id = a.assigned_to
  where a.competition_id = p_competition_id
    and (v_all or u.team_number = v_user.team_number)
  order by a.match_level, a.set_number, a.match_number, u.team_number, u.name;
end;
$$;
revoke all on function public.team_assignment_overview(text, text, text) from public;
grant execute on function public.team_assignment_overview(text, text, text) to anon, authenticated;

-- V1.5.1: competitions with the teams of any TBA event, also from outside
-- Israel. The names of the teams are saved with the competition
-- ({"254": "The Cheesy Poofs"}), so every phone shows them, also offline.
alter table public.competitions
  add column if not exists team_names jsonb not null default '{}'::jsonb;

-- Only names of the competition's teams, at most 100 characters each.
create or replace function public.competition_team_names(
  p_names jsonb,
  p_teams integer[]
)
returns jsonb
language sql
immutable
set search_path = public
as $$
  select coalesce(jsonb_object_agg(e.key, left(trim(e.value), 100)), '{}'::jsonb)
  from jsonb_each_text(
    case when jsonb_typeof(p_names) = 'object' then p_names else '{}'::jsonb end
  ) e
  where e.key ~ '^[1-9][0-9]{0,5}$'
    and e.key::integer = any(p_teams)
    and trim(e.value) <> '';
$$;
revoke all on function public.competition_team_names(jsonb, integer[]) from public;

drop function if exists public.create_competition(text, text, text, text, integer[]);
create or replace function public.create_competition(
  p_requester_id text,
  p_password text,
  p_id text,
  p_name text,
  p_team_numbers integer[],
  p_team_names jsonb default null
)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user public.app_users%rowtype;
  v_teams integer[];
begin
  select * into v_user
  from public.app_users
  where id = p_requester_id and public.app_secret_ok(id, p_password);
  if not found then
    raise exception 'Your sign-in has expired. Log out and log in again' using errcode = '28000';
  end if;
  if v_user.role <> 'Leader' then
    raise exception 'Only a Leader can create a competition';
  end if;
  v_teams := array(
    select distinct n from unnest(coalesce(p_team_numbers, '{}')) n order by n
  );
  if trim(coalesce(p_id, '')) = ''
     or trim(coalesce(p_name, '')) = ''
     or exists (select 1 from unnest(v_teams) n where n <= 0) then
    raise exception 'Enter a competition ID, name, and valid team numbers';
  end if;
  -- Quals: every competition needs at least 12 teams.
  if coalesce(array_length(v_teams, 1), 0) < 12 then
    raise exception 'A competition needs at least 12 teams';
  end if;
  insert into public.competitions(id, name, team_numbers, created_by, team_names)
  values (trim(p_id), trim(p_name), v_teams, p_requester_id,
          public.competition_team_names(p_team_names, v_teams));
  return true;
end;
$$;
revoke all on function public.create_competition(text, text, text, text, integer[], jsonb) from public;
grant execute on function public.create_competition(text, text, text, text, integer[], jsonb) to anon, authenticated;

drop function if exists public.leader_update_competition(text, text, text, text, integer[]);
create or replace function public.leader_update_competition(
  p_requester_id text,
  p_password text,
  p_id text,
  p_name text,
  p_team_numbers integer[],
  p_team_names jsonb default null
)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user public.app_users%rowtype;
  v_comp public.competitions%rowtype;
  v_teams integer[];
begin
  select * into v_user
  from public.app_users
  where id = p_requester_id and public.app_secret_ok(id, p_password);
  if not found then
    raise exception 'Your sign-in has expired. Log out and log in again' using errcode = '28000';
  end if;
  if v_user.role <> 'Leader' then
    raise exception 'Only a Leader can change a competition';
  end if;
  select * into v_comp from public.competitions where id = p_id;
  if not found then
    raise exception 'Competition not found';
  end if;
  if coalesce(v_comp.created_by, '') = '' or not exists (
    select 1 from public.app_users c
    where c.id = v_comp.created_by and c.team_number = v_user.team_number
  ) then
    raise exception 'Only a Leader of the team that created this competition can change it';
  end if;
  v_teams := array(
    select distinct n from unnest(coalesce(p_team_numbers, '{}')) n order by n
  );
  if trim(coalesce(p_name, '')) = ''
     or exists (select 1 from unnest(v_teams) n where n <= 0) then
    raise exception 'Enter a competition name and valid team numbers';
  end if;
  if coalesce(array_length(v_teams, 1), 0) < 12 then
    raise exception 'A competition needs at least 12 teams';
  end if;
  -- Older apps send no names: keep the saved ones (of teams still in it).
  update public.competitions
  set name = trim(p_name),
      team_numbers = v_teams,
      team_names = public.competition_team_names(
        coalesce(v_comp.team_names, '{}'::jsonb) || coalesce(p_team_names, '{}'::jsonb),
        v_teams)
  where id = p_id;
  return true;
end;
$$;
revoke all on function public.leader_update_competition(text, text, text, text, integer[], jsonb) from public;
grant execute on function public.leader_update_competition(text, text, text, text, integer[], jsonb) to anon, authenticated;

-- ===================== V2.0 (FTC) =====================
-- V2.0: FTC accounts. They live in their own tables, so no FRC function
-- (which all read public.app_users) can ever see or trust an FTC account:
-- an FTC Leader of team 1937 is never a Leader of FRC team 1937.

create table if not exists public.ftc_users (
  id text primary key,
  name text not null,
  password text not null,
  role text not null check (role in ('Scouter', 'Leader')),
  team_number integer not null check (team_number > 0),
  team_name text not null default '',
  created_at timestamptz not null default now(),
  google_sub text unique
);
do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'ftc_users_id_not_reserved') then
    alter table public.ftc_users add constraint ftc_users_id_not_reserved
      check (id !~ '^(deleted|team):');
  end if;
end $$;
create unique index if not exists ftc_users_name_key
  on public.ftc_users (lower(name));
alter table public.ftc_users enable row level security;
revoke all on public.ftc_users from anon, authenticated;

-- Each FTC team's sign-up codes (like team_role_codes for FRC).
create table if not exists public.ftc_team_codes (
  team_number integer primary key check (team_number > 0),
  scouter_code text,
  leader_code text
);
alter table public.ftc_team_codes enable row level security;
revoke all on public.ftc_team_codes from anon, authenticated;

-- Google sign-in sessions of FTC accounts.
create table if not exists public.ftc_sessions (
  token text primary key,
  user_id text not null references public.ftc_users(id) on delete cascade,
  created_at timestamptz not null default now()
);
alter table public.ftc_sessions enable row level security;
revoke all on public.ftc_sessions from anon, authenticated;

-- A name belongs to one account only, FRC or FTC.
create or replace function public.account_name_free()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if tg_table_name = 'app_users' then
    if exists (select 1 from public.ftc_users f
               where lower(f.name) = lower(trim(new.name))) then
      raise exception 'This name is already taken. Choose another name.'
        using errcode = '23505';
    end if;
  else
    if exists (select 1 from public.app_users u
               where lower(u.name) = lower(trim(new.name))) then
      raise exception 'This name is already taken. Choose another name.'
        using errcode = '23505';
    end if;
  end if;
  return new;
end;
$$;
drop trigger if exists app_users_name_free on public.app_users;
create trigger app_users_name_free
  before insert or update of name on public.app_users
  for each row execute function public.account_name_free();
drop trigger if exists ftc_users_name_free on public.ftc_users;
create trigger ftc_users_name_free
  before insert or update of name on public.ftc_users
  for each row execute function public.account_name_free();

-- A Google account is linked to one account only, FRC or FTC.
create or replace function public.account_google_free()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if new.google_sub is null then
    return new;
  end if;
  if (tg_table_name = 'app_users' and exists (
        select 1 from public.ftc_users f where f.google_sub = new.google_sub))
     or (tg_table_name = 'ftc_users' and exists (
        select 1 from public.app_users u where u.google_sub = new.google_sub)) then
    raise exception 'This Google account is already linked to another app account';
  end if;
  return new;
end;
$$;
drop trigger if exists app_users_google_free on public.app_users;
create trigger app_users_google_free
  before insert or update of google_sub on public.app_users
  for each row execute function public.account_google_free();
drop trigger if exists ftc_users_google_free on public.ftc_users;
create trigger ftc_users_google_free
  before insert or update of google_sub on public.ftc_users
  for each row execute function public.account_google_free();

create or replace function public.ftc_secret_ok(p_user_id text, p_secret text)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select coalesce(p_secret, '') <> '' and (
    exists (select 1 from public.ftc_users
            where id = p_user_id and password = p_secret)
    or exists (select 1 from public.ftc_sessions
               where user_id = p_user_id and token = p_secret)
  );
$$;
revoke all on function public.ftc_secret_ok(text, text) from public;

create or replace function public.ftc_signup(
  p_id text,
  p_name text,
  p_password text,
  p_role text,
  p_code text,
  p_team_number integer,
  p_team_name text
)
returns table(user_id text, user_name text, user_role text,
              team_number integer, team_name text)
language plpgsql
security definer
set search_path = public
as $$
declare
  v_role text := case lower(coalesce(p_role, ''))
    when 'leader' then 'Leader' else 'Scouter' end;
  v_codes public.ftc_team_codes%rowtype;
  v_code text;
begin
  if coalesce(p_team_number, 0) <= 0 or trim(coalesce(p_team_name, '')) = '' then
    raise exception 'Select a valid team before registering';
  end if;
  if trim(coalesce(p_name, '')) = '' then
    raise exception 'Name and password cannot be empty';
  end if;
  if length(coalesce(p_password, '')) < 5 or p_password ~ '\s' then
    raise exception 'The password must be at least 5 characters, with no spaces';
  end if;
  select * into v_codes from public.ftc_team_codes c
  where c.team_number = p_team_number;
  v_code := case v_role when 'Leader' then v_codes.leader_code
                        else v_codes.scouter_code end;
  if not found or coalesce(v_code, '') = '' then
    raise exception 'This team has not set its access codes yet. Ask your team Leader';
  end if;
  if trim(coalesce(p_code, '')) <> v_code then
    raise exception 'Invalid team-specific role access code';
  end if;
  insert into public.ftc_users(id, name, password, role, team_number, team_name)
  values (p_id, trim(p_name), p_password, v_role, p_team_number,
          left(trim(p_team_name), 100));
  return query
  select p_id, trim(p_name), v_role, p_team_number, left(trim(p_team_name), 100);
exception
  when unique_violation then
    raise exception 'This name is already taken. Choose another name, or log in.';
end;
$$;

-- Login for the V2 app: finds FRC and FTC accounts, and says which.
-- (Older apps keep app_login, which knows FRC accounts only.)
create or replace function public.app_login_any(p_name text, p_password text)
returns table(program text, user_id text, user_name text, user_role text,
              team_number integer, team_name text)
language sql
security definer
set search_path = public
as $$
  (select 'frc'::text, u.id, u.name, u.role, u.team_number,
          coalesce(u.team_name, '')
   from public.app_users u
   where lower(u.name) = lower(trim(p_name))
     and public.app_secret_ok(u.id, p_password)
   limit 1)
  union all
  (select 'ftc'::text, f.id, f.name, f.role, f.team_number, f.team_name
   from public.ftc_users f
   where lower(f.name) = lower(trim(p_name))
     and public.ftc_secret_ok(f.id, p_password)
   limit 1);
$$;

create or replace function public.ftc_google_login()
returns table(user_id text, user_name text, user_role text,
              team_number integer, team_name text, session_token text)
language plpgsql
security definer
set search_path = public
as $$
declare
  v_sub text := auth.uid()::text;
  v_user public.ftc_users%rowtype;
  v_token text;
begin
  if v_sub is null then
    raise exception 'Sign in with Google first' using errcode = '28000';
  end if;
  select * into v_user from public.ftc_users f where f.google_sub = v_sub;
  if not found then
    return;
  end if;
  v_token := replace(gen_random_uuid()::text, '-', '')
          || replace(gen_random_uuid()::text, '-', '');
  insert into public.ftc_sessions(token, user_id) values (v_token, v_user.id);
  return query
  select v_user.id, v_user.name, v_user.role, v_user.team_number,
         v_user.team_name, v_token;
end;
$$;

create or replace function public.ftc_link_google(p_user_id text, p_password text)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  v_sub text := auth.uid()::text;
begin
  if v_sub is null then
    raise exception 'Sign in with Google first' using errcode = '28000';
  end if;
  if not exists (select 1 from public.ftc_users
                 where id = p_user_id and public.ftc_secret_ok(id, p_password)) then
    raise exception 'Invalid account credentials' using errcode = '28000';
  end if;
  if exists (select 1 from public.ftc_users f
             where f.google_sub = v_sub and f.id <> p_user_id) then
    raise exception 'This Google account is already linked to another app account';
  end if;
  update public.ftc_users set google_sub = v_sub where id = p_user_id;
  return true;
end;
$$;

create or replace function public.ftc_end_session(p_user_id text, p_token text)
returns boolean
language sql
security definer
set search_path = public
as $$
  delete from public.ftc_sessions where user_id = p_user_id and token = p_token
  returning true;
$$;

create or replace function public.ftc_profile_update(
  p_user_id text,
  p_current_password text,
  p_new_name text,
  p_new_password text
)
returns table(user_id text, user_name text, user_role text,
              team_number integer, team_name text)
language plpgsql
security definer
set search_path = public
as $$
declare
  v_name text := trim(coalesce(p_new_name, ''));
begin
  if not exists (select 1 from public.ftc_users
                 where id = p_user_id
                   and public.ftc_secret_ok(id, p_current_password)) then
    raise exception 'Current password is incorrect';
  end if;
  if v_name = '' or trim(coalesce(p_new_password, '')) = '' then
    raise exception 'Name and password cannot be empty';
  end if;
  if p_new_password <> p_current_password
     and (length(p_new_password) < 5 or p_new_password ~ '\s') then
    raise exception 'The password must be at least 5 characters, with no spaces';
  end if;
  update public.ftc_users
  set name = v_name,
      password = case when p_new_password = p_current_password then password
                      else p_new_password end
  where id = p_user_id;
  return query
  select f.id, f.name, f.role, f.team_number, f.team_name
  from public.ftc_users f where f.id = p_user_id;
exception
  when unique_violation then
    raise exception 'This name is already taken. Choose another name.';
end;
$$;

create or replace function public.ftc_delete_account(p_user_id text, p_password text)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
begin
  if not exists (select 1 from public.ftc_users
                 where id = p_user_id and public.ftc_secret_ok(id, p_password)) then
    raise exception 'Current password is incorrect';
  end if;
  delete from public.ftc_users where id = p_user_id;
  return true;
end;
$$;

revoke all on function public.account_name_free() from public;
revoke all on function public.account_google_free() from public;
revoke all on function public.ftc_signup(text, text, text, text, text, integer, text) from public;
revoke all on function public.app_login_any(text, text) from public;
revoke all on function public.ftc_google_login() from public;
revoke all on function public.ftc_link_google(text, text) from public;
revoke all on function public.ftc_end_session(text, text) from public;
revoke all on function public.ftc_profile_update(text, text, text, text) from public;
revoke all on function public.ftc_delete_account(text, text) from public;
grant execute on function public.ftc_signup(text, text, text, text, text, integer, text) to anon, authenticated;
grant execute on function public.app_login_any(text, text) to anon, authenticated;
grant execute on function public.ftc_google_login() to authenticated;
grant execute on function public.ftc_link_google(text, text) to authenticated;
grant execute on function public.ftc_end_session(text, text) to anon, authenticated;
grant execute on function public.ftc_profile_update(text, text, text, text) to anon, authenticated;
grant execute on function public.ftc_delete_account(text, text) to anon, authenticated;

-- V2.0: FTC team logos. TOA has no logos, so an FTC Leader uploads the
-- team's logo (a small PNG, base64). Everyone can read them (sign-up list).
create table if not exists public.ftc_team_logos (
  team_number integer primary key check (team_number > 0),
  image text not null check (length(image) between 1 and 200000),
  updated_by text references public.ftc_users(id) on delete set null,
  updated_at timestamptz not null default now()
);
alter table public.ftc_team_logos enable row level security;
revoke all on public.ftc_team_logos from anon, authenticated;

-- Sets (or with null / '' removes) the logo of the Leader's own team.
create or replace function public.ftc_set_team_logo(
  p_user_id text,
  p_password text,
  p_image text
)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user public.ftc_users%rowtype;
begin
  select * into v_user from public.ftc_users
  where id = p_user_id and public.ftc_secret_ok(id, p_password);
  if not found then
    raise exception 'Your sign-in has expired. Log out and log in again'
      using errcode = '28000';
  end if;
  if v_user.role <> 'Leader' then
    raise exception 'Only a Leader can change the team logo';
  end if;
  if coalesce(p_image, '') = '' then
    delete from public.ftc_team_logos where team_number = v_user.team_number;
    return true;
  end if;
  if length(p_image) > 200000 or p_image !~ '^[A-Za-z0-9+/=]+$' then
    raise exception 'The logo image is not valid';
  end if;
  insert into public.ftc_team_logos(team_number, image, updated_by, updated_at)
  values (v_user.team_number, p_image, v_user.id, now())
  on conflict (team_number) do update
  set image = excluded.image,
      updated_by = excluded.updated_by,
      updated_at = now();
  return true;
end;
$$;

create or replace function public.ftc_team_logos()
returns table(team_number integer, image text, updated_at timestamptz)
language sql
stable
security definer
set search_path = public
as $$
  select l.team_number, l.image, l.updated_at from public.ftc_team_logos l;
$$;

revoke all on function public.ftc_set_team_logo(text, text, text) from public;
revoke all on function public.ftc_team_logos() from public;
grant execute on function public.ftc_set_team_logo(text, text, text) to anon, authenticated;
grant execute on function public.ftc_team_logos() to anon, authenticated;
-- ===================== V2.1 (FTC like FRC) =====================
-- FTC's own copies of FRC's team members, codes and assignments functions:
-- the same inputs and outputs, over FTC accounts only (Scouter and Leader).

create table if not exists public.ftc_match_assignments (
  id bigint generated always as identity primary key,
  assigned_to text not null references public.ftc_users(id) on delete cascade,
  competition_id text not null,
  match_level text not null default 'qm',
  set_number integer not null default 1,
  match_number integer not null,
  assigned_by text not null,
  assigned_at timestamptz not null default now(),
  team_number integer not null default 0,
  kind text not null default 'scouting',
  unique (assigned_to, competition_id, match_level, set_number, match_number)
);
create index if not exists ftc_match_assignments_competition
  on public.ftc_match_assignments (competition_id);
alter table public.ftc_match_assignments enable row level security;
revoke all on public.ftc_match_assignments from anon, authenticated;

create or replace function public.ftc_verified_user(p_user_id text, p_password text)
returns public.ftc_users
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user public.ftc_users%rowtype;
begin
  select * into v_user from public.ftc_users
  where id = p_user_id and public.ftc_secret_ok(id, p_password);
  if not found then
    raise exception 'Your sign-in has expired. Log out and log in again'
      using errcode = '28000';
  end if;
  return v_user;
end;
$$;

create or replace function public.ftc_verified_leader(p_user_id text, p_password text, p_action text)
returns public.ftc_users
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user public.ftc_users;
begin
  v_user := public.ftc_verified_user(p_user_id, p_password);
  if v_user.role <> 'Leader' then
    raise exception 'Only a Leader can %', p_action;
  end if;
  return v_user;
end;
$$;

create or replace function public.ftc_leader_team_members(p_requester_id text, p_password text)
returns table(user_id text, user_name text, user_role text)
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user public.ftc_users;
begin
  v_user := public.ftc_verified_leader(p_requester_id, p_password, 'view team members');
  return query
  select u.id, u.name, u.role from public.ftc_users u
  where u.team_number = v_user.team_number
  order by u.name;
end;
$$;

-- Same inputs as FRC's; FTC has no Strategy code (p_strategy_code is ignored).
create or replace function public.ftc_leader_update_team_role_codes(
  p_requester_id text,
  p_password text,
  p_strategy_code text,
  p_leader_code text,
  p_scouter_code text default ''
)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user public.ftc_users;
  v_codes public.ftc_team_codes%rowtype;
  v_leader text := nullif(trim(coalesce(p_leader_code, '')), '');
  v_scouter text := nullif(trim(coalesce(p_scouter_code, '')), '');
begin
  v_user := public.ftc_verified_leader(p_requester_id, p_password, 'change team access codes');
  if v_leader is null and v_scouter is null then
    raise exception 'Enter at least one new access code';
  end if;
  select * into v_codes from public.ftc_team_codes
  where team_number = v_user.team_number;
  if not found then
    raise exception 'This team has not configured role access codes';
  end if;
  v_leader := coalesce(v_leader, v_codes.leader_code);
  v_scouter := coalesce(v_scouter, v_codes.scouter_code);
  if v_scouter = v_leader then
    raise exception 'The Scouter and Leader codes must be different';
  end if;
  update public.ftc_team_codes
  set leader_code = v_leader, scouter_code = v_scouter
  where team_number = v_user.team_number;
  return true;
end;
$$;

create or replace function public.ftc_my_match_assignments(p_user_id text, p_password text)
returns table(competition_id text, match_level text, set_number integer,
              match_number integer, team_number integer, kind text)
language plpgsql
security definer
set search_path = public
as $$
begin
  perform public.ftc_verified_user(p_user_id, p_password);
  return query
  select a.competition_id, a.match_level, a.set_number, a.match_number,
         a.team_number, a.kind
  from public.ftc_match_assignments a
  where a.assigned_to = p_user_id
  order by a.competition_id, a.match_level, a.set_number, a.match_number;
end;
$$;

create or replace function public.ftc_leader_member_match_assignments(
  p_requester_id text, p_password text, p_assigned_to text)
returns table(competition_id text, match_level text, set_number integer,
              match_number integer, team_number integer, kind text)
language plpgsql
security definer
set search_path = public
as $$
declare
  v_leader public.ftc_users;
begin
  v_leader := public.ftc_verified_leader(p_requester_id, p_password, 'view team assignments');
  if not exists (select 1 from public.ftc_users u
                 where u.id = p_assigned_to and u.team_number = v_leader.team_number) then
    raise exception 'The selected user is not a member of your team';
  end if;
  return query
  select a.competition_id, a.match_level, a.set_number, a.match_number,
         a.team_number, a.kind
  from public.ftc_match_assignments a
  where a.assigned_to = p_assigned_to
  order by a.competition_id, a.match_level, a.set_number, a.match_number;
end;
$$;

create or replace function public.ftc_leader_event_assignments(
  p_requester_id text, p_password text, p_competition_id text)
returns table(assigned_to text, own_team boolean, match_level text,
              set_number integer, match_number integer, team_number integer, kind text)
language plpgsql
security definer
set search_path = public
as $$
declare
  v_leader public.ftc_users;
begin
  v_leader := public.ftc_verified_leader(p_requester_id, p_password, 'view team assignments');
  return query
  select case when u.team_number = v_leader.team_number then a.assigned_to end,
         u.team_number = v_leader.team_number,
         a.match_level, a.set_number, a.match_number, a.team_number, a.kind
  from public.ftc_match_assignments a
  join public.ftc_users u on u.id = a.assigned_to
  where a.competition_id = p_competition_id
    and (u.team_number = v_leader.team_number
         or not (public.ftc_team_is_private(v_leader.team_number)
                 or public.ftc_team_is_private(u.team_number)));
end;
$$;

create or replace function public.ftc_leader_set_match_assignments(
  p_requester_id text, p_password text, p_competition_id text, p_rows jsonb)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_leader public.ftc_users;
  v_row jsonb;
  v_role text;
  v_kind text;
  v_level text;
  v_set integer;
  v_match integer;
  v_team integer;
  v_count integer := 0;
begin
  v_leader := public.ftc_verified_leader(p_requester_id, p_password, 'assign matches');
  if trim(coalesce(p_competition_id, '')) = ''
     or jsonb_typeof(p_rows) <> 'array'
     or jsonb_array_length(p_rows) > 3000 then
    raise exception 'Invalid match assignment';
  end if;
  for v_row in select * from jsonb_array_elements(p_rows) loop
    v_role := null;
    select u.role into v_role from public.ftc_users u
    where u.id = v_row->>'assigned_to' and u.team_number = v_leader.team_number;
    if v_role is null then
      raise exception 'Choose someone from your team';
    end if;
    v_kind := coalesce(v_row->>'kind', 'scouting');
    v_level := coalesce(v_row->>'match_level', 'qm');
    v_set := coalesce((v_row->>'set_number')::integer, 1);
    v_match := coalesce((v_row->>'match_number')::integer, 0);
    v_team := coalesce((v_row->>'team_number')::integer, 0);
    if v_match <= 0 or v_set <= 0 or v_team < 0
       or v_kind not in ('scouting', 'super')
       or v_level not in ('pm', 'qm', 'ef', 'qf', 'sf', 'f') then
      raise exception 'Invalid match assignment';
    end if;
    if v_kind = 'super' and (v_role <> 'Leader' or v_team <= 0) then
      raise exception 'Super Scouting is assigned to a Leader, for one robot';
    end if;
    insert into public.ftc_match_assignments(
      assigned_to, competition_id, match_level, set_number, match_number,
      assigned_by, team_number, kind
    ) values (
      v_row->>'assigned_to', p_competition_id, v_level, v_set, v_match,
      p_requester_id, v_team, v_kind
    )
    on conflict (assigned_to, competition_id, match_level, set_number, match_number)
    do update set assigned_by = excluded.assigned_by,
                  team_number = excluded.team_number,
                  kind = excluded.kind,
                  shared = false, -- V3.3
                  assigned_at = now();
    v_count := v_count + 1;
  end loop;
  return v_count;
end;
$$;

create or replace function public.ftc_leader_clear_match_assignments(
  p_requester_id text, p_password text, p_competition_id text,
  p_matches jsonb, p_member_ids text[] default null)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_leader public.ftc_users;
  v_count integer;
begin
  v_leader := public.ftc_verified_leader(p_requester_id, p_password, 'assign matches');
  if trim(coalesce(p_competition_id, '')) = ''
     or jsonb_typeof(coalesce(p_matches, 'null'::jsonb)) <> 'array' then
    raise exception 'Invalid match assignment';
  end if;
  delete from public.ftc_match_assignments a
  using jsonb_array_elements(p_matches) m
  where a.competition_id = p_competition_id
    and a.match_level = m->>'match_level'
    and a.set_number = (m->>'set_number')::integer
    and a.match_number = (m->>'match_number')::integer
    and (p_member_ids is null or a.assigned_to = any(p_member_ids))
    and exists (select 1 from public.ftc_users u
                where u.id = a.assigned_to and u.team_number = v_leader.team_number);
  get diagnostics v_count = row_count;
  return v_count;
end;
$$;

create or replace function public.ftc_leader_set_match_assignment(
  p_requester_id text, p_password text, p_assigned_to text, p_competition_id text,
  p_match_level text, p_set_number integer, p_match_number integer,
  p_assigned boolean, p_team_number integer default 0, p_kind text default 'scouting')
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  v_leader public.ftc_users;
  v_assignee public.ftc_users%rowtype;
begin
  v_leader := public.ftc_verified_leader(p_requester_id, p_password, 'assign matches');
  select * into v_assignee from public.ftc_users
  where id = p_assigned_to and team_number = v_leader.team_number;
  if not found then
    raise exception 'Choose someone from your team';
  end if;
  if trim(coalesce(p_competition_id, '')) = ''
     or p_match_number <= 0
     or p_set_number <= 0
     or coalesce(p_team_number, 0) < 0
     or coalesce(p_kind, 'scouting') not in ('scouting', 'super')
     or p_match_level not in ('pm', 'qm', 'ef', 'qf', 'sf', 'f') then
    raise exception 'Invalid match assignment';
  end if;
  if coalesce(p_kind, 'scouting') = 'super'
     and (v_assignee.role <> 'Leader' or coalesce(p_team_number, 0) <= 0) then
    raise exception 'Super Scouting is assigned to a Leader, for one robot';
  end if;
  if p_assigned then
    insert into public.ftc_match_assignments(
      assigned_to, competition_id, match_level, set_number, match_number,
      assigned_by, team_number, kind
    ) values (
      p_assigned_to, p_competition_id, p_match_level, p_set_number, p_match_number,
      p_requester_id, coalesce(p_team_number, 0), coalesce(p_kind, 'scouting')
    )
    on conflict (assigned_to, competition_id, match_level, set_number, match_number)
    do update set assigned_by = excluded.assigned_by,
                  team_number = excluded.team_number,
                  kind = excluded.kind,
                  shared = false, -- V3.3
                  assigned_at = now();
  else
    delete from public.ftc_match_assignments a
    where a.assigned_to = p_assigned_to
      and a.competition_id = p_competition_id
      and a.match_level = p_match_level
      and a.set_number = p_set_number
      and a.match_number = p_match_number;
  end if;
  return true;
end;
$$;

create or replace function public.ftc_team_assignment_overview(
  p_user_id text, p_password text, p_competition_id text)
returns table(assigned_to text, user_name text, scout_team integer, match_level text,
              set_number integer, match_number integer, team_number integer, kind text)
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user public.ftc_users;
begin
  v_user := public.ftc_verified_user(p_user_id, p_password);
  return query
  select a.assigned_to, u.name, u.team_number, a.match_level, a.set_number,
         a.match_number, a.team_number, a.kind
  from public.ftc_match_assignments a
  join public.ftc_users u on u.id = a.assigned_to
  where a.competition_id = p_competition_id
    and u.team_number = v_user.team_number
  order by a.match_level, a.set_number, a.match_number, u.name;
end;
$$;

revoke all on function public.ftc_verified_user(text, text) from public, anon, authenticated;
revoke all on function public.ftc_verified_leader(text, text, text) from public, anon, authenticated;
revoke all on function public.ftc_leader_team_members(text, text) from public;
revoke all on function public.ftc_leader_update_team_role_codes(text, text, text, text, text) from public;
revoke all on function public.ftc_my_match_assignments(text, text) from public;
revoke all on function public.ftc_leader_member_match_assignments(text, text, text) from public;
revoke all on function public.ftc_leader_event_assignments(text, text, text) from public;
revoke all on function public.ftc_leader_set_match_assignments(text, text, text, jsonb) from public;
revoke all on function public.ftc_leader_clear_match_assignments(text, text, text, jsonb, text[]) from public;
revoke all on function public.ftc_leader_set_match_assignment(text, text, text, text, text, integer, integer, boolean, integer, text) from public;
revoke all on function public.ftc_team_assignment_overview(text, text, text) from public;
grant execute on function public.ftc_leader_team_members(text, text) to anon, authenticated;
grant execute on function public.ftc_leader_update_team_role_codes(text, text, text, text, text) to anon, authenticated;
grant execute on function public.ftc_my_match_assignments(text, text) to anon, authenticated;
grant execute on function public.ftc_leader_member_match_assignments(text, text, text) to anon, authenticated;
grant execute on function public.ftc_leader_event_assignments(text, text, text) to anon, authenticated;
grant execute on function public.ftc_leader_set_match_assignments(text, text, text, jsonb) to anon, authenticated;
grant execute on function public.ftc_leader_clear_match_assignments(text, text, text, jsonb, text[]) to anon, authenticated;
grant execute on function public.ftc_leader_set_match_assignment(text, text, text, text, text, integer, integer, boolean, integer, text) to anon, authenticated;
grant execute on function public.ftc_team_assignment_overview(text, text, text) to anon, authenticated;

-- ===================================================================
-- V2.2.1 (beta): the shared scouting network.
-- * Admins (app_admins) approve new teams and name the coordinators of
--   each event. Admins are added by hand in the database.
-- * Coordinators (event_coordinators) make one shared plan for an event
--   from the scouts every team gives (event_pool), and see every team's
--   assignments at that event. Team 1937 no longer has a built-in rule.
-- * All teams' match forms open to a team after its scouts send
--   network_forms_needed() match forms at that event.
-- * New teams ask to be added (team_signup_requests); an admin approves.
-- ===================================================================

create table if not exists public.app_admins (
  user_id text primary key references public.app_users(id) on delete cascade,
  added_at timestamptz not null default now()
);
alter table public.app_admins enable row level security;
revoke all on public.app_admins from anon, authenticated;

-- competition_id: the competition's id or its TBA event key.
create table if not exists public.event_coordinators (
  competition_id text not null,
  user_id text not null references public.app_users(id) on delete cascade,
  added_by text,
  added_at timestamptz not null default now(),
  primary key (competition_id, user_id)
);
alter table public.event_coordinators enable row level security;
revoke all on public.event_coordinators from anon, authenticated;

create table if not exists public.event_settings (
  competition_id text primary key,
  scouts_per_team integer not null default 2
    check (scouts_per_team between 0 and 20),
  updated_by text,
  updated_at timestamptz not null default now()
);
alter table public.event_settings enable row level security;
revoke all on public.event_settings from anon, authenticated;

-- The scouts each team gives to the shared plan of an event.
create table if not exists public.event_pool (
  competition_id text not null,
  user_id text not null references public.app_users(id) on delete cascade,
  team_number integer not null,
  added_by text,
  added_at timestamptz not null default now(),
  primary key (competition_id, user_id)
);
create index if not exists event_pool_team_idx on public.event_pool(competition_id, team_number);
alter table public.event_pool enable row level security;
revoke all on public.event_pool from anon, authenticated;

-- Assignments made by a coordinator's shared plan.
alter table public.match_assignments
  add column if not exists shared boolean not null default false;

create table if not exists public.team_signup_requests (
  id bigserial primary key,
  team_number integer not null check (team_number between 1 and 99999),
  team_name text not null,
  contact_name text not null,
  leader_code text not null,
  strategy_code text not null,
  scouter_code text not null,
  status text not null default 'pending'
    check (status in ('pending', 'approved', 'declined')),
  created_at timestamptz not null default now(),
  decided_by text,
  decided_at timestamptz
);
create index if not exists team_signup_requests_status_idx on public.team_signup_requests(status, created_at);
alter table public.team_signup_requests enable row level security;
revoke all on public.team_signup_requests from anon, authenticated;

create or replace function public.network_forms_needed()
returns integer language sql immutable as $$ select 4 $$;

-- V3.3: what other teams see of a scout's name.
create or replace function public.first_name(p_name text)
returns text language sql immutable
as $$ select split_part(trim(regexp_replace(coalesce(p_name, ''), '\s+', ' ', 'g')), ' ', 1) $$;
revoke all on function public.first_name(text) from public, anon, authenticated;

create or replace function public.network_is_admin(p_user_id text)
returns boolean
language sql stable security definer set search_path = public
as $$ select exists (select 1 from public.app_admins where user_id = p_user_id) $$;

-- A coordinator of the competition (by its id or TBA key), or an admin.
create or replace function public.network_is_coordinator(p_user_id text, p_competition text)
returns boolean
language sql stable security definer set search_path = public
as $$
  select public.network_is_admin(p_user_id) or exists (
    select 1 from public.event_coordinators c
    where c.user_id = p_user_id
      and (c.competition_id = p_competition
           or c.competition_id in (
             select tba_event_key from public.competitions
             where id = p_competition and tba_event_key is not null)
           or c.competition_id in (
             select id from public.competitions where tba_event_key = p_competition))
  )
$$;

-- Match forms (not practice) the team's scouts sent at the competition.
create or replace function public.network_team_forms(p_team integer, p_competition text)
returns integer
language sql stable security definer set search_path = public
as $$
  select count(*)::integer from public."Scouting" s
  cross join lateral (
    select coalesce(
      (select a.team_number from public.app_users a where a.id = s."scouterId"),
      public.deleted_team(s."scouterId")
    ) as team_number
  ) u
  where u.team_number = p_team and s.competition = p_competition
    and coalesce(s."matchLevel", 'qm') <> 'pm'
$$;

-- V3.2: a Leader chooses if the team takes part in shared scouting. No row:
-- nobody was asked yet, and the team's data stays as it was before V3.2.
create table if not exists public.team_sharing (
  team_number integer primary key,
  shared boolean not null,
  decided_by text,
  decided_at timestamptz not null default now()
);
-- V3.3: which question the Yes answered. 1: match forms and robot pictures,
-- without names (V3.2). 2: also names, Super and Pit forms, and assignments.
alter table public.team_sharing add column if not exists level smallint not null default 1;
alter table public.team_sharing enable row level security;
revoke all on public.team_sharing from anon, authenticated;

-- The team said No: it gives nothing to other teams and gets nothing.
create or replace function public.team_is_private(p_team integer)
returns boolean
language sql stable security definer set search_path = public
as $$
  select exists (
    select 1 from public.team_sharing where team_number = p_team and not shared)
$$;

-- V3.3: the team said Yes to everything that is shared since then.
create or replace function public.team_shares_all(p_team integer)
returns boolean
language sql stable security definer set search_path = public
as $$
  select exists (
    select 1 from public.team_sharing t
    where t.team_number = p_team and t.shared and t.level >= 2)
$$;

-- V3.3: the team said No. Its scouts leave the shared plans.
create or replace function public.team_sharing_left(p_team integer)
returns void
language sql security definer set search_path = public
as $$
  delete from public.match_assignments a using public.app_users u
  where a.shared and u.id = a.assigned_to and u.team_number = p_team;
  delete from public.event_pool p using public.app_users u
  where u.id = p.user_id and u.team_number = p_team;
$$;

create or replace function public.network_data_open(p_user public.app_users, p_competition text)
returns boolean
language sql stable security definer set search_path = public
as $$
  select not public.team_is_private(p_user.team_number)
     and (public.network_is_coordinator(p_user.id, p_competition)
      or public.network_team_forms(p_user.team_number, p_competition)
         >= public.network_forms_needed())
$$;

-- A Leader's answer for the team (V3.2).
create or replace function public.team_sharing_set(
  p_user_id text, p_password text, p_shared boolean
)
returns boolean
language plpgsql security definer set search_path = public
as $$
declare
  v_user public.app_users;
begin
  v_user := public.app_verified_user(p_user_id, p_password);
  if v_user.role <> 'Leader' then
    raise exception 'Only a Leader can do this.' using errcode = '42501';
  end if;
  if p_shared is null then
    raise exception 'Choose Yes or No' using errcode = '22023';
  end if;
  insert into public.team_sharing as t (team_number, shared, decided_by)
  values (v_user.team_number, p_shared, v_user.id)
  on conflict (team_number) do update set
    shared = excluded.shared, decided_by = excluded.decided_by, decided_at = now(),
    -- An older app does not take back a Yes to the newer question.
    level = case when t.shared and excluded.shared then t.level else 1 end;
  if not p_shared then
    perform public.team_sharing_left(v_user.team_number);
  end if;
  return p_shared;
end;
$$;

-- A Leader's answer to the question of V3.3.
create or replace function public.team_sharing_answer(
  p_user_id text, p_password text, p_shared boolean
)
returns boolean
language plpgsql security definer set search_path = public
as $$
declare
  v_user public.app_users;
begin
  v_user := public.app_verified_user(p_user_id, p_password);
  if v_user.role <> 'Leader' then
    raise exception 'Only a Leader can do this.' using errcode = '42501';
  end if;
  if p_shared is null then
    raise exception 'Choose Yes or No' using errcode = '22023';
  end if;
  insert into public.team_sharing (team_number, shared, level, decided_by)
  values (v_user.team_number, p_shared, case when p_shared then 2 else 1 end, v_user.id)
  on conflict (team_number) do update set
    shared = excluded.shared, level = excluded.level,
    decided_by = excluded.decided_by, decided_at = now();
  if not p_shared then
    perform public.team_sharing_left(v_user.team_number);
  end if;
  return p_shared;
end;
$$;
revoke all on function public.team_is_private(integer) from public, anon, authenticated;
revoke all on function public.team_shares_all(integer) from public, anon, authenticated;
revoke all on function public.team_sharing_left(integer) from public, anon, authenticated;
revoke all on function public.team_sharing_answer(text, text, boolean) from public;
grant execute on function public.team_sharing_answer(text, text, boolean) to anon, authenticated;
revoke all on function public.team_sharing_set(text, text, boolean) from public;
grant execute on function public.team_sharing_set(text, text, boolean) to anon, authenticated;

revoke all on function public.network_is_admin(text) from public, anon, authenticated;
revoke all on function public.network_is_coordinator(text, text) from public, anon, authenticated;
revoke all on function public.network_team_forms(integer, text) from public, anon, authenticated;
revoke all on function public.network_data_open(public.app_users, text) from public, anon, authenticated;

-- V3.3: a Leader who makes the shared plan of the event.
create or replace function public.network_makes_plan(p_user public.app_users, p_competition text)
returns boolean
language sql stable security definer set search_path = public
as $$
  select p_user.role = 'Leader' and public.team_shares_all(p_user.team_number)
     and public.network_is_coordinator(p_user.id, p_competition)
$$;
revoke all on function public.network_makes_plan(public.app_users, text) from public, anon, authenticated;

-- What the account can do in the network at a competition (p_competition
-- may be empty: then only admin).
create or replace function public.network_status(
  p_user_id text, p_password text, p_competition text default ''
)
returns jsonb
language plpgsql security definer set search_path = public
as $$
declare
  v_user public.app_users;
  v_comp text := coalesce(p_competition, '');
begin
  v_user := public.app_verified_user(p_user_id, p_password);
  return jsonb_build_object(
    'admin', public.network_is_admin(v_user.id),
    'coordinator', v_comp <> '' and public.network_is_coordinator(v_user.id, v_comp),
    'team_forms', case when v_comp = '' then 0
                  else public.network_team_forms(v_user.team_number, v_comp) end,
    'forms_needed', public.network_forms_needed(),
    'data_open', v_comp <> '' and public.network_data_open(v_user, v_comp),
    -- V3.2: the team's choice (null: no Leader answered yet).
    'sharing', (select t.shared from public.team_sharing t
                where t.team_number = v_user.team_number),
    -- V3.3: the question that a Yes answered.
    'sharing_level', (select case when t.shared then t.level else 0 end
                      from public.team_sharing t
                      where t.team_number = v_user.team_number),
    'scouts_per_team', coalesce(
      (select scouts_per_team from public.event_settings where competition_id = v_comp), 2),
    'pool', coalesce((
      select jsonb_agg(p.user_id order by p.user_id) from public.event_pool p
      where p.competition_id = v_comp and p.team_number = v_user.team_number), '[]'::jsonb),
    'coordinators', coalesce((
      select jsonb_agg(jsonb_build_object('name', public.first_name(u.name), 'team', u.team_number)
                       order by u.team_number, u.name)
      from public.event_coordinators c join public.app_users u on u.id = c.user_id
      where c.competition_id = v_comp and u.role = 'Leader'
        and public.team_shares_all(v_user.team_number)
        and public.team_shares_all(u.team_number)), '[]'::jsonb)
  );
end;
$$;

-- All teams' match forms of a competition changed after p_since (null =
-- all), p_limit at a time in (updated_at, ID) order. Scouter names and ids
-- of other teams are not sent. Only for teams that sent enough forms.
create or replace function public.all_teams_scouting_since(
  p_user_id text,
  p_password text,
  p_competition text,
  p_since timestamptz,
  p_after_at timestamptz default null,
  p_after_id text default null,
  p_limit integer default 1000
)
returns setof jsonb
language plpgsql security definer set search_path = public
as $$
declare
  v_user public.app_users;
begin
  v_user := public.app_verified_user(p_user_id, p_password);
  if public.team_is_private(v_user.team_number) then
    raise exception 'Your team does not take part in shared scouting' using errcode = '42501';
  end if;
  if not public.network_data_open(v_user, p_competition) then
    raise exception 'Your team needs to send % match forms at this event first',
      public.network_forms_needed() using errcode = '42501';
  end if;
  return query
  select to_jsonb(s) || jsonb_build_object(
    'scouterId', 'team:' || u.team_number,
    'scouterName', 'Team ' || u.team_number,
    'scoutingTeam', u.team_number,
    -- V3.1: the key has the scout's id in it, so other teams get the form's
    -- own id instead. A team knows its own keys, and the app needs them to
    -- count its forms once.
    'uniqueKey', case when u.team_number = v_user.team_number
      then s."uniqueKey" else s."ID" end
  )
  from public."Scouting" s
  cross join lateral (
    select coalesce(
      (select a.team_number from public.app_users a where a.id = s."scouterId"),
      public.deleted_team(s."scouterId")
    ) as team_number
  ) u
  where u.team_number is not null
    and not public.team_is_private(u.team_number)
    and s.competition = p_competition
    and (p_since is null or s.updated_at > p_since)
    and (p_after_at is null or (s.updated_at, s."ID") > (p_after_at, coalesce(p_after_id, '')))
  order by s.updated_at, s."ID"
  limit least(greatest(coalesce(p_limit, 1000), 1), 1000);
end;
$$;

-- Ids of match forms deleted after p_since (any team; ids only).
create or replace function public.all_teams_deleted_since(
  p_user_id text, p_password text, p_competition text, p_since timestamptz
)
returns table(record_id text, deleted_at timestamptz)
language plpgsql security definer set search_path = public
as $$
declare
  v_user public.app_users;
begin
  v_user := public.app_verified_user(p_user_id, p_password);
  if public.team_is_private(v_user.team_number) then
    raise exception 'Your team does not take part in shared scouting' using errcode = '42501';
  end if;
  if not public.network_data_open(v_user, p_competition) then
    raise exception 'Your team needs to send % match forms at this event first',
      public.network_forms_needed() using errcode = '42501';
  end if;
  return query
  select d.record_id, d.deleted_at from public.deleted_forms d
  where d.kind = 'scouting' and d.deleted_at > p_since
  order by d.deleted_at, d.id;
end;
$$;

-- V3.3: a person of another team at an event, without the account's id.
create or replace function public.shared_person(p_competition text, p_user_id text)
returns text language sql immutable
as $$ select md5(p_competition || ':' || p_user_id) $$;
revoke all on function public.shared_person(text, text) from public, anon, authenticated;

-- The assignments overview: the own team's. A coordinator of the event (and
-- an admin) also gets the shared plan, with first names (V3.3; before, every
-- assignment of every team).
drop function if exists public.team_assignment_overview(text, text, text);
create function public.team_assignment_overview(
  p_user_id text,
  p_password text,
  p_competition_id text
)
returns table(
  assigned_to text,
  user_name text,
  scout_team integer,
  match_level text,
  set_number integer,
  match_number integer,
  team_number integer,
  kind text,
  shared boolean
)
language plpgsql security definer set search_path = public
as $$
declare
  v_user public.app_users;
  v_all boolean;
begin
  v_user := public.app_verified_user(p_user_id, p_password);
  v_all := public.network_makes_plan(v_user, p_competition_id);
  return query
  select case when u.team_number = v_user.team_number then a.assigned_to
              else public.shared_person(p_competition_id, a.assigned_to) end,
         case when u.team_number = v_user.team_number then u.name
              else public.first_name(u.name) end,
         u.team_number, a.match_level, a.set_number,
         a.match_number, a.team_number, a.kind, a.shared
  from public.match_assignments a
  join public.app_users u on u.id = a.assigned_to
  where a.competition_id = p_competition_id
    and (u.team_number = v_user.team_number
         or (v_all and a.shared and public.team_shares_all(u.team_number)))
  order by a.match_level, a.set_number, a.match_number, u.team_number, u.name;
end;
$$;

-- Leader: the team's scouts for the shared plan of an event (replaces the
-- team's earlier list).
create or replace function public.leader_set_event_pool(
  p_user_id text, p_password text, p_competition text, p_user_ids jsonb
)
returns integer
language plpgsql security definer set search_path = public
as $$
declare
  v_user public.app_users;
  v_id text;
  v_count integer := 0;
begin
  v_user := public.app_verified_user(p_user_id, p_password);
  if v_user.role <> 'Leader' then
    raise exception 'Only a Leader can choose the team''s scouts';
  end if;
  if not public.team_shares_all(v_user.team_number) then
    raise exception 'Your team does not take part in shared scouting' using errcode = '42501';
  end if;
  if trim(coalesce(p_competition, '')) = '' or jsonb_typeof(p_user_ids) <> 'array'
     or jsonb_array_length(p_user_ids) > 30 then
    raise exception 'Invalid list of scouts';
  end if;
  delete from public.event_pool
  where competition_id = p_competition and team_number = v_user.team_number;
  for v_id in select jsonb_array_elements_text(p_user_ids) loop
    if not exists (select 1 from public.app_users
                   where id = v_id and team_number = v_user.team_number) then
      raise exception 'Choose someone from your team';
    end if;
    insert into public.event_pool(competition_id, user_id, team_number, added_by)
    values (p_competition, v_id, v_user.team_number, v_user.id)
    on conflict do nothing;
    v_count := v_count + 1;
  end loop;
  -- V3.3: who is not given anymore leaves the plan.
  delete from public.match_assignments a using public.app_users u
  where a.competition_id = p_competition and a.shared
    and u.id = a.assigned_to and u.team_number = v_user.team_number
    and not exists (select 1 from public.event_pool p
                    where p.competition_id = p_competition and p.user_id = u.id);
  return v_count;
end;
$$;

-- Coordinator: every team's scouts for the event's shared plan.
create or replace function public.coordinator_event_pool(
  p_user_id text, p_password text, p_competition text
)
returns table(user_id text, user_name text, team_number integer)
language plpgsql security definer set search_path = public
as $$
declare
  v_user public.app_users;
begin
  v_user := public.app_verified_user(p_user_id, p_password);
  if not public.network_makes_plan(v_user, p_competition) then
    raise exception 'Only a coordinator of this event can do this' using errcode = '42501';
  end if;
  return query
  select public.shared_person(p_competition, p.user_id), public.first_name(u.name), u.team_number
  from public.event_pool p join public.app_users u on u.id = p.user_id
  where p.competition_id = p_competition and public.team_shares_all(u.team_number)
  order by u.team_number, u.name;
end;
$$;

create or replace function public.coordinator_set_scouts_per_team(
  p_user_id text, p_password text, p_competition text, p_count integer
)
returns void
language plpgsql security definer set search_path = public
as $$
declare
  v_user public.app_users;
begin
  v_user := public.app_verified_user(p_user_id, p_password);
  if not public.network_makes_plan(v_user, p_competition) then
    raise exception 'Only a coordinator of this event can do this' using errcode = '42501';
  end if;
  if p_count is null or p_count < 0 or p_count > 20 then
    raise exception 'Choose between 0 and 20 scouts';
  end if;
  insert into public.event_settings(competition_id, scouts_per_team, updated_by, updated_at)
  values (p_competition, p_count, v_user.id, now())
  on conflict (competition_id) do update
    set scouts_per_team = excluded.scouts_per_team,
        updated_by = excluded.updated_by, updated_at = excluded.updated_at;
end;
$$;

-- Coordinator: save the shared plan. The plan's earlier assignments in the
-- matches of p_clear ("qm_1_12") are removed first; each row is an assignment
-- of a scout in the event's pool (assigned_to: the key of shared_person). All
-- or nothing. V3.3: a team's own assignment stays, and the answer is how many
-- of the rows were saved.
create or replace function public.coordinator_save_shared_plan(
  p_user_id text, p_password text, p_competition text, p_clear jsonb, p_rows jsonb
)
returns integer
language plpgsql security definer set search_path = public
as $$
declare
  v_user public.app_users;
  v_row jsonb;
  v_level text;
  v_set integer;
  v_match integer;
  v_team integer;
  v_kind text;
  v_who public.app_users;
  v_count integer := 0;
begin
  v_user := public.app_verified_user(p_user_id, p_password);
  if not public.network_makes_plan(v_user, p_competition) then
    raise exception 'Only a coordinator of this event can do this' using errcode = '42501';
  end if;
  if jsonb_typeof(p_clear) <> 'array' or jsonb_typeof(p_rows) <> 'array'
     or jsonb_array_length(p_rows) > 6000 or jsonb_array_length(p_clear) > 1000 then
    raise exception 'Invalid shared plan';
  end if;
  delete from public.match_assignments a
  where a.competition_id = p_competition and a.shared
    and (a.match_level || '_' || a.set_number || '_' || a.match_number)
        in (select jsonb_array_elements_text(p_clear));
  for v_row in select * from jsonb_array_elements(p_rows) loop
    select u.* into v_who
    from public.event_pool p join public.app_users u on u.id = p.user_id
    where p.competition_id = p_competition and public.team_shares_all(u.team_number)
      and v_row->>'assigned_to' in (u.id, public.shared_person(p_competition, u.id));
    if not found then
      raise exception 'Everyone in the plan must be one of the scouts the teams gave';
    end if;
    v_level := coalesce(v_row->>'match_level', 'qm');
    v_set := coalesce((v_row->>'set_number')::integer, 1);
    v_match := coalesce((v_row->>'match_number')::integer, 0);
    v_team := coalesce((v_row->>'team_number')::integer, 0);
    v_kind := coalesce(v_row->>'kind', 'scouting');
    if v_match <= 0 or v_set <= 0 or v_team <= 0
       or v_kind not in ('scouting', 'super')
       or v_level not in ('pm', 'qm', 'ef', 'qf', 'sf', 'f') then
      raise exception 'Invalid shared plan';
    end if;
    if v_kind = 'super' and v_who.role not in ('Strategy', 'Leader') then
      raise exception 'Super Scouting is assigned to a Strategy member or a Leader, for one robot';
    end if;
    insert into public.match_assignments as a (
      assigned_to, competition_id, match_level, set_number, match_number,
      assigned_by, team_number, kind, shared
    ) values (
      v_who.id, p_competition, v_level, v_set, v_match,
      v_user.id, v_team, v_kind, true
    )
    on conflict (assigned_to, competition_id, match_level, set_number, match_number)
    do update set assigned_by = excluded.assigned_by,
                  team_number = excluded.team_number,
                  kind = excluded.kind,
                  assigned_at = now()
      where a.shared;
    if found then
      v_count := v_count + 1;
    end if;
  end loop;
  return v_count;
end;
$$;

-- Anyone: ask to add a team that is not set up yet. The codes are the
-- team's sign-up codes once an admin approves.
create or replace function public.request_team_signup(
  p_team_number integer,
  p_team_name text,
  p_contact_name text,
  p_leader_code text,
  p_strategy_code text,
  p_scouter_code text
)
returns void
language plpgsql security definer set search_path = public
as $$
declare
  v_codes text[] := array[trim(coalesce(p_leader_code, '')),
                          trim(coalesce(p_strategy_code, '')),
                          trim(coalesce(p_scouter_code, ''))];
  v_code text;
begin
  if p_team_number is null or p_team_number < 1 or p_team_number > 99999 then
    raise exception 'Enter a valid team number';
  end if;
  if length(trim(coalesce(p_team_name, ''))) not between 1 and 80
     or length(trim(coalesce(p_contact_name, ''))) not between 2 and 60 then
    raise exception 'Fill in the team name and your name';
  end if;
  foreach v_code in array v_codes loop
    if length(v_code) not between 4 and 40 or v_code ~ '\s' then
      raise exception 'Each code needs 4 to 40 characters, with no spaces';
    end if;
  end loop;
  if v_codes[1] = v_codes[2] or v_codes[1] = v_codes[3] or v_codes[2] = v_codes[3] then
    raise exception 'The three codes must be different';
  end if;
  if exists (select 1 from public.team_role_codes where team_number = p_team_number) then
    raise exception 'This team is already set up. Ask your team Leader for the code';
  end if;
  if exists (select 1 from public.team_signup_requests
             where team_number = p_team_number and status = 'pending') then
    raise exception 'This team was already asked for. Wait for an admin to approve it';
  end if;
  if (select count(*) from public.team_signup_requests where status = 'pending') >= 200 then
    raise exception 'Too many teams are waiting. Try again later';
  end if;
  insert into public.team_signup_requests(
    team_number, team_name, contact_name, leader_code, strategy_code, scouter_code
  ) values (
    p_team_number, trim(p_team_name), trim(p_contact_name),
    v_codes[1], v_codes[2], v_codes[3]
  );
end;
$$;

create or replace function public.admin_team_requests(p_user_id text, p_password text)
returns table(id bigint, team_number integer, team_name text, contact_name text, created_at timestamptz)
language plpgsql security definer set search_path = public
as $$
declare
  v_user public.app_users;
begin
  v_user := public.app_verified_user(p_user_id, p_password);
  if not public.network_is_admin(v_user.id) then
    raise exception 'Only an admin can do this' using errcode = '42501';
  end if;
  return query
  select r.id, r.team_number, r.team_name, r.contact_name, r.created_at
  from public.team_signup_requests r
  where r.status = 'pending'
  order by r.created_at;
end;
$$;

create or replace function public.admin_decide_team_request(
  p_user_id text, p_password text, p_id bigint, p_approve boolean
)
returns void
language plpgsql security definer set search_path = public
as $$
declare
  v_user public.app_users;
  v_req public.team_signup_requests;
begin
  v_user := public.app_verified_user(p_user_id, p_password);
  if not public.network_is_admin(v_user.id) then
    raise exception 'Only an admin can do this' using errcode = '42501';
  end if;
  select * into v_req from public.team_signup_requests
  where id = p_id and status = 'pending' for update;
  if not found then
    raise exception 'This request was already handled';
  end if;
  if p_approve then
    if exists (select 1 from public.team_role_codes where team_number = v_req.team_number) then
      raise exception 'This team is already set up';
    end if;
    insert into public.team_catalog(team_number, team_name)
    values (v_req.team_number, v_req.team_name)
    on conflict (team_number) do nothing;
    insert into public.team_role_codes(team_number, strategy_code, leader_code, scouter_code)
    values (v_req.team_number, v_req.strategy_code, v_req.leader_code, v_req.scouter_code);
  end if;
  update public.team_signup_requests
  set status = case when p_approve then 'approved' else 'declined' end,
      decided_by = v_user.id, decided_at = now(),
      -- The codes now live in team_role_codes (or are not needed).
      leader_code = '', strategy_code = '', scouter_code = ''
  where id = p_id;
end;
$$;

-- V3.2: the teams that said No to shared scouting, for an admin. The app of
-- such a team has nothing about it anymore, so an admin turns it on again.
create or replace function public.admin_private_teams(p_user_id text, p_password text)
returns table(team_number integer, team_name text)
language plpgsql security definer set search_path = public
as $$
declare
  v_user public.app_users;
begin
  v_user := public.app_verified_user(p_user_id, p_password);
  if not public.network_is_admin(v_user.id) then
    raise exception 'Only an admin can do this' using errcode = '42501';
  end if;
  return query
  select t.team_number, coalesce(c.team_name,
    (select max(u.team_name) from public.app_users u where u.team_number = t.team_number), '')
  from public.team_sharing t
  left join public.team_catalog c on c.team_number = t.team_number
  where not t.shared
  order by t.team_number;
end;
$$;

-- Only for a team that answered: the others are asked by the app.
create or replace function public.admin_team_sharing_on(
  p_user_id text, p_password text, p_team integer
)
returns boolean
language plpgsql security definer set search_path = public
as $$
declare
  v_user public.app_users;
begin
  v_user := public.app_verified_user(p_user_id, p_password);
  if not public.network_is_admin(v_user.id) then
    raise exception 'Only an admin can do this' using errcode = '42501';
  end if;
  update public.team_sharing
  set shared = true, decided_by = v_user.id, decided_at = now()
  where team_number = p_team;
  if not found then
    raise exception 'This team did not choose yet.' using errcode = 'P0002';
  end if;
  return true;
end;
$$;
revoke all on function public.admin_private_teams(text, text) from public;
revoke all on function public.admin_team_sharing_on(text, text, integer) from public;
grant execute on function public.admin_private_teams(text, text) to anon, authenticated;
grant execute on function public.admin_team_sharing_on(text, text, integer) to anon, authenticated;

create or replace function public.admin_event_coordinators(
  p_user_id text, p_password text, p_competition text
)
returns table(user_id text, user_name text, team_number integer)
language plpgsql security definer set search_path = public
as $$
declare
  v_user public.app_users;
begin
  v_user := public.app_verified_user(p_user_id, p_password);
  if not public.network_is_admin(v_user.id) then
    raise exception 'Only an admin can do this' using errcode = '42501';
  end if;
  return query
  select c.user_id, u.name, u.team_number
  from public.event_coordinators c join public.app_users u on u.id = c.user_id
  where c.competition_id = p_competition
  order by u.team_number, u.name;
end;
$$;

-- Admin: make a Leader (by account name) a coordinator of the event, or
-- remove them.
create or replace function public.admin_set_coordinator(
  p_user_id text, p_password text, p_competition text, p_name text, p_add boolean
)
returns void
language plpgsql security definer set search_path = public
as $$
declare
  v_user public.app_users;
  v_target public.app_users;
begin
  v_user := public.app_verified_user(p_user_id, p_password);
  if not public.network_is_admin(v_user.id) then
    raise exception 'Only an admin can do this' using errcode = '42501';
  end if;
  if trim(coalesce(p_competition, '')) = '' then
    raise exception 'Choose an event first';
  end if;
  select * into v_target from public.app_users
  where lower(name) = lower(trim(coalesce(p_name, '')));
  if not found then
    raise exception 'No account has this name';
  end if;
  if p_add then
    if v_target.role <> 'Leader' or not public.team_shares_all(v_target.team_number) then
      raise exception 'Only a Leader of a team that shares can be a coordinator';
    end if;
    insert into public.event_coordinators(competition_id, user_id, added_by)
    values (p_competition, v_target.id, v_user.id)
    on conflict do nothing;
  else
    delete from public.event_coordinators
    where competition_id = p_competition and user_id = v_target.id;
  end if;
end;
$$;

revoke all on function public.network_status(text, text, text) from public;
revoke all on function public.all_teams_scouting_since(text, text, text, timestamptz, timestamptz, text, integer) from public;
revoke all on function public.all_teams_deleted_since(text, text, text, timestamptz) from public;
revoke all on function public.team_assignment_overview(text, text, text) from public;
revoke all on function public.leader_set_event_pool(text, text, text, jsonb) from public;
revoke all on function public.coordinator_event_pool(text, text, text) from public;
revoke all on function public.coordinator_set_scouts_per_team(text, text, text, integer) from public;
revoke all on function public.coordinator_save_shared_plan(text, text, text, jsonb, jsonb) from public;
revoke all on function public.request_team_signup(integer, text, text, text, text, text) from public;
revoke all on function public.admin_team_requests(text, text) from public;
revoke all on function public.admin_decide_team_request(text, text, bigint, boolean) from public;
revoke all on function public.admin_event_coordinators(text, text, text) from public;
revoke all on function public.admin_set_coordinator(text, text, text, text, boolean) from public;
grant execute on function public.network_status(text, text, text) to anon, authenticated;
grant execute on function public.all_teams_scouting_since(text, text, text, timestamptz, timestamptz, text, integer) to anon, authenticated;
grant execute on function public.all_teams_deleted_since(text, text, text, timestamptz) to anon, authenticated;
grant execute on function public.team_assignment_overview(text, text, text) to anon, authenticated;
grant execute on function public.leader_set_event_pool(text, text, text, jsonb) to anon, authenticated;
grant execute on function public.coordinator_event_pool(text, text, text) to anon, authenticated;
grant execute on function public.coordinator_set_scouts_per_team(text, text, text, integer) to anon, authenticated;
grant execute on function public.coordinator_save_shared_plan(text, text, text, jsonb, jsonb) to anon, authenticated;
grant execute on function public.request_team_signup(integer, text, text, text, text, text) to anon, authenticated;
grant execute on function public.admin_team_requests(text, text) to anon, authenticated;
grant execute on function public.admin_decide_team_request(text, text, bigint, boolean) to anon, authenticated;
grant execute on function public.admin_event_coordinators(text, text, text) to anon, authenticated;
grant execute on function public.admin_set_coordinator(text, text, text, text, boolean) to anon, authenticated;

-- V2.2.1: the older all-teams function (V1.3, used by versions before
-- V2.2.1) follows the same rule: only teams that sent enough match forms
-- at the event get every team's forms.
create or replace function public.all_teams_scouting(
  p_user_id text,
  p_password text,
  p_competition text
)
returns setof jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user public.app_users;
begin
  v_user := public.app_verified_user(p_user_id, p_password);
  if public.team_is_private(v_user.team_number) then
    raise exception 'Your team does not take part in shared scouting' using errcode = '42501';
  end if;
  if not public.network_data_open(v_user, p_competition) then
    raise exception 'Your team needs to send % match forms at this event first',
      public.network_forms_needed() using errcode = '42501';
  end if;
  return query
  select to_jsonb(s) || jsonb_build_object(
    'scouterId', 'team:' || u.team_number,
    'scouterName', 'Team ' || u.team_number,
    'scoutingTeam', u.team_number,
    -- V3.1: the key has the scout's id in it, so other teams get the form's
    -- own id instead. A team knows its own keys, and the app needs them to
    -- count its forms once.
    'uniqueKey', case when u.team_number = v_user.team_number
      then s."uniqueKey" else s."ID" end
  )
  from public."Scouting" s
  cross join lateral (
    select coalesce(
      (select a.team_number from public.app_users a where a.id = s."scouterId"),
      public.deleted_team(s."scouterId")
    ) as team_number
  ) u
  where u.team_number is not null
    and s.competition = p_competition;
end;
$$;

-- ===================================================================
-- V2.3: forms for any game, the pick list and the match plan.
--
-- * The questions of a form live in a form file (scouting_forms), not in
--   the app. An admin publishes the shared form of a game; a Leader
--   publishes the extra questions of their own team. Versions are never
--   changed or deleted, so every submitted form can still be opened.
--   Version 1 of each 2026 form comes with the app and is not in the table.
-- * Submitted forms say which form file they were filled in with.
-- * The pick list belongs to a team at an event and is shared by its
--   Strategy members and Leaders.
-- * The match plan belongs to a team and a match; the whole team reads it.
--
-- Everything here only adds: versions of the app before V2.3 keep working.
-- They cannot correct a form that was filled in with a form file.
-- ===================================================================

-- Nullable on purpose: older versions of the app send forms without these
-- keys, and jsonb_populate_record then fills in null.
alter table public."Scouting"
  add column if not exists "formRef" text default '',
  add column if not exists answers text default '',
  add column if not exists "extraRef" text default '',
  add column if not exists "extraAnswers" text default '';
alter table public."SuperScouting"
  add column if not exists "formRef" text default '',
  add column if not exists answers text default '',
  add column if not exists "extraRef" text default '',
  add column if not exists "extraAnswers" text default '';
alter table public.pit_scouting
  add column if not exists "formRef" text default '',
  add column if not exists answers text default '',
  add column if not exists "extraRef" text default '',
  add column if not exists "extraAnswers" text default '';

create table if not exists public.scouting_forms (
  id bigint generated always as identity primary key,
  program text not null default 'frc' check (program in ('frc', 'ftc')),
  season integer not null check (season between 2020 and 2100),
  kind text not null check (kind in ('match', 'super', 'pit')),
  -- 0 = the shared form of every team, otherwise one team's own questions.
  team_number integer not null default 0,
  version integer not null check (version > 0),
  body jsonb not null,
  published_by text,
  published_name text not null default '',
  published_at timestamptz not null default now(),
  unique (program, season, kind, team_number, version)
);
alter table public.scouting_forms enable row level security;
revoke all on public.scouting_forms from anon, authenticated;

-- One form file as the app reads it.
create or replace function public.scouting_form_json(p_form public.scouting_forms)
returns jsonb
language sql immutable
as $$
  select (p_form).body || jsonb_build_object(
    'id', (p_form).id,
    'program', (p_form).program,
    'season', (p_form).season,
    'kind', (p_form).kind,
    'team', (p_form).team_number,
    'version', (p_form).version,
    'publishedBy', (p_form).published_name,
    'publishedAt', (p_form).published_at
  )
$$;

-- The form files after p_after: the shared ones and those of the account's
-- own team. A phone keeps what it has and asks only for newer ones.
create or replace function public.scouting_forms_get(
  p_user_id text, p_password text, p_after bigint default 0
)
returns setof jsonb
language plpgsql security definer set search_path = public
as $$
declare
  v_user public.app_users;
begin
  v_user := public.app_verified_user(p_user_id, p_password);
  return query
  select public.scouting_form_json(f) from public.scouting_forms f
  where f.id > coalesce(p_after, 0)
    and f.team_number in (0, v_user.team_number)
  order by f.id
  limit 200;
end;
$$;

-- Publishes a new version. p_base is the version it was made from: when
-- somebody published in the meantime nothing is saved, so two people never
-- overwrite each other.
create or replace function public.scouting_form_publish(
  p_user_id text,
  p_password text,
  p_body jsonb,
  p_base integer,
  p_own_team boolean
)
returns jsonb
language plpgsql security definer set search_path = public
as $$
declare
  v_user public.app_users;
  v_team integer;
  v_program text := coalesce(p_body->>'program', 'frc');
  v_season integer;
  v_kind text := p_body->>'kind';
  v_latest integer;
  v_questions integer;
  v_form public.scouting_forms;
begin
  v_user := public.app_verified_user(p_user_id, p_password);
  if p_own_team then
    if v_user.role <> 'Leader' then
      raise exception 'Only a Leader can change the team''s questions' using errcode = '42501';
    end if;
    v_team := v_user.team_number;
  else
    if not public.network_is_admin(v_user.id) then
      raise exception 'Only an admin can publish the form of every team' using errcode = '42501';
    end if;
    v_team := 0;
  end if;
  if jsonb_typeof(p_body) <> 'object'
     or jsonb_typeof(p_body->'season') is distinct from 'number'
     or jsonb_typeof(p_body->'questions') is distinct from 'array'
     or v_kind is null or v_kind not in ('match', 'super', 'pit')
     or length(p_body::text) > 200000 then
    raise exception 'Invalid form' using errcode = '22023';
  end if;
  v_season := (p_body->>'season')::integer;
  v_questions := jsonb_array_length(p_body->'questions');
  -- A team may take back all of its own questions; the shared form always
  -- has some.
  if v_questions > 80 or (v_team = 0 and v_questions = 0) then
    raise exception 'Invalid form' using errcode = '22023';
  end if;

  -- One publish at a time: ids and versions then follow the order in which
  -- phones can see them.
  perform pg_advisory_xact_lock(hashtext('public.scouting_forms'));
  select max(version) into v_latest from public.scouting_forms
  where program = v_program and season = v_season and kind = v_kind
    and team_number = v_team;
  -- Nothing published yet: made from the version 1 of the app, or new. The
  -- shared form in the app can also be newer than the published one (V3.2).
  if coalesce(p_base, 0) < coalesce(v_latest, 0)
     or (v_team <> 0 and coalesce(p_base, 0) > coalesce(v_latest, 1)) then
    -- Not 40001: the API server would run the request again and again.
    raise exception 'A newer version was published' using errcode = 'PT409';
  end if;
  -- Versions are kept forever, so one account cannot fill the database.
  if coalesce(p_base, 0) >= 200 then
    raise exception 'Too many versions of this form' using errcode = '54000';
  end if;

  insert into public.scouting_forms (
    program, season, kind, team_number, version, body, published_by, published_name
  ) values (
    v_program, v_season, v_kind, v_team, coalesce(p_base, 0) + 1,
    p_body - array['id', 'team', 'version', 'publishedBy', 'publishedAt'],
    v_user.id, v_user.name
  ) returning * into v_form;
  return public.scouting_form_json(v_form);
end;
$$;

-- Pictures of the field for "place on the field" questions. The id is made
-- from the picture, so the same picture is kept once.
create table if not exists public.form_images (
  id text primary key,
  team_number integer not null default 0,
  data text not null,
  uploaded_by text,
  uploaded_at timestamptz not null default now()
);
alter table public.form_images enable row level security;
revoke all on public.form_images from anon, authenticated;

create or replace function public.form_image_put(
  p_user_id text, p_password text, p_data text, p_own_team boolean
)
returns text
language plpgsql security definer set search_path = public
as $$
declare
  v_user public.app_users;
  v_team integer;
  v_id text;
begin
  v_user := public.app_verified_user(p_user_id, p_password);
  if p_own_team then
    if v_user.role <> 'Leader' then
      raise exception 'Only a Leader can change the team''s questions' using errcode = '42501';
    end if;
    v_team := v_user.team_number;
  else
    if not public.network_is_admin(v_user.id) then
      raise exception 'Only an admin can publish the form of every team' using errcode = '42501';
    end if;
    v_team := 0;
  end if;
  if coalesce(length(p_data), 0) not between 100 and 1500000
     or p_data !~ '^[A-Za-z0-9+/=]+$' then
    raise exception 'Invalid picture' using errcode = '22023';
  end if;
  v_id := md5(v_team || ':' || p_data);
  if not exists (select 1 from public.form_images where id = v_id)
     and (select count(*) from public.form_images where team_number = v_team)
         >= (case when v_team = 0 then 200 else 30 end) then
    raise exception 'Too many pictures' using errcode = '54000';
  end if;
  insert into public.form_images (id, team_number, data, uploaded_by)
  values (v_id, v_team, p_data, v_user.id)
  on conflict (id) do nothing;
  return v_id;
end;
$$;

create or replace function public.form_image_get(
  p_user_id text, p_password text, p_id text
)
returns text
language plpgsql security definer set search_path = public
as $$
declare
  v_user public.app_users;
begin
  v_user := public.app_verified_user(p_user_id, p_password);
  return (select data from public.form_images
          where id = p_id and team_number in (0, v_user.team_number));
end;
$$;

-- The pick list: one row for each robot. Changes are merged field by field,
-- so one person can drag a team while another writes a note about it.
create table if not exists public.pick_list (
  team_number integer not null,
  competition_id text not null,
  robot integer not null check (robot between 1 and 99999),
  position double precision not null default 0,
  do_not_pick boolean not null default false,
  taken boolean not null default false,
  notes text not null default '',
  removed boolean not null default false,
  updated_by text,
  updated_name text not null default '',
  updated_at timestamptz not null default clock_timestamp(),
  primary key (team_number, competition_id, robot)
);
create index if not exists pick_list_updated_idx
  on public.pick_list(team_number, competition_id, updated_at);
alter table public.pick_list enable row level security;
revoke all on public.pick_list from anon, authenticated;

-- Saves the changes of this phone and returns what changed since p_since
-- (null: the whole list). Strategy members and Leaders only.
create or replace function public.pick_list_sync(
  p_user_id text,
  p_password text,
  p_competition text,
  p_since timestamptz default null,
  p_changes jsonb default '[]'::jsonb
)
returns jsonb
language plpgsql security definer set search_path = public
as $$
declare
  v_user public.app_users;
  v_now timestamptz;
  v_change jsonb;
begin
  v_user := public.app_verified_user(p_user_id, p_password);
  if v_user.role not in ('Strategy', 'Leader') then
    raise exception 'Only Strategy members and Leaders see the pick list' using errcode = '42501';
  end if;
  if trim(coalesce(p_competition, '')) = ''
     or jsonb_typeof(coalesce(p_changes, '[]'::jsonb)) <> 'array'
     or jsonb_array_length(coalesce(p_changes, '[]'::jsonb)) > 300 then
    raise exception 'Invalid pick list' using errcode = '22023';
  end if;
  for v_change in select * from jsonb_array_elements(coalesce(p_changes, '[]'::jsonb)) loop
    insert into public.pick_list as l (
      team_number, competition_id, robot, position, do_not_pick, taken, notes,
      removed, updated_by, updated_name, updated_at
    ) values (
      v_user.team_number,
      p_competition,
      (v_change->>'robot')::integer,
      coalesce((v_change->>'position')::double precision, 0),
      coalesce((v_change->>'do_not_pick')::boolean, false),
      coalesce((v_change->>'taken')::boolean, false),
      left(coalesce(v_change->>'notes', ''), 2000),
      coalesce((v_change->>'removed')::boolean, false),
      v_user.id, v_user.name, clock_timestamp()
    )
    on conflict (team_number, competition_id, robot) do update set
      position = coalesce((v_change->>'position')::double precision, l.position),
      do_not_pick = coalesce((v_change->>'do_not_pick')::boolean, l.do_not_pick),
      taken = coalesce((v_change->>'taken')::boolean, l.taken),
      notes = coalesce(left(v_change->>'notes', 2000), l.notes),
      removed = coalesce((v_change->>'removed')::boolean, l.removed),
      updated_by = excluded.updated_by,
      updated_name = excluded.updated_name,
      updated_at = excluded.updated_at;
  end loop;
  v_now := clock_timestamp();
  return jsonb_build_object(
    'now', v_now,
    'rows', coalesce((
      select jsonb_agg(jsonb_build_object(
        'robot', l.robot,
        'position', l.position,
        'do_not_pick', l.do_not_pick,
        'taken', l.taken,
        'notes', l.notes,
        'removed', l.removed,
        'updated_name', l.updated_name,
        'updated_at', l.updated_at
      ) order by l.position, l.robot)
      from public.pick_list l
      where l.team_number = v_user.team_number
        and l.competition_id = p_competition
        -- A few seconds of overlap: a change of somebody else can become
        -- visible a moment after its time.
        and (p_since is null or l.updated_at > p_since - interval '5 seconds')
    ), '[]'::jsonb)
  );
end;
$$;

-- The match plan: who to defend, who defends and what to tell the drive
-- team. match_key is 'qm12' or 'sf3m1'.
create table if not exists public.match_plans (
  team_number integer not null,
  competition_id text not null,
  match_key text not null,
  body jsonb not null default '{}'::jsonb,
  version integer not null default 1,
  updated_by text,
  updated_name text not null default '',
  updated_at timestamptz not null default now(),
  primary key (team_number, competition_id, match_key)
);
alter table public.match_plans enable row level security;
revoke all on public.match_plans from anon, authenticated;

create or replace function public.match_plan_json(p_plan public.match_plans)
returns jsonb
language sql immutable
as $$
  select jsonb_build_object(
    'match', (p_plan).match_key,
    'plan', (p_plan).body,
    'version', (p_plan).version,
    'updated_name', (p_plan).updated_name,
    'updated_at', (p_plan).updated_at
  )
$$;

-- Every plan of the account's team at an event (any member, so the drive
-- team can read it too).
create or replace function public.match_plans_get(
  p_user_id text, p_password text, p_competition text
)
returns setof jsonb
language plpgsql security definer set search_path = public
as $$
declare
  v_user public.app_users;
begin
  v_user := public.app_verified_user(p_user_id, p_password);
  return query
  select public.match_plan_json(m) from public.match_plans m
  where m.team_number = v_user.team_number and m.competition_id = p_competition
  order by m.match_key;
end;
$$;

-- Saves a plan. p_base is the version it was made from (0 = new). When
-- somebody else saved in the meantime nothing is saved and their plan comes
-- back with "conflict".
create or replace function public.match_plan_save(
  p_user_id text,
  p_password text,
  p_competition text,
  p_match text,
  p_body jsonb,
  p_base integer
)
returns jsonb
language plpgsql security definer set search_path = public
as $$
declare
  v_user public.app_users;
  v_plan public.match_plans;
begin
  v_user := public.app_verified_user(p_user_id, p_password);
  if v_user.role not in ('Strategy', 'Leader') then
    raise exception 'Only Strategy members and Leaders write the match plan' using errcode = '42501';
  end if;
  if trim(coalesce(p_competition, '')) = '' or coalesce(p_match, '') !~ '^[a-z0-9]{2,20}$'
     or jsonb_typeof(p_body) is distinct from 'object' or length(p_body::text) > 20000 then
    raise exception 'Invalid match plan' using errcode = '22023';
  end if;
  insert into public.match_plans as m (
    team_number, competition_id, match_key, body, version, updated_by, updated_name
  ) values (
    v_user.team_number, p_competition, p_match, p_body, 1, v_user.id, v_user.name
  )
  on conflict (team_number, competition_id, match_key) do update set
    body = excluded.body,
    version = m.version + 1,
    updated_by = excluded.updated_by,
    updated_name = excluded.updated_name,
    updated_at = now()
  where m.version = coalesce(p_base, 0)
  returning * into v_plan;
  if v_plan.match_key is null then
    select * into v_plan from public.match_plans
    where team_number = v_user.team_number and competition_id = p_competition
      and match_key = p_match;
    return public.match_plan_json(v_plan) || jsonb_build_object('conflict', true);
  end if;
  return public.match_plan_json(v_plan);
end;
$$;

-- Other teams get the shared answers only: a team's own questions stay with
-- that team.
create or replace function public.all_teams_scouting(
  p_user_id text,
  p_password text,
  p_competition text
)
returns setof jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user public.app_users;
begin
  v_user := public.app_verified_user(p_user_id, p_password);
  if public.team_is_private(v_user.team_number) then
    raise exception 'Your team does not take part in shared scouting' using errcode = '42501';
  end if;
  if not public.network_data_open(v_user, p_competition) then
    raise exception 'Your team needs to send % match forms at this event first',
      public.network_forms_needed() using errcode = '42501';
  end if;
  return query
  select (to_jsonb(s) - 'extraRef' - 'extraAnswers') || jsonb_build_object(
    'scouterId', 'team:' || u.team_number,
    'scouterName', 'Team ' || u.team_number,
    'scoutingTeam', u.team_number,
    -- V3.1: the key has the scout's id in it, so other teams get the form's
    -- own id instead. A team knows its own keys, and the app needs them to
    -- count its forms once.
    'uniqueKey', case when u.team_number = v_user.team_number
      then s."uniqueKey" else s."ID" end
  )
  from public."Scouting" s
  cross join lateral (
    select coalesce(
      (select a.team_number from public.app_users a where a.id = s."scouterId"),
      public.deleted_team(s."scouterId")
    ) as team_number
  ) u
  where u.team_number is not null
    and not public.team_is_private(u.team_number)
    and s.competition = p_competition;
end;
$$;

create or replace function public.all_teams_scouting_since(
  p_user_id text,
  p_password text,
  p_competition text,
  p_since timestamptz,
  p_after_at timestamptz default null,
  p_after_id text default null,
  p_limit integer default 1000
)
returns setof jsonb
language plpgsql security definer set search_path = public
as $$
declare
  v_user public.app_users;
begin
  v_user := public.app_verified_user(p_user_id, p_password);
  if public.team_is_private(v_user.team_number) then
    raise exception 'Your team does not take part in shared scouting' using errcode = '42501';
  end if;
  if not public.network_data_open(v_user, p_competition) then
    raise exception 'Your team needs to send % match forms at this event first',
      public.network_forms_needed() using errcode = '42501';
  end if;
  return query
  select (to_jsonb(s) - 'extraRef' - 'extraAnswers') || jsonb_build_object(
    'scouterId', 'team:' || u.team_number,
    'scouterName', 'Team ' || u.team_number,
    'scoutingTeam', u.team_number,
    -- V3.1: the key has the scout's id in it, so other teams get the form's
    -- own id instead. A team knows its own keys, and the app needs them to
    -- count its forms once.
    'uniqueKey', case when u.team_number = v_user.team_number
      then s."uniqueKey" else s."ID" end
  )
  from public."Scouting" s
  cross join lateral (
    select coalesce(
      (select a.team_number from public.app_users a where a.id = s."scouterId"),
      public.deleted_team(s."scouterId")
    ) as team_number
  ) u
  where u.team_number is not null
    and not public.team_is_private(u.team_number)
    and s.competition = p_competition
    and (p_since is null or s.updated_at > p_since)
    and (p_after_at is null or (s.updated_at, s."ID") > (p_after_at, coalesce(p_after_id, '')))
  order by s.updated_at, s."ID"
  limit least(greatest(coalesce(p_limit, 1000), 1), 1000);
end;
$$;

-- A Leader's correction. New: an app older than V2.3 knows only the old
-- columns, so it cannot correct a form that was filled in with a form file.
-- The answers that have no old column would be lost.
create or replace function public.leader_edit_form(
  p_user_id text,
  p_password text,
  p_kind text,
  p_row jsonb
)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user public.app_users;
  v_id text;
  v_old jsonb;
  v_owner_team integer;
begin
  v_user := public.app_verified_user(p_user_id, p_password);
  if v_user.role <> 'Leader' then
    raise exception 'Only a Leader can edit forms' using errcode = '42501';
  end if;
  if p_kind = 'match' then
    v_id := p_row->>'ID';
    select to_jsonb(s) into v_old from public."Scouting" s where s."ID" = v_id;
  elsif p_kind = 'super' then
    v_id := p_row->>'ID';
    select to_jsonb(s) into v_old from public."SuperScouting" s where s."ID" = v_id;
  elsif p_kind = 'pit' then
    v_id := p_row->>'id';
    select to_jsonb(s) into v_old from public.pit_scouting s where s.id = v_id;
  else
    raise exception 'Unknown form kind';
  end if;
  if v_old is null or v_old->>'scouterId' is null then
    raise exception 'The form was not found' using errcode = 'P0002';
  end if;
  select team_number into v_owner_team from public.app_users
  where id = v_old->>'scouterId';
  v_owner_team := coalesce(v_owner_team, public.deleted_team(v_old->>'scouterId'));
  if v_owner_team is distinct from v_user.team_number then
    raise exception 'You can only edit forms of your own team' using errcode = '42501';
  end if;
  if coalesce(p_row->>'formRef', '') = '' and coalesce(v_old->>'formRef', '') <> '' then
    raise exception 'Update the app to edit this form' using errcode = 'P0001';
  end if;
  -- The scouter and the form id never change.
  p_row := p_row || jsonb_build_object(
    'scouterId', v_old->>'scouterId',
    'scouterName', v_old->>'scouterName'
  );
  -- A phone may still hold the form from before its account was deleted.
  if public.deleted_team(v_old->>'scouterId') is not null then
    p_row := p_row || jsonb_build_object('uniqueKey', v_old->>'uniqueKey');
  end if;
  if p_kind = 'match' then
    delete from public."Scouting" where "ID" = v_id;
    insert into public."Scouting"
    select * from jsonb_populate_record(null::public."Scouting", p_row);
  elsif p_kind = 'super' then
    delete from public."SuperScouting" where "ID" = v_id;
    insert into public."SuperScouting"
    select * from jsonb_populate_record(null::public."SuperScouting", p_row);
  else
    delete from public.pit_scouting where id = v_id;
    insert into public.pit_scouting
    select * from jsonb_populate_record(null::public.pit_scouting, p_row);
  end if;
  return true;
end;
$$;

revoke all on function public.scouting_form_json(public.scouting_forms) from public, anon, authenticated;
revoke all on function public.match_plan_json(public.match_plans) from public, anon, authenticated;
revoke all on function public.scouting_forms_get(text, text, bigint) from public;
revoke all on function public.scouting_form_publish(text, text, jsonb, integer, boolean) from public;
revoke all on function public.form_image_put(text, text, text, boolean) from public;
revoke all on function public.form_image_get(text, text, text) from public;
revoke all on function public.pick_list_sync(text, text, text, timestamptz, jsonb) from public;
revoke all on function public.match_plans_get(text, text, text) from public;
revoke all on function public.match_plan_save(text, text, text, text, jsonb, integer) from public;
grant execute on function public.scouting_forms_get(text, text, bigint) to anon, authenticated;
grant execute on function public.scouting_form_publish(text, text, jsonb, integer, boolean) to anon, authenticated;
grant execute on function public.form_image_put(text, text, text, boolean) to anon, authenticated;
grant execute on function public.form_image_get(text, text, text) to anon, authenticated;
grant execute on function public.pick_list_sync(text, text, text, timestamptz, jsonb) to anon, authenticated;
grant execute on function public.match_plans_get(text, text, text) to anon, authenticated;
grant execute on function public.match_plan_save(text, text, text, text, jsonb, integer) to anon, authenticated;

-- ===================================================================
-- V3: FTC gets what FRC has (a Strategy role, match forms, team
-- questions, the pick list and the match plan), pictures of the robots,
-- and sign-up with Google.
--
-- * FTC functions have the name, arguments and answers of FRC's, with
--   ftc_ before the name. FTC data stays in its own tables, so no FRC
--   function can read it, and a team sees only its own forms.
-- * Everything here only adds: older versions of the app keep working.
-- ===================================================================

-- --- FTC: the Strategy role -------------------------------------------
alter table public.ftc_users drop constraint if exists ftc_users_role_check;
alter table public.ftc_users add constraint ftc_users_role_check
  check (role in ('Scouter', 'Strategy', 'Leader'));
alter table public.ftc_team_codes add column if not exists strategy_code text;

create or replace function public.ftc_signup(
  p_id text,
  p_name text,
  p_password text,
  p_role text,
  p_code text,
  p_team_number integer,
  p_team_name text
)
returns table(user_id text, user_name text, user_role text,
              team_number integer, team_name text)
language plpgsql
security definer
set search_path = public
as $$
declare
  v_role text := case lower(coalesce(p_role, ''))
    when 'leader' then 'Leader'
    when 'strategy' then 'Strategy'
    else 'Scouter' end;
  v_codes public.ftc_team_codes%rowtype;
  v_code text;
begin
  if coalesce(p_team_number, 0) <= 0 or trim(coalesce(p_team_name, '')) = '' then
    raise exception 'Select a valid team before registering';
  end if;
  if trim(coalesce(p_name, '')) = '' then
    raise exception 'Name and password cannot be empty';
  end if;
  if length(coalesce(p_password, '')) < 5 or p_password ~ '\s' then
    raise exception 'The password must be at least 5 characters, with no spaces';
  end if;
  select * into v_codes from public.ftc_team_codes c
  where c.team_number = p_team_number;
  v_code := case v_role when 'Leader' then v_codes.leader_code
                        when 'Strategy' then v_codes.strategy_code
                        else v_codes.scouter_code end;
  if coalesce(v_code, '') = '' then
    raise exception 'This team has not set its access codes yet. Ask your team Leader';
  end if;
  if trim(coalesce(p_code, '')) <> v_code then
    raise exception 'Invalid team-specific role access code';
  end if;
  insert into public.ftc_users(id, name, password, role, team_number, team_name)
  values (p_id, trim(p_name), p_password, v_role, p_team_number,
          left(trim(p_team_name), 100));
  return query
  select p_id, trim(p_name), v_role, p_team_number, left(trim(p_team_name), 100);
exception
  when unique_violation then
    raise exception 'This name is already taken. Choose another name, or log in.';
end;
$$;

-- An empty code keeps the current one, and all codes must differ. A team
-- from before V3 has no Strategy code until its Leader sets one.
create or replace function public.ftc_leader_update_team_role_codes(
  p_requester_id text,
  p_password text,
  p_strategy_code text,
  p_leader_code text,
  p_scouter_code text default ''
)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user public.ftc_users;
  v_codes public.ftc_team_codes%rowtype;
  v_strategy text := nullif(trim(coalesce(p_strategy_code, '')), '');
  v_leader text := nullif(trim(coalesce(p_leader_code, '')), '');
  v_scouter text := nullif(trim(coalesce(p_scouter_code, '')), '');
begin
  v_user := public.ftc_verified_leader(p_requester_id, p_password, 'change team access codes');
  if v_strategy is null and v_leader is null and v_scouter is null then
    raise exception 'Enter at least one new access code';
  end if;
  select * into v_codes from public.ftc_team_codes
  where team_number = v_user.team_number;
  if not found then
    raise exception 'This team has not configured role access codes';
  end if;
  v_strategy := coalesce(v_strategy, v_codes.strategy_code);
  v_leader := coalesce(v_leader, v_codes.leader_code);
  v_scouter := coalesce(v_scouter, v_codes.scouter_code);
  if v_strategy = v_leader
     or v_scouter = v_strategy
     or v_scouter = v_leader then
    raise exception 'The Scouter, Strategy and Leader codes must all be different';
  end if;
  update public.ftc_team_codes
  set strategy_code = v_strategy,
      leader_code = v_leader,
      scouter_code = v_scouter
  where team_number = v_user.team_number;
  return true;
end;
$$;

-- As in V2.1, but Super Scouting can also be given to a Strategy member.
create or replace function public.ftc_leader_set_match_assignments(
  p_requester_id text, p_password text, p_competition_id text, p_rows jsonb)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_leader public.ftc_users;
  v_row jsonb;
  v_role text;
  v_kind text;
  v_level text;
  v_set integer;
  v_match integer;
  v_team integer;
  v_count integer := 0;
begin
  v_leader := public.ftc_verified_leader(p_requester_id, p_password, 'assign matches');
  if trim(coalesce(p_competition_id, '')) = ''
     or jsonb_typeof(p_rows) <> 'array'
     or jsonb_array_length(p_rows) > 3000 then
    raise exception 'Invalid match assignment';
  end if;
  for v_row in select * from jsonb_array_elements(p_rows) loop
    v_role := null;
    select u.role into v_role from public.ftc_users u
    where u.id = v_row->>'assigned_to' and u.team_number = v_leader.team_number;
    if v_role is null then
      raise exception 'Choose someone from your team';
    end if;
    v_kind := coalesce(v_row->>'kind', 'scouting');
    v_level := coalesce(v_row->>'match_level', 'qm');
    v_set := coalesce((v_row->>'set_number')::integer, 1);
    v_match := coalesce((v_row->>'match_number')::integer, 0);
    v_team := coalesce((v_row->>'team_number')::integer, 0);
    if v_match <= 0 or v_set <= 0 or v_team < 0
       or v_kind not in ('scouting', 'super')
       or v_level not in ('pm', 'qm', 'ef', 'qf', 'sf', 'f') then
      raise exception 'Invalid match assignment';
    end if;
    if v_kind = 'super' and (v_role not in ('Strategy', 'Leader') or v_team <= 0) then
      raise exception 'Super Scouting is assigned to a Strategy member or a Leader, for one robot';
    end if;
    insert into public.ftc_match_assignments(
      assigned_to, competition_id, match_level, set_number, match_number,
      assigned_by, team_number, kind
    ) values (
      v_row->>'assigned_to', p_competition_id, v_level, v_set, v_match,
      p_requester_id, v_team, v_kind
    )
    on conflict (assigned_to, competition_id, match_level, set_number, match_number)
    do update set assigned_by = excluded.assigned_by,
                  team_number = excluded.team_number,
                  kind = excluded.kind,
                  shared = false, -- V3.3
                  assigned_at = now();
    v_count := v_count + 1;
  end loop;
  return v_count;
end;
$$;

create or replace function public.ftc_leader_set_match_assignment(
  p_requester_id text, p_password text, p_assigned_to text, p_competition_id text,
  p_match_level text, p_set_number integer, p_match_number integer,
  p_assigned boolean, p_team_number integer default 0, p_kind text default 'scouting')
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  v_leader public.ftc_users;
  v_assignee public.ftc_users%rowtype;
begin
  v_leader := public.ftc_verified_leader(p_requester_id, p_password, 'assign matches');
  select * into v_assignee from public.ftc_users
  where id = p_assigned_to and team_number = v_leader.team_number;
  if not found then
    raise exception 'Choose someone from your team';
  end if;
  if trim(coalesce(p_competition_id, '')) = ''
     or p_match_number <= 0
     or p_set_number <= 0
     or coalesce(p_team_number, 0) < 0
     or coalesce(p_kind, 'scouting') not in ('scouting', 'super')
     or p_match_level not in ('pm', 'qm', 'ef', 'qf', 'sf', 'f') then
    raise exception 'Invalid match assignment';
  end if;
  if coalesce(p_kind, 'scouting') = 'super'
     and (v_assignee.role not in ('Strategy', 'Leader') or coalesce(p_team_number, 0) <= 0) then
    raise exception 'Super Scouting is assigned to a Strategy member or a Leader, for one robot';
  end if;
  if p_assigned then
    insert into public.ftc_match_assignments(
      assigned_to, competition_id, match_level, set_number, match_number,
      assigned_by, team_number, kind
    ) values (
      p_assigned_to, p_competition_id, p_match_level, p_set_number, p_match_number,
      p_requester_id, coalesce(p_team_number, 0), coalesce(p_kind, 'scouting')
    )
    on conflict (assigned_to, competition_id, match_level, set_number, match_number)
    do update set assigned_by = excluded.assigned_by,
                  team_number = excluded.team_number,
                  kind = excluded.kind,
                  shared = false, -- V3.3
                  assigned_at = now();
  else
    delete from public.ftc_match_assignments a
    where a.assigned_to = p_assigned_to
      and a.competition_id = p_competition_id
      and a.match_level = p_match_level
      and a.set_number = p_set_number
      and a.match_number = p_match_number;
  end if;
  return true;
end;
$$;

-- --- FTC: match forms --------------------------------------------------
-- The same columns, defaults and unique key as FRC's "Scouting".
create table if not exists public.ftc_scouting (
  like public."Scouting" including defaults including constraints including indexes
);
alter table public.ftc_scouting enable row level security;
revoke all on public.ftc_scouting from anon, authenticated;

drop trigger if exists ftc_scouting_touch_updated_at on public.ftc_scouting;
create trigger ftc_scouting_touch_updated_at
before insert or update on public.ftc_scouting
for each row execute function public.form_touch_updated_at();

-- Forms that were deleted, so other phones remove them too. Not in
-- deleted_forms: an FTC team can have the number of an FRC team.
create table if not exists public.ftc_deleted_forms (
  id bigserial primary key,
  kind text not null,
  record_id text not null,
  scouter_id text,
  team_number integer,
  deleted_at timestamptz not null default clock_timestamp()
);
create index if not exists ftc_deleted_forms_team_time_idx
  on public.ftc_deleted_forms(team_number, deleted_at);
create index if not exists ftc_deleted_forms_time_idx
  on public.ftc_deleted_forms(deleted_at);
alter table public.ftc_deleted_forms enable row level security;
revoke all on public.ftc_deleted_forms from anon, authenticated;

create or replace function public.ftc_form_record_deletion()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  insert into public.ftc_deleted_forms(kind, record_id, scouter_id, team_number)
  values (
    'scouting',
    old."ID",
    old."scouterId",
    coalesce((select u.team_number from public.ftc_users u where u.id = old."scouterId"),
      public.deleted_team(old."scouterId"))
  );
  -- Kept for 3 days, like deleted_forms.
  delete from public.ftc_deleted_forms
  where deleted_at < clock_timestamp() - interval '3 days';
  return old;
end;
$$;

drop trigger if exists ftc_scouting_record_deletion on public.ftc_scouting;
create trigger ftc_scouting_record_deletion
after delete on public.ftc_scouting
for each row execute function public.ftc_form_record_deletion();

create or replace function public.ftc_submit_scouting(
  p_user_id text, p_password text, p_row jsonb
)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  v_row public.ftc_scouting;
begin
  perform public.ftc_verified_user(p_user_id, p_password);
  v_row := jsonb_populate_record(null::public.ftc_scouting, p_row);
  if v_row."scouterId" is distinct from p_user_id then
    raise exception 'You can only submit your own forms' using errcode = '42501';
  end if;
  delete from public.ftc_scouting
  where "scouterId" = p_user_id
    and ("ID" = v_row."ID" or "uniqueKey" = v_row."uniqueKey");
  insert into public.ftc_scouting select (v_row).*;
  return true;
end;
$$;

create or replace function public.ftc_team_scouting(p_user_id text, p_password text)
returns setof public.ftc_scouting
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user public.ftc_users;
begin
  v_user := public.ftc_verified_user(p_user_id, p_password);
  return query
  select s.* from public.ftc_scouting s
  cross join lateral (
    select coalesce(
      (select a.team_number from public.ftc_users a where a.id = s."scouterId"),
      public.deleted_team(s."scouterId")
    ) as team_number
  ) u
  where u.team_number = v_user.team_number;
end;
$$;

create or replace function public.ftc_team_scouting_since(
  p_user_id text,
  p_password text,
  p_since timestamptz,
  p_after_at timestamptz default null,
  p_after_id text default null
)
returns setof public.ftc_scouting
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user public.ftc_users;
begin
  v_user := public.ftc_verified_user(p_user_id, p_password);
  return query
  select s.* from public.ftc_scouting s
  cross join lateral (
    select coalesce(
      (select a.team_number from public.ftc_users a where a.id = s."scouterId"),
      public.deleted_team(s."scouterId")
    ) as team_number
  ) u
  where u.team_number = v_user.team_number
    and (p_since is null or s.updated_at > p_since)
    and (p_after_at is null or (s.updated_at, s."ID") > (p_after_at, coalesce(p_after_id, '')))
  order by s.updated_at, s."ID";
end;
$$;

-- FTC has no Super Scouting forms: always empty, so the app asks FRC's and
-- FTC's functions in the same way.
create or replace function public.ftc_team_super_scouting_since(
  p_user_id text,
  p_password text,
  p_since timestamptz,
  p_after_at timestamptz default null,
  p_after_id text default null
)
returns setof public."SuperScouting"
language plpgsql
security definer
set search_path = public
as $$
begin
  perform public.ftc_verified_user(p_user_id, p_password);
  return;
end;
$$;

create or replace function public.ftc_team_deleted_forms_since(
  p_user_id text,
  p_password text,
  p_since timestamptz
)
returns table(kind text, record_id text, deleted_at timestamptz)
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user public.ftc_users;
begin
  v_user := public.ftc_verified_user(p_user_id, p_password);
  return query
  select d.kind, d.record_id, d.deleted_at from public.ftc_deleted_forms d
  where d.team_number = v_user.team_number
    and d.deleted_at > p_since
  order by d.deleted_at, d.id;
end;
$$;

-- Who may delete a form: the account that sent it, or a Leader of its team.
create or replace function public.ftc_delete_scouting_record(
  p_record_id text, p_requester_id text, p_password text
)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user public.ftc_users%rowtype;
  v_owner text;
  v_owner_team integer;
begin
  select * into v_user from public.ftc_users
  where id = p_requester_id and public.ftc_secret_ok(id, p_password);
  if not found then
    return false;
  end if;
  select "scouterId" into v_owner from public.ftc_scouting where "ID" = p_record_id;
  if not found then
    return true;
  end if;
  if v_owner = p_requester_id then
    delete from public.ftc_scouting where "ID" = p_record_id;
    return true;
  end if;
  if v_user.role = 'Leader' then
    select team_number into v_owner_team from public.ftc_users where id = v_owner;
    v_owner_team := coalesce(v_owner_team, public.deleted_team(v_owner));
    if v_owner_team is not null and v_owner_team = v_user.team_number then
      delete from public.ftc_scouting where "ID" = p_record_id;
      return true;
    end if;
  end if;
  return false;
end;
$$;

-- A Leader's correction. FTC has only match forms.
create or replace function public.ftc_leader_edit_form(
  p_user_id text,
  p_password text,
  p_kind text,
  p_row jsonb
)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user public.ftc_users;
  v_id text := p_row->>'ID';
  v_old public.ftc_scouting;
  v_owner_team integer;
begin
  v_user := public.ftc_verified_user(p_user_id, p_password);
  if v_user.role <> 'Leader' then
    raise exception 'Only a Leader can edit forms' using errcode = '42501';
  end if;
  if p_kind is distinct from 'match' then
    raise exception 'Unknown form kind';
  end if;
  select * into v_old from public.ftc_scouting s where s."ID" = v_id;
  if not found then
    raise exception 'The form was not found' using errcode = 'P0002';
  end if;
  select team_number into v_owner_team from public.ftc_users
  where id = v_old."scouterId";
  v_owner_team := coalesce(v_owner_team, public.deleted_team(v_old."scouterId"));
  if v_owner_team is distinct from v_user.team_number then
    raise exception 'You can only edit forms of your own team' using errcode = '42501';
  end if;
  if coalesce(p_row->>'formRef', '') = '' and coalesce(v_old."formRef", '') <> '' then
    raise exception 'Update the app to edit this form' using errcode = 'P0001';
  end if;
  -- The scouter and the form id never change.
  p_row := p_row || jsonb_build_object(
    'scouterId', v_old."scouterId",
    'scouterName', v_old."scouterName"
  );
  -- A phone may still hold the form from before its account was deleted.
  if public.deleted_team(v_old."scouterId") is not null then
    p_row := p_row || jsonb_build_object('uniqueKey', v_old."uniqueKey");
  end if;
  delete from public.ftc_scouting where "ID" = v_id;
  insert into public.ftc_scouting
  select * from jsonb_populate_record(null::public.ftc_scouting, p_row);
  return true;
end;
$$;

-- Deleting an account keeps its forms with the team, like FRC's
-- profile_delete_account (V3.1).
create or replace function public.ftc_delete_account(p_user_id text, p_password text)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  v_team integer;
begin
  select team_number into v_team from public.ftc_users
  where id = p_user_id and public.ftc_secret_ok(id, p_password);
  if not found then
    raise exception 'Current password is incorrect';
  end if;
  -- The forms stay with the team, without the person's name or id.
  update public.ftc_scouting
  set "uniqueKey" = 'deleted:' || "ID", "scouterName" = 'Deleted account',
      "scouterId" = 'deleted:' || v_team
  where "scouterId" = p_user_id;
  update public.ftc_deleted_forms set scouter_id = null where scouter_id = p_user_id;
  update public.ftc_form_images set uploaded_by = null where uploaded_by = p_user_id;
  delete from public.ftc_users where id = p_user_id;
  return true;
end;
$$;

-- --- FTC: the pick list and the match plan -------------------------------
create table if not exists public.ftc_pick_list (
  like public.pick_list including defaults including constraints including indexes
);
alter table public.ftc_pick_list enable row level security;
revoke all on public.ftc_pick_list from anon, authenticated;

create or replace function public.ftc_pick_list_sync(
  p_user_id text,
  p_password text,
  p_competition text,
  p_since timestamptz default null,
  p_changes jsonb default '[]'::jsonb
)
returns jsonb
language plpgsql security definer set search_path = public
as $$
declare
  v_user public.ftc_users;
  v_now timestamptz;
  v_change jsonb;
begin
  v_user := public.ftc_verified_user(p_user_id, p_password);
  if v_user.role not in ('Strategy', 'Leader') then
    raise exception 'Only Strategy members and Leaders see the pick list' using errcode = '42501';
  end if;
  if trim(coalesce(p_competition, '')) = ''
     or jsonb_typeof(coalesce(p_changes, '[]'::jsonb)) <> 'array'
     or jsonb_array_length(coalesce(p_changes, '[]'::jsonb)) > 300 then
    raise exception 'Invalid pick list' using errcode = '22023';
  end if;
  for v_change in select * from jsonb_array_elements(coalesce(p_changes, '[]'::jsonb)) loop
    insert into public.ftc_pick_list as l (
      team_number, competition_id, robot, position, do_not_pick, taken, notes,
      removed, updated_by, updated_name, updated_at
    ) values (
      v_user.team_number,
      p_competition,
      (v_change->>'robot')::integer,
      coalesce((v_change->>'position')::double precision, 0),
      coalesce((v_change->>'do_not_pick')::boolean, false),
      coalesce((v_change->>'taken')::boolean, false),
      left(coalesce(v_change->>'notes', ''), 2000),
      coalesce((v_change->>'removed')::boolean, false),
      v_user.id, v_user.name, clock_timestamp()
    )
    on conflict (team_number, competition_id, robot) do update set
      position = coalesce((v_change->>'position')::double precision, l.position),
      do_not_pick = coalesce((v_change->>'do_not_pick')::boolean, l.do_not_pick),
      taken = coalesce((v_change->>'taken')::boolean, l.taken),
      notes = coalesce(left(v_change->>'notes', 2000), l.notes),
      removed = coalesce((v_change->>'removed')::boolean, l.removed),
      updated_by = excluded.updated_by,
      updated_name = excluded.updated_name,
      updated_at = excluded.updated_at;
  end loop;
  v_now := clock_timestamp();
  return jsonb_build_object(
    'now', v_now,
    'rows', coalesce((
      select jsonb_agg(jsonb_build_object(
        'robot', l.robot,
        'position', l.position,
        'do_not_pick', l.do_not_pick,
        'taken', l.taken,
        'notes', l.notes,
        'removed', l.removed,
        'updated_name', l.updated_name,
        'updated_at', l.updated_at
      ) order by l.position, l.robot)
      from public.ftc_pick_list l
      where l.team_number = v_user.team_number
        and l.competition_id = p_competition
        and (p_since is null or l.updated_at > p_since - interval '5 seconds')
    ), '[]'::jsonb)
  );
end;
$$;

create table if not exists public.ftc_match_plans (
  like public.match_plans including defaults including constraints including indexes
);
alter table public.ftc_match_plans enable row level security;
revoke all on public.ftc_match_plans from anon, authenticated;

create or replace function public.ftc_match_plan_json(p_plan public.ftc_match_plans)
returns jsonb
language sql immutable
as $$
  select jsonb_build_object(
    'match', (p_plan).match_key,
    'plan', (p_plan).body,
    'version', (p_plan).version,
    'updated_name', (p_plan).updated_name,
    'updated_at', (p_plan).updated_at
  )
$$;

create or replace function public.ftc_match_plans_get(
  p_user_id text, p_password text, p_competition text
)
returns setof jsonb
language plpgsql security definer set search_path = public
as $$
declare
  v_user public.ftc_users;
begin
  v_user := public.ftc_verified_user(p_user_id, p_password);
  return query
  select public.ftc_match_plan_json(m) from public.ftc_match_plans m
  where m.team_number = v_user.team_number and m.competition_id = p_competition
  order by m.match_key;
end;
$$;

create or replace function public.ftc_match_plan_save(
  p_user_id text,
  p_password text,
  p_competition text,
  p_match text,
  p_body jsonb,
  p_base integer
)
returns jsonb
language plpgsql security definer set search_path = public
as $$
declare
  v_user public.ftc_users;
  v_plan public.ftc_match_plans;
begin
  v_user := public.ftc_verified_user(p_user_id, p_password);
  if v_user.role not in ('Strategy', 'Leader') then
    raise exception 'Only Strategy members and Leaders write the match plan' using errcode = '42501';
  end if;
  if trim(coalesce(p_competition, '')) = '' or coalesce(p_match, '') !~ '^[a-z0-9]{2,20}$'
     or jsonb_typeof(p_body) is distinct from 'object' or length(p_body::text) > 20000 then
    raise exception 'Invalid match plan' using errcode = '22023';
  end if;
  insert into public.ftc_match_plans as m (
    team_number, competition_id, match_key, body, version, updated_by, updated_name
  ) values (
    v_user.team_number, p_competition, p_match, p_body, 1, v_user.id, v_user.name
  )
  on conflict (team_number, competition_id, match_key) do update set
    body = excluded.body,
    version = m.version + 1,
    updated_by = excluded.updated_by,
    updated_name = excluded.updated_name,
    updated_at = now()
  where m.version = coalesce(p_base, 0)
  returning * into v_plan;
  if v_plan.match_key is null then
    select * into v_plan from public.ftc_match_plans
    where team_number = v_user.team_number and competition_id = p_competition
      and match_key = p_match;
    return public.ftc_match_plan_json(v_plan) || jsonb_build_object('conflict', true);
  end if;
  return public.ftc_match_plan_json(v_plan);
end;
$$;

-- --- FTC: a team's own questions ------------------------------------------
-- The shared FTC form is in scouting_forms (program 'ftc', team 0), where
-- an admin publishes it. The questions of FTC teams are here: in
-- scouting_forms the FRC team with the same number would get them. The ids
-- come from the sequence of scouting_forms, so "newer than" works over both.
create table if not exists public.ftc_scouting_forms (
  like public.scouting_forms including defaults including constraints including indexes
);
alter table public.ftc_scouting_forms enable row level security;
revoke all on public.ftc_scouting_forms from anon, authenticated;

create or replace function public.ftc_scouting_forms_get(
  p_user_id text, p_password text, p_after bigint default 0
)
returns setof jsonb
language plpgsql security definer set search_path = public
as $$
declare
  v_user public.ftc_users;
begin
  v_user := public.ftc_verified_user(p_user_id, p_password);
  return query
  select public.scouting_form_json(row(f.*)::public.scouting_forms)
  from (
    select * from public.scouting_forms s
    where s.program = 'ftc' and s.team_number = 0
    union all
    select * from public.ftc_scouting_forms t
    where t.team_number = v_user.team_number
  ) f
  where f.id > coalesce(p_after, 0)
  order by f.id
  limit 200;
end;
$$;

-- The rules of scouting_form_publish, for a team's own questions only.
create or replace function public.ftc_scouting_form_publish(
  p_user_id text,
  p_password text,
  p_body jsonb,
  p_base integer,
  p_own_team boolean
)
returns jsonb
language plpgsql security definer set search_path = public
as $$
declare
  v_user public.ftc_users;
  v_season integer;
  v_kind text := p_body->>'kind';
  v_latest integer;
  v_form public.ftc_scouting_forms;
begin
  v_user := public.ftc_verified_user(p_user_id, p_password);
  if p_own_team is not true then
    raise exception 'Only an admin can publish the form of every team' using errcode = '42501';
  end if;
  if v_user.role <> 'Leader' then
    raise exception 'Only a Leader can change the team''s questions' using errcode = '42501';
  end if;
  if jsonb_typeof(p_body) is distinct from 'object'
     or coalesce(p_body->>'program', 'ftc') <> 'ftc'
     or jsonb_typeof(p_body->'season') is distinct from 'number'
     or jsonb_typeof(p_body->'questions') is distinct from 'array'
     or v_kind is null or v_kind not in ('match', 'super', 'pit')
     or length(p_body::text) > 200000 then
    raise exception 'Invalid form' using errcode = '22023';
  end if;
  v_season := (p_body->>'season')::integer;
  if jsonb_array_length(p_body->'questions') > 80 then
    raise exception 'Invalid form' using errcode = '22023';
  end if;

  -- The lock of scouting_form_publish: they share their ids.
  perform pg_advisory_xact_lock(hashtext('public.scouting_forms'));
  select max(version) into v_latest from public.ftc_scouting_forms
  where season = v_season and kind = v_kind and team_number = v_user.team_number;
  if coalesce(p_base, 0) <> coalesce(v_latest, least(greatest(coalesce(p_base, 0), 0), 1)) then
    raise exception 'A newer version was published' using errcode = 'PT409';
  end if;
  if coalesce(p_base, 0) >= 200 then
    raise exception 'Too many versions of this form' using errcode = '54000';
  end if;

  insert into public.ftc_scouting_forms (
    id, program, season, kind, team_number, version, body, published_by, published_name
  ) values (
    nextval(pg_get_serial_sequence('public.scouting_forms', 'id')),
    'ftc', v_season, v_kind, v_user.team_number, coalesce(p_base, 0) + 1,
    p_body - array['id', 'team', 'version', 'publishedBy', 'publishedAt'],
    v_user.id, v_user.name
  ) returning * into v_form;
  return public.scouting_form_json(row(v_form.*)::public.scouting_forms);
end;
$$;

create table if not exists public.ftc_form_images (
  like public.form_images including defaults including constraints including indexes
);
alter table public.ftc_form_images enable row level security;
revoke all on public.ftc_form_images from anon, authenticated;

create or replace function public.ftc_form_image_put(
  p_user_id text, p_password text, p_data text, p_own_team boolean
)
returns text
language plpgsql security definer set search_path = public
as $$
declare
  v_user public.ftc_users;
  v_id text;
begin
  v_user := public.ftc_verified_user(p_user_id, p_password);
  if p_own_team is not true then
    raise exception 'Only an admin can publish the form of every team' using errcode = '42501';
  end if;
  if v_user.role <> 'Leader' then
    raise exception 'Only a Leader can change the team''s questions' using errcode = '42501';
  end if;
  if coalesce(length(p_data), 0) not between 100 and 1500000
     or p_data !~ '^[A-Za-z0-9+/=]+$' then
    raise exception 'Invalid picture' using errcode = '22023';
  end if;
  v_id := md5('ftc' || v_user.team_number || ':' || p_data);
  if not exists (select 1 from public.ftc_form_images where id = v_id)
     and (select count(*) from public.ftc_form_images
          where team_number = v_user.team_number) >= 30 then
    raise exception 'Too many pictures' using errcode = '54000';
  end if;
  insert into public.ftc_form_images (id, team_number, data, uploaded_by)
  values (v_id, v_user.team_number, p_data, v_user.id)
  on conflict (id) do nothing;
  return v_id;
end;
$$;

-- The team's own pictures, and those of the shared forms.
create or replace function public.ftc_form_image_get(
  p_user_id text, p_password text, p_id text
)
returns text
language plpgsql security definer set search_path = public
as $$
declare
  v_user public.ftc_users;
begin
  v_user := public.ftc_verified_user(p_user_id, p_password);
  return coalesce(
    (select data from public.ftc_form_images
     where id = p_id and team_number = v_user.team_number),
    (select data from public.form_images where id = p_id and team_number = 0)
  );
end;
$$;

-- --- Pictures of the robots (FRC) -------------------------------------------
-- One picture of each robot at an event, for every team that shares (V3.2).
-- Anybody who is signed in can add or replace one.
create table if not exists public.robot_photos (
  competition text not null,
  team_number integer not null check (team_number between 1 and 99999),
  image text not null,
  mime text not null check (mime in ('image/jpeg', 'image/png', 'image/webp')),
  uploaded_by_team integer,
  uploaded_by_name text,
  updated_at timestamptz not null default clock_timestamp(),
  primary key (competition, team_number)
);
create index if not exists robot_photos_time_idx
  on public.robot_photos(competition, updated_at);
alter table public.robot_photos enable row level security;
revoke all on public.robot_photos from anon, authenticated;

-- V3.2: the pictures of a team that does not share, only for that team.
create table if not exists public.team_robot_photos (
  owner_team integer not null,
  competition text not null,
  team_number integer not null check (team_number between 1 and 99999),
  image text not null,
  mime text not null check (mime in ('image/jpeg', 'image/png', 'image/webp')),
  updated_at timestamptz not null default clock_timestamp(),
  primary key (owner_team, competition, team_number)
);
alter table public.team_robot_photos enable row level security;
revoke all on public.team_robot_photos from anon, authenticated;

create or replace function public.robot_photo_put(
  p_user_id text,
  p_password text,
  p_competition text,
  p_team integer,
  p_image text,
  p_mime text
)
returns timestamptz
language plpgsql security definer set search_path = public
as $$
declare
  v_user public.app_users;
  v_at timestamptz;
begin
  v_user := public.app_verified_user(p_user_id, p_password);
  if length(trim(coalesce(p_competition, ''))) not between 1 and 100
     or coalesce(p_team, 0) not between 1 and 99999 then
    raise exception 'Choose an event and a team for the picture' using errcode = '22023';
  end if;
  if coalesce(p_mime, '') not in ('image/jpeg', 'image/png', 'image/webp') then
    raise exception 'The picture must be JPEG, PNG or WebP' using errcode = '22023';
  end if;
  if length(p_image) > 500000 then
    raise exception 'The picture is too big' using errcode = '54000';
  end if;
  if coalesce(p_image, '') !~ '^[A-Za-z0-9+/]+={0,2}$' then
    raise exception 'Invalid picture' using errcode = '22023';
  end if;
  if public.team_is_private(v_user.team_number) then
    insert into public.team_robot_photos as t (
      owner_team, competition, team_number, image, mime, updated_at
    ) values (
      v_user.team_number, p_competition, p_team, p_image, p_mime, clock_timestamp()
    )
    on conflict (owner_team, competition, team_number) do update set
      image = excluded.image, mime = excluded.mime, updated_at = excluded.updated_at
    returning t.updated_at into v_at;
    return v_at;
  end if;
  insert into public.robot_photos (
    competition, team_number, image, mime, uploaded_by_team, uploaded_by_name, updated_at
  ) values (
    p_competition, p_team, p_image, p_mime, v_user.team_number, v_user.name, clock_timestamp()
  )
  on conflict (competition, team_number) do update set
    image = excluded.image,
    mime = excluded.mime,
    uploaded_by_team = excluded.uploaded_by_team,
    uploaded_by_name = excluded.uploaded_by_name,
    updated_at = excluded.updated_at
  returning updated_at into v_at;
  return v_at;
end;
$$;

-- The pictures of an event after p_since (null: all), oldest first. Who took
-- them stays in the database.
create or replace function public.robot_photos_since(
  p_user_id text,
  p_password text,
  p_competition text,
  p_since timestamptz default null
)
returns table(team_number integer, image text, mime text, updated_at timestamptz)
language plpgsql security definer set search_path = public
as $$
declare
  v_user public.app_users;
begin
  v_user := public.app_verified_user(p_user_id, p_password);
  return query
  select x.team_number, x.image, x.mime, x.updated_at
  from (
    select r.team_number, r.image, r.mime, r.updated_at
    from public.robot_photos r
    where r.competition = p_competition
      and (r.uploaded_by_team = v_user.team_number
           or not (public.team_is_private(v_user.team_number)
                   or public.team_is_private(r.uploaded_by_team)))
    union all
    select t.team_number, t.image, t.mime, t.updated_at
    from public.team_robot_photos t
    where t.competition = p_competition and t.owner_team = v_user.team_number
  ) x
  where p_since is null or x.updated_at > p_since
  order by x.updated_at, x.team_number;
end;
$$;

-- --- Sign-up with Google -------------------------------------------------
-- A new account that is linked to the Google account of this device from the
-- start. The normal sign-up makes the account, so the same rules and access
-- codes count. It gets a password nobody knows; the answer is that of
-- app_google_login, with a new session token.
create or replace function public.app_google_signup(
  p_name text,
  p_role text,
  p_team_number integer,
  p_team_name text,
  p_code text
)
returns table(
  user_id text,
  user_name text,
  user_role text,
  team_number integer,
  team_name text,
  session_token text
)
language plpgsql
security definer
set search_path = public
as $$
declare
  v_sub text := auth.uid()::text;
  v_id text := gen_random_uuid()::text;
begin
  if v_sub is null then
    raise exception 'Sign in with Google first' using errcode = '28000';
  end if;
  -- One sign-up at a time for each Google account.
  perform pg_advisory_xact_lock(hashtext('google:' || v_sub));
  if exists (select 1 from public.app_users u where u.google_sub = v_sub)
     or exists (select 1 from public.ftc_users f where f.google_sub = v_sub) then
    raise exception 'This Google account is already linked to an account. Log in with Google instead';
  end if;
  if trim(coalesce(p_name, '')) = '' then
    raise exception 'Name cannot be empty.';
  end if;
  -- No null: app_signup compares the code as it is.
  perform public.app_signup(
    v_id, p_name,
    replace(gen_random_uuid()::text, '-', '') || replace(gen_random_uuid()::text, '-', ''),
    coalesce(p_role, ''), trim(coalesce(p_code, '')),
    coalesce(p_team_number, 0), coalesce(p_team_name, '')
  );
  update public.app_users set google_sub = v_sub where id = v_id;
  return query select * from public.app_google_login();
exception
  when unique_violation then
    raise exception 'This name is already taken. Choose another name, or log in.';
end;
$$;

create or replace function public.ftc_google_signup(
  p_name text,
  p_role text,
  p_team_number integer,
  p_team_name text,
  p_code text
)
returns table(user_id text, user_name text, user_role text,
              team_number integer, team_name text, session_token text)
language plpgsql
security definer
set search_path = public
as $$
declare
  v_sub text := auth.uid()::text;
  v_id text := gen_random_uuid()::text;
begin
  if v_sub is null then
    raise exception 'Sign in with Google first' using errcode = '28000';
  end if;
  perform pg_advisory_xact_lock(hashtext('google:' || v_sub));
  if exists (select 1 from public.app_users u where u.google_sub = v_sub)
     or exists (select 1 from public.ftc_users f where f.google_sub = v_sub) then
    raise exception 'This Google account is already linked to an account. Log in with Google instead';
  end if;
  if trim(coalesce(p_name, '')) = '' then
    raise exception 'Name cannot be empty.';
  end if;
  perform public.ftc_signup(
    v_id, p_name,
    replace(gen_random_uuid()::text, '-', '') || replace(gen_random_uuid()::text, '-', ''),
    coalesce(p_role, ''), trim(coalesce(p_code, '')),
    coalesce(p_team_number, 0), coalesce(p_team_name, '')
  );
  update public.ftc_users set google_sub = v_sub where id = v_id;
  return query select * from public.ftc_google_login();
end;
$$;

revoke all on function public.ftc_form_record_deletion() from public, anon, authenticated;
revoke all on function public.ftc_match_plan_json(public.ftc_match_plans) from public, anon, authenticated;
revoke all on function public.ftc_submit_scouting(text, text, jsonb) from public;
revoke all on function public.ftc_team_scouting(text, text) from public;
revoke all on function public.ftc_team_scouting_since(text, text, timestamptz, timestamptz, text) from public;
revoke all on function public.ftc_team_super_scouting_since(text, text, timestamptz, timestamptz, text) from public;
revoke all on function public.ftc_team_deleted_forms_since(text, text, timestamptz) from public;
revoke all on function public.ftc_delete_scouting_record(text, text, text) from public;
revoke all on function public.ftc_leader_edit_form(text, text, text, jsonb) from public;
revoke all on function public.ftc_pick_list_sync(text, text, text, timestamptz, jsonb) from public;
revoke all on function public.ftc_match_plans_get(text, text, text) from public;
revoke all on function public.ftc_match_plan_save(text, text, text, text, jsonb, integer) from public;
revoke all on function public.ftc_scouting_forms_get(text, text, bigint) from public;
revoke all on function public.ftc_scouting_form_publish(text, text, jsonb, integer, boolean) from public;
revoke all on function public.ftc_form_image_put(text, text, text, boolean) from public;
revoke all on function public.ftc_form_image_get(text, text, text) from public;
revoke all on function public.robot_photo_put(text, text, text, integer, text, text) from public;
revoke all on function public.robot_photos_since(text, text, text, timestamptz) from public;
grant execute on function public.ftc_submit_scouting(text, text, jsonb) to anon, authenticated;
grant execute on function public.ftc_team_scouting(text, text) to anon, authenticated;
grant execute on function public.ftc_team_scouting_since(text, text, timestamptz, timestamptz, text) to anon, authenticated;
grant execute on function public.ftc_team_super_scouting_since(text, text, timestamptz, timestamptz, text) to anon, authenticated;
grant execute on function public.ftc_team_deleted_forms_since(text, text, timestamptz) to anon, authenticated;
grant execute on function public.ftc_delete_scouting_record(text, text, text) to anon, authenticated;
grant execute on function public.ftc_leader_edit_form(text, text, text, jsonb) to anon, authenticated;
grant execute on function public.ftc_pick_list_sync(text, text, text, timestamptz, jsonb) to anon, authenticated;
grant execute on function public.ftc_match_plans_get(text, text, text) to anon, authenticated;
grant execute on function public.ftc_match_plan_save(text, text, text, text, jsonb, integer) to anon, authenticated;
grant execute on function public.ftc_scouting_forms_get(text, text, bigint) to anon, authenticated;
grant execute on function public.ftc_scouting_form_publish(text, text, jsonb, integer, boolean) to anon, authenticated;
grant execute on function public.ftc_form_image_put(text, text, text, boolean) to anon, authenticated;
grant execute on function public.ftc_form_image_get(text, text, text) to anon, authenticated;
grant execute on function public.robot_photo_put(text, text, text, integer, text, text) to anon, authenticated;
grant execute on function public.robot_photos_since(text, text, text, timestamptz) to anon, authenticated;
-- Only with a Google sign-in, like app_google_login.
revoke all on function public.app_google_signup(text, text, integer, text, text) from public, anon;
revoke all on function public.ftc_google_signup(text, text, integer, text, text) from public, anon;
grant execute on function public.app_google_signup(text, text, integer, text, text) to authenticated;
grant execute on function public.ftc_google_signup(text, text, integer, text, text) to authenticated;

-- ===================================================================
-- V3.1: a forgotten password.
--
-- A Leader creates a code for a member of the team, an admin creates one for
-- anybody (V3.2). It works once, for one hour and five tries, and only its hash
-- is kept. With it the person picks a new password on the sign-in screen.
-- ===================================================================
create table if not exists public.password_codes (
  program text not null check (program in ('frc', 'ftc')),
  user_id text not null,
  code_hash text not null,
  expires_at timestamptz not null,
  tries integer not null default 0,
  primary key (program, user_id)
);
alter table public.password_codes enable row level security;
revoke all on public.password_codes from anon, authenticated;

create or replace function public.password_code_hash(p_user_id text, p_code text)
returns text
language sql immutable
as $$
  select encode(sha256(convert_to(p_user_id || ':' || p_code, 'UTF8')), 'hex')
$$;

-- Saves a new code for the account and returns it: 8 digits.
create or replace function public.password_code_new(p_program text, p_member_id text)
returns text
language plpgsql security definer set search_path = public
as $$
declare
  v_code text := lpad(
    (('x' || left(replace(gen_random_uuid()::text, '-', ''), 8))::bit(32)::bigint
      % 100000000)::text, 8, '0');
begin
  delete from public.password_codes where expires_at < now();
  insert into public.password_codes(program, user_id, code_hash, expires_at)
  values (p_program, p_member_id, public.password_code_hash(p_member_id, v_code),
          now() + interval '1 hour')
  on conflict (program, user_id) do update set
    code_hash = excluded.code_hash, expires_at = excluded.expires_at, tries = 0;
  return v_code;
end;
$$;

create or replace function public.leader_password_code(
  p_user_id text, p_password text, p_member_id text
)
returns text
language plpgsql security definer set search_path = public
as $$
declare
  v_user public.app_users;
  v_member public.app_users;
begin
  v_user := public.app_verified_user(p_user_id, p_password);
  if v_user.role <> 'Leader' then
    raise exception 'Only a Leader can do this.' using errcode = '42501';
  end if;
  select * into v_member from public.app_users
  where id = p_member_id and team_number = v_user.team_number;
  if not found then
    raise exception 'This person is not in your team.' using errcode = 'P0002';
  end if;
  if v_member.role = 'Leader' or public.network_is_admin(v_member.id) then
    raise exception 'Only an admin can create a code for a Leader.' using errcode = '42501';
  end if;
  return public.password_code_new('frc', v_member.id);
end;
$$;

create or replace function public.ftc_leader_password_code(
  p_user_id text, p_password text, p_member_id text
)
returns text
language plpgsql security definer set search_path = public
as $$
declare
  v_user public.ftc_users;
  v_member public.ftc_users;
begin
  v_user := public.ftc_verified_user(p_user_id, p_password);
  if v_user.role <> 'Leader' then
    raise exception 'Only a Leader can do this.' using errcode = '42501';
  end if;
  select * into v_member from public.ftc_users
  where id = p_member_id and team_number = v_user.team_number;
  if not found then
    raise exception 'This person is not in your team.' using errcode = 'P0002';
  end if;
  if v_member.role = 'Leader' then
    raise exception 'Only an admin can create a code for a Leader.' using errcode = '42501';
  end if;
  return public.password_code_new('ftc', v_member.id);
end;
$$;

-- Every Leader, and the other admins: the list of V3.1. Newer apps use
-- admin_accounts.
create or replace function public.admin_leaders(p_user_id text, p_password text)
returns table(program text, user_id text, user_name text, team_number integer)
language plpgsql security definer set search_path = public
as $$
declare
  v_user public.app_users;
begin
  v_user := public.app_verified_user(p_user_id, p_password);
  if not public.network_is_admin(v_user.id) then
    raise exception 'Only an admin can do this' using errcode = '42501';
  end if;
  return query
  select l.program, l.id, l.name, l.team_number from (
    select 'frc'::text as program, u.id, u.name, u.team_number from public.app_users u
    where (u.role = 'Leader' or public.network_is_admin(u.id)) and u.id <> v_user.id
    union all
    select 'ftc'::text, f.id, f.name, f.team_number from public.ftc_users f
    where f.role = 'Leader'
  ) l
  order by l.team_number, l.name;
end;
$$;

create or replace function public.account_exists(p_program text, p_id text)
returns boolean
language sql stable security definer set search_path = public
as $$
  select case p_program
    when 'frc' then exists (select 1 from public.app_users where id = p_id)
    when 'ftc' then exists (select 1 from public.ftc_users where id = p_id)
    else false end
$$;
revoke all on function public.account_exists(text, text) from public, anon, authenticated;

create or replace function public.admin_password_code(
  p_user_id text, p_password text, p_program text, p_member_id text
)
returns text
language plpgsql security definer set search_path = public
as $$
declare
  v_user public.app_users;
begin
  v_user := public.app_verified_user(p_user_id, p_password);
  if not public.network_is_admin(v_user.id) then
    raise exception 'Only an admin can do this' using errcode = '42501';
  end if;
  if not public.account_exists(p_program, p_member_id) then
    raise exception 'This account was not found.' using errcode = 'P0002';
  end if;
  return public.password_code_new(p_program, p_member_id);
end;
$$;

-- Returns 'ok', 'wrong' or 'short'. A wrong code must not raise an error:
-- that would undo the counting of the tries. An unknown name also answers
-- 'wrong', so this can't be used to find out who has an account.
create or replace function public.password_code_use(
  p_name text, p_code text, p_new_password text
)
returns text
language plpgsql security definer set search_path = public
as $$
declare
  v_program text;
  v_id text;
  v_hash text;
begin
  if length(coalesce(p_new_password, '')) < 5 or p_new_password ~ '\s' then
    return 'short';
  end if;
  select 'frc', u.id into v_program, v_id from public.app_users u
  where lower(u.name) = lower(trim(p_name)) limit 1;
  if v_id is null then
    select 'ftc', f.id into v_program, v_id from public.ftc_users f
    where lower(f.name) = lower(trim(p_name)) limit 1;
  end if;
  if v_id is null then return 'wrong'; end if;
  update public.password_codes c set tries = c.tries + 1
  where c.program = v_program and c.user_id = v_id
    and c.expires_at > now() and c.tries < 5
  returning c.code_hash into v_hash;
  if v_hash is null or v_hash <> public.password_code_hash(
      v_id, regexp_replace(coalesce(p_code, ''), '\D', '', 'g')) then
    return 'wrong';
  end if;
  delete from public.password_codes c where c.program = v_program and c.user_id = v_id;
  -- The old password and every open sign-in stop working.
  if v_program = 'frc' then
    update public.app_users set password = p_new_password where id = v_id;
    delete from public.app_sessions where user_id = v_id;
  else
    update public.ftc_users set password = p_new_password where id = v_id;
    delete from public.ftc_sessions where user_id = v_id;
  end if;
  return 'ok';
end;
$$;

revoke all on function public.password_code_hash(text, text) from public, anon, authenticated;
revoke all on function public.password_code_new(text, text) from public, anon, authenticated;
revoke all on function public.leader_password_code(text, text, text) from public;
revoke all on function public.ftc_leader_password_code(text, text, text) from public;
revoke all on function public.admin_leaders(text, text) from public;
revoke all on function public.admin_password_code(text, text, text, text) from public;
revoke all on function public.password_code_use(text, text, text) from public;
grant execute on function public.leader_password_code(text, text, text) to anon, authenticated;
grant execute on function public.ftc_leader_password_code(text, text, text) to anon, authenticated;
grant execute on function public.admin_leaders(text, text) to anon, authenticated;
grant execute on function public.admin_password_code(text, text, text, text) to anon, authenticated;
grant execute on function public.password_code_use(text, text, text) to anon, authenticated;

-- ===================================================================
-- V3.2: names in English letters.
--
-- Hebrew names keep working until an admin turns "English names only" on,
-- and that is refused while an account still has one. From then on no account
-- can get such a name. Passwords and access codes may have any letters.
-- ===================================================================
create table if not exists public.app_settings (
  id boolean primary key default true check (id),
  english_names boolean not null default false
);
alter table public.app_settings enable row level security;
revoke all on public.app_settings from anon, authenticated;
insert into public.app_settings(id) values (true) on conflict (id) do nothing;

-- Only printable ASCII (one byte a letter), and not empty.
create or replace function public.is_english_name(p_name text)
returns boolean
language sql immutable
as $$
  select trim(coalesce(p_name, '')) <> ''
    and octet_length(convert_to(p_name, 'UTF8')) = length(p_name)
    and p_name !~ '[[:cntrl:]]'
$$;

-- What the app has to know before anybody signs in.
create or replace function public.app_options()
returns jsonb
language sql stable security definer set search_path = public
as $$
  select jsonb_build_object('english_names',
    coalesce((select s.english_names from public.app_settings s), false))
$$;

create or replace function public.account_name_english()
returns trigger
language plpgsql security definer set search_path = public
as $$
begin
  if not public.is_english_name(new.name)
     and exists (select 1 from public.app_settings s where s.english_names) then
    raise exception 'Write the name in English letters.' using errcode = '22023';
  end if;
  return new;
end;
$$;
drop trigger if exists app_users_name_english on public.app_users;
create trigger app_users_name_english
  before insert or update of name on public.app_users
  for each row execute function public.account_name_english();
drop trigger if exists ftc_users_name_english on public.ftc_users;
create trigger ftc_users_name_english
  before insert or update of name on public.ftc_users
  for each row execute function public.account_name_english();

-- The account's own name: an admin may have changed it.
create or replace function public.account_name(p_user_id text, p_password text)
returns text
language plpgsql security definer set search_path = public
as $$
declare
  v_user public.app_users;
begin
  v_user := public.app_verified_user(p_user_id, p_password);
  return v_user.name;
end;
$$;

create or replace function public.ftc_account_name(p_user_id text, p_password text)
returns text
language plpgsql security definer set search_path = public
as $$
declare
  v_user public.ftc_users;
begin
  v_user := public.ftc_verified_user(p_user_id, p_password);
  return v_user.name;
end;
$$;

-- Every account of FRC and FTC, for an admin.
create or replace function public.admin_accounts(p_user_id text, p_password text)
returns table(program text, user_id text, user_name text, team_number integer, user_role text)
language plpgsql security definer set search_path = public
as $$
declare
  v_user public.app_users;
begin
  v_user := public.app_verified_user(p_user_id, p_password);
  if not public.network_is_admin(v_user.id) then
    raise exception 'Only an admin can do this' using errcode = '42501';
  end if;
  return query
  select l.program, l.id, l.name, l.team_number, l.role from (
    select 'frc'::text as program, u.id, u.name, u.team_number, u.role from public.app_users u
    union all
    select 'ftc'::text, f.id, f.name, f.team_number, f.role from public.ftc_users f
  ) l
  order by l.team_number, l.name;
end;
$$;

-- An admin gives an account a name in English letters, and gets it back. The
-- password and the open sign-ins stay, and so does the name on sent forms.
create or replace function public.admin_rename(
  p_user_id text, p_password text, p_program text, p_member_id text, p_name text
)
returns text
language plpgsql security definer set search_path = public
as $$
declare
  v_user public.app_users;
  v_name text := trim(coalesce(p_name, ''));
begin
  v_user := public.app_verified_user(p_user_id, p_password);
  if not public.network_is_admin(v_user.id) then
    raise exception 'Only an admin can do this' using errcode = '42501';
  end if;
  if not public.is_english_name(v_name) then
    raise exception 'Write the name in English letters.' using errcode = '22023';
  end if;
  if not public.account_exists(p_program, p_member_id) then
    raise exception 'This account was not found.' using errcode = 'P0002';
  end if;
  if p_program = 'ftc' then
    update public.ftc_users set name = v_name where id = p_member_id;
  else
    update public.app_users set name = v_name where id = p_member_id;
  end if;
  return v_name;
exception
  when unique_violation then
    raise exception 'This name is already taken. Choose another name.';
end;
$$;

-- Turns "English names only" on or off, and answers what it is now.
create or replace function public.admin_english_names(
  p_user_id text, p_password text, p_on boolean
)
returns boolean
language plpgsql security definer set search_path = public
as $$
declare
  v_user public.app_users;
begin
  v_user := public.app_verified_user(p_user_id, p_password);
  if not public.network_is_admin(v_user.id) then
    raise exception 'Only an admin can do this' using errcode = '42501';
  end if;
  if coalesce(p_on, false) then
    -- Nobody signs up with a Hebrew name between the check and the switch.
    lock table public.app_users, public.ftc_users in share row exclusive mode;
    if exists (select 1 from public.app_users u where not public.is_english_name(u.name))
       or exists (select 1 from public.ftc_users f where not public.is_english_name(f.name)) then
      raise exception 'Some accounts still have a name that is not in English letters.';
    end if;
  end if;
  update public.app_settings set english_names = coalesce(p_on, false) where id;
  return coalesce(p_on, false);
end;
$$;

revoke all on function public.account_name_english() from public, anon, authenticated;
revoke all on function public.is_english_name(text) from public, anon, authenticated;
revoke all on function public.app_options() from public;
revoke all on function public.account_name(text, text) from public;
revoke all on function public.ftc_account_name(text, text) from public;
revoke all on function public.admin_accounts(text, text) from public;
revoke all on function public.admin_rename(text, text, text, text, text) from public;
revoke all on function public.admin_english_names(text, text, boolean) from public;
grant execute on function public.app_options() to anon, authenticated;
grant execute on function public.account_name(text, text) to anon, authenticated;
grant execute on function public.ftc_account_name(text, text) to anon, authenticated;
grant execute on function public.admin_accounts(text, text) to anon, authenticated;
grant execute on function public.admin_rename(text, text, text, text, text) to anon, authenticated;
grant execute on function public.admin_english_names(text, text, boolean) to anon, authenticated;

-- ===================================================================
-- V3.3: teams that share scout an event together.
-- * shared_forms_since: match, Super and pit forms of the sharing teams.
-- * shared_plan_get: the plan that the coordinators make for everybody.
-- * The same for FTC. Its copies are made from the FRC functions by the
--   block below, so both always work the same.
-- ===================================================================

-- Pit forms also say when they changed, like the other forms.
alter table public.pit_scouting add column if not exists updated_at timestamptz not null default now();
create index if not exists pit_scouting_updated_at_idx on public.pit_scouting(updated_at);
drop trigger if exists pit_scouting_touch_updated_at on public.pit_scouting;
create trigger pit_scouting_touch_updated_at
before insert or update on public.pit_scouting
for each row execute function public.form_touch_updated_at();

-- The kinds of forms there are. FTC has match forms only.
create or replace function public.shared_kinds()
returns text[]
language sql immutable security definer set search_path = public
as $$ select array['match', 'super', 'pit'] $$;

-- Refuses a team that does not take part, and one that did not send enough
-- match forms of its own at the event.
create or replace function public.shared_forms_check(p_user public.app_users, p_competition text)
returns void
language plpgsql stable security definer set search_path = public
as $$
begin
  if public.team_is_private(p_user.team_number) then
    raise exception 'Your team does not take part in shared scouting' using errcode = '42501';
  end if;
  if not public.network_data_open(p_user, p_competition) then
    raise exception 'Your team needs to send % match forms at this event first',
      public.network_forms_needed() using errcode = '42501';
  end if;
end;
$$;

-- The forms of one kind at a competition, changed after p_since (null: all),
-- p_limit at a time in (updated_at, id) order. Never a team's own questions
-- or an account's id. First names, Super and pit forms are only between teams
-- that share all.
create or replace function public.shared_forms_since(
  p_user_id text,
  p_password text,
  p_competition text,
  p_kind text,
  p_since timestamptz default null,
  p_after_at timestamptz default null,
  p_after_id text default null,
  p_limit integer default 1000
)
returns setof jsonb
language plpgsql security definer set search_path = public
as $$
declare
  v_user public.app_users;
  v_all boolean;
begin
  v_user := public.app_verified_user(p_user_id, p_password);
  perform public.shared_forms_check(v_user, p_competition);
  if p_kind is null or p_kind <> all (public.shared_kinds()) then
    raise exception 'Unknown form kind' using errcode = '22023';
  end if;
  v_all := public.team_shares_all(v_user.team_number);
  if p_kind <> 'match' and not v_all then
    raise exception 'Your team does not share these forms' using errcode = '42501';
  end if;
  return query execute format($q$
    select (to_jsonb(s) - 'extraRef' - 'extraAnswers') || jsonb_build_object(
      'scouterId', 'team:' || u.team_number,
      'scouterName', case when u.name is not null and ($3 and t.shares_all)
        then public.first_name(u.name) || ', ' || u.team_number
        else 'Team ' || u.team_number end,
      'scoutingTeam', u.team_number,
      -- The key has the scout's id in it. Another team gets a mark made from
      -- it, so a form that was sent again still replaces the one before.
      'uniqueKey', case when u.team_number = $2
        then s."uniqueKey" else md5(s."uniqueKey") end)
    from %1$s s
    cross join lateral (
      select coalesce(a.team_number, public.deleted_team(s."scouterId")) as team_number, a.name
      from (select 1) one left join public.app_users a on a.id = s."scouterId"
    ) u
    cross join lateral (select public.team_shares_all(u.team_number) as shares_all) t
    where u.team_number is not null
      and not public.team_is_private(u.team_number)
      and ($4 or t.shares_all)
      and s.competition = $1
      and ($5::timestamptz is null or s.updated_at > $5)
      and ($6::timestamptz is null or (s.updated_at, s.%2$I) > ($6, coalesce($7, '')))
    order by s.updated_at, s.%2$I
    limit $8 $q$,
    case p_kind when 'match' then 'public."Scouting"'
                when 'super' then 'public."SuperScouting"'
                else 'public.pit_scouting' end,
    case p_kind when 'pit' then 'id' else 'ID' end)
  using p_competition, v_user.team_number, v_all, p_kind = 'match', p_since,
        p_after_at, p_after_id, least(greatest(coalesce(p_limit, 1000), 1), 1000);
end;
$$;

-- What a phone with the forms still has to know: which forms were deleted
-- after p_since (ids only), and a mark ("state") that changes when a team
-- changes its choice. Then the phone gets everything again.
create or replace function public.shared_forms_changes(
  p_user_id text, p_password text, p_competition text, p_since timestamptz default null
)
returns jsonb
language plpgsql security definer set search_path = public
as $$
declare
  v_user public.app_users;
begin
  v_user := public.app_verified_user(p_user_id, p_password);
  perform public.shared_forms_check(v_user, p_competition);
  return jsonb_build_object(
    'state', (select md5(coalesce(string_agg(
                t.team_number || ':' || t.shared || ':' || t.level, ',' order by t.team_number), ''))
              from public.team_sharing t),
    -- A form that was corrected is deleted and added again: it is not gone.
    'match', (select coalesce(jsonb_agg(distinct d.record_id), '[]'::jsonb)
              from public.deleted_forms d
              where d.kind = 'scouting' and d.deleted_at > p_since
                and not exists (select 1 from public."Scouting" s where s."ID" = d.record_id)),
    'super', (select coalesce(jsonb_agg(distinct d.record_id), '[]'::jsonb)
              from public.deleted_forms d
              where d.kind = 'super' and d.deleted_at > p_since
                and not exists (select 1 from public."SuperScouting" s where s."ID" = d.record_id)));
end;
$$;

-- The shared plan of an event, for every Leader of a team that shares. Others
-- are shown with their first name and team. "mine": the scouts this team
-- gives. Who makes the plan also gets everybody's scouts ("pool") and the
-- matches they have from their own team ("busy").
create or replace function public.shared_plan_get(
  p_user_id text, p_password text, p_competition text
)
returns jsonb
language plpgsql security definer set search_path = public
as $$
declare
  v_user public.app_users;
  v_makes boolean;
begin
  v_user := public.app_verified_user(p_user_id, p_password);
  if v_user.role <> 'Leader' then
    raise exception 'Only a Leader can do this.' using errcode = '42501';
  end if;
  if not public.team_shares_all(v_user.team_number) then
    raise exception 'Your team does not take part in shared scouting' using errcode = '42501';
  end if;
  v_makes := public.network_makes_plan(v_user, p_competition);
  return jsonb_build_object(
    'coordinator', v_makes,
    'coordinators', coalesce((
      select jsonb_agg(jsonb_build_object('name', public.first_name(u.name), 'team', u.team_number)
                       order by u.team_number, u.name)
      from public.event_coordinators c join public.app_users u on u.id = c.user_id
      where c.competition_id = p_competition and u.role = 'Leader'
        and public.team_shares_all(u.team_number)), '[]'::jsonb),
    'mine', coalesce((
      select jsonb_agg(p.user_id order by p.user_id)
      from public.event_pool p join public.app_users u on u.id = p.user_id
      where p.competition_id = p_competition and u.team_number = v_user.team_number), '[]'::jsonb),
    'plan', coalesce((
      select jsonb_agg(jsonb_build_object(
        'assigned_to', public.shared_person(p_competition, u.id),
        'user_name', public.first_name(u.name), 'scout_team', u.team_number,
        'match_level', a.match_level, 'set_number', a.set_number,
        'match_number', a.match_number, 'team_number', a.team_number, 'kind', a.kind)
        order by a.match_level, a.set_number, a.match_number, u.team_number, u.name)
      from public.match_assignments a join public.app_users u on u.id = a.assigned_to
      where a.competition_id = p_competition and a.shared
        and public.team_shares_all(u.team_number)), '[]'::jsonb),
    'pool', case when v_makes then coalesce((
      select jsonb_agg(jsonb_build_object(
        'user_id', public.shared_person(p_competition, u.id),
        'user_name', public.first_name(u.name), 'scout_team', u.team_number, 'user_role', u.role)
        order by u.team_number, u.name)
      from public.event_pool p join public.app_users u on u.id = p.user_id
      where p.competition_id = p_competition
        and public.team_shares_all(u.team_number)), '[]'::jsonb) end,
    'busy', case when v_makes then coalesce((
      select jsonb_agg(jsonb_build_object(
        'assigned_to', public.shared_person(p_competition, u.id),
        'match_level', a.match_level, 'set_number', a.set_number, 'match_number', a.match_number)
        order by a.match_level, a.set_number, a.match_number, u.id)
      from public.event_pool p
      join public.app_users u on u.id = p.user_id
      join public.match_assignments a
        on a.assigned_to = u.id and a.competition_id = p_competition and not a.shared
      where p.competition_id = p_competition
        and public.team_shares_all(u.team_number)), '[]'::jsonb) end);
end;
$$;

-- --- The same for FTC ------------------------------------------------
create table if not exists public.ftc_team_sharing (
  team_number integer primary key,
  shared boolean not null,
  level smallint not null default 1,
  decided_by text,
  decided_at timestamptz not null default now()
);
create table if not exists public.ftc_event_coordinators (
  competition_id text not null,
  user_id text not null references public.ftc_users(id) on delete cascade,
  added_by text,
  added_at timestamptz not null default now(),
  primary key (competition_id, user_id)
);
create table if not exists public.ftc_event_pool (
  competition_id text not null,
  user_id text not null references public.ftc_users(id) on delete cascade,
  team_number integer not null,
  added_by text,
  added_at timestamptz not null default now(),
  primary key (competition_id, user_id)
);
alter table public.ftc_team_sharing enable row level security;
alter table public.ftc_event_coordinators enable row level security;
alter table public.ftc_event_pool enable row level security;
revoke all on public.ftc_team_sharing, public.ftc_event_coordinators, public.ftc_event_pool
  from anon, authenticated;
alter table public.ftc_match_assignments
  add column if not exists shared boolean not null default false;

create or replace function public.ftc_shared_kinds()
returns text[]
language sql immutable security definer set search_path = public
as $$ select array['match'] $$;

-- Admins are FRC accounts. An FTC account is never one, whatever its id.
create or replace function public.ftc_network_is_admin(p_user_id text)
returns boolean
language sql immutable security definer set search_path = public
as $$ select false $$;

create or replace function public.ftc_network_is_coordinator(p_user_id text, p_competition text)
returns boolean
language sql stable security definer set search_path = public
as $$
  select exists (select 1 from public.ftc_event_coordinators c
                 where c.user_id = p_user_id and c.competition_id = p_competition)
$$;

do $$
declare
  v_name text;
  v_def text;
  v_word text;
begin
  -- In this order: each one uses those before it.
  foreach v_name in array array[
    'network_team_forms', 'team_is_private', 'team_shares_all', 'team_sharing_left',
    'network_data_open', 'network_makes_plan', 'team_sharing_answer', 'network_status',
    'shared_forms_check', 'shared_forms_since', 'shared_forms_changes',
    'leader_set_event_pool', 'coordinator_save_shared_plan', 'shared_plan_get'
  ] loop
    select pg_get_functiondef(p.oid) into strict v_def
    from pg_proc p
    where p.pronamespace = 'public'::regnamespace and p.proname = v_name;
    v_def := replace(v_def, '"Scouting"', 'ftc_scouting');
    foreach v_word in array array[
      'app_users', 'app_verified_user', 'deleted_forms', 'match_assignments',
      'event_pool', 'event_coordinators', 'team_sharing', 'shared_kinds',
      'network_is_admin', 'network_is_coordinator',
      'network_team_forms', 'team_is_private', 'team_shares_all', 'team_sharing_left',
      'network_data_open', 'network_makes_plan', 'team_sharing_answer', 'network_status',
      'shared_forms_check', 'shared_forms_since', 'shared_forms_changes',
      'leader_set_event_pool', 'coordinator_save_shared_plan', 'shared_plan_get'
    ] loop
      v_def := regexp_replace(v_def, '\m' || v_word || '\M',
        'ftc_' || regexp_replace(v_word, '^app_', ''), 'g');
    end loop;
    execute v_def;
  end loop;
end $$;

-- --- Admins name the coordinators, FRC and FTC -------------------------
-- The Leaders of the teams that share, and who of them is a coordinator.
create or replace function public.admin_coordinators(
  p_user_id text, p_password text, p_program text, p_competition text
)
returns table(user_id text, user_name text, team_number integer, coordinator boolean)
language plpgsql security definer set search_path = public
as $$
declare
  v_user public.app_users;
begin
  v_user := public.app_verified_user(p_user_id, p_password);
  if not public.network_is_admin(v_user.id) then
    raise exception 'Only an admin can do this' using errcode = '42501';
  end if;
  if p_program = 'ftc' then
    return query
    select u.id, u.name, u.team_number, public.ftc_network_is_coordinator(u.id, p_competition)
    from public.ftc_users u
    where u.role = 'Leader' and public.ftc_team_shares_all(u.team_number)
    order by u.team_number, u.name;
  else
    return query
    select u.id, u.name, u.team_number, exists (
      select 1 from public.event_coordinators c
      where c.user_id = u.id and c.competition_id = p_competition)
    from public.app_users u
    where u.role = 'Leader' and public.team_shares_all(u.team_number)
    order by u.team_number, u.name;
  end if;
end;
$$;

create or replace function public.admin_coordinator_set(
  p_user_id text, p_password text, p_program text, p_competition text,
  p_member_id text, p_on boolean
)
returns boolean
language plpgsql security definer set search_path = public
as $$
declare
  v_user public.app_users;
  v_ok boolean;
begin
  v_user := public.app_verified_user(p_user_id, p_password);
  if not public.network_is_admin(v_user.id) then
    raise exception 'Only an admin can do this' using errcode = '42501';
  end if;
  if trim(coalesce(p_competition, '')) = '' or p_on is null then
    raise exception 'Choose an event first' using errcode = '22023';
  end if;
  if not p_on then
    if p_program = 'ftc' then
      delete from public.ftc_event_coordinators c
      where c.competition_id = p_competition and c.user_id = p_member_id;
    else
      delete from public.event_coordinators c
      where c.competition_id = p_competition and c.user_id = p_member_id;
    end if;
    return false;
  end if;
  if p_program = 'ftc' then
    select u.role = 'Leader' and public.ftc_team_shares_all(u.team_number) into v_ok
    from public.ftc_users u where u.id = p_member_id;
  else
    select u.role = 'Leader' and public.team_shares_all(u.team_number) into v_ok
    from public.app_users u where u.id = p_member_id;
  end if;
  if not coalesce(v_ok, false) then
    raise exception 'Only a Leader of a team that shares can be a coordinator' using errcode = '42501';
  end if;
  if p_program = 'ftc' then
    insert into public.ftc_event_coordinators(competition_id, user_id, added_by)
    values (p_competition, p_member_id, v_user.id) on conflict do nothing;
  else
    insert into public.event_coordinators(competition_id, user_id, added_by)
    values (p_competition, p_member_id, v_user.id) on conflict do nothing;
  end if;
  return true;
end;
$$;

-- The FTC teams that said No, and turning it on again for one of them.
create or replace function public.admin_ftc_private_teams(p_user_id text, p_password text)
returns table(team_number integer, team_name text)
language plpgsql security definer set search_path = public
as $$
declare
  v_user public.app_users;
begin
  v_user := public.app_verified_user(p_user_id, p_password);
  if not public.network_is_admin(v_user.id) then
    raise exception 'Only an admin can do this' using errcode = '42501';
  end if;
  return query
  select t.team_number, coalesce(
    (select max(u.team_name) from public.ftc_users u where u.team_number = t.team_number), '')
  from public.ftc_team_sharing t
  where not t.shared
  order by t.team_number;
end;
$$;

create or replace function public.admin_ftc_sharing_on(
  p_user_id text, p_password text, p_team integer
)
returns boolean
language plpgsql security definer set search_path = public
as $$
declare
  v_user public.app_users;
begin
  v_user := public.app_verified_user(p_user_id, p_password);
  if not public.network_is_admin(v_user.id) then
    raise exception 'Only an admin can do this' using errcode = '42501';
  end if;
  update public.ftc_team_sharing
  set shared = true, decided_by = v_user.id, decided_at = now()
  where team_number = p_team;
  if not found then
    raise exception 'This team did not choose yet.' using errcode = 'P0002';
  end if;
  return true;
end;
$$;

do $$
declare
  f record;
begin
  for f in
    select p.oid::regprocedure as fn, p.proname as name from pg_proc p
    where p.pronamespace = 'public'::regnamespace and p.proname in (
      'shared_kinds', 'shared_forms_check', 'shared_forms_since', 'shared_forms_changes',
      'shared_plan_get', 'admin_coordinators', 'admin_coordinator_set',
      'admin_ftc_private_teams', 'admin_ftc_sharing_on',
      'ftc_shared_kinds', 'ftc_network_is_admin', 'ftc_network_is_coordinator',
      'ftc_network_team_forms', 'ftc_team_is_private', 'ftc_team_shares_all',
      'ftc_team_sharing_left', 'ftc_network_data_open', 'ftc_network_makes_plan',
      'ftc_team_sharing_answer', 'ftc_network_status', 'ftc_shared_forms_check',
      'ftc_shared_forms_since', 'ftc_shared_forms_changes', 'ftc_leader_set_event_pool',
      'ftc_coordinator_save_shared_plan', 'ftc_shared_plan_get')
  loop
    execute format('revoke all on function %s from public, anon, authenticated', f.fn);
    if f.name in (
      'shared_forms_since', 'shared_forms_changes', 'shared_plan_get',
      'admin_coordinators', 'admin_coordinator_set',
      'admin_ftc_private_teams', 'admin_ftc_sharing_on',
      'ftc_team_sharing_answer', 'ftc_network_status', 'ftc_shared_forms_since',
      'ftc_shared_forms_changes', 'ftc_leader_set_event_pool',
      'ftc_coordinator_save_shared_plan', 'ftc_shared_plan_get')
    then
      execute format('grant execute on function %s to anon, authenticated', f.fn);
    end if;
  end loop;
end $$;
