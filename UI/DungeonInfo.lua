-- The small run summary shown inside a dungeon. It only reads the player's XP and money totals,
-- the group's alive state, and encounter events; it never invokes Lootified's gear scorer.
local _, LJ = ...
local L = LJ.L
local Widgets, Theme = LJ.Widgets, LJ.Theme
local C = Theme.COLORS

local Info = {}
LJ.DungeonInfo = Info

local WIDTH, HEAD_H, ROW_H, MAX_VISIBLE_BOSSES = 310, 38, 23, 10
local CONTENT_GAP = 6
local STALE_RUN_SECONDS = 4 * 60 * 60
local frame, rows, driver = nil, {}, nil
local currentInstance, currentRun, previewInstance
local lastXP, lastMoney, nextDeathScan = nil, nil, 0
local clockElapsed = 0
local merchantOpen = false
local formatDuration
local resetCurrentRun

local function settings()
    LJ.cdb.dungeonInfo = type(LJ.cdb.dungeonInfo) == "table" and LJ.cdb.dungeonInfo or {}
    return LJ.cdb.dungeonInfo
end

local function readable(value)
    if value == nil then return false end
    if issecretvalue then
        local ok, secret = pcall(issecretvalue, value)
        if not ok or secret then return false end
    end
    return true
end

