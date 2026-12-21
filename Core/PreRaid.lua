-- The refresh tool resolves acquisition dependencies outside the game.
-- Only routes that reach a non-raid source are included in these tables.
local _, LJ = ...
local P = {}
LJ.PreRaid = P

function P.IsItem(id)
    return id and LJ.Data.PreRaidItems[id] == true or false
end

function P.IsQuest(id)
    return id and LJ.Data.PreRaidQuests[id] == true or false
end

function P.IsCraft(id)
    return id and LJ.Data.PreRaidCrafts[id] == true or false
end

function P.WorldSource(id, npc)
    local sources = LJ.Data.PreRaidWorld[id]
    return sources and sources[npc] == true or false
end
