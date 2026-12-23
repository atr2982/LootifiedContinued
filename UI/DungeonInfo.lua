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
local wingContextValid = false
local resumeNeedsCheck = false
local resumedKills = {}
local resumeBaseline
local lockCheckSerial = 0
local needsLockCheck = false
-- Creature copy identifiers are session-local and are never saved.
local runCopies = setmetatable({}, { __mode = "k" })
local visitGUID, visitCopy, visitChecked, copyUnavailable
local copyDisabled
local combatActive = false
local visibleNameplates = {}
local dungeonsByMap
local clockElapsed = 0
local merchantOpen = false
local formatDuration
local resetCurrentRun
local handleContext
local identifySharedWing, identifySharedWingByEvidence
local scheduleLockCheck
local clearVisitCopy, observeCopy
local now

local DIRE_MAUL_MAP_ID = 429
local DIRE_MAUL_WING_KEYS = { DME = true, DMW = true, DMN = true }
-- Queue IDs describe LFG selection and can be stale for a manually entered wing.
local WING_LFG_KEYS = {
    [229] = { [31] = "LBRS", [43] = "UBRS" },
}

local function settings()
    LJ.cdb.dungeonInfo = type(LJ.cdb.dungeonInfo) == "table" and LJ.cdb.dungeonInfo or {}
    local store = LJ.cdb.dungeonInfo
    -- Earlier versions could save the wrong shared wing or carry progress
    -- through a reset. Those records cannot be verified after upgrading.
    if store.runSchema ~= 2 then
        store.runs, store.run, store.lastDireMaulDoor = {}, nil, nil
        store.runSchema = 2
    end
    return store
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

-- Room names and distinctive creature IDs identify the shared map's wing.
-- Names are matched against the current client's language where available.
-- Room labels are game names. Localized names are checked against the Forever
-- DungeonJournal 3.0.13 room-name data; see AGENTS.md for provenance.
local direMaulRooms = {}
for _, room in ipairs({
    "warpwood quarter",
    "the hidden reach",
    "the conservatory",
    "the shrine of eldretharr",
    "Wucherborkenviertel",
    "Barrio Alabeo",
    "Quartier de Crochebois",
    "Quartiere di Legnotorto",
    "굽이나무 지구",
    "Distrito Lenhatorta",
    "Квартал Криводревов",
    "扭木广场",
    "扭木廣場",
    "Der Versteckte Zugang",
    "El Tramo Oculto",
    "La voie cachée",
    "Percorso Nascosto",
    "비밀 장소",
    "Confins Ocultos",
    "Потайной проход",
    "密径",
    "密徑",
    "Das Konservatorium",
    "El Vivero",
    "Le jardin d'hiver",
    "Bioparco",
    "고요의 정원",
    "O Conservatório",
    "Зимний сад",
    "温室",
    "大溫室",
    "Der Schrein von Eldretharr",
    "Santuario de Eldretharr",
    "Le sanctuaire d'Eldretharr",
    "Santuario di Eldretharr",
    "엘드레사르 제단",
    "Altar de Eldretharr",
    "Святилище Элдретарра",
    "艾德雷斯神殿",
}) do direMaulRooms[norm(room)] = "DME" end
for _, room in ipairs({
    "capital gardens",
    "court of the highborne",
    "prison of immol'thar",
    "athenaeum",
    "the athenaeum",
    "Hauptstadtgärten",
    "Jardines de la Capital",
    "Grands jardins",
    "Giardini della Capitale",
    "수도 정원",
    "Jardins Capitais",
    "Центральный сад",
    "中心花园",
    "中心花園",
    "Hof der Hochgeborenen",
    "Corte de los Altonato",
    "Cour des Bien-nés",
    "Corte degli Alti Nobili",
    "명가의 궁정",
    "A Corte dos Altaneiros",
    "Двор высокорожденных",
    "上层精灵庭院",
    "精靈貴族庭院",
    "Das Gefängnis von Immol'thar",
    "Prisión de Immol'thar",
    "Prison d'Immol'thar",
    "Prigione di Immol'thar",
    "이몰타르의 감옥",
    "Prisão de Immol'thar",
    "Тюрьма Бессмер'тера",
    "伊莫塔尔的牢笼",
    "伊莫塔爾的牢籠",
    "Das Athenaeum",
    "El Athenaeum",
    "Athenaeum",
    "Ateneo",
    "도서관",
    "Ateneu",
    "Читальня",
    "图书馆",
    "圖書館",
    "L'Athenaeum",
    "O Ateneu",
}) do direMaulRooms[norm(room)] = "DMW" end
for _, room in ipairs({
    "gordok commons",
    "the gordok commons",
    "halls of destruction",
    "Hallen der Zerstörung",
    "Salas de la Destrucción",
    "Halls de la Destruction",
    "Sale della Distruzione",
    "파괴의 전당",
    "Salões da Destruição",
    "Гибельные залы",
    "毁灭大厅",
    "毀滅大廳",
}) do direMaulRooms[norm(room)] = "DMN" end
local direMaulCreatures = {
    DME = { [11461] = true, [11462] = true, [11464] = true, [11465] = true, [13021] = true },
    DMW = { [11458] = true, [11459] = true, [11469] = true, [11470] = true, [11471] = true,
        [11472] = true, [11473] = true, [11475] = true, [11480] = true, [11483] = true, [11484] = true },
    DMN = { [11441] = true, [11444] = true, [11445] = true, [11448] = true, [11450] = true, [13036] = true },
}
local function direMaulWingFromRoom()
    for _, getter in ipairs({ GetSubZoneText or false, GetMinimapZoneText or false, GetAreaText or false }) do
        local key = norm(safeCall(getter))
        local wing = direMaulRooms[key]
        if wing then return LJ.instanceByKey and LJ.instanceByKey[wing] end
    end
