
-- ============================================================
-- Migration 005: Fantasy Rosters and Transactions
-- ============================================================

BEGIN;

-- ------------------------------------------------------------
-- 0. SUPPORTING CONSTRAINT
-- ------------------------------------------------------------

CREATE UNIQUE INDEX fantasy_teams_id_league_id_key
    ON public.fantasy_teams(id, league_id);


-- ------------------------------------------------------------
-- 1. ROSTER TRANSACTIONS
-- ------------------------------------------------------------

CREATE TABLE public.roster_transactions (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    league_id UUID NOT NULL
        REFERENCES public.leagues(id) ON DELETE CASCADE,

    transaction_type TEXT NOT NULL
        CHECK (
            transaction_type IN (
                'add',
                'drop',
                'trade',
                'waiver',
                'commissioner_adjustment'
            )
        ),

    status TEXT NOT NULL DEFAULT 'pending'
        CHECK (
            status IN (
                'pending',
                'approved',
                'rejected',
                'cancelled',
                'completed'
            )
        ),

    from_team_id UUID,
    to_team_id UUID,

    initiated_by UUID NOT NULL
        REFERENCES public.profiles(id),

    approved_by UUID
        REFERENCES public.profiles(id),

    notes TEXT,

    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    processed_at TIMESTAMPTZ,

    CONSTRAINT roster_transactions_id_league_key
        UNIQUE (id, league_id),

    CONSTRAINT roster_transactions_from_team_league_fkey
        FOREIGN KEY (from_team_id, league_id)
        REFERENCES public.fantasy_teams(id, league_id),

    CONSTRAINT roster_transactions_to_team_league_fkey
        FOREIGN KEY (to_team_id, league_id)
        REFERENCES public.fantasy_teams(id, league_id),

    CONSTRAINT roster_transactions_at_least_one_team
        CHECK (
            from_team_id IS NOT NULL
            OR to_team_id IS NOT NULL
        ),

    CONSTRAINT roster_transactions_different_teams
        CHECK (
            from_team_id IS NULL
            OR to_team_id IS NULL
            OR from_team_id <> to_team_id
        )
);

CREATE INDEX roster_transactions_league_idx
    ON public.roster_transactions(league_id);

CREATE INDEX roster_transactions_from_team_idx
    ON public.roster_transactions(from_team_id);

CREATE INDEX roster_transactions_to_team_idx
    ON public.roster_transactions(to_team_id);

CREATE INDEX roster_transactions_status_idx
    ON public.roster_transactions(league_id, status);


-- ------------------------------------------------------------
-- 2. ROSTER TRANSACTION ITEMS
-- ------------------------------------------------------------

CREATE TABLE public.roster_transaction_items (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    transaction_id UUID NOT NULL,
    league_id UUID NOT NULL,
    fantasy_team_id UUID NOT NULL,

    -- Do not add an inline CHECK here.
    -- The named constraint below handles validation.
    asset_type TEXT NOT NULL,

    driver_id UUID
        REFERENCES public.drivers(id),

    constructor_id UUID
        REFERENCES public.constructors(id),

    action TEXT NOT NULL
        CHECK (action IN ('add', 'remove')),

    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),

    CONSTRAINT roster_transaction_items_asset_type_check
        CHECK (
            (
                asset_type = 'driver'
                AND driver_id IS NOT NULL
                AND constructor_id IS NULL
            )
            OR
            (
                asset_type = 'constructor'
                AND constructor_id IS NOT NULL
                AND driver_id IS NULL
            )
        ),

    CONSTRAINT roster_transaction_items_transaction_fkey
        FOREIGN KEY (transaction_id, league_id)
        REFERENCES public.roster_transactions(id, league_id)
        ON DELETE CASCADE,

    CONSTRAINT roster_transaction_items_team_fkey
        FOREIGN KEY (fantasy_team_id, league_id)
        REFERENCES public.fantasy_teams(id, league_id)
);

CREATE INDEX roster_transaction_items_transaction_idx
    ON public.roster_transaction_items(transaction_id);

CREATE INDEX roster_transaction_items_team_idx
    ON public.roster_transaction_items(fantasy_team_id);

CREATE INDEX roster_transaction_items_driver_idx
    ON public.roster_transaction_items(driver_id)
    WHERE driver_id IS NOT NULL;

CREATE INDEX roster_transaction_items_constructor_idx
    ON public.roster_transaction_items(constructor_id)
    WHERE constructor_id IS NOT NULL;


-- ------------------------------------------------------------
-- 3. FANTASY ROSTER ASSETS
-- ------------------------------------------------------------