local function safeCall(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c, d, e, f, g, h, i, j = pcall(fn, ...)
    if ok then return a, b, c, d, e, f, g, h, i, j end
end

local function norm(text)
    if not readable(text) or type(text) ~= "string" then return "" end
    return text:lower():gsub("[%s%p]", "")
end

local function matchesBossName(boss, wantedName)
    if wantedName == "" then return false end
    if wantedName == norm(boss.name) or wantedName == norm(boss.englishName) then return true end
    for _, alias in ipairs(boss.encounterNames or {}) do
        if wantedName == norm(alias) then return true end
    end
    return false
end

local function dungeonList()
    return LJ.instancesByKind and LJ.instancesByKind.dungeon or LJ.Data.Instances or {}
end

local function findDungeon(name, mapID)
    local key = norm(name)
    if key ~= "" then
        for _, inst in ipairs(dungeonList()) do
            if inst.kind == "dungeon" and (norm(inst.name) == key or norm(inst.englishName) == key) then
                return inst
            end
        end
    end
    -- Forever's GetInstanceInfo instanceID is the instance map ID. Use it only when unique;
    -- several wings/sub-dungeons can share an ID in Lootified's catalog.
    if readable(mapID) and type(mapID) == "number" then
        local found
        for _, inst in ipairs(dungeonList()) do
            if inst.kind == "dungeon" then
                for _, id in ipairs(inst.instanceIDs or {}) do
                    if id == mapID then
                        if found then return nil end
                        found = inst
                    end
                end
            end
        end
        return found
    end
end

local function context()
    local name, instanceType, _, _, _, _, _, mapID = safeCall(GetInstanceInfo)
    if not readable(instanceType) or instanceType ~= "party" then return nil end
    return findDungeon(name, mapID)
end

local function now()
    return safeCall(GetServerTime) or safeCall(time) or 0
end

local function readXP()
    local level = safeCall(UnitLevel, "player")
    local xp = safeCall(UnitXP, "player")
    local maxXP = safeCall(UnitXPMax, "player")
    if not (readable(level) and readable(xp) and readable(maxXP)) then return nil end
    if type(level) ~= "number" or type(xp) ~= "number" or type(maxXP) ~= "number" then return nil end
    return { level = level, xp = xp, max = maxXP }
end

local function readMoney()
    local money = safeCall(GetMoney)
    if readable(money) and type(money) == "number" then return money end
end

local function groupUnits()
    local units = { "player" }
    local count = safeCall(GetNumGroupMembers) or 0
    if not readable(count) or type(count) ~= "number" then count = 0 end
    local inRaid = safeCall(IsInRaid)
    if readable(inRaid) and inRaid == true then
        for i = 1, math.min(count, 40) do units[#units + 1] = "raid" .. i end
    else
        for i = 1, math.min(math.max(count - 1, 0), 4) do units[#units + 1] = "party" .. i end
    end
    return units
end

local function isDead(unit)
    local dead = safeCall(UnitIsDeadOrGhost, unit)
    if not readable(dead) or type(dead) ~= "boolean" or not dead then return false end
    local feign = safeCall(UnitIsFeignDeath, unit)
    return not (readable(feign) and feign == true)
end

local function initialDeadSet()
    local dead = {}
    for _, unit in ipairs(groupUnits()) do
        local guid = safeCall(UnitGUID, unit)
        if readable(guid) and type(guid) == "string" and isDead(unit) then dead[guid] = true end
    end
    return dead
end

local function createRun(inst)
    local store = LJ.cdb.dungeonInfo
    clockElapsed = 0
    currentRun = {
        key = inst.key,
        started = now(),
        lastSeen = now(),
        leftAt = nil,
        elapsed = 0,
        active = true,
        xp = 0,
        gold = 0,
        deaths = 0,
        dead = initialDeadSet(),
        killed = {},
        npcKills = {},
        encounterIDs = {},
        hidden = false,
    }
    store.runs = type(store.runs) == "table" and store.runs or {}
    store.runs[inst.key] = currentRun
    store.run = currentRun
    lastXP, lastMoney = readXP(), readMoney()
end

local function resumeRun(inst)
    local store = settings()
    store.runs = type(store.runs) == "table" and store.runs or {}
    local stored = store.runs[inst.key]
    if type(stored) ~= "table" and type(store.run) == "table" and store.run.key == inst.key then
        stored = store.run
    end
    if type(stored) == "table" and stored.key == inst.key and type(stored.started) == "number" then
        -- The client does not expose a reliable instance-copy/reset identifier.
        -- Treat a run unseen for four hours as stale so an automatic instance
        -- expiration cannot resurrect old boss clears on the next visit.
        local lastActivity = type(stored.leftAt) == "number" and stored.leftAt
            or (type(stored.lastSeen) == "number" and stored.lastSeen or stored.started)
        local currentTime = now()
        if currentTime >= lastActivity and currentTime - lastActivity >= STALE_RUN_SECONDS then
            store.runs[inst.key] = nil
            if store.run == stored then store.run = nil end
            stored = nil
        end
    end
    if type(stored) == "table" and stored.key == inst.key and type(stored.started) == "number" then
        clockElapsed = 0
        currentRun = stored
        store.runs[inst.key] = currentRun
        store.run = currentRun
        -- Older saved runs only have a wall-clock start timestamp. Convert them once;
        -- live display updates use accumulated frame time below.
        if type(currentRun.elapsed) ~= "number" then
            currentRun.elapsed = math.max(0, now() - currentRun.started)
        end
        currentRun.dead = type(currentRun.dead) == "table" and currentRun.dead or {}
        currentRun.killed = type(currentRun.killed) == "table" and currentRun.killed or {}
        currentRun.npcKills = type(currentRun.npcKills) == "table" and currentRun.npcKills or {}
        currentRun.encounterIDs = type(currentRun.encounterIDs) == "table" and currentRun.encounterIDs or {}
        currentRun.active = true
        currentRun.lastSeen = now()
        currentRun.leftAt = nil
        lastXP, lastMoney = readXP(), readMoney()
        return true
    end
    createRun(inst)
    return false
end

local function isCurrentRunDisplayed()
    return frame and frame:IsShown() and currentRun and currentRun.active and currentInstance
        and currentRun.key == currentInstance.key and not previewInstance
end

local function advanceRunClock(elapsed)
    if not (currentRun and currentRun.active) then return end
    clockElapsed = clockElapsed + (elapsed or 0)
    if clockElapsed < 1 then return end

    local wholeSeconds = math.floor(clockElapsed)
    clockElapsed = clockElapsed - wholeSeconds
    currentRun.elapsed = (currentRun.elapsed or 0) + wholeSeconds
    currentRun.lastSeen = now()
    if isCurrentRunDisplayed() then
        frame.time:SetText(formatDuration(currentRun.elapsed))
    end
end

local function ensureFrame()
    if frame then return end
    frame = CreateFrame("Frame", "LootifiedDungeonInfo", UIParent)
    frame:SetScript("OnUpdate", function(_, elapsed)
        if isCurrentRunDisplayed() then advanceRunClock(elapsed) end
    end)
    frame:SetWidth(WIDTH)
    frame:SetFrameStrata("DIALOG")
    frame:SetFrameLevel(80)
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    local position = settings().position
    if type(position) == "table" and type(position.point) == "string" and type(position.relativePoint) == "string"
        and type(position.x) == "number" and type(position.y) == "number" then
        frame:SetPoint(position.point, UIParent, position.relativePoint, position.x, position.y)
    else
        frame:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -24, -145)
    end
    frame.fill = Widgets.CreateBox(frame, "BACKGROUND", -2, 10)
    frame.ring = Widgets.CreateBox(frame, "BACKGROUND", -1, 10, true)
    local function styleBackground()
        frame.fill:SetGradient("VERTICAL", C.winTop, C.winBottom)
        frame.ring:SetColor(Theme.IsClassic() and Theme.HEARTH.windowBorder or Theme.PANE.windowBorder)
    end
    styleBackground()

    frame.header = CreateFrame("Frame", nil, frame)
    frame.header:SetPoint("TOPLEFT", 12, -8)
    frame.header:SetPoint("TOPRIGHT", -8, -8)
    frame.header:SetHeight(HEAD_H)
    frame.header:EnableMouse(true)
    frame.header:RegisterForDrag("LeftButton")
    frame.header:SetScript("OnDragStart", function() frame:StartMoving() end)
    frame.header:SetScript("OnDragStop", function()
        frame:StopMovingOrSizing()
        local point, _, relativePoint, x, y = frame:GetPoint(1)
        settings().position = { point = point, relativePoint = relativePoint, x = x, y = y }
    end)
    frame.headerDivider = Widgets.Solid(frame, "BORDER", 0, C.white, 0.22)
    frame.headerDivider:SetHeight(1)
    frame.headerDivider:SetPoint("TOPLEFT", frame, "TOPLEFT", 12, -(HEAD_H + 8))
    frame.headerDivider:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -12, -(HEAD_H + 8))
    frame.title = Widgets.Text(frame.header, "titleSmall", C.title)
    frame.title:SetPoint("LEFT", 0, 1)
    frame.count = Widgets.Text(frame.header, "bodySmall", C.okText, "OVERLAY", "RIGHT")
    frame.count:SetPoint("RIGHT", -34, 1)
    frame.close = Widgets.CreateButton(frame.header, nil, "icon", "close", 24, 24)
    frame.close:SetPoint("RIGHT", 0, 0)
    Widgets.SetTooltip(frame.close, "Close", "Close the dungeon run summary.", "ANCHOR_BOTTOM")
    frame.close:SetScript("OnClick", function()
        local key = (previewInstance and previewInstance.key) or (currentInstance and currentInstance.key)
        if not previewInstance and currentRun and currentInstance and currentRun.key == currentInstance.key then currentRun.hidden = true end
        previewInstance = nil
        frame:Hide()
        if key then LJ:Fire("DUNGEON_INFO_VISIBILITY_CHANGED", key) end
    end)
    frame.reset = Widgets.CreateButton(frame.header, nil, "ghost", "reset", 24, 24)
    frame.reset:SetPoint("RIGHT", frame.close, "LEFT", -4, 0)
    Widgets.SetTooltip(frame.reset, "Reset run", nil, "ANCHOR_BOTTOM")
    frame.reset:SetScript("OnClick", function()
        if resetCurrentRun then resetCurrentRun() end
    end)
    frame.count:ClearAllPoints()
    frame.count:SetPoint("RIGHT", frame.reset, "LEFT", -8, 1)

    frame.dungeon = Widgets.Text(frame, "body", C.text1)
    frame.dungeon:SetPoint("TOPLEFT", 14, -(HEAD_H + 10 + CONTENT_GAP))
    frame.dungeon:SetWidth(WIDTH - 115)
    frame.time = Widgets.Text(frame, "bodySmall", C.text3, "OVERLAY", "RIGHT")
    frame.time:SetPoint("TOPRIGHT", -14, -(HEAD_H + 11 + CONTENT_GAP))
    frame.stats = {}
    local statLabels = { "Deaths", "XP earned", "Gold earned" }
    for i, text in ipairs(statLabels) do
        local group = CreateFrame("Frame", nil, frame)
        group:SetPoint("TOPLEFT", 14 + (i - 1) * 96, -(HEAD_H + 31 + CONTENT_GAP))
        group:SetSize(94, 30)
        group.label = Widgets.Text(group, "small", C.text4)
        group.label:SetPoint("TOPLEFT")
        group.label:SetWidth(94)
        group.value = Widgets.Text(group, "bodySmall", C.text2)
        group.value:SetPoint("TOPLEFT", 0, -13)
        group.value:SetWidth(94)
        frame.stats[i] = group
    end
    frame.line = LJ.Kit.FadeLine(frame, 0.55)
    frame.line:SetPoint("TOPLEFT", 12, -(HEAD_H + 67 + CONTENT_GAP))
    frame.line:SetPoint("TOPRIGHT", -12, -(HEAD_H + 67 + CONTENT_GAP))
    frame.bossTitle = Widgets.Text(frame, "small", C.text4)
    frame.bossTitle:SetPoint("TOPLEFT", 14, -(HEAD_H + 77 + CONTENT_GAP))
    frame.bossTitle:SetText(L("Bosses"))
    frame.bossScroll, frame.bossContent = Widgets.CreateScrollArea(frame, 3)
    frame.bossScroll:SetPoint("TOPLEFT", frame, "TOPLEFT", 14, -(HEAD_H + 90 + CONTENT_GAP))
    frame.bossScroll:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -18, -(HEAD_H + 90 + CONTENT_GAP))