end
local function direMaulWingFromCreature(npcID, name)
    if npcID then
        for key, ids in pairs(direMaulCreatures) do
            if ids[npcID] then return LJ.instanceByKey and LJ.instanceByKey[key] end
        end
    end
    return wingFromEvidence(dungeonsForMap(DIRE_MAUL_MAP_ID), npcID, name)
end
local function direMaulWingFromVisibleNPCs()
    local found, conflict
    local function inspect(unit)
        local inst = direMaulWingFromCreature(npcIDFromGUID(safeCall(UnitGUID, unit)), safeCall(UnitName, unit))
        if inst and found and found ~= inst then conflict = true end
        if inst then found = inst end
    end
    for _, unit in ipairs({ "target", "mouseover", "boss1", "boss2", "boss3", "boss4", "boss5" }) do inspect(unit) end
    for unit in pairs(visibleNameplates) do inspect(unit) end
    return not conflict and found or nil
end

local function findDungeon(name, mapID, hintNPCID, hintName, lfgDungeonID, forcedKey)
    local key = norm(name)
    if readable(mapID) and mapID == DIRE_MAUL_MAP_ID then
        -- The map ID is shared. A room or a creature in this visit takes
        -- precedence over queue metadata, saved runs and Journal selections.
        local room = direMaulWingFromRoom()
        if room then return room end
        local hint = direMaulWingFromCreature(hintNPCID, hintName)
        if hint then return hint end
        local visible = direMaulWingFromVisibleNPCs()
        if visible then return visible end
        if currentInstance and currentRun and currentRun.active and wingContextValid
            and DIRE_MAUL_WING_KEYS[currentInstance.key] then return currentInstance end
        -- Only an explicit instance name is useful when no room is available.
        for _, inst in ipairs(dungeonsForMap(mapID)) do
            if key ~= "" and (key == norm(inst.name) or key == norm(inst.englishName)) then return inst end
        end
        return nil
    end
    if key ~= "" then
        for _, inst in ipairs(dungeonList()) do
            if inst.kind == "dungeon" and (norm(inst.name) == key or norm(inst.englishName) == key) then
                return inst
            end
        end
    end
    local lfgWing = wingFromLFG(mapID, lfgDungeonID)
    if lfgWing then return lfgWing end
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
        if dungeonType(instanceType) and readable(mapID) and mapID ~= DIRE_MAUL_MAP_ID then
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
    resumeNeedsCheck, resumedKills, resumeBaseline = false, {}, nil
    local instanceName = safeCall(GetInstanceInfo)
    currentRun = {
        key = inst.key,
        instanceName = readable(instanceName) and type(instanceName) == "string" and instanceName or nil,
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
        lockKilled = {},
        hidden = false,
    }
    if visitChecked and visitCopy then runCopies[currentRun] = visitCopy end
    store.runs = type(store.runs) == "table" and store.runs or {}
    store.runs[inst.key] = currentRun
    store.run = currentRun
    lastXP, lastMoney = readXP(), readMoney()
end

