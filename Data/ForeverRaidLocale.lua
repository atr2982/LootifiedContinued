-- LANGUAGE REVIEW: New Forever raid quest titles, objectives and NPC names below
-- need verification against each game's localized client. Preserve existing
-- translations where available. This layer also survives generated pack refreshes.
local _, LJ = ...
local ids = { 4182, 98325, 4903, 6502, 6602, 93314, 99600, 99602, 96265, 96266, 97267,
    98969, 98974, 98970, 98981, 98979, 99004, 99019, 99025, 99020, 99036, 99039, 99042 }
for lang, loader in pairs(LJ.Locales) do
    local original = loader
    LJ.Locales[lang] = function()
        local pack = original()
        for _, id in ipairs(ids) do
            local q = LJ.Data.Quests[id]
            if q then
                -- LANGUAGE REVIEW: untranslated entries retain their source wording.
                pack.questName[id] = pack.questName[id] or q.name
                pack.questObj[id] = pack.questObj[id] or q.obj
                for _, role in ipairs({ "start", "finish" }) do
                    local loc = q[role]
                    if type(loc) == "table" and loc.id and loc.name then
                        local names = loc.kind == "item" and pack.item or pack.npc
                        names[loc.id] = names[loc.id] or loc.name
                    end
                end
                for _, id in ipairs(q.choice or {}) do
                    local meta = LJ.Data.Items[id]
                    local name = meta and meta:match("^(.-)|")
                    if name and name ~= "" then pack.item[id] = pack.item[id] or name end
                end
            end
        end
        for _, inst in ipairs(LJ.Data.Instances) do
            if inst.key == "HYJAL" or inst.key == "BARROW" then
                pack.instance[inst.key] = pack.instance[inst.key] or inst.name
            end
            if inst.key == "HYJAL" or inst.key == "BARROW" or inst.key == "ONY" then
                local function AddItem(id)
                    local meta = LJ.Data.Items[id]
                    local name = meta and meta:match("^(.-)|")
                    if name and name ~= "" then pack.item[id] = pack.item[id] or name end
                end
                for _, boss in ipairs(inst.bosses) do
                    if boss.npc then pack.npc[boss.npc] = pack.npc[boss.npc] or boss.name end
                    for _, id in ipairs(boss.loot or {}) do AddItem(id) end
                end
                for _, id in ipairs(inst.trash or {}) do AddItem(id) end
            end
        end
        return pack
    end
end
