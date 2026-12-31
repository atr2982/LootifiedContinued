-- Browse the standing requirements recorded for each reputation.
local _, LJ = ...
local L, F = LJ.L, LJ.F
local DB, Kit, Widgets = LJ.Database, LJ.Kit, LJ.Widgets
local Items, Theme, Util = LJ.Items, LJ.Theme, LJ.Util
local C = Theme.COLORS
local data = LJ.Data.ReputationItems
local records

local function Standing(id)
    local info = C_Reputation and C_Reputation.GetFactionDataByID and C_Reputation.GetFactionDataByID(id)
    return info and info.reaction
end

local function Records()
    if records then return records end
    local byID = {}
    records = {}
    for id in pairs(data.names) do
        local rec = { id = id, name = Items.ReputationName(id) or tostring(id), side = data.sides[id], items = {}, ranks = {} }
        byID[id] = rec
        records[#records + 1] = rec
    end
    local itemNames = {}
    for itemID, routes in pairs(data.items) do
        itemNames[itemID] = Items.GetQuickInfo(itemID) or tostring(itemID)
        for _, route in ipairs(routes) do
            local rec = byID[route[1]]
            if rec then
                rec.items[#rec.items + 1] = { id = itemID, rank = route[2], recipe = route[4], quest = route[5] }
                rec.ranks[route[2]] = true
            end
        end
    end
    for _, rec in ipairs(records) do
        table.sort(rec.items, function(a, b)
            if a.rank ~= b.rank then return a.rank < b.rank end
            local an, bn = itemNames[a.id], itemNames[b.id]
            if an ~= bn then return an < bn end
            return a.id < b.id
        end)
    end
    return records
end

local function Passes(rec, state)
    if state.side ~= "ALL" and rec.side and rec.side ~= state.side then return false end
    if state.contents == "ITEMS" and #rec.items == 0 then return false end
    return state.rank == "ALL" or rec.ranks[state.rank] == true
end

local function ByName(a, b)
    if a.name ~= b.name then return a.name < b.name end
    return a.id < b.id
end

local ranks = { { key = "ALL", text = "All" } }
for rank = -1, 7 do
    ranks[#ranks + 1] = { key = rank, text = Items.ReputationStanding(rank) or tostring(rank) }
end

Kit.KINDS.dbReputation = {
    height = DB.ROW_HEIGHT,
    create = function(parent)
        local f = DB.CreateRow(parent)
        f.icon = Widgets.Glyph(f, "star", 20, C.gold)
        f.icon:SetPoint("LEFT", 10, 1)
        f.count = DB.Cell(f, "chip", "RIGHT")
        return f
    end,
    fill = function(f, rec)
        f.name:SetText(rec.name)
        local standing = Standing(rec.id)
        f.sub:SetText(standing and Items.ReputationStanding(standing - 1) or "")
        DB.PlaceName(f, DB.ICON)
        f.count:SetText(tostring(#rec.items))
        DB.PlaceCell(f, f.count, 2)
        f.selected, f.hovered = f.sheet.page.selected == rec.id, f:IsMouseOver()
        DB.RowVisual(f)
    end,
}

local function CreateDetail(page, panel)
    local hero = DB.Hero(panel, 100)
    hero.name = Widgets.Text(hero, "titleSmall", C.white)
    hero.name:SetPoint("TOPLEFT", 18, -18)
    hero.name:SetPoint("RIGHT", -16, 0)
    hero.line = Widgets.Text(hero, "bodySmall", C.text3)
    hero.line:SetPoint("TOPLEFT", hero.name, "BOTTOMLEFT", 0, -6)
    hero.credit = Widgets.CreateButton(hero, "https://foreverdb.net", "ghost", "link", nil, 22)
    hero.credit:SetPoint("TOPLEFT", 14, -62)
    hero.credit:SetScript("OnClick", function() LJ.UI.HelpBox:ShowLink("https://foreverdb.net") end)
    page.hero = hero
    page.detailSheet = Kit.Sheet(panel, 5)
    page.detailSheet.scroll:SetPoint("TOPLEFT", 16, -102)
    page.detailSheet.scroll:SetPoint("BOTTOMRIGHT", -16, 16)
end

local function FillDetail(page, rec)
    local sheet = page.detailSheet
    sheet:Reset(272)
    page.hero:SetShown(rec ~= nil)
    if not rec then
        sheet:Add("empty", { title = L("Nothing found"), text = L("Pick a reputation to see its items."), glyph = "star" })
        sheet:Finish()
        return
    end
    page.hero.name:SetText(Util.Upper(rec.name))
    local standing = Standing(rec.id)
    page.hero.line:SetText(standing and (L("Your standing") .. " · " .. (Items.ReputationStanding(standing - 1) or ""))
        or L("Items with a reputation requirement"))
    local selectedRank = page:State().rank
    local groups = {}
    for _, item in ipairs(rec.items) do
        if selectedRank == "ALL" or selectedRank == item.rank then
            groups[item.rank] = groups[item.rank] or {}
            local id = item.id
            local recipeName = item.recipe and Items.GetQuickInfo(item.recipe)
            local quest = item.quest and LJ.Quests.Get(item.quest)
            local questName = quest and quest.name or (item.quest and data.quests[item.quest])
            local sub = recipeName and (L("Recipe") .. " · " .. recipeName) or (questName and (L("Quest") .. " · " .. questName))
            table.insert(groups[item.rank], { id = id, sub = sub,
                onClick = function() DB.Go("items", id) end })
        end
    end
    for rank = -1, 7 do
        local list = groups[rank]
        if list then
            sheet:Add("section", { text = Items.ReputationStanding(rank) or tostring(rank), count = #list })
            sheet:Grid("item", list, 1, Kit.M().item)
        end
    end
    if not next(groups) then
        sheet:Add("text", { text = L("No reputation items recorded."), font = "bodySmall", color = C.text3 })
    end
    sheet:Finish(8)
end

DB.Page({
    key = "reputations", scope = "Reputations", placeholder = "Search reputations",
    sorts = {
        { key = "name", text = "Name", column = 1, compare = ByName },
        { key = "items", text = "Items", column = 2, compare = function(a, b)
            if #a.items ~= #b.items then return #a.items > #b.items end
            return ByName(a, b)
        end },
    },
    filters = {
        { key = "side", label = "Faction", kind = "chips", stacked = true, options = {
            { key = "ALL", text = "All" }, { key = "a", text = "Alliance" }, { key = "h", text = "Horde" } } },
        { key = "contents", label = "Items", kind = "chips", stacked = true, options = {
            { key = "ALL", text = "All" }, { key = "ITEMS", text = "With items" } } },
        { key = "rank", label = "Required standing", kind = "chips", stacked = true, options = ranks },
    },
    columns = { { title = "Reputation" }, { title = "Items", width = 52, justify = "RIGHT" } },
    rowKind = "dbReputation", icon = DB.ICON,
    Records = Records, Passes = Passes,
    Reveal = function(state) state.side, state.contents, state.rank = "ALL", "ALL", "ALL" end,
    SearchKey = function(rec) return DB.SearchKey(rec.name, tostring(rec.id)) end,
    CreateDetail = CreateDetail, FillDetail = FillDetail,
})

LJ:On("FACTION_STANDING_CHANGED", function()
    local page = LJ.UI.pageSets.database.reputations
    if page and page.root and page.root:IsVisible() then page:Refresh() end
end)