local function prepareResumeCheck(run)
    resumeNeedsCheck, resumedKills = true, {}
    resumeBaseline = {
        elapsed = run.elapsed or 0, xp = run.xp or 0, gold = run.gold or 0,
        deaths = run.deaths or 0, npcKills = {},
    }
    for index, killed in pairs(run.killed or {}) do
        if killed then resumedKills[index] = true end
    end
    for index, kills in pairs(run.npcKills or {}) do
        resumeBaseline.npcKills[index] = {}
        for id, killed in pairs(kills) do
            if killed then resumeBaseline.npcKills[index][id] = true end
        end
    end
end

local function resumeRun(inst)
    local store = settings()
    store.runs = type(store.runs) == "table" and store.runs or {}
    local stored = store.runs[inst.key]
    if type(stored) ~= "table" and type(store.run) == "table" and store.run.key == inst.key then
        stored = store.run
    end
    if type(stored) == "table" and stored.key == inst.key and type(stored.started) == "number" then
        -- A copy may expire while we are away. Four hours is a stale-run
        -- fallback; earlier resets are checked using messages, lock data,
        -- session-local creature copy evidence and repeated bosses.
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
        if stored.leftAt ~= nil or stored.active == false then prepareResumeCheck(stored) end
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
        currentRun.lockKilled = type(currentRun.lockKilled) == "table" and currentRun.lockKilled or {}
        currentRun.active = true
        local instanceName = safeCall(GetInstanceInfo)
        if readable(instanceName) and type(instanceName) == "string" then
            currentRun.instanceName = instanceName
        end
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
    elseif selectedSharedWing and not DIRE_MAUL_WING_KEYS[inst.key] then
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
    if clearVisitCopy then clearVisitCopy() end
    wingContextValid = false
    resumeNeedsCheck = false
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
        -- A shared Dire Maul map after a loading transition does not prove
        -- that the previous wing is still active.
        local _, kind, _, _, _, _, _, mapID = safeCall(GetInstanceInfo)
        if not worldLoading and dungeonType(kind) and readable(mapID) and mapID == DIRE_MAUL_MAP_ID
            and currentInstance and DIRE_MAUL_WING_KEYS[currentInstance.key] and not wingContextValid then
            leaveRun()
        end
        return
    end

    if currentInstance == inst and currentRun and currentRun.active then
        wingContextValid = true
        currentRun.lastSeen = now()
        if needsLockCheck then
            needsLockCheck = false
            scheduleLockCheck()
        end
        return
    end
    pendingExit, exitRequested = nil, false
    if currentRun and currentRun.active then
        currentRun.active = false
        currentRun.lastSeen = now()
        currentRun.leftAt = currentRun.lastSeen
    end
    currentInstance = inst
    wingContextValid = true
    clearVisitCopy()
    resumeRun(inst)
    currentRun.enteredAt = now()
    needsLockCheck = false
    scheduleLockCheck()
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
    visibleNameplates = {}
    wingContextValid = false
    pendingExit = nil
    lockCheckSerial = lockCheckSerial + 1
    needsLockCheck = true
    clearVisitCopy()
    if currentRun and currentRun.active then
        exitRequested = true
        prepareResumeCheck(currentRun)
    end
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

local function restartAfterReset()
    if not (resumeNeedsCheck and currentRun and currentInstance) then return false end
    local inst, previous, oldKills, baseline = currentInstance, currentRun, resumedKills, resumeBaseline
    createRun(inst)
    -- Keep progress earned after re-entry if a reset is discovered later.
    if baseline then
        currentRun.elapsed = math.max(0, (previous.elapsed or 0) - baseline.elapsed)
        currentRun.started = now() - currentRun.elapsed
        currentRun.xp = math.max(0, (previous.xp or 0) - baseline.xp)
        currentRun.gold = math.max(0, (previous.gold or 0) - baseline.gold)
        currentRun.deaths = math.max(0, (previous.deaths or 0) - baseline.deaths)
        for bossIndex, killed in pairs(previous.killed or {}) do
            if killed and not oldKills[bossIndex] then currentRun.killed[bossIndex] = true end
        end
        for bossIndex, kills in pairs(previous.npcKills or {}) do
            local old = baseline.npcKills[bossIndex] or {}
            for id, killed in pairs(kills) do
                if killed and not old[id] then
                    currentRun.npcKills[bossIndex] = currentRun.npcKills[bossIndex] or {}
                    currentRun.npcKills[bossIndex][id] = true
                end
            end
        end
    end
    if frame and frame:IsShown() and not previewInstance then render(inst, currentRun) end
    return true
end

