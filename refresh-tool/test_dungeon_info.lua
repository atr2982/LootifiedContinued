-- Offline Forever API/event simulation. Run from the addon root with Lua 5.1+.
local state = { name = "Blackrock Spire", kind = "party", map = 229, combat = false, units = {} }
local timers, handlers, frames, allFrames = {}, {}, {}, {}
local secret = {}
function issecretvalue(value) return value == secret end
function GetInstanceInfo() return state.name, state.kind, 1, "", 5, 0, false, state.map, 5, state.lfg end
function IsInInstance() return state.kind ~= "none", state.kind end
function UnitAffectingCombat() return state.combat end
function UnitGUID(unit) return state.units[unit] and state.units[unit].guid end
function UnitName(unit) return state.units[unit] and state.units[unit].name end
function UnitIsDeadOrGhost(unit) return state.units[unit] and state.units[unit].dead or false end
function UnitIsFeignDeath() return false end
function InCombatLockdown() return state.combat end
function GetSubZoneText() return state.subzone end
function UnitLevel() return 60 end
function UnitXP() return 0 end
function UnitXPMax() return 100 end
function GetMoney() return 0 end
function GetNumGroupMembers() return 0 end
function GetTime() return 10 end
function GetServerTime() return 100 end
function GetNumLootItems() return state.loot and 1 or 0 end
function GetLootSourceInfo() return state.loot, 1 end
function GetInstanceLockTimeRemaining() return 60, false, #(state.locked or {}), 0 end
function GetInstanceLockTimeRemainingEncounter(index)
    local entry = (state.locked or {})[index]
    if entry then return entry.name, nil, entry.killed end
