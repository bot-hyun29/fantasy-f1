
-- ============================================================
-- Migration 004: Fantasy League Configuration
-- ============================================================
-- Creates league-specific configuration tables.
-- Does NOT modify official F1 reference data or results.
-- ============================================================

BEGIN;

-- ------------------------------------------------------------
-- 1. DRAFTS
-- One draft configuration per league.
-- ------------------------------------------------------------

CREATE TABLE public.drafts (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    league_id UUID NOT NULL UNIQUE
        REFERENCES public.leagues(id) ON DELETE CASCADE,

    status TEXT NOT NULL DEFAULT 'pending'
        CHECK (status IN ('pending', 'in_progress', 'completed', 'cancelled')),

    scheduled_at TIMESTAMPTZ,
    started_at TIMESTAMPTZ,
    completed_at TIMESTAMPTZ,

    rounds INTEGER NOT NULL DEFAULT 1
        CHECK (rounds > 0),

    pick_timer_seconds INTEGER
        CHECK (pick_timer_seconds IS NULL OR pick_timer_seconds > 0),

    -- Ordered list of profile UUIDs.
    -- Actual draft picks will be stored separately in a future migration.
    draft_order JSONB NOT NULL DEFAULT '[]'::jsonb
        CHECK (jsonb_typeof(draft_order) = 'array'),

    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX drafts_league_idx
    ON public.drafts(league_id);


-- ------------------------------------------------------------
-- 2. ROSTER SLOTS
-- Defines the number of driver and constructor slots.
-- A quantity of zero means that slot type is not required.
-- ------------------------------------------------------------

CREATE TABLE public.roster_slots (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    league_id UUID NOT NULL
        REFERENCES public.leagues(id) ON DELETE CASCADE,

    slot_type TEXT NOT NULL
        CHECK (slot_type IN ('driver', 'constructor')),

    quantity INTEGER NOT NULL DEFAULT 0
        CHECK (quantity >= 0),

    is_required BOOLEAN NOT NULL DEFAULT true,

    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),

    CONSTRAINT roster_slots_league_slot_type_key
        UNIQUE (league_id, slot_type)
);

CREATE INDEX roster_slots_league_idx
    ON public.roster_slots(league_id);


-- ------------------------------------------------------------
-- 3. SCORING RULE TIERS
-- Stores configurable scoring values.
-- This table stores rules only; it does not calculate scores.
-- position = 0 can represent a general, non-position-specific rule.
-- ------------------------------------------------------------

CREATE TABLE public.scoring_rule_tiers (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    league_id UUID NOT NULL
        REFERENCES public.leagues(id) ON DELETE CASCADE,

    rule_key TEXT NOT NULL
        CHECK (length(trim(rule_key)) > 0),

    position INTEGER NOT NULL DEFAULT 0
        CHECK (position >= 0),

    points NUMERIC(10, 2) NOT NULL DEFAULT 0,

    description TEXT,

    is_enabled BOOLEAN NOT NULL DEFAULT true,

    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),

    CONSTRAINT scoring_rule_tiers_unique_key
        UNIQUE (league_id, rule_key, position)
);

CREATE INDEX scoring_rule_tiers_league_idx
    ON public.scoring_rule_tiers(league_id);


-- ------------------------------------------------------------
-- 4. LEAGUE ASSET RATINGS
-- League-specific valuations for drivers and constructors.
-- Exactly one of driver_id or constructor_id must be populated.
-- ------------------------------------------------------------

CREATE TABLE public.league_asset_ratings (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    league_id UUID NOT NULL
        REFERENCES public.leagues(id) ON DELETE CASCADE,

    driver_id UUID
        REFERENCES public.drivers(id) ON DELETE CASCADE,

    constructor_id UUID
        REFERENCES public.constructors(id) ON DELETE CASCADE,

    rating NUMERIC(10, 2) NOT NULL DEFAULT 0
        CHECK (rating >= 0),

    is_available BOOLEAN NOT NULL DEFAULT true,

    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),

    CONSTRAINT league_asset_ratings_exactly_one_asset
        CHECK (
            (driver_id IS NOT NULL AND constructor_id IS NULL)
            OR
            (driver_id IS NULL AND constructor_id IS NOT NULL)
        )
);

-- Prevent duplicate driver ratings within a league.
CREATE UNIQUE INDEX league_asset_ratings_driver_key
    ON public.league_asset_ratings(league_id, driver_id)
    WHERE driver_id IS NOT NULL;

-- Prevent duplicate constructor ratings within a league.
CREATE UNIQUE INDEX league_asset_ratings_constructor_key
    ON public.league_asset_ratings(league_id, constructor_id)
    WHERE constructor_id IS NOT NULL;

CREATE INDEX league_asset_ratings_league_idx
    ON public.league_asset_ratings(league_id);


-- ------------------------------------------------------------
-- 5. LEAGUE INVITES
-- Stores invitation metadata.
-- Store only a hash of an invitation token, never the raw token.
-- ------------------------------------------------------------

