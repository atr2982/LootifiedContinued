-- Offline integration test. Run with Lua 5.1 and the installed addon directory as arg[1].
local root = assert(arg[1], "Pass the installed addon directory")
local LJ = {
    Data = { Instances = {}, BiS = {}, Items = {}, Crafted = { [12640] = true, [252485] = true },
        WorldDrops = { [272403] = "Test|3|55|12345:10" }, WorldQuestRewards = {} },
    cdb = { list = { preRaid = true, quests = true, dungeons = true, rare = true, crafted = true,
        world = true, chance = 0 } },
    charDefaults = { list = { preRaid = false } },
    Player = { class = "DRUID", faction = "Horde", race = 1 },
    Quests = { rewardOf = { [12640] = { 7782, 6502 } },
        Get = function(id) return { id = id, min = 1, level = 1 } end,
        IsForSide = function() return true end, IsForClass = function() return true end,
        IsForRace = function() return true end },
    Util = { SearchKey = function(s) return s end },
    L = function(s) return s end, F = string.format,
    Listen = function() end, On = function() end, Fire = function() end,
}
CreateFrame = function() return { RegisterEvent = function() end, SetScript = function() end } end
local function loadAddonFile(name) assert(loadfile(root .. "/" .. name))("LootifiedContinued", LJ) end
loadAddonFile("Data/PreRaidDependencies.lua")
loadAddonFile("Core/PreRaid.lua")
loadAddonFile("Core/Items.lua")
local I = LJ.Items
I.IsAvailableNow = function() return true end
LJ.instanceByKey = { RAID = { kind = "raid" }, DUNGEON = { kind = "dungeon" } }
I.sources[12640] = { { inst = "RAID" } }
I.sources[272403] = { { inst = "DUNGEON" } }
local function check(actual, expected, label)
    assert(actual == expected, label .. ": expected " .. tostring(expected) .. ", got " .. tostring(actual))
end
check(I.InList(273898, "DRUID", 60, false, {}), false, "raid craft excluded")
check(I.InList(19383, "DRUID", 60, true, {}), false, "fallback excludes raid reward")
check(I.InList(12640, "DRUID", 60, false, {}), true, "non-raid craft allowed")
check(I.InList(252485, "DRUID", 60, false, {}), true, "Warbear Helm allowed with incomplete source data")
check(I.InList(272403, "DRUID", 60, false, {}), true, "dungeon item allowed")
LJ.cdb.list.quests, LJ.cdb.list.crafted = false, false
-- Use a different level to isolate the cache for the changed filter.
check(I.InList(12640, "DRUID", 59, false, {}), false, "raid drop cannot satisfy dungeon source")
LJ.cdb.list.preRaid = false
check(I.InList(273898, "DRUID", 60, true, {}), true, "toggle off restores fallback")
print("Pre-Raid list integration tests passed")
