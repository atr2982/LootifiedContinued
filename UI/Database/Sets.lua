-- Lootified - the database's Tier Sets page. The tier/class filters select set pieces;
-- each piece is a row, and its item details and acquisition sources appear on the right.
local _, LJ = ...
local L, F = LJ.L, LJ.F

local DB = LJ.Database
local Kit = LJ.Kit
local Widgets = LJ.Widgets
local Theme = LJ.Theme
local Util = LJ.Util
local Items = LJ.Items
local Quests = LJ.Quests
local ITEM_META = (LJ.Data.TierSetItemMeta and LJ.Data.TierSetItemMeta.items) or {}
local C = Theme.COLORS

local SLOT_ICON = {
    INVTYPE_HEAD = "Interface\\PaperDoll\\UI-PaperDoll-Slot-Head",
    INVTYPE_SHOULDER = "Interface\\PaperDoll\\UI-PaperDoll-Slot-Shoulder",
    INVTYPE_CHEST = "Interface\\PaperDoll\\UI-PaperDoll-Slot-Chest",
    INVTYPE_ROBE = "Interface\\PaperDoll\\UI-PaperDoll-Slot-Chest",
    INVTYPE_WAIST = "Interface\\PaperDoll\\UI-PaperDoll-Slot-Waist",
    INVTYPE_LEGS = "Interface\\PaperDoll\\UI-PaperDoll-Slot-Legs",
    INVTYPE_FEET = "Interface\\PaperDoll\\UI-PaperDoll-Slot-Feet",
    INVTYPE_WRIST = "Interface\\PaperDoll\\UI-PaperDoll-Slot-Wrists",
    INVTYPE_HAND = "Interface\\PaperDoll\\UI-PaperDoll-Slot-Hands",
    INVTYPE_FINGER = "Interface\\PaperDoll\\UI-PaperDoll-Slot-Finger",
}

-- Tier set rows need only the equipment slot, not the armor or weapon subtype.
local SLOT_LABEL = {
    INVTYPE_HEAD = "Head", INVTYPE_NECK = "Neck", INVTYPE_SHOULDER = "Shoulder",
    INVTYPE_CLOAK = "Back", INVTYPE_CHEST = "Chest", INVTYPE_ROBE = "Chest",
    INVTYPE_WRIST = "Wrist", INVTYPE_HAND = "Hands", INVTYPE_WAIST = "Waist",
    INVTYPE_LEGS = "Legs", INVTYPE_FEET = "Feet", INVTYPE_FINGER = "Finger",
    INVTYPE_TRINKET = "Trinket",
}

local function EquipSlotName(itemID)
    local _, _, _, equipLoc = C_Item.GetItemInfoInstant(itemID)
    local meta = ITEM_META[itemID]
    equipLoc = (equipLoc and equipLoc ~= "" and equipLoc) or (meta and meta.equipLoc)
    local label = equipLoc and SLOT_LABEL[equipLoc]
    return label and L(label) or nil
end

local function CatalogSlotName(itemID)
    local slot = EquipSlotName(itemID)
    if slot then return slot end
    local _, slotText = Items.GetMeta(itemID)
    local plainSlot = slotText and slotText:match("^([^,]+)")
    return plainSlot and L(plainSlot) or nil
end

local function QualityColor(quality)
    if quality and quality > 1 then return Util.QualityColor(quality) end
    return 1, 1, 1
end

-- Community item databases and Forever item listings confirm the standard
-- quality for each tier even when the item has not entered this client's
-- cache. Tier 0.5 is the exception: its pieces are a verified Rare/Epic mix,
-- recorded per item in TierSetItemMeta. References: GuildLoot's Rare/Epic set
-- index and item records; Forever item listings (including discovered items).
local TIER_QUALITY_FALLBACK = {
    [0] = 3, -- Rare
    [1] = 4, -- Epic
    [2] = 4, -- Epic
    [3] = 4, -- Epic
}

local function SetItemQuality(itemID, infoID, tier, meta)
    -- Prefer the curated per-item data for Tier 0.5, where quality varies.
    if meta and meta.quality then return meta.quality end

    -- The public Forever item/set listings identify Tier 0 as Rare and Tiers
    -- 1-3 as Epic. Use that known quality before client lookups: an uncached
    -- hidden item can otherwise return a placeholder quality from the API.
    local tierQuality = TIER_QUALITY_FALLBACK[tier]
    if tierQuality then return tierQuality end

    local _, catalogQuality = Items.GetQuickInfo(infoID)
    if catalogQuality and catalogQuality > 1 then return catalogQuality end
    local clientQuality = C_Item.GetItemQualityByID(itemID)
    if clientQuality and clientQuality > 1 then return clientQuality end