CREATE TABLE public.league_invites (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    league_id UUID NOT NULL
        REFERENCES public.leagues(id) ON DELETE CASCADE,

    email TEXT,

    invite_code_hash TEXT NOT NULL UNIQUE,

    role TEXT NOT NULL DEFAULT 'manager'
        CHECK (role = 'manager'),

    status TEXT NOT NULL DEFAULT 'pending'
        CHECK (status IN ('pending', 'accepted', 'revoked', 'expired')),

    expires_at TIMESTAMPTZ,

    created_by UUID NOT NULL DEFAULT auth.uid()
        REFERENCES public.profiles(id),

    accepted_by UUID
        REFERENCES public.profiles(id),

    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX league_invites_league_idx
    ON public.league_invites(league_id);

CREATE INDEX league_invites_email_idx
    ON public.league_invites(email);


-- ------------------------------------------------------------
-- 6. LEAGUE EVENTS
-- Controls which official F1 events count in a league.
-- Does not modify the official events table.
-- ------------------------------------------------------------

CREATE TABLE public.league_events (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    league_id UUID NOT NULL
        REFERENCES public.leagues(id) ON DELETE CASCADE,

    event_id UUID NOT NULL
        REFERENCES public.events(id) ON DELETE CASCADE,

    is_included BOOLEAN NOT NULL DEFAULT true,

    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),

    CONSTRAINT league_events_league_event_key
        UNIQUE (league_id, event_id)
);

CREATE INDEX league_events_league_idx
    ON public.league_events(league_id);

CREATE INDEX league_events_event_idx
    ON public.league_events(event_id);


-- ============================================================
-- ROW LEVEL SECURITY
-- ============================================================

ALTER TABLE public.drafts ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.roster_slots ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.scoring_rule_tiers ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.league_asset_ratings ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.league_invites ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.league_events ENABLE ROW LEVEL SECURITY;


-- ------------------------------------------------------------
-- DRAFTS
-- Members can read; commissioners can manage.
-- ------------------------------------------------------------

CREATE POLICY "League members can view drafts"
ON public.drafts
FOR SELECT
TO authenticated
USING (public.is_league_member(league_id));

CREATE POLICY "Commissioners can manage drafts"
ON public.drafts
FOR ALL
TO authenticated
USING (public.is_commissioner(league_id))
WITH CHECK (public.is_commissioner(league_id));


-- ------------------------------------------------------------
-- ROSTER SLOTS
-- ------------------------------------------------------------

CREATE POLICY "League members can view roster slots"
ON public.roster_slots
FOR SELECT
TO authenticated
USING (public.is_league_member(league_id));

CREATE POLICY "Commissioners can manage roster slots"
ON public.roster_slots
FOR ALL
TO authenticated
USING (public.is_commissioner(league_id))
WITH CHECK (public.is_commissioner(league_id));


-- ------------------------------------------------------------
-- SCORING RULE TIERS
-- ------------------------------------------------------------

CREATE POLICY "League members can view scoring rules"
ON public.scoring_rule_tiers
FOR SELECT
TO authenticated
USING (public.is_league_member(league_id));

CREATE POLICY "Commissioners can manage scoring rules"
ON public.scoring_rule_tiers
FOR ALL
TO authenticated
USING (public.is_commissioner(league_id))
WITH CHECK (public.is_commissioner(league_id));


-- ------------------------------------------------------------
-- LEAGUE ASSET RATINGS
-- ------------------------------------------------------------

CREATE POLICY "League members can view asset ratings"
ON public.league_asset_ratings
FOR SELECT
TO authenticated
USING (public.is_league_member(league_id));

CREATE POLICY "Commissioners can manage asset ratings"
ON public.league_asset_ratings
FOR ALL
TO authenticated
USING (public.is_commissioner(league_id))
WITH CHECK (public.is_commissioner(league_id));


-- ------------------------------------------------------------
-- LEAGUE INVITES
-- Commissioners only. Members cannot read invitation hashes.
-- ------------------------------------------------------------

CREATE POLICY "Commissioners can view invites"
ON public.league_invites
FOR SELECT
TO authenticated
USING (public.is_commissioner(league_id));

CREATE POLICY "Commissioners can create invites"
ON public.league_invites
FOR INSERT
TO authenticated
WITH CHECK (
    public.is_commissioner(league_id)
    AND created_by = auth.uid()
);

CREATE POLICY "Commissioners can update invites"
ON public.league_invites
FOR UPDATE
TO authenticated
USING (public.is_commissioner(league_id))
WITH CHECK (public.is_commissioner(league_id));

CREATE POLICY "Commissioners can delete invites"
ON public.league_invites
FOR DELETE
TO authenticated
USING (public.is_commissioner(league_id));


-- ------------------------------------------------------------
-- LEAGUE EVENTS
-- ------------------------------------------------------------

CREATE POLICY "League members can view league events"
ON public.league_events
FOR SELECT
TO authenticated
USING (public.is_league_member(league_id));

CREATE POLICY "Commissioners can manage league events"
ON public.league_events
FOR ALL
TO authenticated
USING (public.is_commissioner(league_id))
WITH CHECK (public.is_commissioner(league_id));


-- ============================================================
-- TABLE PRIVILEGES
-- RLS still determines which rows users can access.
-- ============================================================

GRANT SELECT, INSERT, UPDATE, DELETE
ON public.drafts,
   public.roster_slots,
   public.scoring_rule_tiers,
   public.league_asset_ratings,
   public.league_invites,
   public.league_events
TO authenticated;

COMMIT;

-- ============================================================
-- END MIGRATION 004
-- ============================================================
