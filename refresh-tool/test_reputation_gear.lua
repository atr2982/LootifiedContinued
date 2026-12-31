-- Offline integration test. Pass the installed addon directory as arg[1].
local root = assert(arg[1], "Pass the installed addon directory")
local listeners = {}
local LJ = {
    Data = { Instances = {}, BiS = {}, Crafted = {}, WorldDrops = {}, WorldQuestRewards = {} },
    cdb = { list = { quests = true, dungeons = true, rare = true, crafted = true, world = true,
        reputation = true, preRaid = false, chance = 10, cloth = true, leather = true, mail = true, plate = true } },
    charDefaults = { list = { reputation = true, preRaid = false } },
    Player = { class = "DRUID", faction = "Horde", level = 60, race = 2,
        CanClassUse = function() return true end, CanDualWield = function() return false end },
    Quests = { rewardOf = {}, Get = function() end },
    Util = { SearchKey = function(s) return s end }, L = function(s) return s end, F = string.format,
    UpgradeScoring = { CacheKey = function() return "test" end },
    On = function() end, Debug = function() end,
}
function LJ:Listen(event, fn) listeners[event] = listeners[event] or {}; table.insert(listeners[event], fn) end
function LJ:Fire(event, ...) for _, fn in ipairs(listeners[event] or {}) do fn(...) end end
CreateFrame = function() return { RegisterEvent = function() end, SetScript = function() end } end
debugprofilestop = function() return 0 end
C_Item = { GetItemInfoInstant = function(id)
    if id == 19323 or id == 19383 then return id, nil, nil, "INVTYPE_2HWEAPON", nil, 2, 5 end
    return id, nil, nil, "INVTYPE_FINGER", nil, 4, 0
end }
C_Reputation = { GetFactionDataByID = function(id) return { name = "Faction " .. id } end }
FACTION_STANDING_LABEL8 = "Exalted"
local function loadAddonFile(name) assert(loadfile(root .. "/" .. name))("LootifiedContinued", LJ) end
loadAddonFile("Data/ReputationGear.lua")
loadAddonFile("Data/ReputationItems.lua")
loadAddonFile("Data/PreRaidDependencies.lua")
loadAddonFile("Core/PreRaid.lua")
loadAddonFile("Core/Items.lua")
loadAddonFile("Core/Scoring.lua")
local I, S = LJ.Items, LJ.Scoring
local function check(value, label) assert(value, label) end
check(I.GetReputationSource(19323)[1] == 729, "Horde AV source")
check(I.GetReputationSourceText(19323) == "Reputation: Faction 729 (Exalted)", "source text")
check(I.GetReputationRequirements(273898)[1][1] == 2765, "crafted Hyjal item reputation")
check(I.GetReputationRequirements(273898)[1][4] == 273966, "crafted item links its pattern")
check(I.GetReputationRequirements(273966)[1][2] == -1, "unknown standing stays unspecified")
check(I.GetReputationRequirements(273964)[1][2] == 4, "Friendly pattern")
check(I.ReputationStanding(7) == "Exalted", "zero-based standing labels")
check(I.InList(19323, "DRUID", 60, false, {}), "reputation enabled")
check(I.InList(20214, "DRUID", 60, false, {}), "Horde Defilers gear")
check(not I.InList(20070, "DRUID", 60, false, {}), "Alliance gear rejected for Horde")
LJ.Player.faction = "Alliance"
LJ:Fire("LIST_CHANGED")
check(I.GetReputationSource(19323)[1] == 730, "Alliance AV source")
check(I.InList(20070, "DRUID", 60, false, {}), "Alliance Arathor gear")
check(not I.InList(20214, "DRUID", 60, false, {}), "Horde gear rejected for Alliance")
I.SetListChoice("preRaid", true)
check(I.InList(19323, "DRUID", 60, false, {}), "AV gear is pre-raid")
check(not I.InList(19383, "DRUID", 60, false, {}), "raid gear stays excluded")
I.SetListChoice("preRaid", false)
I.SetListChoice("reputation", false)
check(not I.InList(19323, "DRUID", 60, false, {}), "reputation disabled")
I.SetListChoice("reputation", true)
local pool = {}; for _, id in ipairs(S.GetWorldCandidateIDs()) do pool[id] = true end
check(pool[20070] and pool[20214], "reputation gear enters ranking pool")
-- Exercise the real slot ranking with controlled stat and client data.
S.GetBaseCandidateIDs = function() return {} end
S.GetWorldCandidateIDs = function() return { 19323, 19383 } end
S.GetCatalogGearIDs = function() return {} end
S.GetRankHitContext = function() return 0, false end
S.MissingSkill = function() return nil end
S.Score = function() return 10 end
LJ.instanceByKey.TESTRAID = { kind = "raid" }
I.sources[19383] = { { inst = "TESTRAID" } }
I.IsShipped = function() return true end
I.GetKnownLevels = function() return 55, 60 end
I.HasKnownStats = function() return true end
I.GetKnownStats = function() return { Strength = 18 } end
local spec = { class = "DRUID", key = "bear" }
local ranking = S.RankAll(spec)
check(#ranking.bySlot.TWOHAND == 2, "two-hand reputation weapon ranks: " .. #ranking.bySlot.TWOHAND
    .. ", available " .. tostring(I.IsAvailableNow(19323)) .. "/" .. tostring(I.IsAvailableNow(19383))
    .. ", list " .. tostring(I.InList(19323, "DRUID", 60, false, {})) .. "/" .. tostring(I.InList(19383, "DRUID", 60, false, {})))
I.SetListChoice("preRaid", true)
ranking = S.RankAll(spec)
check(#ranking.bySlot.TWOHAND == 1 and ranking.bySlot.TWOHAND[1].id == 19323, "pre-raid ranks AV weapon only")
print("Reputation gear integration tests passed")
