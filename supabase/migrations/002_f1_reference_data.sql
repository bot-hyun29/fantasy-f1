
-- Fantasy F1
-- Migration 002: F1 reference data

-- ==========================================
-- 1. SEASONS
-- ==========================================

create table public.seasons (
    year integer primary key,
    name text not null,
    status text not null default 'upcoming'
        check (status in ('upcoming', 'active', 'completed')),
    created_at timestamptz not null default now()
);


-- ==========================================
-- 2. DRIVERS
-- ==========================================

create table public.drivers (
    id uuid primary key default gen_random_uuid(),
    provider_id text unique,
    first_name text not null,
    last_name text not null,
    full_name text not null,
    abbreviation text,
    nationality text,
    permanent_number integer,
    is_active boolean not null default true,
    created_at timestamptz not null default now()
);


-- ==========================================
-- 3. CONSTRUCTORS
-- ==========================================

create table public.constructors (
    id uuid primary key default gen_random_uuid(),
    provider_id text unique,
    name text not null,
    nationality text,
    team_color text,
    is_active boolean not null default true,
    created_at timestamptz not null default now()
);


-- ==========================================
-- 4. CIRCUITS
-- ==========================================

create table public.circuits (
    id uuid primary key default gen_random_uuid(),
    provider_id text unique,
    name text not null,
    location text,
    country text,
    latitude numeric(9, 6),
    longitude numeric(9, 6),
    length_km numeric(7, 3),
    created_at timestamptz not null default now()
);


-- ==========================================
-- 5. EVENTS
-- ==========================================

create table public.events (
    id uuid primary key default gen_random_uuid(),
    season_year integer not null references public.seasons(year),
    circuit_id uuid references public.circuits(id),
    provider_id text unique,
    round_number integer not null,
    name text not null,
    official_name text,
    country text,
    start_date date,
    end_date date,
    status text not null default 'scheduled'
        check (status in ('scheduled', 'completed', 'cancelled')),
    created_at timestamptz not null default now(),

    unique (season_year, round_number)
);


-- ==========================================
-- 6. EVENT SESSIONS
-- ==========================================

create table public.event_sessions (
    id uuid primary key default gen_random_uuid(),
    event_id uuid not null references public.events(id) on delete cascade,
    provider_id text unique,
    session_type text not null
        check (session_type in (
            'practice_1',
            'practice_2',
            'practice_3',
            'sprint_qualifying',
            'sprint',
            'qualifying',
            'race'
        )),
    scheduled_at timestamptz,
    status text not null default 'scheduled'
        check (status in ('scheduled', 'completed', 'cancelled')),
    created_at timestamptz not null default now(),

    unique (event_id, session_type)
);


-- ==========================================
-- 7. INDEXES
-- ==========================================

create index events_season_idx
on public.events(season_year);

create index events_circuit_idx
on public.events(circuit_id);

create index sessions_event_idx
on public.event_sessions(event_id);


-- ==========================================
-- 8. ROW LEVEL SECURITY
-- ==========================================

alter table public.seasons enable row level security;
alter table public.drivers enable row level security;
alter table public.constructors enable row level security;
alter table public.circuits enable row level security;
alter table public.events enable row level security;
alter table public.event_sessions enable row level security;


-- ==========================================
-- 9. PUBLIC READ ACCESS
-- ==========================================

create policy "Anyone can view seasons"
on public.seasons
for select
to anon, authenticated
using (true);

create policy "Anyone can view drivers"
on public.drivers
for select
to anon, authenticated
using (true);

create policy "Anyone can view constructors"
on public.constructors
for select
to anon, authenticated
using (true);

create policy "Anyone can view circuits"
on public.circuits
for select
to anon, authenticated
using (true);

create policy "Anyone can view events"
on public.events
for select
to anon, authenticated
using (true);

create policy "Anyone can view event sessions"
on public.event_sessions
for select
to anon, authenticated
using (true);


-- ==========================================
-- 10. TABLE PERMISSIONS
-- ==========================================

grant select on
    public.seasons,
    public.drivers,
    public.constructors,
    public.circuits,
    public.events,
    public.event_sessions
to anon, authenticated;

-- Writes will be handled through trusted server-side
-- ingestion, not directly by ordinary users.

-- End of migration 002