end

local function SetPieceIcon(icon, itemID, quality)
    local meta = ITEM_META[itemID]
    if not meta then
        icon:SetItem(itemID)
        return
    end
    if meta.revealed or C_Item.IsItemDataCachedByID(itemID) then
        icon:SetItem(itemID)
    else
        icon.itemID = itemID
        icon:SetCount(nil)
        icon:SetOwned(false)
    end
    icon.icon:SetTexture((meta.icon and meta.icon ~= 0) and meta.icon or SLOT_ICON[meta.equipLoc]
        or "Interface\\PaperDoll\\UI-PaperDoll-Slot-Chest")
    icon.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    icon.icon:SetDesaturated(false)
    if quality and quality > 1 then
        icon:SetQualityColor(Util.QualityColor(quality))
    else
        icon:SetQualityColor(1, 1, 1, 0.22)
    end
end

local CLASS_ORDER = { "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "SHAMAN", "MAGE", "WARLOCK", "DRUID" }
local CLASSES, CLASS_NAME = {}, {}
for _, token in ipairs(CLASS_ORDER) do
    local name = LOCALIZED_CLASS_NAMES_MALE[token] or token
    CLASSES[#CLASSES + 1] = { key = token, text = name }
    CLASS_NAME[token] = name
end

local TIERS = {
    { key = "ALL", text = "All tiers" },
    { key = "0", text = "Tier 0" },
    { key = "0.5", text = "Tier 0.5" },
    { key = "1", text = "Tier 1" },
    { key = "2", text = "Tier 2" },
    { key = "3", text = "Tier 3" },
}

local function TierText(tier)
    return L("Tier " .. tostring(tier))
end

local function SetName(row)
    if not row.displayName then
        local name = C_Item.GetItemSetInfo(row.setID)
        row.displayName = (type(name) == "string" and name ~= "" and name) or row.setName
    end
    return row.displayName
end

local function PieceSlot(itemID)
    return EquipSlotName(itemID) or ""
end

-- Hidden Forever tier items can have a different item ID from the established item with the same name.
-- Build a name index only when the detail panel is first used, then reuse existing verified loot/quest records.
local sourceNameIndex
local function AddSourceName(itemID)
    local name = Items.GetMeta(itemID) or Items.GetQuickInfo(itemID)
    if not name or name == "" then return end
    local ids = sourceNameIndex[name]
    if not ids then ids = { seen = {} }; sourceNameIndex[name] = ids end
    if ids.seen[itemID] then return end
    ids.seen[itemID] = true
    ids[#ids + 1] = itemID
end

local function BuildSourceNameIndex()
    if sourceNameIndex then return end
    sourceNameIndex = {}
    for _, inst in ipairs(LJ.Data.Instances or {}) do
        for _, itemID in ipairs(inst.trash or {}) do AddSourceName(itemID) end
        for _, boss in ipairs(inst.bosses or {}) do
            for _, itemID in ipairs(boss.loot or {}) do AddSourceName(itemID) end
        end
    end
    for itemID in pairs(Quests.rewardOf or {}) do AddSourceName(itemID) end
    for itemID in pairs(LJ.Data.Crafted or {}) do AddSourceName(itemID) end
end

local function SourceItemIDs(row)
    BuildSourceNameIndex()
    local ids, seen = { row.id }, { [row.id] = true }
    local meta = ITEM_META[row.id]
    if meta and meta.sourceItemID and not seen[meta.sourceItemID] then
        seen[meta.sourceItemID] = true
        ids[#ids + 1] = meta.sourceItemID
    end
    local name = meta and meta.name or Items.GetMeta(row.id) or Items.GetQuickInfo(row.id)
    local slot = CatalogSlotName(row.id)
    for _, itemID in ipairs((name and sourceNameIndex[name]) or {}) do
        if not seen[itemID] and (not slot or CatalogSlotName(itemID) == slot) then
            seen[itemID] = true
            ids[#ids + 1] = itemID
        end
    end
    return ids
end

local function TooltipItemID(row)
    local ids = SourceItemIDs(row)
    for index = 2, #ids do
        if Items.GetMeta(ids[index]) or Items.GetQuickInfo(ids[index]) then return ids[index] end
    end
    return ids[1] or row.id
end

local TIER05_QUEST_BY_SLOT = {
    INVTYPE_WRIST = "An Earnest Proposition",
    INVTYPE_WAIST = "Just Compensation", INVTYPE_HAND = "Just Compensation",
    INVTYPE_FEET = "Anthion's Parting Words", INVTYPE_LEGS = "Anthion's Parting Words",
    INVTYPE_SHOULDER = "Anthion's Parting Words",
    INVTYPE_HEAD = "Saving the Best for Last", INVTYPE_CHEST = "Saving the Best for Last",
    INVTYPE_ROBE = "Saving the Best for Last",
}

local function Tier05Quest(row)
    local meta = ITEM_META[row.id]
    local _, _, _, equipLoc = C_Item.GetItemInfoInstant(row.id)
    equipLoc = (equipLoc and equipLoc ~= "" and equipLoc) or (meta and meta.equipLoc)
    local questName = TIER05_QUEST_BY_SLOT[equipLoc]
    if not questName then return nil end

    local playerSide = LJ.Player and LJ.Player.faction == "Horde" and "H" or "A"
    local fallback
    for qid, quest in pairs(LJ.Data.Quests or {}) do
        if quest.name == questName and Quests.IsForClass(quest, row.class) then
            fallback = fallback or quest
            if Quests.IsForSide(quest, playerSide) then return Quests.Get(qid) end
        end
    end
    return fallback
end

local function FallbackName(setName, slot)
    if slot and slot ~= "" then return setName .. " · " .. slot end
    return setName
end

local function Records()
    local list = {}
    for _, set in ipairs(LJ.Data.TierSets.sets) do
        local setRow = { setID = set.id, tier = set.tier, class = set.class, setName = set.name }
        setRow.displayName = SetName(setRow)
        setRow.className = CLASS_NAME[setRow.class] or setRow.class
        setRow.tierName = TierText(setRow.tier)
        for order, itemID in ipairs(set.items) do
            local meta = ITEM_META[itemID]
            local infoID = (meta and meta.sourceItemID) or itemID
            local name = Items.GetQuickInfo(infoID)
            local quality = SetItemQuality(itemID, infoID, set.tier, meta)
            local slot = PieceSlot(itemID)
            list[#list + 1] = {
                id = itemID, setID = set.id, setName = setRow.displayName, tier = set.tier,
                tierName = setRow.tierName, class = set.class, className = setRow.className,
                name = name or (meta and meta.name) or FallbackName(setRow.displayName, slot),
                quality = quality,
                slot = slot, order = order,
            }
        end
    end
    return list
end

local function Passes(row, state)
    return (state.tier == "ALL" or state.tier == tostring(row.tier))
        and (state.class == "ALL" or state.class == row.class)
end

local function BySetOrder(a, b)
    if a.tier ~= b.tier then return a.tier < b.tier end
    if a.className ~= b.className then return a.className < b.className end
    if a.setName ~= b.setName then return a.setName < b.setName end
    return a.order < b.order
end

local SORTS = {
    { key = "tier", text = "Tier", column = 3, compare = BySetOrder },
    { key = "name", text = "Name", column = 1, compare = function(a, b)
        local an, bn = Items.GetQuickInfo(a.id), Items.GetQuickInfo(b.id)
        an, bn = an or a.name, bn or b.name
        if an ~= bn then return an < bn end
        return BySetOrder(a, b)
    end },
    { key = "slot", text = "Slot", column = 2, compare = function(a, b)
        if a.slot ~= b.slot then return a.slot < b.slot end
        return BySetOrder(a, b)
    end },
}

-- A piece is requested only as its row enters the visible area (or it becomes the selected detail).
-- Unrevealed records have no ItemSparse row in the current Forever build, so use their verified Item-table
-- icon/slot metadata and avoid repeatedly asking the client for data that does not exist yet.
local tierSetRequested = {}
local function LoadPiece(id)
    local meta = ITEM_META[id]
    if meta and meta.sourceItemID then return Items.Get(meta.sourceItemID) end
    if meta and not meta.revealed and not C_Item.IsItemDataCachedByID(id) then
        return { name = meta.name, quality = meta.quality, loaded = false }
    end
    local item = Items.Get(id)
    if meta and meta.revealed and not tierSetRequested[id] and not item.loaded and not item.failed then
        tierSetRequested[id] = true
        Items.Request(id)
    end
    return item
end

Kit.KINDS.dbTierPiece = {
    height = DB.ROW_HEIGHT,
    create = function(parent, sheet)
        local f = DB.CreateRow(parent)
        local cols = sheet.page.cols
        f.glow = f:CreateTexture(nil, "BACKGROUND", nil, 3)
        f.glow:SetTexture(Theme.TEX.glow)
        f.glow:SetBlendMode("ADD")
        f.glow:SetSize(50, 50)
        f.icon = Widgets.CreateItemIcon(f, DB.ICON)
        f.icon:SetPoint("LEFT", cols.pos[1], 1)
        f.icon:EnableMouse(false)
        f.glow:SetPoint("CENTER", f.icon, "CENTER")
        f.slot = DB.Cell(f, "bodySmall")
        f.tier = DB.Cell(f, "chip")
        return f
    end,
    fill = function(f, row)
        local page, cols = f.sheet.page, f.sheet.page.cols
        local item = LoadPiece(row.id)
        local quality = row.quality or (item.quality and item.quality > 1 and item.quality)
            or C_Item.GetItemQualityByID(row.id)
        local r, g, b = QualityColor(quality)
        SetPieceIcon(f.icon, row.id, quality)
        f.glow:SetVertexColor(r, g, b, quality and quality >= 2 and 0.4 or 0)
        f.name:SetText(item.name or row.name)
        f.name:SetTextColor(r, g, b)
        local slot = PieceSlot(row.id)
        if slot ~= "" then row.slot = slot end
        f.sub:SetText(row.setName .. " · " .. row.className)
        DB.PlaceName(f, DB.ICON)
        f.slot:SetText(row.slot)
        DB.PlaceCell(f, f.slot, 2)
        f.tier:SetText(row.tierName)
        DB.PlaceCell(f, f.tier, 3)
        f.selected = page.selected == row.id
        f.hovered = f:IsMouseOver()
        DB.RowVisual(f)
    end,
}

local HERO = 104
local function CreateDetail(page, panel)
    local hero = DB.Hero(panel, HERO)
    hero.icon = Widgets.CreateItemIcon(hero, 58)
    hero.icon:SetPoint("TOPLEFT", 18, -20)
    hero.name = Widgets.Text(hero, "titleSmall", C.white)
    hero.name:SetPoint("TOPLEFT", hero.icon, "TOPRIGHT", 14, -2)
    hero.name:SetPoint("RIGHT", -16, 0)
    hero.name:SetWordWrap(true)
    hero.name:SetMaxLines(2)
    hero.line = Widgets.Text(hero, "bodySmall", DB.TEXT)
    hero.line:SetPoint("TOPLEFT", hero.name, "BOTTOMLEFT", 0, -5)
    hero.line:SetPoint("RIGHT", -16, 0)
    page.hero = hero
    page.detailSheet = Kit.Sheet(panel, 5)
    page.detailSheet.scroll:SetPoint("TOPLEFT", 16, -(HERO + 2))
    page.detailSheet.scroll:SetPoint("BOTTOMRIGHT", -16, 16)
end

local function AddQuestSource(sheet, q)
    local start = q.start
    if start then
        local faction = q.side and Quests.SideText(q.side) or ""
        sheet:Add("where", { label = "Quest", glyph = "flag", name = start.name or q.giver or q.name,
            zone = faction, spot = start })
    end
    local status = Quests.GetStatus(q)
    local glyph, color = LJ.PaneQuests.StatusGlyph(status)
    sheet:Add("row", { glyph = glyph, glyphColor = color, text = q.name,
        sub = F("Level %s", q.level or "?"), onClick = function() DB.Go("quests", q.id) end })
end

local function FillDetail(page, row)
    local hero, sheet = page.hero, page.detailSheet
    sheet:Reset(272)
    hero:SetShown(row ~= nil)
    if not row then
        sheet:Add("empty", { title = L("No item picked"), text = L("Pick an item in the list to see where it drops."), glyph = "package" })
        sheet:Finish()
        return
    end

    local item = LoadPiece(row.id)
    local meta = ITEM_META[row.id]
    local quality = row.quality or (item.quality and item.quality > 1 and item.quality)
        or C_Item.GetItemQualityByID(row.id)
    local r, g, b = QualityColor(quality)
    SetPieceIcon(hero.icon, row.id, quality)
    hero.name:SetText(Util.Upper(item.name or row.name))
    hero.name:SetTextColor(math.min(1, r * 0.75 + 0.3), math.min(1, g * 0.75 + 0.3), math.min(1, b * 0.75 + 0.3))
    local facts = { row.className, row.tierName, row.setName }
    local slot = PieceSlot(row.id)
    if slot ~= "" then row.slot = slot end
    if row.slot ~= "" then facts[#facts + 1] = row.slot end
    if item.minLevel and item.minLevel > 1 then facts[#facts + 1] = F("Requires level %d", item.minLevel) end
    hero.line:SetText(table.concat(facts, " · "))
    hero.glow:SetVertexColor(r, g, b, quality and quality >= 2 and 0.28 or 0.1)

    local sources, mobs, random = {}, {}, nil
    local sourceSeen, mobSeen = {}, {}
    local quests, questSeen = {}, {}
    local requiredBy, requiredSeen = {}, {}
    local startQuests, startSeen = {}, {}
    local craftedText
    for _, sourceID in ipairs(SourceItemIDs(row)) do
        for _, source in ipairs(Items.GetSources(sourceID) or {}) do
            local key = source.inst .. ":" .. tostring(source.boss)
            if not sourceSeen[key] then sourceSeen[key] = true; sources[#sources + 1] = source end
        end
        local itemMobs, itemRandom = Items.GetWorldSources(sourceID)
        for _, drop in ipairs(itemMobs or {}) do
            local key = drop.mob and drop.mob.id
            if key and not mobSeen[key] then mobSeen[key] = true; mobs[#mobs + 1] = drop end
        end
        random = random or itemRandom
        for _, qid in ipairs(Quests.rewardOf[sourceID] or {}) do
            local q = Quests.Get(qid)
            if q and not questSeen[q.id] then questSeen[q.id] = true; quests[#quests + 1] = q end
        end
        for _, q in ipairs(Items.GetWorldQuestSources(sourceID) or {}) do
            if q and not questSeen[q.id] then questSeen[q.id] = true; quests[#quests + 1] = q end
        end
        for _, qid in ipairs(Quests.neededFor[sourceID] or {}) do
            local q = Quests.Get(qid)
            if q and not requiredSeen[q.id] then requiredSeen[q.id] = true; requiredBy[#requiredBy + 1] = q end
        end
        local started = Quests.startedBy[sourceID]
        local startQuest = started and Quests.Get(started)
        if startQuest and not startSeen[startQuest.id] then
            startSeen[startQuest.id] = true
            startQuests[#startQuests + 1] = startQuest
        end
        craftedText = craftedText or Items.GetCraftedText(sourceID) or LJ.BiS.FindCuratedSource(sourceID)
    end

    local total = #sources + #mobs + (random and 1 or 0)
    if total > 0 then
        sheet:Add("section", { text = L("Drops from"), count = total })
        for _, source in ipairs(sources) do
            local inst = LJ.instanceByKey[source.inst]
            if inst then
                local boss = source.boss > 0 and inst.bosses[source.boss] or nil
                if boss then
                    sheet:Add("dbSource", { text = boss.name, sub = inst.name,
                        boss = boss, inst = inst,
                        onClick = function() DB.Go("mobs", DB.BossID(inst.key, source.boss)) end })
                else
                    sheet:Add("dbSource", { text = L("Trash mobs"), sub = inst.name, emblem = "bag",
                        onClick = function() DB.Go("places", DB.InstanceID(inst.key)) end })
                end
            end
        end
        for _, drop in ipairs(mobs) do
            local mob = drop.mob
            local zone = Items.GetMobZone(mob)
            sheet:Add("dbSource", { text = mob.name,
                sub = (zone and (zone .. " · ") or "") .. F("Level %s", Util.LevelRange(mob.minLevel, mob.maxLevel)),
                display = mob.display, emblem = Theme.BossEmblem(mob), rare = mob.isRare,
                onClick = function() DB.Go("mobs", DB.WorldMobID(mob.id)) end })
        end
        if random then
            sheet:Add("dbSource", { text = L("Random world drop"), glyph = "globe",
                sub = F("Almost any mob of level %s", Util.LevelRange(random.minLevel, random.maxLevel)) })
        end
    end

    if #quests > 0 then
        sheet:Add("section", { text = L("Quest reward"), count = #quests })
        for _, q in ipairs(quests) do AddQuestSource(sheet, q) end
    end
    if #requiredBy > 0 then
        sheet:Add("section", { text = L("Quest"), count = #requiredBy })
        for _, q in ipairs(requiredBy) do AddQuestSource(sheet, q) end
    end
    if #startQuests > 0 then
        sheet:Add("section", { text = L("Quest") })
        for _, q in ipairs(startQuests) do AddQuestSource(sheet, q) end
    end
    local tierQuestShown = false
    if row.tier == 0.5 then
        local upgradeQuest = Tier05Quest(row)
        local alreadyShown = false
        if upgradeQuest then
            for _, q in ipairs(quests) do if q.id == upgradeQuest.id then alreadyShown = true; break end end
            if not alreadyShown then
                sheet:Add("section", { text = L("Quest reward") })
                AddQuestSource(sheet, upgradeQuest)
                tierQuestShown = true
            end
        end
    end
    if total == 0 and #quests == 0 and #requiredBy == 0 and #startQuests == 0 and not tierQuestShown then
        local known = craftedText or Items.GetCraftedText(row.id) or LJ.BiS.FindCuratedSource(row.id)
        sheet:Add("section", { text = L("Where it comes from") })
        if known then
            sheet:Add("text", { text = known, font = "bodySmall", color = C.text2, spacing = 3 })
        elseif row.tier >= 1 then
            sheet:Add("text", { text = L("This item is not in your game client yet. Its raid source will be added when the raid opens and can be verified."),
                font = "bodySmall", color = C.text2, spacing = 3 })
        elseif meta and not meta.revealed and not C_Item.IsItemDataCachedByID(row.id) then
            sheet:Add("text", { text = L("This item is not in your game client yet (datamined / upcoming)."),
                font = "bodySmall", color = C.text2, spacing = 3 })
        end
    end
    sheet:Finish(8)
end

local page = DB.Page({
    key = "sets", scope = "Tier Sets", placeholder = "Search items, slots, sources",
    looks = { "modern", "classic" },
    filterWidth = 150,
    sorts = SORTS,
    filters = {
        { key = "tier", label = "Tier", kind = "chips", stacked = true, options = TIERS },
        { key = "class", label = "Class", kind = "chips", stacked = true, options = (function()
            local options = { { key = "ALL", text = "All classes" } }
            for _, class in ipairs(CLASSES) do options[#options + 1] = class end
            return options
        end)() },
    },
    columns = { { title = "Item" }, { title = "Slot", width = 76 }, { title = "Tier", width = 50 } },
    rowKind = "dbTierPiece", icon = DB.ICON,
    OnRowEnter = function(f, row)
        if row then Widgets.ShowItemTooltip(f, TooltipItemID(row)) end
    end,
    Records = Records, Passes = Passes,
    SearchKey = function(row)
        local name = Items.GetQuickInfo(row.id) or row.name
        return DB.SearchKey(name, row.slot, row.setName, row.className, row.tierName, tostring(row.id))
    end,
    Find = function(id)
        for _, set in ipairs(LJ.Data.TierSets.sets) do
            for order, itemID in ipairs(set.items) do
                if itemID == id then
                    for _, row in ipairs(Records()) do
                        if row.id == id and row.setID == set.id then return row end
                    end
                    local name, quality = Items.GetQuickInfo(id)
                    local meta = ITEM_META[id]
                    local slot = PieceSlot(id)
                    return { id = id, setID = set.id, tier = set.tier, tierName = TierText(set.tier),
                        class = set.class, className = CLASS_NAME[set.class] or set.class,
                        setName = set.name, name = name or (meta and meta.name) or FallbackName(set.name, slot),
                        quality = quality or (meta and meta.quality), slot = slot, order = order }
                end
            end
        end
    end,
    CreateDetail = CreateDetail, FillDetail = FillDetail,
})

LJ:Listen("WINDOW_CLOSED", function() tierSetRequested = {} end)
