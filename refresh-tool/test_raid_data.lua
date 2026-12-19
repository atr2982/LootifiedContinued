-- Run from the addon root with Lua 5.1+ or Fengari.
local addon = { Data = {} }
local function loadAddon(path)
    assert(loadfile(path))("LootifiedContinued", addon)
end
loadAddon("Data/Items.lua")
loadAddon("Data/Instances.lua")
loadAddon("Data/ForeverBossDisplays.lua")
loadAddon("Data/Quests.lua")
loadAddon("Data/TierSets.lua")
loadAddon("Data/TierSetItemMeta.lua")
-- This quest is supplied by the collected layer in the game.
addon.Data.Quests[98325] = { name = "Blood and Thunder" }
loadAddon("Data/ForeverRaidData.lua")
loadAddon("Data/ForeverTierNames.lua")
loadAddon("Data/ForeverRaidQuests.lua")
local expected = { HYJAL = 13, BARROW = 9, ONY = 1 }
local modelInstances = { HYJAL = true, BARROW = true, ONY = true, BLACKMAW = true, SHAPER = true }
for _, raid in ipairs(addon.Data.Instances) do
    if modelInstances[raid.key] then
        local seen = {}
        for _, boss in ipairs(raid.bosses) do
            assert(boss.display, raid.key .. ": missing model for " .. boss.name)
            assert(not seen[boss.display], raid.key .. ": repeated model for " .. boss.name)
            seen[boss.display] = true
        end
    end
    if expected[raid.key] then
        assert(#raid.bosses == expected[raid.key], raid.key .. " boss count")
        for _, boss in ipairs(raid.bosses) do
            assert(#boss.loot > 0, raid.key .. ": " .. boss.name .. " has no loot")
            local seen = {}
            for _, id in ipairs(boss.loot) do
                assert(not seen[id], "Duplicate loot " .. id)
                assert(addon.Data.Items[id], "Missing item " .. id)
                seen[id] = true
            end
        end
        local seen = {}
        for _, id in ipairs(addon.Data.InstanceQuests[raid.key] or {}) do
            assert(not seen[id], "Duplicate quest " .. id)
            assert(addon.Data.Quests[id], "Missing quest " .. id)
            seen[id] = true
        end
        assert(next(seen), raid.key .. " has no quests")
    end
end
local function model(key, name)
    for _, inst in ipairs(addon.Data.Instances) do
        if inst.key == key then
            for _, boss in ipairs(inst.bosses) do if boss.name == name then return boss.display end end
        end
    end
end
assert(model("HYJAL", "Bandalar") == 136071)
assert(model("HYJAL", "Gharalis the Abyssal") == 138177)
assert(model("HYJAL", "The Wild King") == 139660)
assert(model("BLACKMAW", "Impaan the Imprisoner") == 130432)
assert(model("SHAPER", "Izha'Rel and Tor'Rel") == 143040)
assert(addon.Data.Quests[93314].next[1] == 99600)
assert(addon.Data.Quests[99602].reward[1] == 294110)
assert(addon.Data.Quests[96266].pre[1] == 96265)
assert(addon.Data.Quests[4182].attunement == "ONY_START")
assert(addon.Data.Quests[98325].attunement == "ONY_START")
assert(#addon.Data.Quests[98969].choice == 6)
assert(#addon.Data.Quests[99025].choice == 6)
assert(#addon.Data.Quests[99042].choice == 6)
assert(addon.Data.Items[280950]:find("Spiritcaller Breastplate", 1, true))
for _, lang in ipairs({ "enUS", "deDE", "esES", "esMX", "frFR", "koKR", "ptBR", "ruRU", "zhCN", "zhTW" }) do
    loadAddon("Data/Locale_" .. lang .. ".lua")
end
loadAddon("Data/ForeverRaidLocale.lua")
for lang, loader in pairs(addon.Locales) do
    local pack = loader()
    for _, key in ipairs({ "HYJAL", "BARROW", "ONY" }) do
        if key ~= "ONY" then assert(pack.instance[key], lang .. " missing " .. key) end
        for _, id in ipairs(addon.Data.InstanceQuests[key]) do
            local q = addon.Data.Quests[id]
            if q.instanceRow then
                assert(pack.questName[id], lang .. " missing quest name " .. id)
                if q.obj then assert(pack.questObj[id], lang .. " missing objective " .. id) end
            end
        end
    end
end
print("Raid data checks passed")
