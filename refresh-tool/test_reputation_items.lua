-- Offline checks for the generated reputation index and Database filters.
local root = assert(arg[1], "Pass the installed addon directory")
local function check(value, label) assert(value, label) end
local LJ = { Data = {}, Kit = { KINDS = {} }, Widgets = {}, Theme = { COLORS = {} }, Util = {},
    L = function(s) return s end, F = string.format, On = function() end, Listen = function() end }
local function loadAddonFile(name) assert(loadfile(root .. "/" .. name))("LootifiedContinued", LJ) end
loadAddonFile("Data/ReputationItems.lua")
local data = LJ.Data.ReputationItems
local count = 0
for id, routes in pairs(data.items) do
    count = count + 1
    check(data.fallback[id] and data.fallback[id][1], "missing item name " .. id)
    local seen = {}
    for _, route in ipairs(routes) do
        local faction, rank, side, recipe, quest = route[1], route[2], route[3], route[4], route[5]
        check(data.names[faction], "missing faction " .. faction)
        check(rank >= -1 and rank <= 7, "invalid rank " .. id)
        check(side == "" or side == "a" or side == "h", "invalid side " .. id)
        check(not recipe or data.items[recipe], "missing recipe " .. id)
        check(not quest or data.quests[quest], "missing quest name " .. id)
        local key = faction .. ":" .. rank
        check(not seen[key], "duplicate route " .. id .. " " .. key)
        seen[key] = true
    end
end
check(count > 1500, "incomplete index")
check(data.items[273898][1][1] == 2765 and data.items[273898][1][4] == 273966, "Grovekeeper recipe")
check(data.items[273964][1][2] == 4 and data.items[273966][1][2] == -1, "Hyjal standing")
check(#data.items[19323] == 2 and data.items[19323][1][3] ~= data.items[19323][2][3], "faction alternatives")
check(data.items[274025][1][1] == 2765 and data.items[274025][1][2] == 7, "Hyjal tabard")

local definitions = {}
LJ.Database = { ROW_HEIGHT = 46, ICON = 30, Page = function(def) definitions[def.key] = def end }
LJ.Items = { ReputationName = function(id) return data.names[id] end,
    ReputationStanding = function(rank) return tostring(rank) end,
    GetQuickInfo = function(id) return data.fallback[id] and data.fallback[id][1] end }
loadAddonFile("UI/Database/Reputations.lua")
local def = definitions.reputations
local factions = {}; for _, rec in ipairs(def.Records()) do factions[rec.id] = rec end
check(#factions[2765].items > 100, "Hyjal includes patterns and crafted results")
check(def.Passes(factions[2765], { side = "a", contents = "ITEMS", rank = -1 }), "above-friendly filter")
check(not def.Passes(factions[730], { side = "h", contents = "ITEMS", rank = "ALL" }), "faction filter")
check(not def.Passes(factions[2807], { side = "ALL", contents = "ITEMS", rank = "ALL" }), "empty faction filter")
LJ.Theme.COLORS = {}
LJ.Util.QualityColor = function() return 1, 1, 1 end
LJ.Lists = { SLOT_FILTERS = {}, PassesClass = function() return true end }
LJ.Items.GetReputationRequirements = function(id) return data.items[id] end
LJ.Database.InLevels = function() return true end
LJ.Database.Tokens = function(s) local t = {}; for w in s:lower():gmatch("%S+") do t[#t + 1] = w end; return t end
LJ.Database.SearchKey = function(...) return table.concat({ ... }, " "):lower() end
loadAddonFile("UI/Database/Items.lua")
local itemDef = definitions.items
local filters = { slot = "ALL", quality = { true, true, true, true }, level = { 1, 60 },
    sources = { reputation = true }, repSearch = "Guardians of Hyjal" }
check(itemDef.Passes({ id = 273898, quality = 4, level = 60, kinds = 64 }, filters), "reputation source search")
check(not itemDef.Passes({ id = 19323, quality = 4, level = 60, kinds = 64 }, filters), "other reputation excluded")
filters.repSearch = ""
check(itemDef.Passes({ id = 19323, quality = 4, level = 60, kinds = 64 }, filters), "all reputation items")
filters.sources.reputation = false
check(not itemDef.Passes({ id = 19323, quality = 4, level = 60, kinds = 64 }, filters), "source disabled")
print("Reputation index and Database filter tests passed (" .. count .. " items)")
