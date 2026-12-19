-- Forever raid quests, reviewed 2026-12-19. Sources and open questions are
-- recorded in RAID_DATA_SOURCES.md. Load after the collected/curated layers.
local _, LJ = ...
local quests, lists = LJ.Data.Quests, LJ.Data.InstanceQuests

local function add(list, id)
    for _, value in ipairs(list) do if value == id then return end end
    list[#list + 1] = id
end
-- Generated records often share their arrays. Copy before extending one quest.
local function copy(list)
    local result = {}
    for i, value in ipairs(list or {}) do result[i] = value end
    return result
end
local function put(id, fields)
    local q = quests[id] or {}
    quests[id] = q
    for key, value in pairs(fields) do q[key] = value end
    return q
end
local function link(a, b)
    local first, second = quests[a], quests[b]
    first.next = copy(first.next)
    second.pre = copy(second.pre)
    add(first.next, b)
    add(second.pre, a)
end
local function jereman(location)
    return { kind = "npc", id = 278025, name = "Jereman", zone = "inside Hyjal Summit — " .. location, inside = true }
end
local hyjal = {
    { 93314, "The Gods of the Summit", "Explore the Verdant Labyrinth, the Undergrove and the Southern Peaks in Hyjal Summit." },
    { 99600, "The Darkness Below", "Explore the Rootspire beneath Hyjal Summit." },
    { 99602, "The Wild King Must Die", "Defeat the Wild King in Hyjal Summit." },
}
lists.HYJAL = {}
for _, row in ipairs(hyjal) do
    put(row[1], { name = row[2], obj = row[3], level = 60, min = 60, side = "BOTH",
        src = "forever", inst = { "HYJAL" }, instanceRow = true })
    add(lists.HYJAL, row[1])
end
local afterBandalar = jereman("after defeating Bandalar")
local councilStairs = jereman("at the bottom of the winding stairs to Council of Thorns")
local byNythus = jereman("beside Nythus the Dreambound")
quests[93314].start, quests[93314].finish = afterBandalar, councilStairs
quests[99600].start, quests[99600].finish = councilStairs, byNythus
quests[99602].start, quests[99602].finish = byNythus, byNythus
link(93314, 99600)
link(99600, 99602)
quests[99602].reward = { 294110 }
quests[93314].rep = { { "Guardians of Hyjal", 200 }, { "Cenarion Circle", 200 } }
quests[99600].rep = { { "Guardians of Hyjal", 200 } }
quests[99602].rep = { { "Guardians of Hyjal", 200 } }
LJ.Data.Items[294110] = LJ.Data.Items[294110] or "Big Bauble Bag|Bag|N"

local thera = { kind = "npc", id = 268606, name = "Thera Duskwhisper", zone = "Winterspring", map = 1452, x = 52.9, y = 40.4 }
put(96265, { name = "Secret of the Barrow Deeps", level = 60, min = 60, side = "BOTH", src = "forever",
    inst = { "BARROW" }, instanceRow = true, obj = "Bring the Corrupted Gemstone to Thera Duskwhisper in Winterspring.",
    start = { kind = "item", id = 277154, name = "Corrupted Gemstone",
        text = "Combine the five boss shards in Barrow Deeps to start this quest." }, finish = thera })
put(96266, { name = "Secret of the Barrow Deeps", level = 60, min = 60, side = "BOTH", src = "forever",
    inst = { "BARROW" }, instanceRow = true, obj = "Bring 2 Arcanite Bars, a Greater Eternal Essence and an Intricate Filigree to Thera Duskwhisper.",
    start = thera, finish = thera, reward = { 277136 },
    items = { { id = 12360, count = 2 }, { id = 16203, count = 1 }, { id = 277153, count = 1 } } })
link(96265, 96266)
put(97267, { name = "Unsullied Owl Statuette", level = 60, min = 60, side = "BOTH", src = "forever",
    inst = { "BARROW" }, instanceRow = true, obj = "Bring the Unsullied Owl Statuette to Thera Duskwhisper.",
    start = { kind = "item", id = 275985, name = "Unsullied Owl Statuette",
        text = "Found on enemies inside Barrow Deeps." }, finish = thera })
lists.BARROW = { 96265, 96266, 97267 }

-- Show the raid destination for both faction chains, including the start.
-- Preserve their dungeon associations and existing prerequisite links.
local function associate(id, key)
    local q = quests[id]
    if not q then return end
    q.inst = copy(q.inst)
    add(q.inst, key)
    add(lists[key], id)
end
for _, id in ipairs({ 4182, 98325, 4903, 6502, 6602 }) do associate(id, "ONY") end
-- Dragonkin Menace starts the Alliance chain; Blood and Thunder starts Horde.
for _, id in ipairs({ 4182, 98325 }) do
    if quests[id] then quests[id].attunement, quests[id].instanceRow = "ONY_START", true end
end
for _, id in ipairs({ 6502, 6602 }) do
    if quests[id] then quests[id].attunement, quests[id].instanceRow = "ONY_FINAL", true end
end

-- Token quests are also shown at the dungeons where their objectives are found.
local loren = { kind = "npc", id = 268044, name = "Loren Ravenlock", zone = "Mount Hyjal", map = 2482, x = 68.6, y = 47.8 }
local tokens = {
    { { 98969, 98974, 98970 }, name = "The Eyes of the Spire", places = { "UBRS", "ONY" },
      token = { 279033, 279032, 279031 }, tokenName = "Helm", slot = "INVTYPE_HEAD", objectives = { 285808, 285868 },
      obj = "Collect the Eye of Blackhand and Eye of Drakkisath in Upper Blackrock Spire." },
    { { 98981, 98979, 99004 }, name = "The Weight of the World", places = { "STRATLIVE", "STRATUD", "HYJAL" },
      token = { 279030, 279029, 279028 }, tokenName = "Pauldrons", slot = "INVTYPE_SHOULDER", objectives = { 285872, 285873 },
      obj = "Collect the Mantle of the Grand Crusader and Shattered Pauldron of Rivendare in Stratholme." },
    { { 99019, 99025, 99020 }, name = "Heart of Flesh, Heart of Stone", places = { "SHAPER", "HYJAL" },
      token = { 279026, 279025, 279024 }, tokenName = "Chestguard", slot = "CHEST", objectives = { 285951, 285952 },
      obj = "Collect the Direhorn Matriarch's Heart and Stone Heart of the Watcher in Shaper's Terrace." },
    { { 99036, 99039, 99042 }, name = "The Path of Frost", places = { "SCHOLO", "HYJAL" },
      token = { 279042, 279041, 279040 }, tokenName = "Boots", slot = "INVTYPE_FEET", objectives = { 285960, 285962 },
      obj = "Collect an Everfrost Sample and Gandling's Signet Ring in Scholomance." },
}
local objectiveNames = {
    [285808] = "Eye of Blackhand", [285868] = "Eye of Drakkisath",
    [285872] = "Mantle of the Grand Crusader", [285873] = "Shattered Pauldron of Rivendare",
    [285951] = "Direhorn Matriarch's Heart", [285952] = "Stone Heart of the Watcher",
    [285960] = "Everfrost Sample", [285962] = "Gandling's Signet Ring",
}
for id, name in pairs(objectiveNames) do
    LJ.Data.Items[id] = LJ.Data.Items[id] or (name .. "|Quest Item|NQ")
end
-- The token itself comes from the raid; show it there as a source as well.
-- Each ID is a class-specific quest. Only known IDs are registered here.
local classes = { { "WARRIOR", "SHAMAN", "WARLOCK" }, { "PALADIN", "PRIEST", "ROGUE" }, { "HUNTER", "MAGE", "DRUID" } }
for _, row in ipairs(tokens) do
    for _, group in ipairs(row) do
        for i, id in ipairs(group) do
            local q = put(id, { name = row.name, obj = row.obj, level = 60, min = 60, side = "BOTH",
                src = "forever", start = loren, finish = loren, inst = row.places, classes = classes[i] })
            local tokenID = row.token[i]
            local tokenName = "Corrupted " .. row.tokenName .. " of the " .. ({ "Harbinger", "Sentinel", "Warden" })[i]
            LJ.Data.Items[tokenID] = LJ.Data.Items[tokenID] or (tokenName .. "|Quest Item|N")
            q.items = { { id = tokenID, count = 1 } }
            -- The class group can choose any of its Tier 1 pieces for this slot.
            -- Use the verified ItemSet membership and item-table equip locations.
            local allowed, choices = {}, {}
            for _, class in ipairs(classes[i]) do allowed[class] = true end
            local meta = LJ.Data.TierSetItemMeta.items
            for _, set in ipairs(LJ.Data.TierSets.sets) do
                if set.tier == 1 and set.id >= 2098 and set.id <= 2115 and allowed[set.class] then
                    for _, itemID in ipairs(set.items) do
                        local item = meta[itemID]
                        if item and (item.equipLoc == row.slot or
                            (row.slot == "CHEST" and (item.equipLoc == "INVTYPE_CHEST" or item.equipLoc == "INVTYPE_ROBE"))) then
                            add(choices, itemID)
                        end
                    end
                end
            end
            if #choices > 0 then q.choice = choices end
            for _, objective in ipairs(row.objectives) do
                q.items[#q.items + 1] = { id = objective, count = 1, questDrop = true }
            end
            for _, key in ipairs(row.places) do
                lists[key] = lists[key] or {}
                add(lists[key], id)
            end
        end
    end
end
