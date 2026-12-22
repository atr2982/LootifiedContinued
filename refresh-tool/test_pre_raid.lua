local root = assert(arg[1], "Pass the installed addon directory")
local LJ = { Data = { Items = {}, InstanceQuests = {}, TierSetItemMeta = {items = {}}, TierSets = {sets = {}} }, Items = { sources = {} }, Quests = { rewardOf = {} }, instanceByKey = {} }
local function load(name) assert(loadfile(root .. "/" .. name))("LootifiedContinued", LJ) end
load("Data/PreRaidDependencies.lua")
load("Core/PreRaid.lua")
local P = LJ.PreRaid
local function check(actual, expected, label)
    assert(actual == expected, label .. ": expected " .. tostring(expected) .. ", got " .. tostring(actual))
end
for _, id in ipairs({273898, 273966, 274030, 19383, 19384, 17010, 17011, 17012, 17203, 18562, 15410, 18703}) do
    check(P.IsItem(id), false, "raid item " .. id)
end
for _, id in ipairs({11370, 11382, 11371}) do check(P.IsItem(id), true, "non-raid material " .. id) end
check(P.IsCraft(273898), false, "Grovekeeper Spaulders craft")
check(P.IsCraft(12640), true, "Lionheart Helm craft")
check(P.IsQuest(7782), false, "Lord of Blackrock quest")
check(P.IsQuest(6502), true, "Onyxia attunement quest")
check(P.IsItem(18348), false, "Quel'Serrar requires Onyxia")
check(P.IsItem(12717), true, "guide-reported Lionheart pattern from dungeon trash")
check(P.IsItem(272403), true, "item with a non-raid source")
for _, id in ipairs({252485, 252894, 15407, 99999999}) do
    check(P.IsItem(id), true, "unresolved item remains visible " .. id)
end
check(P.IsCraft(252485), true, "Warbear Helm craft remains visible")
check(P.IsQuest(99999999), true, "unknown quest remains visible")
check(P.WorldSource(99999999, 123), true, "unknown world source remains visible")
check(P.WorldSource(17112, 12397), false, "Lord Kazzak source excluded")
local count = 0
for item, npcs in pairs(LJ.Data.PreRaidExcludedWorld) do
    for npc in pairs(npcs) do check(P.WorldSource(item, npc), false, "raid world source"); count = count + 1 end
end
assert(count > 0, "world source index empty")
print("Pre-Raid acquisition tests passed; indexed world sources:", count)
