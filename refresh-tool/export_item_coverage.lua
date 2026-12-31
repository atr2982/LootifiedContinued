-- Export the active addon catalog for build_verified_item_stats.mjs.
-- The reviewed fallback layer is intentionally not loaded.
local root = assert(arg[1], "pass the active addon directory")
local LJ = { Data = {}, Util = { SearchKey = function(s) return s end },
    L = function(s) return s end, F = string.format, Listen = function() end, On = function() end }
CreateFrame = function() return { RegisterEvent = function() end, SetScript = function() end } end
local function loadAddon(file) assert(loadfile(root .. "/" .. file))("LootifiedContinued", LJ) end
for _, file in ipairs({ "Data/Items.lua", "Data/Instances.lua", "Data/ForeverRaidData.lua",
    "Data/TierSets.lua", "Data/TierSetItemMeta.lua", "Data/BiS.lua", "Data/Quests.lua",
    "Data/ItemStats.lua", "Data/ConditionalItemStats.lua", "Data/ItemClasses.lua", "Data/Crafted.lua",
    "Data/ReputationGear.lua", "Data/ReputationItems.lua", "Data/PreRaidDependencies.lua",
    "Data/UnavailableSources.lua", "Data/WorldDrops.lua", "Data/WorldQuests.lua", "Data/ForeverDB.lua",
    "Data/ForeverDBDungeons.lua", "Data/CollectedOverrides.lua", "Data/RefreshOverrides.lua",
    "Data/ForeverRaidQuests.lua", "Core/Items.lua", "Core/PreRaid.lua", "Core/Quests.lua" }) do loadAddon(file) end
local D, sources, blocked, alternatives = LJ.Data, {}, {}, {}
-- Item sources are indexed lazily. Access them by ID to populate the lookup.
for id in pairs(D.Items or {}) do
    local list = LJ.Items.sources[id]
    if list and #list > 0 then
        sources[id] = true
        local allRaid = true
        for _, source in ipairs(list) do
            local instance = LJ.instanceByKey[source.inst]
            if not instance or instance.kind ~= "raid" then allRaid = false end
        end
        if allRaid then blocked[id] = true else alternatives[id] = true end
    end
end
for id, q in pairs(D.Quests or {}) do
    for _, field in ipairs({ "reward", "choice" }) do
        for _, item in ipairs(q[field] or {}) do
            sources[item] = true
            if LJ.PreRaid.IsQuest(id) then alternatives[item] = true else blocked[item] = true end
        end
    end
end
for id in pairs(D.Crafted or {}) do
    sources[id] = true
    if LJ.PreRaid.IsCraft(id) then alternatives[id] = true else blocked[id] = true end
end
for _, map in ipairs({ D.WorldDrops or {}, D.WorldQuestRewards or {},
    D.ReputationGear and D.ReputationGear.items or {} }) do
    for id in pairs(map) do sources[id], alternatives[id] = true, true end
end
-- Forever vendor evidence confirms Valiant's Waistguard from Pix Xizzix.
-- Plans: Lionheart Helm also has a Scholomance source in the Forever guide.
-- https://www.wowhead.com/forever/item=272403/valiants-waistguard
-- https://warcrafthub.com/forever/item/12717-plans-lionheart-helm
alternatives[272403], alternatives[12717] = true, true
for id in pairs(blocked) do
    if not alternatives[id] then
        print("raidonly\t" .. id)
        if LJ.PreRaid.IsItem(id) then print("raidgap\t" .. id) end
    end
end
for id, record in pairs(D.ItemStats.items) do
    local stats = record:match("|([^|]*)$")
    print("item\t" .. id .. "\t" .. ((stats and stats ~= "" and stats ~= "-") and "full" or "empty") .. "\t" .. (stats or ""))
end
for id in pairs(sources) do print("source\t" .. id) end
for id in pairs(D.ItemClasses or {}) do print("class\t" .. id) end
for id, record in pairs(D.ForeverDB and D.ForeverDB.items or {}) do
    if record.inventoryTypeId and record.inventoryTypeId > 0 and record.classId and record.subclassId then
        print("type\t" .. id)
    end
end