local function restartAfterRepeatedBoss(index, npcID)
    local wasKilled
    if npcID then
        wasKilled = resumeBaseline and resumeBaseline.npcKills[index] and resumeBaseline.npcKills[index][npcID]
    else
        wasKilled = resumedKills[index]
    end
    return wasKilled and restartAfterReset() or false
end

clearVisitCopy = function()
    visitGUID, visitCopy, visitChecked, copyUnavailable = nil, nil, false, false
end

-- Forever may obscure GUID components. Two distinct creatures must agree
-- within this visit before comparing the copy with one observed in this session.
observeCopy = function(unit)
    if not (currentInstance and currentRun and currentRun.active)
        or worldLoading or needsLockCheck or visitChecked or copyUnavailable or copyDisabled then return end
    local guid = safeCall(UnitGUID, unit)
    if not (readable(guid) and type(guid) == "string") then return end
    if guid == visitGUID then return end
    local kind, copy = guid:match("^(%a+)%-[^-]*%-[^-]*%-[^-]*%-([^-]+)%-%d+%-")
    if (kind ~= "Creature" and kind ~= "Vehicle") or not copy or copy == "0" then return end
    if context() ~= currentInstance then return end
    if not visitGUID then visitGUID, visitCopy = guid, copy; return end
    if copy ~= visitCopy then copyUnavailable, copyDisabled = true, true; return end
    visitChecked = true
    local previous = runCopies[currentRun]
    if previous and previous ~= copy and resumeNeedsCheck then restartAfterReset() end
    runCopies[currentRun] = copy
end

-- The lock API can provide encounter states for the instance being entered.
-- Normal dungeons may return no lock data. Never interpret an empty response
-- as a reset, and only compare names that match this dungeon's boss list.
local function readLockStates()
    if not (currentInstance and currentRun and currentRun.active) then return nil end
    local _, kind, _, _, _, _, _, mapID = safeCall(GetInstanceInfo)
    if not (dungeonType(kind) and readable(mapID)) then return nil end
    local sameMap = false
    for _, id in ipairs(currentInstance.instanceIDs or {}) do
        if id == mapID then sameMap = true; break end
    end
    if not sameMap then return nil end
    local seconds, _, total = safeCall(GetInstanceLockTimeRemaining)
    if not (readable(seconds) and type(seconds) == "number" and seconds >= 0
        and readable(total) and type(total) == "number" and total > 0 and total <= 100) then return nil end
    local states = {}
    local bosses = bossList(currentInstance)
    for i = 1, total do
        local name, _, killed, ineligible = safeCall(GetInstanceLockTimeRemainingEncounter, i)
        if readable(name) and type(name) == "string" and readable(killed) and type(killed) == "boolean" then
            for _, entry in ipairs(bosses) do
                if matchesBossName(entry.boss, norm(name)) then
                    if killed or (readable(ineligible) and ineligible == false) then
                        states[entry.sourceIndex] = killed
                    end
                    break
                end
            end
        end
    end
    if next(states) then return states end
end

scheduleLockCheck = function()
    if not (C_Timer and C_Timer.After and currentRun and currentRun.active) then return end
    lockCheckSerial = lockCheckSerial + 1
    local serial, run = lockCheckSerial, currentRun
    local function check(previousAlive, attempt)
        if serial ~= lockCheckSerial or currentRun ~= run or not run.active or worldLoading then return end
        local states = readLockStates()
        if states then
            run.lockKilled = type(run.lockKilled) == "table" and run.lockKilled or {}
            local alive = {}
            if resumeNeedsCheck then
                for index, killed in pairs(states) do
                    -- A false flag alone is not proof of a reset. Require a
                    -- previous confirmed lock flag for this encounter too.
                    if killed == false and run.lockKilled[index] and resumedKills[index] then
                        alive[index] = true
                        if previousAlive and previousAlive[index] then
                            restartAfterRepeatedBoss(index)
                            run = currentRun
                            break
                        end
                    end
                end
            end
            local changed = false
            for index, killed in pairs(states) do
                if killed then
                    run.lockKilled[index] = true
                    if not run.killed[index] then run.killed[index] = true; changed = true end
                end
            end
            if changed and frame and frame:IsShown() and not previewInstance then render(currentInstance, run) end
            if next(alive) and resumeNeedsCheck and attempt < 3 then
                C_Timer.After(1, function() check(alive, attempt + 1) end)
            end
        elseif attempt < 3 then
            C_Timer.After(1, function() check(nil, attempt + 1) end)
        end
    end
    C_Timer.After(1, function() check(nil, 1) end)
end

