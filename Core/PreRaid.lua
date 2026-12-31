-- The refresh tool resolves acquisition dependencies outside the game.
-- Only confirmed raid requirements are included in these exclusion tables.
local _, LJ = ...
local P = {}
LJ.PreRaid = P

function P.IsItem(id)
    return id ~= nil and LJ.Data.PreRaidExcludedItems[id] ~= true
        and not (LJ.Data.VerifiedRaidGatedItems and LJ.Data.VerifiedRaidGatedItems[id])
end

function P.IsQuest(id)
    return id ~= nil and LJ.Data.PreRaidExcludedQuests[id] ~= true
end

function P.IsCraft(id)
    return id ~= nil and LJ.Data.PreRaidExcludedCrafts[id] ~= true
end

function P.WorldSource(id, npc)
    local sources = LJ.Data.PreRaidExcludedWorld[id]
    return not sources or sources[npc] ~= true
end