CREATE TABLE public.fantasy_roster_assets (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    league_id UUID NOT NULL
        REFERENCES public.leagues(id) ON DELETE CASCADE,

    fantasy_team_id UUID NOT NULL,

    -- Do not add an inline CHECK here.
    -- The named constraint below handles validation.
    asset_type TEXT NOT NULL,

    driver_id UUID
        REFERENCES public.drivers(id),

    constructor_id UUID
        REFERENCES public.constructors(id),

    acquired_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    released_at TIMESTAMPTZ,

    acquired_via_transaction_id UUID,

    CONSTRAINT fantasy_roster_assets_asset_type_check
        CHECK (
            (
                asset_type = 'driver'
                AND driver_id IS NOT NULL
                AND constructor_id IS NULL
            )
            OR
            (
                asset_type = 'constructor'
                AND constructor_id IS NOT NULL
                AND driver_id IS NULL
            )
        ),

    CONSTRAINT fantasy_roster_assets_release_time_check
        CHECK (
            released_at IS NULL
            OR released_at >= acquired_at
        ),

    CONSTRAINT fantasy_roster_assets_team_fkey
        FOREIGN KEY (fantasy_team_id, league_id)
        REFERENCES public.fantasy_teams(id, league_id),

    CONSTRAINT fantasy_roster_assets_transaction_fkey
        FOREIGN KEY (acquired_via_transaction_id, league_id)
        REFERENCES public.roster_transactions(id, league_id)
);

CREATE UNIQUE INDEX fantasy_roster_assets_active_driver_key
    ON public.fantasy_roster_assets(league_id, driver_id)
    WHERE driver_id IS NOT NULL
      AND released_at IS NULL;

CREATE UNIQUE INDEX fantasy_roster_assets_active_constructor_key
    ON public.fantasy_roster_assets(league_id, constructor_id)
    WHERE constructor_id IS NOT NULL
      AND released_at IS NULL;

CREATE INDEX fantasy_roster_assets_league_idx
    ON public.fantasy_roster_assets(league_id);

CREATE INDEX fantasy_roster_assets_team_idx
    ON public.fantasy_roster_assets(fantasy_team_id);

CREATE INDEX fantasy_roster_assets_driver_idx
    ON public.fantasy_roster_assets(driver_id)
    WHERE driver_id IS NOT NULL;

CREATE INDEX fantasy_roster_assets_constructor_idx
    ON public.fantasy_roster_assets(constructor_id)
    WHERE constructor_id IS NOT NULL;


-- ============================================================
-- 4. ROW LEVEL SECURITY
-- ============================================================

ALTER TABLE public.roster_transactions
    ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.roster_transaction_items
    ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.fantasy_roster_assets
    ENABLE ROW LEVEL SECURITY;


-- ------------------------------------------------------------
-- ROSTER TRANSACTIONS
-- ------------------------------------------------------------

CREATE POLICY "League members can view roster transactions"
ON public.roster_transactions
FOR SELECT
TO authenticated
USING (
    public.is_league_member(league_id)
);

CREATE POLICY "League members can create roster transactions"
ON public.roster_transactions
FOR INSERT
TO authenticated
WITH CHECK (
    public.is_league_member(league_id)
    AND initiated_by = auth.uid()
    AND status = 'pending'
);

CREATE POLICY "Commissioners can update roster transactions"
ON public.roster_transactions
FOR UPDATE
TO authenticated
USING (
    public.is_commissioner(league_id)
)
WITH CHECK (
    public.is_commissioner(league_id)
);

CREATE POLICY "Commissioners can delete roster transactions"
ON public.roster_transactions
FOR DELETE
TO authenticated
USING (
    public.is_commissioner(league_id)
);


-- ------------------------------------------------------------
-- ROSTER TRANSACTION ITEMS
-- ------------------------------------------------------------

CREATE POLICY "League members can view transaction items"
ON public.roster_transaction_items
FOR SELECT
TO authenticated
USING (
    public.is_league_member(league_id)
);

CREATE POLICY "Initiators can add transaction items"
ON public.roster_transaction_items
FOR INSERT
TO authenticated
WITH CHECK (
    EXISTS (
        SELECT 1
        FROM public.roster_transactions rt
        WHERE rt.id = roster_transaction_items.transaction_id
          AND rt.league_id = roster_transaction_items.league_id
          AND rt.initiated_by = auth.uid()
          AND rt.status = 'pending'
          AND (
              rt.from_team_id = roster_transaction_items.fantasy_team_id
              OR rt.to_team_id = roster_transaction_items.fantasy_team_id
          )
          AND public.is_league_member(rt.league_id)
    )
);


-- ------------------------------------------------------------
-- FANTASY ROSTER ASSETS
-- ------------------------------------------------------------

CREATE POLICY "League members can view fantasy roster assets"
ON public.fantasy_roster_assets
FOR SELECT
TO authenticated
USING (
    public.is_league_member(league_id)
);

CREATE POLICY "Commissioners can manage fantasy roster assets"
ON public.fantasy_roster_assets
FOR ALL
TO authenticated
USING (
    public.is_commissioner(league_id)
)
WITH CHECK (
    public.is_commissioner(league_id)
);


-- ============================================================
-- 5. TABLE PRIVILEGES
-- ============================================================

GRANT SELECT, INSERT, UPDATE, DELETE
ON public.roster_transactions
TO authenticated;

GRANT SELECT, INSERT
ON public.roster_transaction_items
TO authenticated;

GRANT SELECT, INSERT, UPDATE, DELETE
ON public.fantasy_roster_assets
TO authenticated;

COMMIT;

-- ============================================================
-- END MIGRATION 005
-- ============================================================
