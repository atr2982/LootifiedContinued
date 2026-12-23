-- Run with Lua 5.1+ or Fengari, passing the installed addon directory.
local root = assert(arg[1], "Pass the installed addon directory")
local page
local LJ = {
    Data = { Items = {}, WorldDrops = {} },
    Player = { faction = "Horde", class = "DRUID", race = 2, ProfessionRank = function() return 0 end },
    L = function(s) return s end, F = string.format,
    Listen = function() end, On = function() end,
    Theme = { COLORS = {} }, Kit = { KINDS = {} }, PaneQuests = {}, BiS = {}, Widgets = {},
    UI = { RegisterPage = function() end },
    Database = { Page = function(p) page = p end },
    Util = {
        SearchKey = function(s) return (s or ""):lower() end,
        LetterCount = function(tokens) return #table.concat(tokens) end,
    },
    Scoring = { GetAllCandidateIDs = function() return {} end },
}
C_QuestLog = { IsQuestFlaggedCompleted = function() return false end, IsOnQuest = function() return false end }
local function loadAddon(path) assert(loadfile(root .. "/" .. path))("LootifiedContinued", LJ) end
loadAddon("Data/Instances.lua")
loadAddon("Data/Quests.lua")
loadAddon("Core/Quests.lua")
loadAddon("Data/RefreshOverrides.lua")
LJ.instanceByKey = {}
for _, inst in ipairs(LJ.Data.Instances) do LJ.instanceByKey[inst.key] = inst end
assert(LJ.Data.Quests[98830].hideFromLists and LJ.Data.Quests[98830].availability == "unconfirmed")
local function contains(list, id)
    for _, q in ipairs(list) do if q.id == id then return true end end
    return false
end
for _, filter in ipairs({ "MINE", "ALLIANCE", "HORDE", "ALL" }) do
    local list = LJ.Quests.ListForInstance("DMW", filter)
    assert(not contains(list, 98830), "Broken Glaive appears for " .. filter)
    assert(contains(list, 7461), "Playable West quest missing for " .. filter)
end
LJ.Items = { GetQuestZone = function() return "" end, GetQuickInfo = function() return "" end,
    GetWorldZones = function() return {} end }
loadAddon("UI/Database/Quests.lua")
assert(not contains(page.Records(), 98830), "Broken Glaive appears in the quest database list")
LJ.Data.Instances = {} -- Search quest rows without building instance or boss results.
loadAddon("UI/SearchPage.lua")
local function searchQuest(name, id)
    local results = LJ.UI.Search(name)
    for _, result in ipairs(results) do if result.kind == "quest" and result.questID == id then return true end end
    return false
end
assert(not searchQuest("The Broken Glaive", 98830), "Broken Glaive appears in search")
assert(searchQuest("The Madness Within", 7461), "Playable West quest missing from search")
print("Quest visibility tests passed")
