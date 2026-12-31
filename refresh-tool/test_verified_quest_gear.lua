-- Offline regression for the missing Breastplate of Bloodthirst. Run with the
-- installed addon directory as arg[1] and a Lua interpreter.
local root = assert(arg[1], "Pass the installed addon directory")
local callbacks = {}
local LJ = {
    Data = { Instances = {}, BiS = {}, Crafted = {} },
    db = {}, cdb = { list = { preRaid = true, quests = true, dungeons = true,
        rare = true, crafted = true, world = true, leather = true, chance = 0 } },
    Util = { SearchKey = function(s) return s end, IsSecret = function() return false end },
    L = function(s) return s end, F = string.format, ENGLISH_CLIENT = true,
}
function LJ:Listen(event, fn)
    callbacks[event] = callbacks[event] or {}
    table.insert(callbacks[event], fn)
end
function LJ:On() end
function LJ:Debug() end
function LJ:Fire() end
CreateFrame = function() return { RegisterEvent = function() end, SetScript = function() end } end
GetBuildInfo = function() return "1.60.1", "71542" end
GetLocale = function() return "enUS" end
UnitClass = function() return "Druid", "DRUID" end
UnitLevel = function() return 60 end
UnitFactionGroup = function() return "Horde" end
UnitRace = function() return "Orc", "Orc", 2 end
debugprofilestop = function() return 0 end
local live = {}
C_Item = { GetItemInfoInstant = function(id)
    if live[id] then return id, "Armor", "Leather", "INVTYPE_CHEST", 123, 4, 2 end
end, IsItemDataCachedByID = function() return false end }
local function loadAddon(name)
    assert(loadfile(root .. "/" .. name))("LootifiedContinued", LJ)
end
local function check(actual, expected, label)
    assert(actual == expected, label .. ": expected " .. tostring(expected) .. ", got " .. tostring(actual))
end
-- Load the actual source tables as well as the item data. The fallback must
-- preserve the same acquisition and raid rules used by the installed addon.
for _, file in ipairs({
    "Data/Items.lua", "Data/Instances.lua", "Data/ForeverRaidData.lua",
    "Data/TierSets.lua", "Data/TierSetItemMeta.lua", "Data/BiS.lua",
    "Data/Quests.lua", "Data/ItemStats.lua", "Data/ConditionalItemStats.lua",
    "Data/ItemClasses.lua", "Data/Crafted.lua", "Data/ReputationGear.lua",
    "Data/ReputationItems.lua", "Data/PreRaidDependencies.lua", "Data/UnavailableSources.lua",
    "Data/WorldDrops.lua", "Data/WorldQuests.lua", "Data/ForeverDB.lua",
    "Data/ForeverDBDungeons.lua", "Data/CollectedOverrides.lua", "Data/RefreshOverrides.lua",
    "Data/ForeverRaidQuests.lua",
}) do loadAddon(file) end
loadAddon("Data/VerifiedItemInfo.lua")
loadAddon("Core/Items.lua")
loadAddon("Core/PreRaid.lua")
loadAddon("Core/Player.lua")
loadAddon("Core/Quests.lua")
loadAddon("Core/Scoring.lua")
LJ.Player.class, LJ.Player.faction, LJ.Player.race, LJ.Player.level = "DRUID", "Horde", 2, 60
for _, fn in ipairs(callbacks.DB_READY or {}) do fn() end
local I, S = LJ.Items, LJ.Scoring
local catalog = {}
for _, id in ipairs(S.GetCatalogGearIDs()) do catalog[id] = true end
for _, id in ipairs({ 12757, 12756, 12752, 2165, 2173, 13315, 280505 }) do
    check(catalog[id], true, "verified item in catalog " .. id)
end
check(I.IsKnownMissing(12757), false, "reviewed record supersedes stale missing marker")
check(LJ.Quests.rewardOf[12757][1], 5068, "quest reward index")
check(I.IsPreRaid(12757), true, "pre-raid availability")
local id, _, _, loc, _, class, sub = I.GetGearInfoInstant(12757)
check(id, 12757, "undisclosed item ID")
check(loc, "INVTYPE_CHEST", "undisclosed chest slot")
check(class, 4, "armor class")
check(sub, 2, "leather subclass")
check(I.GetGearInfoInstant(999999), nil, "unknown items remain unknown")
for _, entry in ipairs({
    { 2165, "INVTYPE_CLOAK", 1 }, { 2173, "INVTYPE_WAIST", 2 },
    { 13315, "INVTYPE_HOLDABLE", 0 }, { 280505, "INVTYPE_CHEST", 2 },
}) do
    local _, _, _, slot, _, classID, subclassID = I.GetGearInfoInstant(entry[1])
    check(slot, entry[2], "verified slot " .. entry[1])
    check(classID, 4, "verified armor class " .. entry[1])
    check(subclassID, entry[3], "verified subclass " .. entry[1])
