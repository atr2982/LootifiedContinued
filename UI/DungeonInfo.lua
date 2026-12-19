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
local lastXP, lastMoney = nil, nil
local pendingExit, exitSerial = nil, 0
local exitRequested = false
local worldLoading = false
local combatActive = false
local visibleNameplates = {}
local dungeonsByMap
local clockElapsed = 0
local merchantOpen = false
local formatDuration
local resetCurrentRun
local handleContext
local identifySharedWing, identifySharedWingByEvidence
local now

local DIRE_MAUL_WINGS = { "DME", "DMW", "DMN" }
local DIRE_MAUL_MAP_ID = 429
local DIRE_MAUL_APPROACH_MAP_ID = 1444
local DIRE_MAUL_DOOR_RADIUS = 2.0
local DIRE_MAUL_DOOR_MAX_AGE = 5 * 60
local DIRE_MAUL_DOORS = {
    { key = "DME", x = 64.8, y = 30.2 }, -- Eldreth Row gate
    { key = "DME", x = 67.2, y = 34.9 }, -- East wing inner gate
    { key = "DME", x = 76.5, y = 35.9 }, -- Lariss Pavilion back door
    { key = "DMW", x = 60.2, y = 30.4 }, -- Capital Gardens
    { key = "DMN", x = 62.4, y = 24.8 }, -- Gordok Commons
}
local DIRE_MAUL_WING_KEYS = { DME = true, DMW = true, DMN = true }
-- Forever LFGDungeons IDs, checked against client data build 1.60.1.71542.
-- These distinguish wings that share the same GetInstanceInfo map ID.
local WING_LFG_KEYS = {
    [229] = { [31] = "LBRS", [43] = "UBRS" },
    [429] = { [33] = "DME", [35] = "DMW", [37] = "DMN" },
}

local function settings()
    LJ.cdb.dungeonInfo = type(LJ.cdb.dungeonInfo) == "table" and LJ.cdb.dungeonInfo or {}
    return LJ.cdb.dungeonInfo
end

local function readable(value)
    if issecretvalue then
        local ok, secret = pcall(issecretvalue, value)
        if not ok or secret then return false end
    end
    return value ~= nil
end

local function wingFromLFG(mapID, lfgID)
    if not (readable(mapID) and readable(lfgID)) then return nil end
    if type(mapID) ~= "number" or type(lfgID) ~= "number" then return nil end
    local key = WING_LFG_KEYS[mapID] and WING_LFG_KEYS[mapID][lfgID]
    return key and LJ.instanceByKey and LJ.instanceByKey[key]
end

