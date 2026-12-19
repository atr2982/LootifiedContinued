-- Forever creature display IDs. The IDs are model IDs, not NPC IDs.
-- Reviewed against AtlasLootClassic's Forever data at commit
-- 4046c925050fb15d8d3ec3a4b9adc902f0e739ad. Impaan and Gortek were
-- cross-checked with the Forever NPC renders on wowhelm.com.
-- Match by NPC ID so encounter order and translated names cannot mix models.
local _, LJ = ...
local displays = {
    -- Blackmaw Hold
    [247195] = 140708, [247206] = 130432, [247209] = 130440,
    [247198] = 130427, [247234] = 130447, [247207] = 130436,
    [247231] = 131644, [269104] = 12235, [269111] = 145808,
    -- Shaper's Terrace
    [253201] = 142989, [261811] = 143039, [261812] = 144514,
    [261813] = 144511, [262127] = 144515, [253218] = 143040,
    [261974] = 143035, [262081] = 143063, [272561] = 147098,
    [262297] = 143122, [261993] = 143129, [261809] = 143832,
    -- Hyjal Summit
    [249790] = 136071, [250076] = 137771, [250081] = 136165,
    [250080] = 136166, [261790] = 142976, [257638] = 140306,
    [250070] = 140148, [250075] = 138177, [250077] = 136184,
    [249787] = 136065, [253861] = 138023, [250074] = 136167,
    [250082] = 136168, [250084] = 136171, [250083] = 136169,
    [250085] = 136170, [250078] = 137726, [250079] = 139660,
    -- Barrow Deeps and Onyxia's Lair
    [259867] = 141938, [259904] = 145087, [259902] = 144154,
    [259866] = 144287, [259907] = 144670, [259911] = 142070,
    [259905] = 105317, [259906] = 2834, [259912] = 142071,
    [259913] = 144614, [10184] = 8570,
}
for _, inst in ipairs(LJ.Data.Instances) do
    if inst.era == "forever" then
        for _, boss in ipairs(inst.bosses or {}) do
            local display = boss.npc and displays[boss.npc]
            if not display then
                for _, npc in ipairs(boss.npcIDs or {}) do
                    if displays[npc] then display = displays[npc] break end
                end
            end
            if display then boss.display = display end
        end
    end
end