end

local function bossList(inst)
    local list = {}
    for index, boss in ipairs(inst.bosses or {}) do
        local ringOfLawEncounter = inst.key == "BRD" and boss.npc
            and ((boss.npc >= 9027 and boss.npc <= 9032) or boss.npc == 16059)
        if not boss.rare and not ringOfLawEncounter then
            list[#list + 1] = { boss = boss, sourceIndex = index }
        end
    end
    return list
end

local function addBossRow(index)
    local row = CreateFrame("Frame", nil, frame.bossContent)
    row:SetHeight(ROW_H)
    row.number = Widgets.Text(row, "small", C.text4, "OVERLAY", "RIGHT")
    row.number:SetPoint("LEFT", 0, 0)
    row.number:SetWidth(22)
    row.name = Widgets.Text(row, "bodySmall", C.text2)
    row.name:SetPoint("LEFT", row.number, "RIGHT", 8, 0)
    row.name:SetPoint("RIGHT", -2, 0)
    rows[index] = row
    return row
end

formatDuration = function(seconds)
    seconds = math.max(0, math.floor(seconds or 0))
    local h, m, s = math.floor(seconds / 3600), math.floor(seconds % 3600 / 60), seconds % 60
    return ("%02d:%02d:%02d"):format(h, m, s)
end

local function formatNumber(value)
    value = math.max(0, math.floor(value or 0))
    local result = safeCall(BreakUpLargeNumbers, value)
    if type(result) == "string" then return result end
    result = tostring(value):reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
    return result
end

local function render(inst, run)
    if not (frame and inst) then return end
    local bosses = bossList(inst)
    local killed = run and run.killed or {}
    local complete = 0
    for _, entry in ipairs(bosses) do if killed[entry.sourceIndex] then complete = complete + 1 end end
    frame.title:SetText(L("Dungeon Info"))
    frame.count:SetText(complete .. "/" .. #bosses)
    local savedPreviewRun = previewInstance and settings().runs and settings().runs[inst.key]
    if type(savedPreviewRun) ~= "table" and previewInstance and settings().run and settings().run.key == inst.key then
        savedPreviewRun = settings().run
    end
    frame.reset:SetShown((run ~= nil and currentRun == run and run.active and not previewInstance)
        or (previewInstance and type(savedPreviewRun) == "table"))
    frame.dungeon:SetText(inst.name or "")
    frame.time:SetText(formatDuration(run and run.elapsed or 0))
    frame.stats[1].label:SetText(L("Deaths"))
    frame.stats[1].value:SetText(tostring(run and run.deaths or 0))
    frame.stats[2].label:SetText(L("XP earned"))
    frame.stats[2].value:SetText(formatNumber(run and run.xp or 0))
    local money = run and run.gold or 0
    local moneyText = safeCall(GetMoneyString, money, true) or "0"
    frame.stats[3].label:SetText(L("Gold earned"))
    frame.stats[3].value:SetText(moneyText)
    local visibleBosses = math.min(#bosses, MAX_VISIBLE_BOSSES)
    frame.bossScroll:SetHeight(math.max(1, visibleBosses) * ROW_H)
    if frame.bossScroll.instanceKey ~= inst.key then
        frame.bossScroll.instanceKey = inst.key
        frame.bossScroll:ScrollToTop()
    end
    for i, entry in ipairs(bosses) do
        local row = rows[i] or addBossRow(i)
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", frame.bossContent, "TOPLEFT", 0, -((i - 1) * ROW_H))
        row:SetPoint("RIGHT", frame.bossContent, "RIGHT", 0, 0)
        row.number:SetText(i .. ".")
        row.name:SetText(entry.boss.name or "")
        local done = killed[entry.sourceIndex]
        row.name:SetTextColor(done and C.text4[1] or C.text2[1], done and C.text4[2] or C.text2[2], done and C.text4[3] or C.text2[3])
        row.name:SetAlpha(done and 0.42 or 1)
        row:Show()
    end
    for i = #bosses + 1, #rows do rows[i]:Hide() end
    frame.bossScroll:SetContentHeight(math.max(1, #bosses) * ROW_H)
    frame:SetHeight(HEAD_H + 92 + CONTENT_GAP + math.max(1, visibleBosses) * ROW_H + 12)
end

local function setShown(inst, run)
    ensureFrame()
    render(inst, run)
    frame:Show()
end

resetCurrentRun = function()
    if not (frame and frame:IsShown()) then return end
    if previewInstance then
        local inst = previewInstance
        local store = settings()
        store.runs = type(store.runs) == "table" and store.runs or {}
        store.runs[inst.key] = nil
        if store.run and store.run.key == inst.key then store.run = nil end
        if currentRun and currentRun.key == inst.key then currentRun = nil end
        render(inst, nil)
        LJ:Fire("DUNGEON_INFO_VISIBILITY_CHANGED", inst.key)
        return
    end
    if not (currentInstance and currentRun and currentRun.active and currentRun.key == currentInstance.key) then return end
    local inst = currentInstance
    createRun(inst)
    render(inst, currentRun)
    LJ:Fire("DUNGEON_INFO_VISIBILITY_CHANGED", inst.key)
end

function Info:Toggle(instKey)
    local inst = LJ.instanceByKey[instKey]
    if not (inst and inst.kind == "dungeon") then return end
    if frame and frame:IsShown() and ((previewInstance and previewInstance.key == inst.key)
        or (not previewInstance and currentInstance and currentInstance.key == inst.key)) then
        if not previewInstance and currentRun and currentRun.key == inst.key and currentInstance == inst then currentRun.hidden = true end
        previewInstance = nil
        frame:Hide()
        LJ:Fire("DUNGEON_INFO_VISIBILITY_CHANGED", inst.key)
        return
    end
    if currentRun and currentRun.key == inst.key and currentRun.active and currentInstance == inst then
        currentRun.hidden = false
        previewInstance = nil
        setShown(inst, currentRun)
    else
        previewInstance = inst
        setShown(inst, nil)
    end
    LJ:Fire("DUNGEON_INFO_VISIBILITY_CHANGED", inst.key)
end

function Info:IsShownFor(instKey)
    return frame and frame:IsShown() and ((not previewInstance and currentRun and currentRun.key == instKey and currentInstance
        and currentInstance.key == instKey) or (previewInstance and previewInstance.key == instKey)) or false
end

local function handleContext()
    local inst = context()
    if not inst then
        if currentRun and currentRun.active then
            currentRun.active = false
            currentRun.lastSeen = now()
            currentRun.leftAt = currentRun.lastSeen
        end
        if driver then driver:Hide() end
        currentInstance = nil
        previewInstance = nil
        if frame then frame:Hide() end
        return
    end
    if currentInstance == inst and currentRun and currentRun.active then
        currentRun.lastSeen = now()
        return
    end
    currentInstance = inst
    resumeRun(inst)
    currentRun.enteredAt = now()
    if driver then driver:Show() end
    if not currentRun.hidden then
        previewInstance = nil
        setShown(inst, currentRun)
    end
    LJ:Fire("DUNGEON_INFO_VISIBILITY_CHANGED", inst.key)
end

local function markRunLeftWorld()
    local key = currentInstance and currentInstance.key
    if currentRun and currentRun.active then
        currentRun.active = false
        currentRun.lastSeen = now()
        currentRun.leftAt = currentRun.lastSeen
    end
    if driver then driver:Hide() end
    currentInstance = nil
    previewInstance = nil
    if frame then frame:Hide() end
    if key then LJ:Fire("DUNGEON_INFO_VISIBILITY_CHANGED", key) end
end

local function updateXP()
    local cur, previous, gained = readXP(), lastXP
    if cur then lastXP = cur end
    if not (currentRun and currentRun.active and cur and previous) then return end
    gained = cur.xp - previous.xp
    if cur.level > previous.level or gained < 0 then gained = (previous.max - previous.xp) + cur.xp end
    if gained > 0 then
        currentRun.xp = (currentRun.xp or 0) + gained
        currentRun.lastSeen = now()
        if frame and frame:IsShown() and currentInstance then render(currentInstance, currentRun) end
    end
end

local function updateMoney()
    local cur, previous = readMoney(), lastMoney
    if cur then lastMoney = cur end
    if not (currentRun and currentRun.active and cur and previous) or merchantOpen or cur <= previous then return end
    currentRun.gold = (currentRun.gold or 0) + cur - previous
    currentRun.lastSeen = now()
    if frame and frame:IsShown() and currentInstance then render(currentInstance, currentRun) end
end

local function updateDeaths()
    if not (currentRun and currentRun.active) then return end
    currentRun.dead = type(currentRun.dead) == "table" and currentRun.dead or {}
    local changed = false
    for _, unit in ipairs(groupUnits()) do
        local guid = safeCall(UnitGUID, unit)
        if readable(guid) and type(guid) == "string" then
            if isDead(unit) then
                if not currentRun.dead[guid] then
                    currentRun.dead[guid] = true
                    currentRun.deaths = (currentRun.deaths or 0) + 1
                    changed = true
                end
            elseif unit ~= "player" and currentRun.dead[guid] then
                currentRun.dead[guid] = nil
            end
        end
    end
    if changed and frame and frame:IsShown() and currentInstance then render(currentInstance, currentRun) end
end

local function recordPlayerDeath()
    if not (currentRun and currentRun.active and currentInstance) then return end
    local guid = safeCall(UnitGUID, "player")
    if not (readable(guid) and type(guid) == "string") then return end
    currentRun.dead = type(currentRun.dead) == "table" and currentRun.dead or {}
    if currentRun.dead[guid] then return end
    -- PLAYER_DEAD is authoritative and can arrive before UnitIsDeadOrGhost changes,
    -- or just before the player leaves the instance for the graveyard.
    currentRun.dead[guid] = true
    currentRun.deaths = (currentRun.deaths or 0) + 1
    currentRun.lastSeen = now()
    if frame and frame:IsShown() and currentInstance then render(currentInstance, currentRun) end
end

local function clearPlayerDeath()
    local guid = safeCall(UnitGUID, "player")
    if currentRun and type(currentRun.dead) == "table" and readable(guid) and type(guid) == "string" then
        currentRun.dead[guid] = nil
    end
end

local function bossEntryForEncounter(encounterID, encounterName)
    if not currentInstance or not currentRun then return nil end
    local hasEncounterID = readable(encounterID) and type(encounterID) == "number"
    local wantedName = norm(encounterName)
    for _, entry in ipairs(bossList(currentInstance)) do
        local knownID = currentRun.encounterIDs and currentRun.encounterIDs[entry.sourceIndex]
        local boss = entry.boss
        if (hasEncounterID and knownID == encounterID) or matchesBossName(boss, wantedName) then
            return entry
        end
    end
end

local function markNPCDeath(unitGUID)
    if not (currentInstance and currentRun and currentRun.active and readable(unitGUID)
        and type(unitGUID) == "string") then return end

    local unitType, _, _, _, _, rawNPCID = strsplit("-", unitGUID)
    if unitType ~= "Creature" then return end
    local npcID = tonumber(rawNPCID)
    if not npcID then return end

    local changed, killedNames = false, {}
    for _, entry in ipairs(bossList(currentInstance)) do
        local boss = entry.boss
        if boss.npc == npcID and not currentRun.killed[entry.sourceIndex] then
            currentRun.killed[entry.sourceIndex] = true
            killedNames[norm(boss.name)] = true
            killedNames[norm(boss.englishName)] = true
            changed = true
        elseif boss.npcIDs then
            for _, trackedID in ipairs(boss.npcIDs) do
                if trackedID == npcID then
                    currentRun.npcKills[entry.sourceIndex] = currentRun.npcKills[entry.sourceIndex] or {}
                    currentRun.npcKills[entry.sourceIndex][npcID] = true
                    local allKilled = true
                    for _, requiredID in ipairs(boss.npcIDs) do
                        if not currentRun.npcKills[entry.sourceIndex][requiredID] then
                            allKilled = false
                            break
                        end
                    end
                    if allKilled and not currentRun.killed[entry.sourceIndex] then
                        currentRun.killed[entry.sourceIndex] = true
                    end
                    changed = true
                    break
                end
            end
        elseif boss.npc == npcID then
            killedNames[norm(boss.name)] = true
            killedNames[norm(boss.englishName)] = true
        end
    end

    for _, entry in ipairs(bossList(currentInstance)) do
        local boss = entry.boss
        if boss.alsoKilledWith and killedNames[norm(boss.alsoKilledWith)]
            and not currentRun.killed[entry.sourceIndex] then
            currentRun.killed[entry.sourceIndex] = true
            changed = true
        end
    end

    if changed then
        currentRun.lastSeen = now()
        if frame and frame:IsShown() then render(currentInstance, currentRun) end
    end
end

local function markBosses(encounterID, encounterName, unitStatus)
    if not (currentInstance and currentRun and currentRun.active) then return end
    local bossEntries = bossList(currentInstance)
    local ids, names = {}, {}
    if readable(unitStatus) and type(unitStatus) == "table" then
        for _, status in ipairs(unitStatus) do
            if type(status) == "table" then
                local health = status.remainingHealthPercent
                local defeated = readable(health) and type(health) == "number" and health <= 0
                if defeated and readable(status.creatureID) and type(status.creatureID) == "number" then ids[status.creatureID] = true end
                if defeated and readable(status.creatureName) then names[norm(status.creatureName)] = true end
            end
        end
    end
    local encounterKey = norm(encounterName)
    local changed = false
    for _, entry in ipairs(bossEntries) do
        local boss = entry.boss
        local sharedFight = boss.alsoKilledWith and (encounterKey == norm(boss.alsoKilledWith)
            or names[norm(boss.alsoKilledWith)])
        local matches = (boss.npc and ids[boss.npc]) or names[norm(boss.name)]
            or names[norm(boss.englishName)]
            or matchesBossName(boss, encounterKey)
            or sharedFight

        if boss.npcIDs then
            currentRun.npcKills[entry.sourceIndex] = currentRun.npcKills[entry.sourceIndex] or {}
            local npcKills = currentRun.npcKills[entry.sourceIndex]
            for index, npcID in ipairs(boss.npcIDs) do
                if ids[npcID] or (boss.npcNames and names[norm(boss.npcNames[index])])
                    or (boss.npcNames and encounterKey == norm(boss.npcNames[index])) then
                    npcKills[npcID] = true
                    changed = true
                end
            end
            local allKilled = true
            for _, npcID in ipairs(boss.npcIDs) do
                if not npcKills[npcID] then allKilled = false; break end
            end
            if (allKilled or matches) and not currentRun.killed[entry.sourceIndex] then
                currentRun.killed[entry.sourceIndex] = true
                changed = true
            end
        elseif matches and not currentRun.killed[entry.sourceIndex] then
            currentRun.killed[entry.sourceIndex] = true
            if type(currentRun.encounterIDs) ~= "table" then currentRun.encounterIDs = {} end
            if readable(encounterID) and type(encounterID) == "number" then
                currentRun.encounterIDs[entry.sourceIndex] = encounterID
            end
            changed = true
        end
    end
    if changed then
        currentRun.lastSeen = now()
        if frame and frame:IsShown() then render(currentInstance, currentRun) end
    end
end

local function resetRunForRepeatedBoss(encounterID, encounterName)
    if not (currentInstance and currentRun and currentRun.active) then return end
    local entry = bossEntryForEncounter(encounterID, encounterName)
    if not (entry and currentRun.killed[entry.sourceIndex]) then return end

    local wasHidden = currentRun.hidden
    local enteredAt = type(currentRun.enteredAt) == "number" and currentRun.enteredAt or now()
    local elapsed = math.max(0, now() - enteredAt)
    createRun(currentInstance)
    currentRun.hidden = wasHidden
    currentRun.started = enteredAt
    currentRun.elapsed = elapsed
    currentRun.enteredAt = enteredAt
    if frame and frame:IsShown() then render(currentInstance, currentRun) end
end

local function getResetMessageName(message)
    local format = INSTANCE_RESET_SUCCESS
    if not (readable(message) and type(message) == "string" and type(format) == "string") then return nil end

    local formats = { format }
    local first, second = format:match("|1([^;]*);([^;]*);")
    if first then
        formats = {
            (format:gsub("|1[^;]*;[^;]*;", first, 1)),
            (format:gsub("|1[^;]*;[^;]*;", second, 1)),
        }
    end
    for _, text in ipairs(formats) do
        local pattern = text:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0")
        pattern = pattern:gsub("%%%%s", "(.+)", 1)
        local name = message:match("^" .. pattern .. "$")
        if name then return name end
    end
end

local function handleInstanceResetMessage(_, message)
    local resetName = getResetMessageName(message)
    if not resetName then return end

    local store = settings()
    store.runs = type(store.runs) == "table" and store.runs or {}
    local candidates = {}
    for key, run in pairs(store.runs) do
        if type(run) == "table" then candidates[#candidates + 1] = { key = key, run = run } end
    end
    if type(store.run) == "table" then
        local found = false
        for _, entry in ipairs(candidates) do if entry.run == store.run then found = true; break end end
        if not found then candidates[#candidates + 1] = { key = store.run.key, run = store.run } end
    end

    for _, entry in ipairs(candidates) do
        local run = entry.run
        local inst = LJ.instanceByKey and LJ.instanceByKey[entry.key or run.key]
        if inst and inst.kind == "dungeon" and not (currentInstance and currentInstance.key == inst.key) then
            local matched = norm(resetName) == norm(inst.name) or norm(resetName) == norm(inst.englishName)
            if not matched then
                for _, mapID in ipairs(inst.instanceIDs or {}) do
                    local realName = safeCall(GetRealZoneText, mapID)
                    if readable(realName) and norm(resetName) == norm(realName) then
                        matched = true
                        break
                    end
                end
            end
            if matched then
                store.runs[inst.key] = nil
                if store.run == run then store.run = nil end
                if currentRun == run then currentRun = nil end
            end
        end
    end
end

local function scheduleContext()
    LJ:Debounce("dungeon-info-context", 0.25, handleContext)
end

LJ:On("PLAYER_ENTERING_WORLD", scheduleContext)
LJ:On("PLAYER_LEAVING_WORLD", markRunLeftWorld)
LJ:On("ZONE_CHANGED_NEW_AREA", scheduleContext)
LJ:On("PLAYER_XP_UPDATE", updateXP)
LJ:On("PLAYER_LEVEL_UP", updateXP)
LJ:On("PLAYER_MONEY", updateMoney)
LJ:On("MERCHANT_SHOW", function() merchantOpen = true; lastMoney = readMoney() end)
LJ:On("MERCHANT_CLOSED", function() merchantOpen = false; lastMoney = readMoney() end)
LJ:On("GROUP_ROSTER_UPDATE", updateDeaths)
LJ:On("PLAYER_DEAD", recordPlayerDeath)
LJ:On("PLAYER_ALIVE", clearPlayerDeath)
LJ:On("PLAYER_UNGHOST", clearPlayerDeath)
LJ:On("CHAT_MSG_SYSTEM", handleInstanceResetMessage)
LJ:On("ENCOUNTER_START", function(_, encounterID, encounterName)
    resetRunForRepeatedBoss(encounterID, encounterName)
end)
LJ:On("ENCOUNTER_END", function(_, encounterID, encounterName, _, _, success, unitStatus)
    if success == 1 or success == true then markBosses(encounterID, encounterName, unitStatus) end
end)
LJ:On("BOSS_KILL", function(_, encounterID, encounterName)
    markBosses(encounterID, encounterName)
end)
LJ:On("UNIT_DIED", function(_, unitGUID)
    markNPCDeath(unitGUID)
end)
LJ:On("PARTY_KILL", function(_, _, targetGUID)
    markNPCDeath(targetGUID)
end)
LJ:Listen("SKIN_CHANGED", function()
    if not frame then return end
    -- Match the app window's opaque background and border in the active look.
    frame.fill:SetGradient("VERTICAL", C.winTop, C.winBottom)
    frame.ring:SetColor(Theme.IsClassic() and Theme.HEARTH.windowBorder or Theme.PANE.windowBorder)
end)

driver = CreateFrame("Frame")
driver:SetScript("OnUpdate", function(_, elapsed)
    local t = GetTime()
    -- The visible panel owns its live refresh. Keep elapsed time moving here only while
    -- the panel is hidden or showing a preview for a different dungeon.
    if currentRun and currentRun.active and not isCurrentRunDisplayed() then advanceRunClock(elapsed) end
    if currentRun and currentRun.active and t >= nextDeathScan then
        nextDeathScan = t + 1
        updateDeaths()
        currentRun.lastSeen = now()
    end
end)
driver:Hide()