local function safeCall(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c, d, e, f, g, h, i, j = pcall(fn, ...)
    if ok then return a, b, c, d, e, f, g, h, i, j end
end

-- Some dungeon wings support raid-sized groups. Only catalogued dungeons
-- are resolved below, so accepting the raid instance type excludes actual raids.
local function dungeonType(kind)
    return readable(kind) and (kind == "party" or kind == "raid")
end

local function norm(text)
    if not readable(text) or type(text) ~= "string" then return "" end
    return text:lower():gsub("[%s%p]", "")
end

local function matchesBossName(boss, wantedName)
    if wantedName == "" then return false end
    if wantedName == norm(boss.name) or wantedName == norm(boss.englishName) then return true end
    for _, names in ipairs({ boss.encounterNames or {}, boss.localizedEncounterNames or {} }) do
        for _, alias in ipairs(names) do
            if wantedName == norm(alias) then return true end
        end
    end
    return false
end

local function matchesNPCName(boss, index, wantedName)
    if wantedName == "" then return false end
    return (boss.npcNames and wantedName == norm(boss.npcNames[index]))
        or (boss.englishNPCNames and wantedName == norm(boss.englishNPCNames[index]))
end

local function dungeonList()
    return LJ.instancesByKind and LJ.instancesByKind.dungeon or LJ.Data.Instances or {}
end

local function direMaulWingFromDoor()
    local saved = settings().lastDireMaulDoor
    if type(saved) ~= "table" or type(saved.key) ~= "string" or type(saved.at) ~= "number" then return nil end
    local currentTime = now()
    if currentTime < saved.at or currentTime - saved.at > DIRE_MAUL_DOOR_MAX_AGE then return nil end
    for _, key in ipairs(DIRE_MAUL_WINGS) do
        if saved.key == key then return LJ.instanceByKey and LJ.instanceByKey[key] end
    end
end

local function npcIDFromGUID(guid)
    if not readable(guid) or type(guid) ~= "string" then return nil end
    local unitType, _, _, _, _, rawNPCID = strsplit("-", guid)
    if unitType == "Creature" then return tonumber(rawNPCID) end
end

-- Several Forever wings share GetInstanceInfo's map ID and name. Only use
-- an NPC/name as evidence when it identifies exactly one wing on that map.
local function dungeonsForMap(mapID)
    if not (readable(mapID) and type(mapID) == "number") then return {} end
    if not dungeonsByMap then
        dungeonsByMap = {}
        for _, inst in ipairs(dungeonList()) do
            if inst.kind == "dungeon" then
                for _, id in ipairs(inst.instanceIDs or {}) do
                    dungeonsByMap[id] = dungeonsByMap[id] or {}
                    table.insert(dungeonsByMap[id], inst)
                end
            end
        end
    end
    return dungeonsByMap[mapID] or {}
end

local function wingFromEvidence(candidates, npcID, name)
    local wanted = norm(name)
    if not npcID and wanted == "" then return nil end
    local found
    for _, inst in ipairs(candidates) do
        local matched = false
        for _, boss in ipairs(inst.bosses or {}) do
            if (npcID and boss.npc == npcID) or (not npcID and matchesBossName(boss, wanted)) then
                matched = true
            elseif npcID then
                for _, id in ipairs(boss.npcIDs or {}) do
                    if id == npcID then matched = true; break end
                end
            end
            if not matched and not npcID and wanted ~= "" then
                for index in ipairs(boss.npcIDs or {}) do
                    if matchesNPCName(boss, index, wanted) then matched = true; break end
                end
            end
            if matched then break end
        end
        if matched then
            if found then return nil end
            found = inst
        end
    end
    if not found and npcID and wanted ~= "" then
        return wingFromEvidence(candidates, nil, name)
    end
    return found
end

local function wingFromLabel(candidates, label)
    local wanted = norm(label)
    if wanted == "" then return nil end
    local found
    for _, inst in ipairs(candidates) do
        local matched = false
        for _, name in ipairs({ inst.name, inst.englishName or inst.name }) do
            if wanted == norm(name) then matched = true; break end
            -- Some LFG labels put the wing after the shared instance name.
            local direction, base = name:match("^(Upper) (.+)$")
            if not direction then direction, base = name:match("^(Lower) (.+)$") end
            if not direction then base, direction = name:match("^(.+):%s*(.+)$") end
            if direction and base and wanted == norm(base .. " " .. direction) then matched = true; break end
            -- Zone text can contain only the wing name. The map has already
            -- restricted the candidates to wings of the same instance.
            if direction and base and wanted == norm(direction) then matched = true; break end
        end
        if matched then
            if found then return nil end
            found = inst
        end
    end
    return found
end

local function wingFromVisibleUnits(candidates)
    local found
    local function inspect(unit)
        local inst = wingFromEvidence(candidates, npcIDFromGUID(safeCall(UnitGUID, unit)), safeCall(UnitName, unit))
        if inst and found and found ~= inst then return false end
        if inst then found = inst end
        return true
    end
    for _, unit in ipairs({ "target", "mouseover", "focus", "boss1", "boss2", "boss3", "boss4", "boss5" }) do
        if not inspect(unit) then return nil end
    end
    for unit in pairs(visibleNameplates) do
        if not inspect(unit) then return nil end
    end
    return found
end

local function direMaulWingFromNPC(npcID, wantedName)
    if not npcID and (not readable(wantedName) or type(wantedName) ~= "string") then return nil end
    local wanted = norm(wantedName or "")
    for _, key in ipairs(DIRE_MAUL_WINGS) do
        local inst = LJ.instanceByKey and LJ.instanceByKey[key]
        for _, boss in ipairs(inst and inst.bosses or {}) do
            local matches = npcID and (boss.npc == npcID)
            if not matches and npcID and boss.npcIDs then
                for _, id in ipairs(boss.npcIDs) do
                    if id == npcID then matches = true; break end
                end
            end
            if not matches and wanted ~= "" then
                matches = wanted == norm(boss.name) or wanted == norm(boss.englishName)
                if not matches then
                    for _, alias in ipairs(boss.encounterNames or {}) do
                        if wanted == norm(alias) then matches = true; break end
                    end
                end
            end
            if matches then return inst end
        end
    end
end

local function direMaulWingFromVisibleNPCs()
    local found
    local function inspect(unit)
        local guid = safeCall(UnitGUID, unit)
        local name = safeCall(UnitName, unit)
        local inst = direMaulWingFromNPC(npcIDFromGUID(guid), name)
        if inst and found and found.key ~= inst.key then return false end
        if inst then found = inst end
        return true
    end
    for _, unit in ipairs({ "target", "mouseover", "focus" }) do
        if not inspect(unit) then return nil end
    end
    for unit in pairs(visibleNameplates) do
        if not inspect(unit) then return nil end
    end
    return found
end

local function sampleDireMaulDoor()
    local _, instanceType = safeCall(GetInstanceInfo)
    if dungeonType(instanceType) then return end

    local mapID = safeCall(C_Map and C_Map.GetBestMapForUnit, "player")
    if not readable(mapID) or mapID ~= DIRE_MAUL_APPROACH_MAP_ID then
        settings().lastDireMaulDoor = nil
        return
    end

    local position = safeCall(C_Map and C_Map.GetPlayerMapPosition, mapID, "player")
    if not position then return end
    local x, y = safeCall(position.GetXY, position)
    if not (readable(x) and readable(y) and type(x) == "number" and type(y) == "number") then
        settings().lastDireMaulDoor = nil
        return
    end
    x, y = x * 100, y * 100

    local nearest, nearestDistance, secondDistance
    for _, door in ipairs(DIRE_MAUL_DOORS) do
        local inst = LJ.instanceByKey and LJ.instanceByKey[door.key]
        local dx, dy = x - door.x, y - door.y
        local distance = math.sqrt(dx * dx + dy * dy)
        if not nearestDistance or distance < nearestDistance then
            secondDistance = nearestDistance
            nearest, nearestDistance = inst, distance
        elseif not secondDistance or distance < secondDistance then
            secondDistance = distance
        end
    end

    if nearest and nearestDistance <= DIRE_MAUL_DOOR_RADIUS
        and (not secondDistance or secondDistance - nearestDistance >= 0.75) then
        settings().lastDireMaulDoor = { key = nearest.key, at = now() }
    end
end

local function direMaulWingFromLFGID(lfgDungeonID)
    if not (readable(lfgDungeonID) and type(lfgDungeonID) == "number") then return nil end
    local info = safeCall(C_LFGInfo and C_LFGInfo.GetDungeonInfo, lfgDungeonID)
    local lfgName = readable(info) and type(info) == "table" and info.name
    local key = norm(lfgName)
    if key == "" then return nil end
    if key:find("diremaul", 1, true) then
        if key:find("east", 1, true) or key:find("warpwood", 1, true) then
            return LJ.instanceByKey and LJ.instanceByKey.DME
        elseif key:find("west", 1, true) or key:find("capitalgardens", 1, true) then
            return LJ.instanceByKey and LJ.instanceByKey.DMW
        elseif key:find("north", 1, true) or key:find("gordokcommons", 1, true) then
            return LJ.instanceByKey and LJ.instanceByKey.DMN
        end
    end
end

local function direMaulWingFromName(lfgName)
    local key = norm(lfgName)
    if key == "" then return nil end
    local isDireMaul = key:find("diremaul", 1, true) ~= nil
    if (isDireMaul and (key:find("east", 1, true) or key:find("warpwood", 1, true)))
        or key:find("warpwoodquarter", 1, true) then
        return LJ.instanceByKey and LJ.instanceByKey.DME
    elseif (isDireMaul and (key:find("west", 1, true) or key:find("capitalgardens", 1, true)))
        or key:find("capitalgardens", 1, true) then
        return LJ.instanceByKey and LJ.instanceByKey.DMW
    elseif (isDireMaul and (key:find("north", 1, true) or key:find("gordokcommons", 1, true)))
        or key:find("gordokcommons", 1, true) then
        return LJ.instanceByKey and LJ.instanceByKey.DMN
    end
end

local function findDungeon(name, mapID, hintNPCID, hintName, lfgDungeonID, forcedKey)
    local key = norm(name)
    if key ~= "" then
        for _, inst in ipairs(dungeonList()) do
            if inst.kind == "dungeon" and (norm(inst.name) == key or norm(inst.englishName) == key) then
                return inst
            end
        end
    end
    local lfgWing = wingFromLFG(mapID, lfgDungeonID)
    if lfgWing then return lfgWing end
    if readable(mapID) and mapID == DIRE_MAUL_MAP_ID and (key == "diremaul" or key == "") then
        if DIRE_MAUL_WING_KEYS[forcedKey] then
            return LJ.instanceByKey and LJ.instanceByKey[forcedKey]
        end
        local hint = wingFromEvidence(dungeonsForMap(mapID), hintNPCID, hintName)
        if hint then return hint end
        local lfgWing = direMaulWingFromLFGID(lfgDungeonID)
            or direMaulWingFromName(safeCall(C_LFGInfo and C_LFGInfo.GetActiveLFGDungeonName))
        if lfgWing then return lfgWing end
        local namedWing = direMaulWingFromName(safeCall(GetRealZoneText))
            or direMaulWingFromName(safeCall(GetSubZoneText))
            or direMaulWingFromName(safeCall(GetAreaText))
        if namedWing then return namedWing end
        if currentInstance and currentRun and currentRun.active and DIRE_MAUL_WING_KEYS[currentInstance.key] then
            return currentInstance
        end
        return direMaulWingFromDoor()
            or direMaulWingFromNPC(hintNPCID, hintName)
            or direMaulWingFromVisibleNPCs()
    end
    local candidates = dungeonsForMap(mapID)
    if #candidates == 1 then return candidates[1] end
    if #candidates == 0 then return nil end
    -- The selected Journal wing and a previously resolved run remain valid
    -- while the client reports this shared map.
    for _, inst in ipairs(candidates) do
        if forcedKey == inst.key then return inst end
    end
    local hint = wingFromEvidence(candidates, hintNPCID, hintName)
    if hint then return hint end
    local lfgInfo
    if readable(lfgDungeonID) and type(lfgDungeonID) == "number" then
        lfgInfo = safeCall(C_LFGInfo and C_LFGInfo.GetDungeonInfo, lfgDungeonID)
    end
    local lfgName = readable(lfgInfo) and type(lfgInfo) == "table" and lfgInfo.name or nil
    local labeled = wingFromLabel(candidates, lfgName)
        or wingFromLabel(candidates, safeCall(C_LFGInfo and C_LFGInfo.GetActiveLFGDungeonName))
        or wingFromLabel(candidates, safeCall(GetSubZoneText))
        or wingFromLabel(candidates, safeCall(GetMinimapZoneText))
        or wingFromLabel(candidates, safeCall(GetZoneText))
    if labeled then return labeled end
    for _, inst in ipairs(candidates) do
        if currentInstance == inst and currentRun and currentRun.active then return inst end
    end
    return wingFromLabel(candidates, safeCall(GetRealZoneText))
        or wingFromLabel(candidates, safeCall(GetSubZoneText))
        or wingFromLabel(candidates, safeCall(GetAreaText))
        or wingFromVisibleUnits(candidates)
end

local function context(hintNPCID, hintName, forcedKey)
    local name, instanceType, _, _, _, _, _, mapID, _, lfgDungeonID = safeCall(GetInstanceInfo)
    if not dungeonType(instanceType) then return nil end
    return findDungeon(name, mapID, hintNPCID, hintName, lfgDungeonID, forcedKey)
end

function Info:GetCurrentInstance()
    local detected = context()
    if detected then return detected end

    -- A shared-map wing may already be resolved for the active run even when
    -- a fresh scan has no new signal. Let auto-open use that same live context.
    if currentInstance and currentRun and currentRun.active and currentRun.key == currentInstance.key then
        local _, instanceType, _, _, _, _, _, mapID = safeCall(GetInstanceInfo)
        if dungeonType(instanceType) and readable(mapID) then
            for _, knownMapID in ipairs(currentInstance.instanceIDs or {}) do
                if knownMapID == mapID and not LJ:GetInstanceByMapID(mapID) then
                    return currentInstance
                end
            end
        end
    end
end

now = function()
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
    row.check = row:CreateTexture(nil, "ARTWORK")
    row.check:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
    row.check:SetSize(18, 18)
    row.check:SetPoint("LEFT", 1, 0)
    row.check:SetVertexColor(C.okText[1], C.okText[2], C.okText[3], 1)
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
        local done = killed[entry.sourceIndex]
        row.number:SetText(done and "" or (i .. "."))
        row.check:SetShown(done and true or false)
        row.name:SetText(entry.boss.name or "")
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

    local activeContext = context()
    local selectedSharedWing = false
    if not activeContext then
        local _, instanceType, _, _, _, _, _, mapID = safeCall(GetInstanceInfo)
        if dungeonType(instanceType) and readable(mapID) then
            for _, candidate in ipairs(dungeonsForMap(mapID)) do
                if candidate == inst then selectedSharedWing = true; break end
            end
        end
    end

    if activeContext and activeContext.key == inst.key then
        if not (currentRun and currentRun.active and currentInstance == inst) then handleContext() end
        currentRun.hidden = false
        previewInstance = nil
        setShown(inst, currentRun)
    elseif selectedSharedWing then
        -- The Journal supplies the wing when the client only reports a shared map.
        handleContext(nil, nil, inst.key)
        if currentRun and currentRun.active and currentInstance == inst then
            currentRun.hidden = false
            previewInstance = nil
            setShown(inst, currentRun)
        else
            previewInstance = inst
            setShown(inst, nil)
        end
    elseif currentRun and currentRun.key == inst.key and currentRun.active and currentInstance == inst then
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

local function leaveRun()
    exitRequested = false
    local key = currentInstance and currentInstance.key
    if currentRun and currentRun.active then
        currentRun.active = false
        currentRun.lastSeen = now()
        currentRun.leftAt = currentRun.lastSeen
    end
    if driver then driver:Hide() end
    currentInstance = nil
    if not previewInstance then
        if frame then frame:Hide() end
    end
    if key then LJ:Fire("DUNGEON_INFO_VISIBILITY_CHANGED", key) end
end

local function confirmExit()
    if not (currentInstance and currentRun and currentRun.active) then return end
    local locked = safeCall(InCombatLockdown)
    if combatActive or (readable(locked) and locked == true) then return end
    local _, instanceType, _, _, _, _, _, mapID = safeCall(GetInstanceInfo)
    if not readable(instanceType) then return end
    if instanceType == "party" or instanceType == "raid" then
        if not (readable(mapID) and type(mapID) == "number") then return end
        for _, id in ipairs(currentInstance.instanceIDs or {}) do
            if id == mapID then return false end
        end
    end
    local inInstance, confirmedType = safeCall(IsInInstance)
    local combat = safeCall(UnitAffectingCombat, "player")
    if not (readable(inInstance) and readable(confirmedType) and readable(combat)) or combat then return end
    if confirmedType ~= instanceType then return end
    if (instanceType == "none" and inInstance == false)
        or (instanceType ~= "none" and inInstance == true and
            ((instanceType ~= "party" and instanceType ~= "raid")
                or (readable(mapID) and type(mapID) == "number"))) then
        return true
    end
end

local function scheduleExitConfirmation(firstCheck, retries)
    if not (currentInstance and currentRun and currentRun.active) then return end
    exitRequested = true
    if worldLoading or pendingExit or not C_Timer or not C_Timer.After then return end
    exitSerial = exitSerial + 1
    local serial = exitSerial
    pendingExit = serial
    C_Timer.After(2, function()
        if pendingExit ~= serial then return end
        pendingExit = nil
        if worldLoading then return end
        local locked = safeCall(InCombatLockdown)
        -- Keep the exit request until PLAYER_REGEN_ENABLED. Loading or
        -- instance information can be transient throughout combat.
        if combatActive or (readable(locked) and locked == true) then return end
        local confirmed = confirmExit()
        if confirmed then
            if firstCheck then
                leaveRun()
            else
                scheduleExitConfirmation(true, retries)
            end
        elseif (retries or 0) < 5 then
            scheduleExitConfirmation(false, (retries or 0) + 1)
        else
            exitRequested = false
        end
    end)
end

handleContext = function(hintNPCID, hintName, forcedKey)
    local inst = context(hintNPCID, hintName, forcedKey)
    if not inst then
        -- Target and nameplate changes can arrive while instance information
        -- is unavailable. Only a world or zone transition can confirm an exit.
        return
    end

    if currentInstance == inst and currentRun and currentRun.active then
        currentRun.lastSeen = now()
        return
    end
    pendingExit, exitRequested = nil, false
    if currentRun and currentRun.active then
        currentRun.active = false
        currentRun.lastSeen = now()
        currentRun.leftAt = currentRun.lastSeen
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
    -- This event also fires for loading screens. Recheck after the new world
    -- has loaded instead of discarding the active run immediately.
    worldLoading = true
    pendingExit = nil
    if currentRun and currentRun.active then exitRequested = true end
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

local function markNPCDeath(unitGUID, unitName)
    if not (currentInstance and currentRun and currentRun.active) then return end
    local npcID = npcIDFromGUID(unitGUID)
    local wantedName = norm(unitName)
    if not npcID and wantedName == "" then return end

    local changed, killedNames = false, {}
    for _, entry in ipairs(bossList(currentInstance)) do
        local boss = entry.boss
        local sameBoss = (npcID and boss.npc == npcID)
            or (not boss.npcIDs and matchesBossName(boss, wantedName))
        if sameBoss and not currentRun.killed[entry.sourceIndex] then
            currentRun.killed[entry.sourceIndex] = true
            killedNames[norm(boss.name)] = true
            if norm(boss.englishName) ~= "" then killedNames[norm(boss.englishName)] = true end
            changed = true
        elseif boss.npcIDs then
            for index, trackedID in ipairs(boss.npcIDs) do
                if (npcID and trackedID == npcID) or matchesNPCName(boss, index, wantedName) then
                    currentRun.npcKills[entry.sourceIndex] = currentRun.npcKills[entry.sourceIndex] or {}
                    if currentRun.npcKills[entry.sourceIndex][trackedID] then break end
                    currentRun.npcKills[entry.sourceIndex][trackedID] = true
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
        elseif sameBoss then
            killedNames[norm(boss.name)] = true
            if norm(boss.englishName) ~= "" then killedNames[norm(boss.englishName)] = true end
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

local function recordLootSources()
    if not (currentInstance and currentRun and currentRun.active) then
        local _, instanceType = safeCall(GetInstanceInfo)
        if not dungeonType(instanceType) then return end
        handleContext()
    end
    if not (GetNumLootItems and GetLootSourceInfo) then return end
    local count = safeCall(GetNumLootItems)
    if not (readable(count) and type(count) == "number") then return end
    local function recordSources(ok, ...)
        if not ok then return end
        -- GetLootSourceInfo returns alternating GUID and quantity values.
        for i = 1, select("#", ...), 2 do
            local guid = select(i, ...)
            identifySharedWing(guid)
            markNPCDeath(guid)
        end
    end
    for slot = 1, count do
        recordSources(pcall(GetLootSourceInfo, slot))
    end
end

local function markBosses(encounterID, encounterName, unitStatus)
    if not (currentInstance and currentRun and currentRun.active) then return end
    local bossEntries = bossList(currentInstance)
    local ids, names = {}, {}
    if readable(unitStatus) and type(unitStatus) == "table" then
        for _, status in ipairs(unitStatus) do
            if readable(status) and type(status) == "table" then
                local health = status.remainingHealthPercent
                local defeated = readable(health) and type(health) == "number" and health <= 0
                if defeated and readable(status.creatureID) and type(status.creatureID) == "number" then ids[status.creatureID] = true end
                if defeated and readable(status.creatureName) and norm(status.creatureName) ~= "" then
                    names[norm(status.creatureName)] = true
                end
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
                local npcName = boss.npcNames and norm(boss.npcNames[index]) or ""
                local englishName = boss.englishNPCNames and norm(boss.englishNPCNames[index]) or ""
                if ids[npcID] or matchesNPCName(boss, index, encounterKey)
                    or (npcName ~= "" and names[npcName]) or (englishName ~= "" and names[englishName]) then
                    npcKills[npcID] = true
                    changed = true
                end
            end
            local allKilled = true
            for _, npcID in ipairs(boss.npcIDs) do
                if not npcKills[npcID] then allKilled = false; break end
            end
            -- A successful encounter named for the entire group also counts.
            -- A single defeated unit does not complete a multi-unit encounter.
            if (allKilled or matchesBossName(boss, encounterKey) or sharedFight)
                and not currentRun.killed[entry.sourceIndex] then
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

-- Some encounters do not send a usable encounter event. Inspect only units
-- reported by the client, and only when their death state and identity can
-- be read. Names can still be useful when a GUID is restricted.
local function inspectDeadUnit(unit)
    if not (currentInstance and currentRun and currentRun.active
        and readable(unit) and type(unit) == "string" and isDead(unit)) then return end
    local guid, name = safeCall(UnitGUID, unit), safeCall(UnitName, unit)
    markNPCDeath(guid, name)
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

identifySharedWingByEvidence = function(npcID, unitName)
    local _, instanceType, _, _, _, _, _, mapID = safeCall(GetInstanceInfo)
    if not (dungeonType(instanceType) and readable(mapID)) then return end
    local candidates = dungeonsForMap(mapID)
    if #candidates < 2 then return end
    local inst = wingFromEvidence(candidates, npcID, unitName)
    if inst and not (currentInstance == inst and currentRun and currentRun.active) then
        handleContext(npcID, unitName)
    end
end

identifySharedWing = function(unitGUID, unitName)
    identifySharedWingByEvidence(npcIDFromGUID(unitGUID), unitName)
end

local function identifyEncounterWing(encounterName, unitStatus)
    identifySharedWing(nil, encounterName)
    if not (readable(unitStatus) and type(unitStatus) == "table") then return end
    for _, status in ipairs(unitStatus) do
        if readable(status) and type(status) == "table" then
            local npcID = status.creatureID
            if readable(npcID) and type(npcID) == "number" then
                identifySharedWingByEvidence(npcID, status.creatureName)
            end
        end
    end
end

local function identifyUnit(unit)
    local guid, name = safeCall(UnitGUID, unit), safeCall(UnitName, unit)
    identifySharedWing(guid, name)
end

-- An unsupported optional event must not stop the remaining handlers or the
-- run driver from being created. Some Forever events can be unavailable.
local function onEvent(event, handler)
    if C_EventUtils and C_EventUtils.IsEventValid then
        local ok, valid = pcall(C_EventUtils.IsEventValid, event)
        if ok and valid == false then return false end
    end
    local ok, registered = pcall(LJ.On, LJ, event, handler)
    return ok and registered ~= false
end

onEvent("PLAYER_ENTERING_WORLD", function()
    worldLoading = false
    local locked = safeCall(InCombatLockdown)
    if readable(locked) then combatActive = locked == true end
    scheduleContext()
    if currentRun and currentRun.active then scheduleExitConfirmation() end
end)
onEvent("PLAYER_LEAVING_WORLD", markRunLeftWorld)
onEvent("ZONE_CHANGED_NEW_AREA", function()
    scheduleContext()
    scheduleExitConfirmation()
end)
onEvent("PLAYER_TARGET_CHANGED", function() identifyUnit("target"); inspectDeadUnit("target"); scheduleContext() end)
onEvent("UPDATE_MOUSEOVER_UNIT", function() identifyUnit("mouseover"); inspectDeadUnit("mouseover"); scheduleContext() end)
onEvent("NAME_PLATE_UNIT_ADDED", scheduleContext)
onEvent("NAME_PLATE_UNIT_ADDED", function(_, unit)
    if not (readable(unit) and type(unit) == "string") then return end
    visibleNameplates[unit] = true
    identifyUnit(unit)
end)
onEvent("NAME_PLATE_UNIT_REMOVED", function(_, unit)
    if readable(unit) and type(unit) == "string" then
        inspectDeadUnit(unit)
        visibleNameplates[unit] = nil
    end
end)
onEvent("LOOT_READY", recordLootSources)
onEvent("LOOT_OPENED", recordLootSources)
onEvent("PLAYER_REGEN_DISABLED", function() combatActive = true end)
onEvent("PLAYER_REGEN_ENABLED", function()
    combatActive = false
    if exitRequested then scheduleExitConfirmation() end
    updateDeaths()
end)
onEvent("PLAYER_XP_UPDATE", updateXP)
onEvent("PLAYER_LEVEL_UP", updateXP)
onEvent("PLAYER_MONEY", updateMoney)
onEvent("MERCHANT_SHOW", function() merchantOpen = true; lastMoney = readMoney() end)
onEvent("MERCHANT_CLOSED", function() merchantOpen = false; lastMoney = readMoney() end)
onEvent("GROUP_ROSTER_UPDATE", updateDeaths)
onEvent("PLAYER_DEAD", recordPlayerDeath)
onEvent("PLAYER_ALIVE", clearPlayerDeath)
onEvent("PLAYER_UNGHOST", clearPlayerDeath)
onEvent("CHAT_MSG_SYSTEM", handleInstanceResetMessage)
onEvent("ENCOUNTER_START", function(_, encounterID, encounterName)
    identifySharedWing(nil, encounterName)
    handleContext(nil, encounterName)
end)
onEvent("ENCOUNTER_END", function(_, encounterID, encounterName, _, _, success, unitStatus)
    if readable(success) and (success == 1 or success == true) then
        identifyEncounterWing(encounterName, unitStatus)
        handleContext(nil, encounterName)
        markBosses(encounterID, encounterName, unitStatus)
    end
end)
onEvent("BOSS_KILL", function(_, encounterID, encounterName)
    identifySharedWing(nil, encounterName)
    handleContext(nil, encounterName)
    markBosses(encounterID, encounterName)
end)
onEvent("UNIT_DIED", function(_, unitGUID)
    identifySharedWing(unitGUID)
    markNPCDeath(unitGUID)
end)
onEvent("PARTY_KILL", function(_, _, targetGUID)
    identifySharedWing(targetGUID)
    markNPCDeath(targetGUID)
end)
onEvent("UNIT_LOOT", function(_, unitGUID, hasLoot)
    if not (readable(hasLoot) and hasLoot == true) then return end
    identifySharedWing(unitGUID)
    markNPCDeath(unitGUID)
end)
LJ:Listen("SKIN_CHANGED", function()
    if not frame then return end
    -- Match the app window's opaque background and border in the active look.
    frame.fill:SetGradient("VERTICAL", C.winTop, C.winBottom)
    frame.ring:SetColor(Theme.IsClassic() and Theme.HEARTH.windowBorder or Theme.PANE.windowBorder)
end)

driver = CreateFrame("Frame")
driver:SetScript("OnUpdate", function(_, elapsed)
    -- The visible panel owns its live refresh. Keep elapsed time moving here only while
    -- the panel is hidden or showing a preview for a different dungeon.
    if currentRun and currentRun.active and not isCurrentRunDisplayed() then advanceRunClock(elapsed) end
end)
-- Limit health notifications to the units the player can inspect. Registering
-- UNIT_HEALTH for every unit produces excessive traffic in a group.
if driver.RegisterUnitEvent then
    pcall(driver.RegisterUnitEvent, driver, "UNIT_HEALTH", "target", "focus", "boss1", "boss2", "boss3", "boss4", "boss5")
    driver:SetScript("OnEvent", function(_, event, unit)
        if event == "UNIT_HEALTH" then inspectDeadUnit(unit) end
    end)
end
driver:Hide()

-- Retry after loading if the instance information was unavailable at the first
-- zone event. The tracker itself stays dormant outside dungeons.
if C_Timer and C_Timer.NewTicker then
    C_Timer.NewTicker(1, function()
        if worldLoading then return end
        if currentRun and currentRun.active then updateDeaths() end
        sampleDireMaulDoor()
        local name, instanceType, _, _, _, _, _, mapID = safeCall(GetInstanceInfo)
        if dungeonType(instanceType) and readable(mapID) then
            local sameMap = false
            if currentInstance and currentRun and currentRun.active then
                for _, id in ipairs(currentInstance.instanceIDs or {}) do
                    if id == mapID then sameMap = true; break end
                end
            end
            if not sameMap or (mapID == DIRE_MAUL_MAP_ID and norm(name) == "diremaul") then
                handleContext()
            end
        end
    end)
end