local function inspectReturnedBoss(unit)
    if not (resumeNeedsCheck and currentRun and currentInstance) then return end
    local id = npcIDFromGUID(safeCall(UnitGUID, unit))
    local name = norm(safeCall(UnitName, unit))
    local dead = safeCall(UnitIsDeadOrGhost, unit)
    if (not id and name == "") or not readable(dead) or dead ~= false then return end
    local feign = safeCall(UnitIsFeignDeath, unit)
    if readable(feign) and feign == true then return end
    for _, entry in ipairs(bossList(currentInstance)) do
        local boss = entry.boss
        if (id and boss.npc == id) or (not id and matchesBossName(boss, name)) then
            restartAfterRepeatedBoss(entry.sourceIndex)
            return
        end
        for index, npcID in ipairs(boss.npcIDs or {}) do
            if ((id and npcID == id) or (not id and matchesNPCName(boss, index, name)))
                and restartAfterRepeatedBoss(entry.sourceIndex, npcID) then return end
        end
    end
end

local function markNPCDeath(unitGUID, unitName, confirmedKill)
    if not (currentInstance and currentRun and currentRun.active) then return end
    local npcID = npcIDFromGUID(unitGUID)
    local wantedName = norm(unitName)
    if not npcID and wantedName == "" then return end

    local changed, killedNames = false, {}
    for _, entry in ipairs(bossList(currentInstance)) do
        local boss = entry.boss
        local sameBoss = (npcID and boss.npc == npcID)
            or (not boss.npcIDs and matchesBossName(boss, wantedName))
        if confirmedKill and sameBoss then
            restartAfterRepeatedBoss(entry.sourceIndex)
        end
        if confirmedKill and npcID and boss.npcIDs then
            for _, id in ipairs(boss.npcIDs) do
                if id == npcID then restartAfterRepeatedBoss(entry.sourceIndex, npcID); break end
            end
        end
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
        if confirmedKill then scheduleLockCheck() end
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
    if resumeNeedsCheck then
        for _, entry in ipairs(bossEntries) do
            local boss = entry.boss
            for _, npcID in ipairs(boss.npcIDs or {}) do
                if ids[npcID] and restartAfterRepeatedBoss(entry.sourceIndex, npcID) then break end
            end
            if (boss.npc and ids[boss.npc]) or matchesBossName(boss, encounterKey)
                or (norm(boss.name) ~= "" and names[norm(boss.name)]) then
                if restartAfterRepeatedBoss(entry.sourceIndex) then break end
            end
        end
    end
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
        scheduleLockCheck()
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
    local format = INSTANCE_RESET_SUCCESS or "%s has been reset."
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
    local allReset = false
    if readable(message) and type(message) == "string" then
        for _, format in ipairs({ INSTANCE_RESET_ALL_SUCCESS or false, INSTANCE_RESET_ALL or false }) do
            if type(format) == "string" and message == format then allReset = true end
        end
        if message == "All instances have been reset." then allReset = true end
    end
    if not resetName and not allReset then return end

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
        if inst and inst.kind == "dungeon" then
            local resetKey = norm(resetName)
            local matched = allReset or (resetKey ~= "" and (resetKey == norm(inst.name)
                or resetKey == norm(inst.englishName) or resetKey == norm(run.instanceName)))
            -- Reset messages may use the shared instance name. GetRealZoneText
            -- describes the player's current zone and cannot look up a map ID.
            local sharedName = (inst.name or ""):match("^(.+):%s*[^:]+$")
            local sharedEnglish = (inst.englishName or ""):match("^(.+):%s*[^:]+$")
            if not sharedName then
                sharedName = (inst.name or ""):match("^Upper (.+)$") or (inst.name or ""):match("^Lower (.+)$")
            end
            if not sharedEnglish then
                sharedEnglish = (inst.englishName or ""):match("^Upper (.+)$") or (inst.englishName or ""):match("^Lower (.+)$")
            end
            if not matched and norm(resetName) ~= "" then
                matched = (sharedName and norm(resetName) == norm(sharedName))
                    or (sharedEnglish and norm(resetName) == norm(sharedEnglish))
                    or (DIRE_MAUL_WING_KEYS[inst.key] and norm(resetName) == "diremaul")
            end
            if matched then
                store.runs[inst.key] = nil
                if store.run == run then store.run = nil end
                if currentRun == run then
                    leaveRun()
                    currentRun = nil
                end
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
    local inst
    if mapID == DIRE_MAUL_MAP_ID then
        inst = direMaulWingFromCreature(npcID, unitName)
    else
        inst = wingFromEvidence(candidates, npcID, unitName)
    end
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