end
live[12757] = true
check(select(5, I.GetGearInfoInstant(12757)), 123, "live item facts take precedence")
live[12757] = nil
local stats = I.GetKnownStats(12757, {})
check(stats.Agility, 29, "agility")
check(stats.Strength, 17, "strength")
check(stats.Stamina, 20, "stamina")
check(stats.Armor, 190, "armor")
check(stats.HitRating, 10, "hit rating")
-- Other rewards use the same fallback, including class-restricted gear.
local legs = I.GetKnownStats(12756, {})
check(legs.Intellect, 20, "Arcana intellect")
check(legs.SpellPowerAll, 27, "Arcana spell power")
check(LJ.Quests.rewardOf[12756][1], 5067, "Arcana quest source")
check(I.GetGearInfoInstant(12756), 12756, "Arcana item type")
check(I.IsClassAllowed(12752, "DRUID"), true, "Savant druid allowed")
check(I.IsClassAllowed(12752, "WARRIOR"), false, "Savant warrior excluded")
check(I.GetKnownStats(12752, {}).CritRating, 28, "Savant crit rating")
check(I.GetKnownStats(13030, {}).NatureResistance, 6, "existing empty stat record restored")
check(I.GetKnownStats(17068, {}).WeaponHitDamage, 149.5, "weapon average damage")
local lo, hi, speed = I.GetWeapon(17068)
check(lo, 104, "weapon minimum")
check(hi, 195, "weapon maximum")
check(speed, 2.9, "weapon speed")
check(I.IsPreRaid(17068), false, "raid source remains excluded from pre-raid")
-- Raid token rewards must stay excluded even when the reward itself has no
-- direct raid drop and was missing from the dependency index.
for _, id in ipairs({ 280987, 280993, 280999 }) do
    check(I.IsPreRaid(id), false, "Hyjal token reward excluded " .. id)
end
check(I.IsPreRaid(272403), true, "vendor alternative remains pre-raid")
check(I.IsPreRaid(12717), true, "dungeon recipe alternative remains pre-raid")
local _, _, _, shoulderLoc, _, shoulderClass, shoulderSub = I.GetGearInfoInstant(280987)
check(I.InList(280987, "DRUID", 60, false,
    { equipLoc = shoulderLoc, classID = shoulderClass, subclassID = shoulderSub }), false,
    "pre-raid excludes Hyjal reward")
LJ.cdb.list.preRaid = false
check(I.InList(280987, "DRUID", 60, false,
    { equipLoc = shoulderLoc, classID = shoulderClass, subclassID = shoulderSub }), true,
    "raid reward remains available with pre-raid off")
LJ.cdb.list.preRaid = true
local min, ilvl = I.GetKnownLevels(12757)
check(I.UseLevelFrom(12757, min, ilvl), 57, "quest required level")
check(I.InList(12757, "DRUID", 60, false,
    { equipLoc = loc, classID = class, subclassID = sub }), true, "quest and leather filters")
-- Exercise the real ranking path with an undisclosed item and controlled
-- weights. This checks inclusion, without claiming the live spec's score.
LJ.UpgradeScoring = {
    Scale = function() return {} end,
    Weights = function() return { Agility = 1, Strength = 1, Stamina = 1, Hit = 1 } end,
    CacheKey = function() return "test" end,
}
S.GetBaseCandidateIDs = function() return {} end
S.GetWorldCandidateIDs = function() return { 12757, 12756, 12752 } end
S.GetCatalogGearIDs = function() return {} end
S.GetRankHitContext = function() return 0, false end
local spec = { class = "DRUID", key = "BEAR" }
local result = S.RankAll(spec, { maxLevel = 60 })
check(result.bySlot.CHEST[1] and result.bySlot.CHEST[1].id, 12757, "ranked as chest")
check(result.bySlot.LEGS[1], nil, "unweighted caster legs do not rank for bear")
check(result.bySlot.HEAD[1], nil, "unweighted caster head does not rank for bear")
check(S.RankAll(spec, { maxLevel = 56 }).bySlot.CHEST[1], nil, "level restriction remains")
LJ.cdb.list.quests = false
check(I.InList(12757, "DRUID", 59, false,
    { equipLoc = loc, classID = class, subclassID = sub }), false, "quest filter remains")
LJ.cdb.list.quests, LJ.cdb.list.leather = true, false
check(I.InList(12757, "DRUID", 58, false,
    { equipLoc = loc, classID = class, subclassID = sub }), false, "armor filter remains")
for _, lang in ipairs({ "enUS", "deDE", "esES", "esMX", "frFR", "koKR", "ptBR", "ruRU", "zhCN", "zhTW" }) do
    loadAddon("Data/Locale_" .. lang .. ".lua")
    assert(LJ.Locales[lang]().item[12757], "missing item name in " .. lang)
    assert(LJ.Locales[lang]().item[12756], "missing Arcana name in " .. lang)
    assert(LJ.Locales[lang]().item[280987], "missing Grovekeeper name in " .. lang)
    local names = LJ.Locales[lang]().item
    for id in pairs(LJ.Data.VerifiedItemInfo) do
        assert(names[id], "missing verified item name " .. id .. " in " .. lang)
    end
end
print("Verified quest gear regression passed")
