
-- Fantasy F1
-- Migration 001: Initial database foundation

create extension if not exists pgcrypto;

-- ==========================================
-- 1. USER PROFILES
-- ==========================================

create table public.profiles (
    id uuid primary key references auth.users(id) on delete cascade,
    display_name text not null,
    avatar_url text,
    created_at timestamptz not null default now()
);

-- Automatically create a profile when a user signs up.

create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    insert into public.profiles (id, display_name)
    values (
        new.id,
        coalesce(
            nullif(new.raw_user_meta_data ->> 'display_name', ''),
            split_part(new.email, '@', 1)
        )
    );

    return new;
end;
$$;

create trigger on_auth_user_created
after insert on auth.users
for each row execute function public.handle_new_user();


-- ==========================================
-- 2. LEAGUES
-- ==========================================

create table public.leagues (
    id uuid primary key default gen_random_uuid(),
    name text not null,
    season integer not null,
    created_by uuid not null references public.profiles(id),
    visibility text not null default 'private'
        check (visibility in ('private', 'public')),
    scoring_format text not null default 'head_to_head_points'
        check (scoring_format in (
            'head_to_head_points',
            'head_to_head_categories',
            'rotisserie',
            'lock_in'
        )),
    draft_type text not null default 'snake'
        check (draft_type in ('snake', 'auction', 'manual')),
    max_members integer not null default 10
        check (max_members between 2 and 30),
    status text not null default 'setup'
        check (status in ('setup', 'active', 'completed')),
    created_at timestamptz not null default now()
);


-- ==========================================
-- 3. LEAGUE MEMBERS
-- ==========================================

create table public.league_members (
    league_id uuid not null references public.leagues(id) on delete cascade,
    user_id uuid not null references public.profiles(id) on delete cascade,
    role text not null default 'manager'
        check (role in ('commissioner', 'manager')),
    status text not null default 'active'
        check (status in ('invited', 'active')),
    joined_at timestamptz not null default now(),
    primary key (league_id, user_id)
);


-- ==========================================
-- 4. FANTASY TEAMS
-- ==========================================

create table public.fantasy_teams (
    id uuid primary key default gen_random_uuid(),
    league_id uuid not null references public.leagues(id) on delete cascade,
    owner_id uuid not null references public.profiles(id),
    team_name text not null,
    abbreviation text,
    created_at timestamptz not null default now(),
    unique (league_id, owner_id)
);


-- ==========================================
-- 5. PERMISSION HELPERS
-- ==========================================

create or replace function public.is_league_member(
    target_league_id uuid
)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select exists (
        select 1
        from public.league_members
        where league_id = target_league_id
          and user_id = (select auth.uid())
          and status = 'active'
    );
$$;

create or replace function public.is_commissioner(
    target_league_id uuid
)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select exists (
        select 1
        from public.league_members
        where league_id = target_league_id
          and user_id = (select auth.uid())
          and role = 'commissioner'
          and status = 'active'
    );
$$;


-- ==========================================
-- 6. AUTOMATIC COMMISSIONER MEMBERSHIP
-- ==========================================

create or replace function public.add_league_creator()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    insert into public.league_members (
        league_id,
        user_id,
        role,
        status
    )
    values (
        new.id,
        new.created_by,
        'commissioner',
        'active'
    );

    return new;
end;
$$;

create trigger on_league_created
after insert on public.leagues
for each row execute function public.add_league_creator();


-- ==========================================
-- 7. ENABLE ROW LEVEL SECURITY
-- ==========================================

alter table public.profiles enable row level security;
alter table public.leagues enable row level security;
alter table public.league_members enable row level security;
alter table public.fantasy_teams enable row level security;


-- ==========================================
-- 8. PROFILE POLICIES
-- ==========================================

create policy "Authenticated users can view profiles"
on public.profiles
for select
to authenticated
using (true);

create policy "Users can update their own profile"
on public.profiles
for update
to authenticated
using (id = (select auth.uid()))
with check (id = (select auth.uid()));


-- ==========================================
-- 9. LEAGUE POLICIES
-- ==========================================

create policy "Members can view their leagues"
on public.leagues
for select
to authenticated
using (
    created_by = (select auth.uid())
    or public.is_league_member(id)
);

create policy "Authenticated users can create leagues"
on public.leagues
for insert
to authenticated
with check (created_by = (select auth.uid()));

create policy "Commissioners can update their leagues"
on public.leagues
for update
to authenticated
using (public.is_commissioner(id))
with check (public.is_commissioner(id));

create policy "Commissioners can delete their leagues"
on public.leagues
for delete
to authenticated
using (public.is_commissioner(id));


-- ==========================================
-- 10. LEAGUE MEMBERSHIP POLICIES
-- ==========================================

create policy "Members can view league membership"
on public.league_members
for select
to authenticated
using (
    user_id = (select auth.uid())
    or public.is_league_member(league_id)
);

create policy "Commissioners can add members"
on public.league_members
for insert
to authenticated
with check (public.is_commissioner(league_id));

create policy "Commissioners can update members"
on public.league_members
for update
to authenticated
using (public.is_commissioner(league_id))
with check (public.is_commissioner(league_id));

create policy "Commissioners can remove members"
on public.league_members
for delete
to authenticated
using (public.is_commissioner(league_id));


-- ==========================================
-- 11. FANTASY TEAM POLICIES
-- ==========================================

create policy "League members can view fantasy teams"
on public.fantasy_teams
for select
to authenticated
using (public.is_league_member(league_id));

create policy "Members can create their own fantasy team"
on public.fantasy_teams
for insert
to authenticated
with check (
    owner_id = (select auth.uid())
    and public.is_league_member(league_id)
);

create policy "Owners and commissioners can update teams"
on public.fantasy_teams
for update
to authenticated
using (
    owner_id = (select auth.uid())
    or public.is_commissioner(league_id)
)
with check (
    owner_id = (select auth.uid())
    or public.is_commissioner(league_id)
);

create policy "Owners and commissioners can delete teams"
on public.fantasy_teams
for delete
to authenticated
using (
    owner_id = (select auth.uid())
    or public.is_commissioner(league_id)
);


-- ==========================================
-- 12. PERMISSION FUNCTION ACCESS
-- ==========================================

revoke all on function public.is_league_member(uuid) from public;
revoke all on function public.is_commissioner(uuid) from public;

grant execute on function public.is_league_member(uuid)
to authenticated;

grant execute on function public.is_commissioner(uuid)
to authenticated;

-- End of migration 001
