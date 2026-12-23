-- Offline regression test for release availability, independent of Pre-Raid Only.
local root = assert(arg[1], "Pass the installed addon directory")
local LJ = {
    Data = { Items = {}, Crafted = { [273898] = "165", [12640] = "164" }, WorldDrops = {}, WorldQuestRewards = {} },
    cdb = { list = { preRaid = false, quests = true, dungeons = true, rare = true, crafted = true,
        world = true, chance = 0 } },
    Player = { class = "DRUID", faction = "Horde", race = 1 },
    Quests = { rewardOf = {} }, Util = { SearchKey = function(s) return s end },
    L = function(s) return s end, F = string.format,
    Listen = function() end, On = function() end, Fire = function() end,
}
CreateFrame = function() return { RegisterEvent = function() end, SetScript = function() end } end
local function loadAddon(name) assert(loadfile(root .. "/" .. name))("LootifiedContinued", LJ) end
loadAddon("Data/Instances.lua")
loadAddon("Data/ForeverRaidData.lua")
loadAddon("Data/PreRaidDependencies.lua")
loadAddon("Data/UnavailableSources.lua")
loadAddon("Core/PreRaid.lua")
loadAddon("Core/Items.lua")
local I = LJ.Items
LJ.Data.WorldDrops[17070] = "Fang of the Mystics|4|60|6109:19"
LJ.Data.WorldDrops[1203] = "Aegis of Stormwind|3|49|15740:10;15741:10;15742:10|51|57|370"
LJ.Data.WorldDrops[1973] = "Orb of Deception|3|54|15740:10;15741:10;15742:10|55|61|266"
LJ.Data.WorldDrops[2564] = "Elven Spirit Claws|3|45|15740:10;15741:10;15742:10|47|53|343"
local function check(actual, expected, label)
    assert(actual == expected, label .. ": expected " .. tostring(expected) .. ", got " .. tostring(actual))
end
for _, id in ipairs({ 18803, 19383, 17182, 17193, 17010, 18562, 19019, 17070, 18608, 18609, 18713, 18715 }) do
    check(I.IsAvailableNow(id), false, "unreleased item " .. id)
    check(I.InList(id, "DRUID", 60, true, {}), false, "fallback excludes " .. id)
end
for _, id in ipairs({ 1203, 1973, 2564, 17068, 18423, 15410, 278206, 273898, 273966, 274030, 11370, 11382, 252485 }) do
    check(I.IsAvailableNow(id), true, "available item " .. id)
end
check(I.InList(273898, "DRUID", 60, false, {}), true, "live raid craft with toggle off")
check(I.InList(17068, "DRUID", 60, false, {}), true, "live Onyxia drop with toggle off")
check(I.IsWorldSourceAvailable(17070, 6109), false, "Azuregos source")
check(I.IsWorldSourceAvailable(17070, 12345), true, "other source")
check(I.IsQuestAvailable(7782), false, "Blackwing quest")
check(I.IsQuestAvailable(7490), true, "Onyxia quest")
check(I.IsQuestAvailable(93314), true, "live raid quest")
LJ.instanceByKey.TEST_CLOSED = { available = false }
check(I.IsInstanceAvailable("TEST_CLOSED"), false, "closed instance")
check(I.IsInstanceAvailable("ONY"), true, "live instance")
for _, inst in ipairs(LJ.Data.Instances) do
    if inst.key == "ONY" or inst.key == "HYJAL" or inst.key == "BARROW" then
        for _, boss in ipairs(inst.bosses) do
            for _, id in ipairs(boss.loot) do
                check(I.IsAvailableNow(id), true, "live raid loot " .. id .. " from " .. boss.name)
            end
        end
    end
end
LJ.cdb.list.preRaid = true
check(I.InList(273898, "DRUID", 60, false, {}), false, "live raid craft excluded by optional toggle")
check(I.InList(17068, "DRUID", 60, true, {}), false, "live raid drop excluded by optional toggle")
check(I.InList(12640, "DRUID", 60, false, {}), true, "non-raid craft remains available")
for item, npcs in pairs(LJ.Data.UnavailableWorld) do
    for npc in pairs(npcs) do check(I.IsWorldSourceAvailable(item, npc), false, "unavailable world source") end
end
print("Content availability tests passed")
