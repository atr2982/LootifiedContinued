-- Lootified - is an item an upgrade for the character's active spec? One answer per item (its link: a random suffix
-- like "of the Bear" counts) for the box beside a loot roll, the box Alt+Click opens and the item tooltips
-- (UI/ItemCheckBox.lua, UI/Tooltip.lua). Sim (LJ.cdb.rating): what the sim found with what is worn now (this module's
-- own fights of the item, or those of the sim Best in Slot while the level and what is worn are the ones it fought
-- with), else the hidden ranking's estimate (Core/Scoring.lua). Percent: the spec's stat weights, as its Best in Slot
-- list, with the share the item adds to the whole gear (no item fights); the same share per sheet slot and for
-- whole sets (the pickers, the Best in Slot sheet). And what keeps the character from wearing it (its class, a
-- profession, its level). An item fights only on a press (the box's Sim, Alt+Click): against what is worn, in each
-- slot it goes in; the slot where it does more counts. Its numbers are kept per character and spec (LootifiedCharData.itemSims) with
-- the level and the gear they were fought with. No frames here.
local _, LJ = ...
local L, F = LJ.L, LJ.F

local Sim = LJ.Sim
local SimBiS = LJ.SimBiS
local Items = LJ.Items
local Player = LJ.Player
local Scoring = LJ.Scoring

local ItemCheck = {}
LJ.ItemCheck = ItemCheck

-- Loot-roll frames and item tooltips can ask for the same verdict several
-- times. Keep the equipped baseline and completed item verdicts while the
-- character's scoring state is unchanged; a new drop only needs its own score.
local shareCache, shareIndex, shareCacheCount = {}, {}, 0
local InvalidateItemComparison
local wornTotalCache = {}
local comparisonGeneration = 0
local SHARE_CACHE_LIMIT = 2048

local function ComparisonState(spec)
    return table.concat({ comparisonGeneration, spec.class or "", spec.key or "",
        Player.level or UnitLevel("player") or 1 }, ":")
end

local function ClearComparisonCaches()
    comparisonGeneration = comparisonGeneration + 1
    shareCache, shareIndex, shareCacheCount, wornTotalCache = {}, {}, 0, {}
end

-- The item of a link: its ID, the key of its numbers (the ID; with a random suffix "ID:suffix") and whether it has a
-- random suffix (the item string's seventh field, as Scoring.GetStatsForLink reads it).
local function Parse(link)
    local id = tonumber(link:match("item:(%d+)"))
    assert(id, "no item link: " .. link)
    local suffix = link:match("item:%d+:[^:]*:[^:]*:[^:]*:[^:]*:[^:]*:(%-?%d*)")
    if suffix and suffix ~= "" and suffix ~= "0" then return id, id .. ":" .. suffix, true end
    return id, tostring(id), false
end
ItemCheck.Parse = Parse

-- The sheet slots the simulator can fight an item in now: those of SimBiS.SheetSlots without the off hand beside a
-- two-hander in the main hand.
local function FightSlots(itemID)
    local mainHand = GetInventoryItemID("player", SimBiS.INV_SLOT.MAINHAND)
    local twoHand = mainHand and LJ.BiS.IsTwoHand(mainHand)
    local slots = {}
    for _, slot in ipairs(SimBiS.SheetSlots(itemID) or {}) do
        if not (slot == "OFFHAND" and twoHand) then slots[#slots + 1] = slot end
    end
    return slots
end

-- What the sim says about an item with what is worn now: { delta, err, slot (sheet slot) }; nil when it never fought
-- with what is worn now (its own fights first, then the sim Best in Slot's for an item without a random suffix: the
-- slot where it does more).
function ItemCheck.Number(link)
    local spec = Player:GetActiveSpec()
    if not (spec and LJ.UI.Sim.RanksItems(spec)) then return nil end
    local id, key, suffixed = Parse(link)
    local setup = SimBiS.Setup()
    local own = LJ.cdb.itemSims[spec.key]
    local e = own and own[key]
    if e and e.setup == setup and e.level == Player.level then return e end
    if suffixed then return nil end
    local rec = SimBiS.Get(spec)
    if not (rec and SimBiS.Fought(rec)) then return nil end
    local best
    for _, slot in ipairs(FightSlots(id)) do
        local row = SimBiS.SlotGain(spec, slot, id)
        if row and (not best or row.delta > best.delta) then
            best = { delta = row.delta, err = row.err, slot = slot }
        end
    end
    return best
end

-- The direction of a number: "up" (an upgrade: more than twice its error, SimBiS.Shows), "down" or "same".
function ItemCheck.Direction(n)
    if SimBiS.Shows(n.delta, n.err) then return "up" end
    if SimBiS.Shows(-n.delta, n.err) then return "down" end
    return "same"
end

-- The direction of a verdict by the stat weights (kind "stats"): "up", "down" or "same" (the share shown as +0.0 %);
-- without a share (an empty slot) up when it scores at all.
function ItemCheck.StatsDirection(v)
    if not v.pct then return v.better and "up" or "same" end
    if v.pct > 0 then return "up" end
    if v.pct < 0 then return "down" end
    return "same"
end

function ItemCheck.FormatPercent(value)
    if type(value) ~= "number" then return nil end
    local rounded = math.floor(math.abs(value) * 10 + 0.5) / 10
    local sign = value > 0 and "+" or value < 0 and "-" or ""
    if value ~= 0 and rounded == 0 then return sign .. "<0.1%" end
    return sign .. ("%.1f%%"):format(rounded)
end

-- Gear for a slot of the sheet (Scoring's slots: weapons, armor, rings ...); bags, shirts, tabards, ammo are none.
local function IsGear(equipLoc)
    return equipLoc == "INVTYPE_WEAPON" or Scoring.EQUIPLOC_SLOTS[equipLoc] ~= nil
end

-- Score a complete loadout with the same PawnForever hit-cap rule as an item
-- comparison. Individual item scores are assembled by Scoring.Score, then
-- their linear hit terms are replaced by the capped total hit value.
local function ScoreLoadout(spec, itemForSlot, linkForSlot, memo)
    local total, totalHit, dualWielding = 0, 0, false
    local mainID = itemForSlot("MAINHAND")
    local twoHand = mainID and LJ.BiS.IsTwoHand(mainID)
    for _, sheetSlot in ipairs(LJ.BiS.SLOTS) do
        local itemID = itemForSlot(sheetSlot)
        if itemID and not (sheetSlot == "OFFHAND" and twoHand) then
            local link = linkForSlot and linkForSlot(sheetSlot)
            local slotMemo = memo and memo[sheetSlot]
            local entry = slotMemo and slotMemo[itemID]
            if entry and entry.link ~= link then entry = nil end
            if not entry then
                local stats = link and Scoring.GetStatsForLink(link)
                if not (stats and next(stats)) then stats = Scoring.GetStats(itemID) end
                if not stats then return nil end
                local _, _, _, equipLoc, _, classID = C_Item.GetItemInfoInstant(itemID)
                local dataSlot
                if sheetSlot == "MAINHAND" then
                    dataSlot = LJ.BiS.IsTwoHand(itemID) and "TWOHAND" or "MAINHAND"
                elseif sheetSlot == "OFFHAND" then
                    dataSlot = "OFFHAND"
                elseif sheetSlot == "RANGED" then
                    dataSlot = LJ.BiS.ResolveDataSlot(spec, sheetSlot) or Scoring.EQUIPLOC_SLOTS[equipLoc]
                else
                    dataSlot = LJ.BiS.ResolveDataSlot(spec, sheetSlot) or sheetSlot
                end
                local score = Scoring.Score(itemID, spec, dataSlot, true, stats)
                if score == nil then return nil end
                entry = { link = link, score = score, hit = Scoring.HitStatPercent(stats, spec), weapon = classID == 2 }
                if memo then
                    slotMemo = slotMemo or {}
                    memo[sheetSlot] = slotMemo
                    slotMemo[itemID] = entry
                end
            end
            total = total + entry.score
            totalHit = totalHit + entry.hit
            if sheetSlot == "OFFHAND" and entry.weapon then dualWielding = true end
        end
    end

    local baseHit = memo and memo.baseHit
    if baseHit == nil then
        local equippedSlots = {}
        for slotID = 1, 18 do equippedSlots[#equippedSlots + 1] = slotID end
        baseHit = Scoring.HitContext(spec, equippedSlots, dualWielding)
        if memo then memo.baseHit = baseHit end
    end
    if baseHit == nil then return nil end
    local hitWeight = LJ.UpgradeScoring.Weights(spec).Hit or 0
    local beyond = dualWielding and 0.4 or 0
    local hitValue = Scoring.HitWorth(baseHit + totalHit, Scoring.HitCap(spec), beyond)
        - Scoring.HitWorth(baseHit, Scoring.HitCap(spec), beyond)
    return total - totalHit * hitWeight + hitValue * hitWeight
end
ItemCheck.ScoreLoadout = ScoreLoadout

-- The score of everything worn (every sheet slot), used as the empty-slot
-- percentage base and the baseline for a full Best in Slot loadout.
local function WornTotal(spec)
    if not spec then return nil end
    local state = ComparisonState(spec)
    local cached = wornTotalCache[state]
    if cached ~= nil then return cached end
    local total = ScoreLoadout(spec,
        function(slot) return Player:GetEquippedItemID(SimBiS.INV_SLOT[slot]) end,
        function(slot) return Player:GetEquippedLink(SimBiS.INV_SLOT[slot]) end)
    if total ~= nil then wornTotalCache[state] = total end
    return total
end
ItemCheck.WornTotal = WornTotal

-- The hidden ranking's estimate for an item (its stats from the link) against what is worn where it goes: better
-- (true when it scores above what is worn in one of its slots), the item worn there (the slot where it scores the
-- most above it) and what it adds to the whole gear in percent (WornTotal; nil when nothing worn scores); nil while
-- the stats of the item or of what is worn there are not known yet.
local function Estimate(spec, id, link, facts, comparisonOptions)
    local stats
    if link then stats = Scoring.GetStatsForLink(link)
    else stats = Scoring.GetCatalogStats(id) or Scoring.GetStats(id) end
    local hasSuffix
    if link then local _, _, suffix = Parse(link); hasSuffix = suffix end
    if (not stats or not next(stats)) and not hasSuffix then
        if Items.IsShipped(id) then
            stats = Scoring.GetStats(id)
        else
            stats = Scoring.GetCachedStats(id) or Items.GetKnownStats(id, {})
        end
    end
    if not (stats and next(stats)) then return nil end

    local loc = facts.equipLoc
    local isPairItem = facts.classID == 2 and (loc == "INVTYPE_2HWEAPON" or loc == "INVTYPE_WEAPON"
        or loc == "INVTYPE_WEAPONMAINHAND" or loc == "INVTYPE_WEAPONOFFHAND")
        or loc == "INVTYPE_SHIELD" or loc == "INVTYPE_HOLDABLE"
    if isPairItem then
        local equippedOnly = comparisonOptions and comparisonOptions.equippedOnly
        local pair = Scoring.CompareWeapon(id, spec, stats, loc, not equippedOnly)
        if not pair then return nil end
        local replacesSlot = pair.slot == "OFFHAND" and 17 or 16
        local replaces = Player:GetEquippedItemID(replacesSlot)
        local replacesLink = Player:GetEquippedLink(replacesSlot)
        local pct = pair.current > 0 and pair.delta / pair.current * 100
        if not pct and not equippedOnly then
            local total = WornTotal(spec)
            pct = total and total > 0 and pair.delta / total * 100 or nil
        end
        return pair.delta > 0, replaces, pct,
            pair.delta, pair.candidate, pair.current, pair.slot, replacesLink
    end

    local best, replaces, replacesLink, bestScore, bestWorn, bestSlot
    for _, dataSlot in ipairs(Scoring.GetItemSlots(facts, spec.class)) do
        local worn, wornID, wornLink, hitBase, dualWielding = Scoring.GetReplacementScore(spec, dataSlot)
        if worn == nil then return nil end
        if hitBase == nil then return nil end
        local score = Scoring.Score(id, spec, dataSlot, true, stats, hitBase, dualWielding)
        if not score then return nil end
        local margin = score - worn
        if not best or margin > best then
            best, replaces, replacesLink, bestScore, bestWorn, bestSlot = margin, wornID, wornLink, score, worn, dataSlot
        end
    end
    if not best then return nil end
    local pct
    if bestWorn > 0 then
        pct = best / bestWorn * 100
    else
        local total = not (comparisonOptions and comparisonOptions.equippedOnly) and WornTotal(spec)
        pct = total and total > 0 and best / total * 100 or nil
    end
    return best > 0, replaces, pct,
        best, bestScore, bestWorn, bestSlot, replacesLink
end

-- An item by the stat weights of a spec (Percent: the tooltips and the boxes):
-- { better, pct, replaces } as Estimate gives them; nil while its stats or those of what is worn there are not known.
local function ShareItem(spec, link, id, comparisonOptions)
    if not spec then return nil end
    local state = ComparisonState(spec)
    local byLink = shareCache[state]
    local cacheLink = link and (comparisonOptions and comparisonOptions.equippedOnly and ("roll:" .. link) or link) or id
    local cached = byLink and byLink[cacheLink]
    if cached ~= nil then return cached end
    local _, _, _, equipLoc, _, classID, subclassID = C_Item.GetItemInfoInstant(link or id)
    local facts = { id = id, equipLoc = equipLoc, classID = classID, subclassID = subclassID }
    if not Player:CanClassUse(facts, spec.class) then return nil end
    local better, replaces, pct, points, score, current, slot, replacesLink = Estimate(spec, id, link, facts, comparisonOptions)
    if better == nil then return nil end
    local result = { better = better, pct = pct, points = points, score = score, current = current,
        empty = replaces == nil, replaces = replaces, replacesLink = replacesLink, slot = slot }
    byLink = byLink or {}
    shareCache[state] = byLink
    byLink[cacheLink] = result
    local index = shareIndex[id] or {}
    shareIndex[id] = index
    index[#index + 1] = { state = state, key = cacheLink }
    shareCacheCount = shareCacheCount + 1
    if shareCacheCount > SHARE_CACHE_LIMIT then
        shareCache, shareIndex, shareCacheCount = {}, {}, 0
    end
    return result
end

function ItemCheck.Share(spec, link, comparisonOptions)
    if type(link) ~= "string" or LJ.Util.IsSecret(link) then return nil end
    local id = Parse(link)
    return ShareItem(spec, link, id, comparisonOptions)
end

-- Dungeon and quest catalog entries have no random suffix. Compare their
-- current item stats directly without constructing a tooltip link per row.
function ItemCheck.ShareItem(spec, id)
    if type(id) ~= "number" then return nil end
    return ShareItem(spec, nil, id)
end

-- Warm the small equipped baseline before loot popups can arrive. If a scoring
-- input changes, invalidate immediately and rebuild outside combat when possible.
local function ContextChanged()
    ClearComparisonCaches()
end

for _, message in ipairs({ "EQUIPMENT_CHANGED", "PLAYER_CHANGED", "SPEC_CHANGED",
    "CONTENT_AVAILABILITY_CHANGED", "SCORING_CONTEXT_CHANGED", "BAGS_CHANGED" }) do
    LJ:Listen(message, ContextChanged)
end
for _, event in ipairs({ "PLAYER_EQUIPMENT_CHANGED", "BAG_UPDATE_DELAYED", "PLAYER_TALENT_UPDATE", "TRAIT_CONFIG_UPDATED",
    "TRAIT_CONFIG_LIST_UPDATED" }) do
    LJ:On(event, ContextChanged)
end
LJ:On("PLAYER_ENTERING_WORLD", ContextChanged)
local function ItemChanged(_, itemID)
    if not itemID then return end
    InvalidateItemComparison(itemID)
    for slotID = 1, 18 do
        if Player:GetEquippedItemID(slotID) == itemID then
            ClearComparisonCaches()
            break
        end
    end
end
LJ:Listen("ITEM_DATA_UPDATED", ItemChanged)
LJ:Listen("ITEM_STATS_CHANGED", ItemChanged)

-- An item in a sheet slot by a spec's stat weights against what is worn in that slot (a two-hander in the main hand:
-- against both hands): its gain relative to the replaced item, matching item tooltips; use whole-gear share only when
-- the slot's current score is zero. 0 for what is worn there, nil when the stats are not known yet.
function ItemCheck.SlotShare(spec, slot, id)
    if id == GetInventoryItemID("player", SimBiS.INV_SLOT[slot]) then return 0 end
    local share = ItemCheck.Share(spec, Items.GetLink(id))
    return share and share.pct or nil
end

-- The weapon picker can show one hand at a time. Compare those rows only with
-- the matching equipped slot; TWOHAND replaces the equipped weapon setup.
function ItemCheck.SlotShareForSlot(spec, slot, id)
    local invSlot = slot == "TWOHAND" and 16 or SimBiS.INV_SLOT[slot]
    if not invSlot or id == GetInventoryItemID("player", invSlot) then return nil end
    if slot == "OFFHAND" and not GetInventoryItemID("player", 17) then return nil end
    local current, _, _, hitBase, dualWielding = Scoring.GetReplacementScore(spec, slot)
    if current == nil or current <= 0 or hitBase == nil then return nil end
    local stats = Scoring.GetStats(id)
    if not stats then return nil end
    local score = Scoring.Score(id, spec, slot, true, stats, hitBase, dualWielding)
    if score == nil then return nil end
    return (score - current) / current * 100
end

-- A set by a spec's stat weights against what is worn, in percent (Percent: the Best in Slot sheet; the
-- weights add up, so it is the set's own share, no estimate): pick(slot) gives its item of a sheet slot (none beside a
-- two-hander in its main hand); nil while the stats of an item are not known yet or nothing worn scores.
function ItemCheck.SetShare(spec, pick)
    local worn = WornTotal(spec)
    if not worn or worn <= 0 then return nil end
    local set = ScoreLoadout(spec, pick)
    if set == nil then return nil end
    return (set - worn) / worn * 100
end

-- The verdict on an item for the active spec; nil without a spec or for things that are not gear. { kind, ... }:
--   "worn": the character wears it;
--   "cannot": why (its class cannot use it, an off-hand weapon without Dual Wield, a profession it lacks, armor lighter
--     than a tank wears: LJ.BiS.ArmorFits);
--   "level": level (the level it can be worn from);
--   "sim": delta, err, slot (what the sim found, ItemCheck.Number);
--   "estimate": better (the hidden ranking's estimate, not simmed yet);
--   "stats": better, pct (Percent: the stat weights decide; pct: what it adds to the whole gear, nil while nothing worn
--     scores);
--   "unknown": not simmed and no estimate yet (the game has not all data of the item or of what is worn there).
-- sim, estimate, stats and unknown also have replaces (the item worn where it goes, nil: that slot is empty); all but
-- stats canSim (the simulator plays the spec and has a slot to fight it in; never with Percent).
function ItemCheck.Get(link, comparisonOptions)
    local spec = Player:GetActiveSpec()
    if not spec then return nil end
    local id = Parse(link)
    local _, _, subType, equipLoc, _, classID, subclassID = C_Item.GetItemInfoInstant(link)
    if not IsGear(equipLoc) then return nil end
    if C_Item.IsEquippedItem(id) then return { kind = "worn" } end
    local facts = { id = id, equipLoc = equipLoc, classID = classID, subclassID = subclassID }
    if not Player:CanClassUse(facts, spec.class) then
        if not Items.IsClassAllowed(id, spec.class) then return { kind = "cannot", why = L("Only other classes can use it.") } end
        if equipLoc == "INVTYPE_WEAPONOFFHAND" and not Player:CanDualWield(spec.class) then
            return { kind = "cannot", why = L("You cannot dual wield.") }
        end
        return { kind = "cannot", why = F(L("%s: your class cannot use it."), subType) }
    end
    local linkStats = Scoring.GetStatsForLink(link)
    if not Scoring.IsSpecEligible(id, spec, Scoring.EQUIPLOC_SLOTS[equipLoc], linkStats) then
        return { kind = "cannot", why = L("This item has caster effects that Feral form cannot use.") }
    end
    local skill = Scoring.MissingSkill(id)
    if skill then return { kind = "cannot", why = skill } end
    -- Compare future-level drops too: the tooltip's percentage is useful before the item can be equipped.
    -- Keep the actual armor-training restriction, since that is class usability rather than item level.
    local armorLevel = classID == 4 and Player.ARMOR[spec.class][subclassID]
    if armorLevel and armorLevel > Player.level then return { kind = "level", level = armorLevel } end
    if not LJ.BiS.ArmorFits(spec, id, Player.level) then
        return { kind = "cannot", why = L("Tanks wear their heaviest armor.") }
    end

    local slots = FightSlots(id)
    if (comparisonOptions and comparisonOptions.equippedOnly) or not LJ.UI.Sim.RanksItems(spec) then
        local verdict = LJ.UpgradeScoring.Check(link, spec, comparisonOptions)
        if verdict == nil or verdict == false then
            return { kind = "unknown", canSim = false,
                replaces = slots[1] and GetInventoryItemID("player", SimBiS.INV_SLOT[slots[1]]) }
        end
        local showRollGain = comparisonOptions and comparisonOptions.equippedOnly
        return { kind = "stats", better = verdict.upgrade,
            pct = (verdict.upgrade or showRollGain) and verdict.gain or nil,
            gainText = (verdict.upgrade or showRollGain) and LJ.UpgradeScoring.GainText(verdict) or nil,
            replaces = verdict.slot and GetInventoryItemID("player", verdict.slot), verdict = verdict }
    end
    local canSim = LJ.UI.Sim.Model(spec) ~= nil and #slots > 0
    local n = ItemCheck.Number(link)
    if n then
        return { kind = "sim", delta = n.delta, err = n.err, slot = n.slot, canSim = canSim,
            replaces = GetInventoryItemID("player", SimBiS.INV_SLOT[n.slot]) }
    end
    local better, replaces = Estimate(spec, id, link, facts)
    if better ~= nil then return { kind = "estimate", better = better, replaces = replaces, canSim = canSim } end
    return { kind = "unknown", canSim = canSim,
        replaces = slots[1] and GetInventoryItemID("player", SimBiS.INV_SLOT[slots[1]]) }
end

InvalidateItemComparison = function(itemID)
    local entries = shareIndex[itemID]
    if not entries then return end
    for _, entry in ipairs(entries) do
        local byLink = shareCache[entry.state]
        if byLink and byLink[entry.key] then
            byLink[entry.key] = nil
            shareCacheCount = shareCacheCount - 1
        end
    end
    shareIndex[itemID] = nil
end

---------------------------------------------------------------------------
-- Fighting an item
---------------------------------------------------------------------------
-- The item fighting now (one at a time): { key, link, progress (0-1), gear, level }; nil when none fights.
ItemCheck.running = nil
-- Why the last press of an item did not fight: [key] = text for the player.
ItemCheck.problems = {}

-- Keeps what an item did in the slot where it did more, with the gear and level it fought with; the spec's numbers of
-- other gear or another level go (they no longer count).
local function Save(spec, key, row, slot, run)
    local list = LJ.cdb.itemSims[spec.key] or {}
    for k, e in pairs(list) do
        if e.setup ~= run.setup or e.level ~= run.level then list[k] = nil end
    end
    list[key] = { delta = row.delta, err = row.err, slot = slot, setup = run.setup, level = run.level }
    LJ.cdb.itemSims[spec.key] = list
end

local function Problem(key, text)
    ItemCheck.problems[key] = text
    LJ:Fire("ITEM_CHECK_CHANGED")
end

-- Fights an item (link) against what is worn: Sim.Jobs.FIGHTS fights in each slot it goes in (Sim.Jobs.ItemGain),
-- once the game has the data of the item and of everything worn; keeps the slot where it does more (ItemCheck.Number
-- has it). The press of a box's Sim or Alt+Click (the sim speed is picked: UI.SimSpeed); another item's press or
-- another sim takes its place. A character that cannot be read (in combat, no weapon ...) or an item the game has no
-- data of leaves its text in ItemCheck.problems.
function ItemCheck.Start(link)
    local spec = Player:GetActiveSpec()
    local model = assert(LJ.UI.Sim.Model(spec), "the simulator does not play the active spec")
    local id, key = Parse(link)
    ItemCheck.problems[key] = nil
    local slots = FightSlots(id)
    assert(#slots > 0, "no slot to fight item " .. id .. " in")
    local function Fight(gear)
        local stats = Scoring.GetStatsForLink(link)
        if not stats then
            Problem(key, L("The game has no data of this item yet: press Sim again in a moment."))
            return
        end
        local ok, char = pcall(Sim.Character.Read, model, spec.key)
        if not ok then
            Problem(key, LJ.UI.Sim.ProblemText(char))
            return
        end
        char.slotStats = gear
        local inv = {}
        for i, slot in ipairs(slots) do inv[i] = SimBiS.INV_SLOT[slot] end
        local run = { key = key, link = link, progress = 0, setup = SimBiS.Setup(), level = Player.level }
        ItemCheck.running = run
        local db = LJ.db.sim
        Sim.Jobs.Start(Sim.Jobs.ItemGain(char, model, { length = db.length, levelOffset = db.target }, Sim.Jobs.FIGHTS,
            id, stats, inv), function(p)
            run.progress = p
            -- a message per percent (the boxes show it)
            local pct = math.floor(p * 100)
            if pct ~= run.shown then
                run.shown = pct
                LJ:Fire("ITEM_CHECK_PROGRESS")
            end
        end, function(result, err)
            if ItemCheck.running ~= run then return end
            ItemCheck.running = nil
            if err then
                Problem(key, F(L("The simulator stopped: %s"), (tostring(err):gsub("^.-:%d+: ", ""))))
                return
            end
            local best, slot
            for i, row in ipairs(result.rows) do
                if not row.failed and (not best or row.delta > best.delta) then best, slot = row, slots[i] end
            end
            if best then
                Save(spec, key, best, slot, run)
            else
                ItemCheck.problems[key] = F(L("The simulator stopped: %s"), result.rows[1].failed)
            end
            LJ:Fire("ITEM_CHECK_CHANGED")
        end, function()
            if ItemCheck.running == run then
                ItemCheck.running = nil
                LJ:Fire("ITEM_CHECK_CHANGED")
            end
        end, true)
        LJ:Fire("ITEM_CHECK_CHANGED")
    end
    -- the item's own data first (its stats), then what is worn
    if Scoring.GetStatsForLink(link) then
        SimBiS.WhenGearRead(Fight)
    else
        Items.Request(id, function() SimBiS.WhenGearRead(Fight) end, true)
    end
end

-- Stops the item fighting now (its numbers are not kept).
function ItemCheck.Stop()
    if ItemCheck.running then Sim.Jobs.Cancel() end
end