onEvent("PLAYER_ENTERING_WORLD", function(_, isInitialLogin, isReloadingUi)
    -- A new login cannot inherit a verified live run from the previous session.
    -- A UI reload preserves the current session's run.
    if readable(isInitialLogin) and isInitialLogin == true and not (readable(isReloadingUi) and isReloadingUi == true) then
        local store = settings()
        store.runs, store.run, store.lastDireMaulDoor = {}, nil, nil
        currentRun, currentInstance = nil, nil
        resumeNeedsCheck, wingContextValid = false, false
        if frame and not previewInstance then frame:Hide() end
        if driver then driver:Hide() end
    elseif readable(isReloadingUi) and isReloadingUi == true then
        local store = settings()
        local _, kind, _, _, _, _, _, mapID = safeCall(GetInstanceInfo)
        for key, run in pairs(store.runs or {}) do
            if type(run) == "table" and run.active then
                local inst, sameMap = LJ.instanceByKey[key], false
                for _, id in ipairs(inst and inst.instanceIDs or {}) do
                    if readable(mapID) and id == mapID then sameMap = true; break end
                end
                if not dungeonType(kind) or not sameMap or (store.run and store.run.key ~= key) then
                    run.active = false
                    run.leftAt = run.leftAt or run.lastSeen or run.started
                end
            end
        end
    elseif currentRun and currentRun.active and not needsLockCheck then
        -- Some transitions reach this event without a preceding leaving-world
        -- notification. Recheck the current copy even if the map ID is unchanged.
        prepareResumeCheck(currentRun)
        needsLockCheck = true
        clearVisitCopy()
    end
    worldLoading = false
    local locked = safeCall(InCombatLockdown)
    if readable(locked) then combatActive = locked == true end
    scheduleContext()
    if currentRun and currentRun.active then scheduleExitConfirmation() end
end)
onEvent("PLAYER_LEAVING_WORLD", markRunLeftWorld)
onEvent("ZONE_CHANGED", scheduleContext)
onEvent("ZONE_CHANGED_INDOORS", scheduleContext)
onEvent("ZONE_CHANGED_NEW_AREA", function()
    scheduleContext()
    scheduleExitConfirmation()
end)
onEvent("PLAYER_TARGET_CHANGED", function() identifyUnit("target"); observeCopy("target"); inspectReturnedBoss("target"); inspectDeadUnit("target"); scheduleContext() end)
onEvent("UPDATE_MOUSEOVER_UNIT", function() identifyUnit("mouseover"); observeCopy("mouseover"); inspectReturnedBoss("mouseover"); inspectDeadUnit("mouseover"); scheduleContext() end)
onEvent("NAME_PLATE_UNIT_ADDED", scheduleContext)
onEvent("NAME_PLATE_UNIT_ADDED", function(_, unit)
    if not (readable(unit) and type(unit) == "string") then return end
    visibleNameplates[unit] = true
    identifyUnit(unit)
    observeCopy(unit)
    inspectReturnedBoss(unit)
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
onEvent("UPDATE_INSTANCE_INFO", function()
    if not worldLoading then scheduleLockCheck() end
end)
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
    markNPCDeath(unitGUID, nil, true)
end)
onEvent("PARTY_KILL", function(_, _, targetGUID)
    identifySharedWing(targetGUID)
    markNPCDeath(targetGUID, nil, true)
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
        if currentRun and currentRun.active and not visitChecked and not copyUnavailable and not copyDisabled then
            observeCopy("target")
            observeCopy("mouseover")
            for i = 1, 5 do observeCopy("boss" .. i) end
            for unit in pairs(visibleNameplates) do observeCopy(unit) end
        end
        if resumeNeedsCheck and currentRun and currentRun.active then
            inspectReturnedBoss("target")
            for unit in pairs(visibleNameplates) do inspectReturnedBoss(unit) end
        end
        if currentRun and currentRun.active then updateDeaths() end
        local name, instanceType, _, _, _, _, _, mapID = safeCall(GetInstanceInfo)
        if dungeonType(instanceType) and readable(mapID) then
            local sameMap = false
            if currentInstance and currentRun and currentRun.active then
                for _, id in ipairs(currentInstance.instanceIDs or {}) do
                    if id == mapID then sameMap = true; break end
                end
            end
            if not sameMap or mapID == DIRE_MAUL_MAP_ID then
                handleContext()
            end
        end
    end)
end