end
function strsplit(sep, value)
    local parts, start = {}, 1
    while true do
        local first, last = value:find(sep, start, true)
        if not first then parts[#parts + 1] = value:sub(start); break end
        parts[#parts + 1] = value:sub(start, first - 1)
        start = last + 1
    end
    local unpackValues = unpack or table.unpack
    return unpackValues(parts)
end
C_Timer = {
    After = function(_, fn) timers[#timers + 1] = fn end,
    NewTicker = function() end,
}
local function noop() end
local function newFrame()
    local f = { shown = true, scripts = {} }
    function f:Show() self.shown = true end
    function f:Hide() self.shown = false end
    function f:IsShown() return self.shown end
    function f:SetShown(v) self.shown = v end
    function f:SetScript(k, v) self.scripts[k] = v end
    function f:CreateTexture() return newFrame() end
    function f:RegisterUnitEvent(event, ...) self.unitEvent = event; return true end
    return setmetatable(f, { __index = function() return noop end })
end
function CreateFrame(_, name)
    local f = newFrame()
    allFrames[#allFrames + 1] = f
    if name then frames[name] = f end
    return f
end
local colors = setmetatable({}, { __index = function() return { 1, 1, 1 } end })
local widgets = {
    CreateBox = newFrame, Text = newFrame, CreateButton = newFrame,
    Solid = newFrame, SetTooltip = noop,
    CreateScrollArea = function() return newFrame(), newFrame() end,
}
local lj = {
    cdb = {}, L = function(s) return s end, Widgets = widgets,
    Theme = { COLORS = colors, IsClassic = function() return false end, PANE = { windowBorder = {} } },
    Kit = { FadeLine = newFrame }, instanceByKey = {}, instancesByKind = { dungeon = {} },
}
local blockedEvents = {}
function lj:On(event, fn)
    if blockedEvents[event] == "error" then error("event registration blocked") end
    if blockedEvents[event] == "false" then return false end
    handlers[event] = handlers[event] or {}; table.insert(handlers[event], fn)
    return true
end
function lj:Listen() end
function lj:Fire() end
function lj:Debounce(_, _, fn) fn() end
local function event(name, ...)
    for _, fn in ipairs(handlers[name] or {}) do fn(name, ...) end
end
local function flush()
    local count = 0
    while #timers > 0 do
        count = count + 1
        assert(count < 20, "timer loop")
        table.remove(timers, 1)()
    end
end
assert(loadfile("Data/Instances.lua"))("LootifiedContinued", lj)
for _, inst in ipairs(lj.Data.Instances) do
    lj.instanceByKey[inst.key] = inst
    if inst.kind == "dungeon" then table.insert(lj.instancesByKind.dungeon, inst) end
end
assert(loadfile("UI/DungeonInfo.lua"))("LootifiedContinued", lj)
local function guid(id) return "Creature-0-1-2-3-" .. id .. "-0000000001" end
local function killed(key, index) return lj.cdb.dungeonInfo.runs[key].killed[index] end

-- Shared map initially has no identifiable wing. A visible boss resolves it.
event("PLAYER_ENTERING_WORLD")
assert(not lj.cdb.dungeonInfo or not lj.cdb.dungeonInfo.runs)
state.units.nameplate1 = { guid = guid(9196), name = "Highlord Omokk" }
event("NAME_PLATE_UNIT_ADDED", "nameplate1")
assert(lj.cdb.dungeonInfo.runs.LBRS.active)
assert(frames.LootifiedDungeonInfo:IsShown())
state.combat = true
event("PLAYER_REGEN_DISABLED")
state.name, state.kind, state.map = nil, nil, nil
event("PLAYER_TARGET_CHANGED")
flush()
assert(frames.LootifiedDungeonInfo:IsShown(), "combat closed the panel")
state.name, state.kind, state.map = "Blackrock Spire", "party", 229
event("PARTY_KILL", "Player-1", guid(9196))
assert(killed("LBRS", 3), "party kill did not mark Omokk")
event("UNIT_DIED", guid(9236))
assert(killed("LBRS", 6), "unit death did not mark Vosh'gajin")
state.loot = guid(9237)
event("LOOT_READY")
assert(killed("LBRS", 7), "loot did not mark Voone")
state.units.nameplate1 = { guid = guid(10220), name = "Halycon", dead = true }
-- Inspect a visible dead boss on a unit event.
local driver
for _, f in ipairs(allFrames) do
    if f ~= frames.LootifiedDungeonInfo and f.scripts.OnUpdate then driver = f end
end
assert(driver, "missing driver")
assert(driver.unitEvent == "UNIT_HEALTH")
driver.scripts.OnEvent(driver, "UNIT_HEALTH", "target")
state.units.target = state.units.nameplate1
driver.scripts.OnEvent(driver, "UNIT_HEALTH", "target")
assert(killed("LBRS", 13), "visible dead unit did not mark Halycon")
event("ENCOUNTER_END", 999, "Overlord Wyrmthalak", 1, 5, 0, {})
assert(not killed("LBRS", 16), "a wipe marked a boss")
event("ENCOUNTER_END", 999, "Overlord Wyrmthalak", 1, 5, 1, {})
assert(killed("LBRS", 16), "successful encounter did not mark the boss")
event("UNIT_DIED", secret)
event("PARTY_KILL", secret, secret)
event("ENCOUNTER_END", secret, secret, 1, 5, secret, secret)
-- A transition reported during combat must wait for combat to end.
state.kind, state.map = "none", 0
event("PLAYER_LEAVING_WORLD")
flush()
assert(frames.LootifiedDungeonInfo:IsShown(), "loading screen closed the panel")
event("PLAYER_ENTERING_WORLD")
flush()
assert(frames.LootifiedDungeonInfo:IsShown(), "combat transition closed the panel")
state.combat = false
event("PLAYER_REGEN_ENABLED")
flush()
assert(not frames.LootifiedDungeonInfo:IsShown(), "confirmed exit did not close the panel")
assert(not lj.cdb.dungeonInfo.runs.LBRS.active)

-- A selected shared wing can start a run even without a visible boss.
state.kind, state.map, state.name = "party", 229, "Blackrock Spire"
state.units, state.loot = {}, nil
lj.DungeonInfo:Toggle("UBRS")
assert(lj.cdb.dungeonInfo.runs.UBRS.active)
event("BOSS_KILL", 1000, "General Drakkisath")
assert(killed("UBRS", 8), "selected wing did not track its boss")

-- Encounter unit status can identify a wing even when its encounter name
-- differs from the catalog name.
state.kind, state.map = "none", 0
event("PLAYER_LEAVING_WORLD")
event("PLAYER_ENTERING_WORLD")
flush()
state.kind, state.map, state.name = "party", 229, "Blackrock Spire"
event("ENCOUNTER_END", 1001, "An unfamiliar encounter", 1, 5, 1, {
    { creatureID = 9196, creatureName = "Highlord Omokk", remainingHealthPercent = 0 },
})
assert(killed("LBRS", 3), "encounter status did not resolve and mark the wing")

-- Numeric LFG IDs distinguish shared wings even without a localized label.
state.kind, state.map = "none", 0
event("PLAYER_LEAVING_WORLD")
event("PLAYER_ENTERING_WORLD")
flush()
state.kind, state.map, state.name, state.lfg = "party", 229, "Blackrock Spire", 43
state.units, state.loot = {}, nil
event("PLAYER_ENTERING_WORLD")
assert(lj.DungeonInfo:GetCurrentInstance().key == "UBRS", "LFG ID did not resolve upper spire")
event("UNIT_LOOT", guid(10363), true)
assert(killed("UBRS", 8), "lootable unit did not mark Drakkisath")
-- A previously killed boss starting again must not clear other progress.
event("ENCOUNTER_START", 1000, "General Drakkisath")
assert(killed("UBRS", 8), "starting an encounter cleared the run")
-- A readable dead unit name can be used when the GUID is restricted.
state.units.target = { guid = secret, name = "The Beast", dead = true }
event("PLAYER_TARGET_CHANGED")
assert(killed("UBRS", 7), "readable dead boss name did not mark the boss")

-- A subzone label can distinguish wings without an LFG ID.
state.kind, state.map = "none", 0
event("PLAYER_LEAVING_WORLD")
event("PLAYER_ENTERING_WORLD")
flush()
state.kind, state.map, state.name, state.lfg, state.subzone = "party", 189, "Scarlet Monastery", nil, "Library"
event("PLAYER_ENTERING_WORLD")
assert(lj.DungeonInfo:GetCurrentInstance().key == "SMLIB", "subzone did not resolve library")

-- Registration failures must not abort loading or prevent the other trackers.
handlers, allFrames, frames, timers = {}, {}, {}, {}
lj.cdb = {}
blockedEvents.NAME_PLATE_UNIT_ADDED = "error"
blockedEvents.UNIT_DIED = "false"
blockedEvents.PARTY_KILL = "error"
blockedEvents.UNIT_LOOT = "error"
state.kind, state.map, state.name, state.lfg, state.subzone = "party", 229, "Blackrock Spire", 31, nil
assert(loadfile("UI/DungeonInfo.lua"))("LootifiedContinued", lj)
event("PLAYER_ENTERING_WORLD")
assert(frames.LootifiedDungeonInfo and frames.LootifiedDungeonInfo:IsShown(), "blocked events prevented startup")
event("ENCOUNTER_END", 111, "Highlord Omokk", 1, 5, 1, {})
assert(killed("LBRS", 3), "encounter end failed with blocked optional events")
event("BOSS_KILL", 112, "War Master Voone")
assert(killed("LBRS", 7), "boss kill failed with blocked optional events")
print("Dungeon Info event tests passed")
