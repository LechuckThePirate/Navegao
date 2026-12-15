local _, ns = ...

-- Questie's quest objectives (the swords to slay, the bags to loot, the hands, the cogs...), read from Questie while
-- it runs, when it is installed: nothing of its data is copied into Navegao. Questie keeps the icons it has put on
-- the world map in QuestieMap.questIdFrames ([questID] = { frame names }); each map icon (not its minimap twin)
-- carries its uiMapID, its x and y (0-100) and `data`: the objective's target's name, the quest, and which icon.

local OBJECTIVE_ICONS = { [1] = true, [2] = true, [3] = true, [4] = true, [5] = true } -- slay, loot, event, object, talk

local function questieMap()
    if not (QuestieLoader and QuestieLoader.ImportModule and Questie and Questie.usedIcons) then return nil end
    local ok, map = pcall(QuestieLoader.ImportModule, QuestieLoader, "QuestieMap")
    return ok and type(map) == "table" and type(map.questIdFrames) == "table" and map or nil
end

-- Whether Questie is there to read.
function ns.Questie_Available()
    return questieMap() ~= nil
end

local function questName(data)
    local q = data.QuestData
    return type(q) == "table" and (q.name or q.Name) or nil
end

-- Every objective icon Questie shows: { point (with .pin = { title, texture, size }), questID, quest = its name,
-- target = what to slay, loot or use there }.
function ns.Questie_Objectives()
    local map = questieMap()
    if not map then return {} end
    local out = {}
    for questID, names in pairs(map.questIdFrames) do
        for _, name in pairs(names) do
            local f = _G[name]
            local data = f and f.data
            -- (frames are pooled: one reused for another quest is skipped until Questie lists it again)
            if data and not f.miniMapIcon and data.Id == questID and OBJECTIVE_ICONS[data.Icon] and f.UiMapID and f.x then
                local quest = questName(data)
                local target = data.Name or quest
                local p = ns.PointFromMap(f.UiMapID, f.x / 100, f.y / 100, target)
                if p then
                    p.pin = { title = quest and (target .. "\n|cffffd100" .. quest .. "|r") or target,
                        texture = Questie.usedIcons[data.Icon], size = 14 }
                    out[#out + 1] = { point = p, questID = questID, quest = quest, target = target, icon = data.Icon }
                end
            end
        end
    end
    return out
end
