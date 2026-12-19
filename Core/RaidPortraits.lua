-- Resolve missing Forever boss portraits on demand. Never query all models at login.
local _, LJ = ...
local Portraits = {}
LJ.RaidPortraits = Portraits
local owners, started, queue = {}, {}, {}
for _, inst in ipairs(LJ.Data.Instances) do
    if inst.era == "forever" and (inst.kind == "raid" or inst.key == "BLACKMAW" or inst.key == "SHAPER") then
        for _, boss in ipairs(inst.bosses) do owners[boss] = inst end
    end
end
local model, working
local dirty, pending = {}, false
local function Readable(value)
    return not (issecretvalue and issecretvalue(value))
end
local function Notify(inst)
    dirty[inst.key] = true
    if pending then return end
    pending = true
    local function Flush()
        local keys = dirty
        dirty, pending = {}, false
        for key in pairs(keys) do LJ:Fire("RAID_PORTRAITS_UPDATED", key) end
    end
    if C_Timer and C_Timer.After then C_Timer.After(1.5, Flush) else Flush() end
end
local function Display(boss)
    if not boss.npc or not CreateFrame then return end
    local saved = LJ.db and LJ.db.gameTexts and LJ.db.gameTexts.enUS
    local id = saved and saved.npcDisplays and saved.npcDisplays[boss.npc]
    if Readable(id) and type(id) == "number" and id > 0 then return id end
    if not model then
        model = CreateFrame("PlayerModel", nil, UIParent)
        model:SetSize(1, 1)
        model:SetPoint("TOPLEFT", UIParent, "BOTTOMRIGHT")
    end
    if C_TooltipInfo and C_TooltipInfo.GetHyperlink then
        pcall(C_TooltipInfo.GetHyperlink, string.format("unit:Creature-0-0-0-0-%d-0000000000", boss.npc))
    end
    -- GetDisplayInfo can still contain the previous creature while the next
    -- model loads. Clearing first prevents that display from being cached.
    model:ClearModel()
    model:SetCreature(boss.npc)
    id = model:GetDisplayInfo()
    if Readable(id) and type(id) == "number" and id > 0 then return id end
end
local function Step()
    local task = table.remove(queue, 1)
    if not task then working = false return end
    local ok, display = pcall(Display, task.boss)
    if ok and display then
        task.boss.display = display
        Notify(task.inst)
    elseif task.tries < 3 then
        task.tries = task.tries + 1
        queue[#queue + 1] = task
    end
    if C_Timer and C_Timer.After then C_Timer.After(0.5, Step) else working = false end
end
function Portraits.Resolve(inst)
    if not inst or not (inst.kind == "raid" or inst.key == "BLACKMAW" or inst.key == "SHAPER")
        or inst.era ~= "forever" or started[inst] then return end
    started[inst] = true
    -- Encounter Journal supplies the display ID when the client exposes it.
    local journal = C_EncounterJournal and C_EncounterJournal.GetInstanceForGameMap
    local ok, journalID = false, nil
    if journal and inst.instanceIDs then ok, journalID = pcall(journal, inst.instanceIDs[1]) end
    if ok and Readable(journalID) and type(journalID) == "number" and journalID > 0 and EJ_GetEncounterInfoByIndex and EJ_GetCreatureInfo then
        local byNPC = {}
        for i = 1, 50 do
            local success, name, _, encounter = pcall(EJ_GetEncounterInfoByIndex, i, journalID)
            if not success or not Readable(name) or type(name) ~= "string" or not Readable(encounter)
                or type(encounter) ~= "number" then break end
            local found, npc, _, _, display = pcall(EJ_GetCreatureInfo, 1, encounter)
            if found and Readable(display) and type(display) == "number" and display > 0 then
                if Readable(npc) and type(npc) == "number" then byNPC[npc] = display end
            end
        end
        for _, boss in ipairs(inst.bosses) do
            if not boss.display then
                boss.display = (boss.npc and byNPC[boss.npc]) or nil
                if not boss.display then
                    for _, npc in ipairs(boss.npcIDs or {}) do
                        if byNPC[npc] then boss.display = byNPC[npc] break end
                    end
                end
            end
        end
    end
    for _, boss in ipairs(inst.bosses) do
        if not boss.display and boss.npc then queue[#queue + 1] = { boss = boss, inst = inst, tries = 1 } end
    end
    if not working and #queue > 0 then
        working = true
        if C_Timer and C_Timer.After then C_Timer.After(0, Step) else Step() end
    end
end
function Portraits.Get(boss)
    if boss and owners[boss] then Portraits.Resolve(owners[boss]) end
    return boss and boss.display
end
