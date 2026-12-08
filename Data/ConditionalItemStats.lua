-- Forever-specific conditional combat stats for general-use Best in Slot scoring.
-- This file is independent of /lf collect so a client refresh cannot reintroduce
-- target-only values into the ordinary ranking.
-- Checked 2026-12-08 against the Forever item tooltips and the completed client
-- collection for build 1.60.1.71309. Sources: wowhead.com/forever/item=13209,
-- /13017, /18420, /19812, /23206, and /23207.
local _, LJ = ...
LJ.Data.GeneralScoringItemRules = {
    -- Purely target-specific combat value; these items have no general combat stats.
    [13209] = { exclude = true }, -- Seal of the Dawn: +78 Attack Power vs Undead.
    [19812] = { exclude = true }, -- Rune of the Dawn: spell damage vs Undead only.
    [23206] = { exclude = true }, -- Mark of the Champion: +150 Attack Power vs Undead and Demons.
    [23207] = { exclude = true }, -- Mark of the Champion: spell damage vs Undead and Demons only.

    -- Keep the item's unconditional stats, but remove the target-only stat that
    -- the Forever client collection folds into its ordinary AttackPower value.
    [18420] = { subtract = { AttackPower = 30 } }, -- Bonecrusher: +30 Attack Power vs Undead only.
}
