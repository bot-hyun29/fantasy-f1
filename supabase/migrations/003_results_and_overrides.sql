
-- Fantasy F1
-- Migration 003: Results, corrections, and league overrides

-- ==========================================
-- 1. DRIVER EVENT ENTRIES
-- ==========================================

create table public.driver_event_entries (
    id uuid primary key default gen_random_uuid(),
    event_id uuid not null references public.events(id) on delete cascade,
    driver_id uuid not null references public.drivers(id),
    constructor_id uuid not null references public.constructors(id),
    car_number integer,
    entry_status text not null default 'entered'
        check (entry_status in ('entered', 'withdrawn')),
    created_at timestamptz not null default now(),

    unique (event_id, driver_id)
);

create index driver_entries_constructor_idx
on public.driver_event_entries(constructor_id);


-- ==========================================
-- 2. OFFICIAL SESSION RESULTS
-- ==========================================

create table public.session_results (
    id uuid primary key default gen_random_uuid(),
    session_id uuid not null references public.event_sessions(id) on delete cascade,
    entry_id uuid not null references public.driver_event_entries(id),

    position integer,
    classified_position integer,
    grid_position integer,
    points numeric(7, 2) not null default 0,
    laps_completed integer,
    status_text text,
    is_classified boolean not null default false,
    fastest_lap boolean not null default false,
    time_ms bigint,
    gap_ms bigint,

    provider_id text unique,
    source_updated_at timestamptz,
    created_at timestamptz not null default now(),

    unique (session_id, entry_id),

    check (position is null or position > 0),
    check (classified_position is null or classified_position > 0),
    check (grid_position is null or grid_position > 0),
    check (laps_completed is null or laps_completed >= 0),
    check (time_ms is null or time_ms >= 0),
    check (gap_ms is null or gap_ms >= 0)
);

create index session_results_session_idx
on public.session_results(session_id);

create index session_results_entry_idx
on public.session_results(entry_id);


-- ==========================================
-- 3. OFFICIAL RESULT CORRECTION HISTORY
-- ==========================================

create table public.result_corrections (
    id uuid primary key default gen_random_uuid(),
    session_result_id uuid not null
        references public.session_results(id),
    previous_values jsonb not null,
    corrected_values jsonb not null,
    reason text not null,
    corrected_by uuid references public.profiles(id),
    created_at timestamptz not null default now()
);

create index result_corrections_result_idx
on public.result_corrections(session_result_id);


-- ==========================================
-- 4. LEAGUE-SPECIFIC RESULT OVERRIDES
-- ==========================================

create table public.league_result_overrides (
    id uuid primary key default gen_random_uuid(),
    league_id uuid not null
        references public.leagues(id) on delete cascade,
    session_result_id uuid not null
        references public.session_results(id) on delete cascade,

    field_name text not null
        check (field_name in (
            'position',
            'classified_position',
            'grid_position',
            'points',
            'laps_completed',
            'status_text',
            'is_classified',
            'fastest_lap',
            'time_ms',
            'gap_ms'
        )),

    override_value jsonb not null,
    reason text not null,
    created_by uuid not null references public.profiles(id),
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now(),

    unique (league_id, session_result_id, field_name)
);

create index league_overrides_league_idx
on public.league_result_overrides(league_id);

create index league_overrides_result_idx
on public.league_result_overrides(session_result_id);


-- ==========================================
-- 5. ENABLE ROW LEVEL SECURITY
-- ==========================================

alter table public.driver_event_entries enable row level security;
alter table public.session_results enable row level security;
alter table public.result_corrections enable row level security;
alter table public.league_result_overrides enable row level security;


-- ==========================================
-- 6. PUBLIC READ ACCESS TO OFFICIAL DATA
-- ==========================================

create policy "Anyone can view driver event entries"
on public.driver_event_entries
for select
to anon, authenticated
using (true);

create policy "Anyone can view session results"
on public.session_results
for select
to anon, authenticated
using (true);

grant select on
    public.driver_event_entries,
    public.session_results
to anon, authenticated;


-- ==========================================
-- 7. LEAGUE OVERRIDE POLICIES
-- ==========================================

create policy "League members can view result overrides"
on public.league_result_overrides
for select
to authenticated
using (
    public.is_league_member(league_id)
);

create policy "Commissioners can create result overrides"
on public.league_result_overrides
for insert
to authenticated
with check (
    public.is_commissioner(league_id)
    and created_by = (select auth.uid())
);

create policy "Commissioners can update result overrides"
on public.league_result_overrides
for update
to authenticated
using (
    public.is_commissioner(league_id)
)
with check (
    public.is_commissioner(league_id)
);

create policy "Commissioners can delete result overrides"
on public.league_result_overrides
for delete
to authenticated
using (
    public.is_commissioner(league_id)
);

grant select, insert, update, delete
on public.league_result_overrides
to authenticated;


-- ==========================================
-- 8. INTERNAL CORRECTION HISTORY
-- ==========================================

-- No public or authenticated-user policies are created
-- for result_corrections.
-- This table is reserved for trusted server-side operations.

-- End of migration 003
