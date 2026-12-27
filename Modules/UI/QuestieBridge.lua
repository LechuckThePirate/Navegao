local _, ns = ...

-- Quest objectives on the map (the swords to slay, the bags to loot...): where each objective of the quests in the
-- log still to be done can be done. Two sources, neither copied into Navegao:
--
-- * QuestieDB (the addon, `LibQuestieDB`, its public API): what each quest asks for (creatures, objects, items, an
--   event's spot), where those creatures and objects spawn, and who drops each item. The quest log says which
--   objectives are still to do: the game's objectives are in the order Questie gives them (creatures, objects,
--   items, kill credits, spells, then the event, with QuestieDB's "...ObjectiveFirst" hints), matched one to one.
--   Spawns are kept per zone (its AreaID, through QuestieDB's area -> uiMap table) in the zone map's 0-100.
-- * Questie, when it runs but QuestieDB isn't there: the icons it has put on the world map
--   (QuestieMap.questIdFrames: each map frame's `data`, `UiMapID`, `x`, `y`).

local QUESTIEDB_CONTRACT = 4
local MAX_DROPPERS = 25 -- an item dropped by more creatures than this (cloth, meat...) is shown at none: too vague

-- Icon types as Questie numbers them, and Navegao's own pictures when Questie's are not there.
local SLAY, LOOT, EVENT, OBJECT = 1, 2, 3, 4
local OWN_ICONS = {
    [SLAY] = "Interface\\Cursor\\Attack", [LOOT] = "Interface\\Cursor\\Pickup",
    [EVENT] = "Interface\\Cursor\\Quest", [OBJECT] = "Interface\\Cursor\\Interact", [5] = "Interface\\Cursor\\Speak",
}
local OBJECTIVE_ICONS = { [1] = true, [2] = true, [3] = true, [4] = true, [5] = true } -- slay, loot, event, object, talk

local function iconTexture(kind)
    local used = Questie and Questie.usedIcons
    return used and used[kind] or OWN_ICONS[kind]
end

------------------------------------------------------------------------------------------------- QuestieDB

local db         -- LibQuestieDB, once checked
local areaToMap  -- [AreaID] = uiMapID
local spots = {} -- ["npc:123"] = { points }, worked out once

local function questieDB()
    if db ~= nil then return db or nil end
    db = false
    local lib = LibQuestieDB
    if type(lib) == "table" and lib.Quest and lib.Npc and lib.Object and lib.Item
        and (not lib.RequireContract or lib.RequireContract(QUESTIEDB_CONTRACT)) then
        db = lib
    end
    return db or nil
end

-- QuestieDB keeps its area -> uiMap tables as Lua source ("return { ... }"), the override on top.
-- (loadstring is the game's Lua 5.1; later ones, where the tests may run, have load)
local compile = loadstring or load -- luacheck: ignore 143
local function decode(text)
    if type(text) == "table" then return text end
    if type(text) ~= "string" then return {} end
    local chunk = compile(text)
    local ok, t = pcall(chunk or error)
    return ok and type(t) == "table" and t or {}
end

local function mapOfArea(area)
    if not areaToMap then
        areaToMap = {}
        local zones = db.Support and db.Support.Get and db.Support.Get("ZoneDB")
        local private = zones and zones.private or {}
        for k, v in pairs(decode(private.areaIdToUiMapId)) do areaToMap[k] = v end
        for k, v in pairs(decode(private.areaIdToUiMapIdOverride)) do areaToMap[k] = v end
        local parents = decode(private.subZoneToParentZone)
        for k, v in pairs(decode(private.subZoneToParentZoneOverride)) do parents[k] = v end
        for sub, parent in pairs(parents) do
            if not areaToMap[sub] and areaToMap[parent] then areaToMap[sub] = areaToMap[parent] end
        end
    end
    local map = areaToMap[area]
    return map and map > 0 and map or nil
end

-- A spawn list ({ [AreaID] = { { x, y }, ... } }, 0-100) as world points; inside instances (-1) left out.
local function pointsOf(list, out)
    for area, coords in pairs(type(list) == "table" and list or {}) do
        local map = mapOfArea(area)
        if map then
            for _, xy in ipairs(coords) do
                if xy[1] and xy[1] >= 0 and xy[2] >= 0 then
                    out[#out + 1] = ns.PointFromMap(map, xy[1] / 100, xy[2] / 100)
                end
            end
        end
    end
    return out
end

local function get(entity, field, id)
    local ok, v = pcall(entity[field], id)
    return ok and v or nil
end

-- Where a creature or an object spawns, kept.
local function spawnsOf(kind, id)
    local key = kind .. ":" .. id
    if not spots[key] then
        spots[key] = pointsOf(get(kind == "npc" and db.Npc or db.Object, "spawns", id), {})
    end
    return spots[key]
end

-- The places of one objective: { { point, name } }, and its icon.
local function placesOf(objective)
    local out = {}
    local function add(kind, id)
        local name = get(kind == "npc" and db.Npc or db.Object, "name", id)
        for _, p in ipairs(spawnsOf(kind, id)) do out[#out + 1] = { point = p, name = name } end
    end
    local t = objective.type
    if t == "monster" then
        add("npc", objective.id)
        return out, SLAY
    elseif t == "killcredit" then
        for _, id in ipairs(objective.ids or {}) do add("npc", id) end
        return out, SLAY
    elseif t == "object" then
        add("object", objective.id)
        return out, OBJECT
    elseif t == "item" then
        local npcs, objects = get(db.Item, "npcDrops", objective.id) or {}, get(db.Item, "objectDrops", objective.id) or {}
        if #npcs + #objects <= MAX_DROPPERS then
            for _, id in ipairs(npcs) do add("npc", id) end
            for _, id in ipairs(objects) do add("object", id) end
        end
        return out, #npcs > 0 and LOOT or OBJECT
    elseif t == "event" then
        for _, p in ipairs(pointsOf(objective.spawns, {})) do out[#out + 1] = { point = p, name = objective.text } end
        return out, EVENT
    end
    return out, nil
end

-- A quest's objectives as QuestieDB knows them, in the order the quest log lists them.
local function objectivesOf(questID)
    local list = {}
    local raw = get(db.Quest, "objectives", questID) or {}
    local first = db.ObjectiveFirst or {}
    local function put(o, firstSet)
        if firstSet and firstSet[questID] then table.insert(list, 1, o) else list[#list + 1] = o end
    end
    for _, c in ipairs(raw[1] or {}) do put({ type = "monster", id = c[1], text = c[2] }) end
    for _, c in ipairs(raw[2] or {}) do put({ type = "object", id = c[1], text = c[2] }, first.objectObjectiveFirst) end
    for _, c in ipairs(raw[3] or {}) do put({ type = "item", id = c[1], text = c[2] }, first.itemObjectiveFirst) end
    if raw[4] then put({ type = "reputation" }) end
    for _, c in ipairs(type(raw[5]) == "table" and raw[5] or {}) do
        put({ type = "killcredit", ids = c[1], id = c[2], text = c[3] }, first.killCreditObjectiveFirst)
    end
    for _, c in ipairs(raw[6] or {}) do put({ type = "spell", id = c[1], text = c[2] }, first.spellObjectiveFirst) end
    local trigger = get(db.Quest, "triggerEnd", questID)
    if trigger then put({ type = "event", text = trigger[1], spawns = trigger[2] }, first.eventObjectiveFirst) end
    return list
end

-- The quests in the log not yet complete: { id, title }. Forever has C_QuestLog.GetInfo and no GetQuestLogTitle;
-- other classic clients the other way round. (Only read: an addon writing to C_QuestLog taints the game's UI.)
local function complete(questID, flag)
    if flag == 1 or flag == true then return true end
    local isComplete = C_QuestLog and C_QuestLog.IsComplete
    return isComplete ~= nil and isComplete(questID) == true
end

local function questLog()
    local out = {}
    local function add(questID, title, isHeader, isComplete)
        if questID and questID > 0 and not isHeader and not complete(questID, isComplete) then
            out[#out + 1] = { id = questID, title = title }
        end
    end
    local log = C_QuestLog
    if log and log.GetNumQuestLogEntries and log.GetInfo then
        for i = 1, (log.GetNumQuestLogEntries()) or 0 do
            local info = log.GetInfo(i)
            if info then add(info.questID, info.title, info.isHeader, info.isComplete) end
        end
    elseif GetNumQuestLogEntries and GetQuestLogTitle then
        for i = 1, (GetNumQuestLogEntries()) or 0 do
            local title, _, _, isHeader, _, isComplete, _, questID = GetQuestLogTitle(i)
            add(questID, title, isHeader, isComplete)
        end
    end
    return out
end

-- Whether the game says the objective (its i-th, of the kind QuestieDB says) is done.
local function finished(questID, i)
    if not (C_QuestLog and C_QuestLog.GetQuestObjectives) then return false end
    local ok, list = pcall(C_QuestLog.GetQuestObjectives, questID)
    local o = ok and list and list[i]
    return o ~= nil and o.finished == true
end

local function fromQuestieDB()
    local out = {}
    for _, q in ipairs(questLog()) do
        local title = q.title or get(db.Quest, "name", q.id)
        for i, objective in ipairs(objectivesOf(q.id)) do
            if not finished(q.id, i) then
                local places, kind = placesOf(objective)
                for _, place in ipairs(places) do
                    local target = place.name or objective.text or title
                    local p = ns.Point(place.point.c, place.point.x, place.point.y, target) -- (the kept spawns are shared)
                    p.pin = { title = title and (target .. "\n|cffffd100" .. title .. "|r") or target,
                        texture = iconTexture(kind), size = 14 }
                    p.pin.questID = q.id
                    out[#out + 1] = { point = p, questID = q.id, quest = title, target = target, icon = kind }
                end
            end
        end
    end
    return out
end

------------------------------------------------------------------------------------------------- Questie

local function questieMap()
    if not (QuestieLoader and QuestieLoader.ImportModule and Questie and Questie.usedIcons) then return nil end
    local ok, map = pcall(QuestieLoader.ImportModule, QuestieLoader, "QuestieMap")
    return ok and type(map) == "table" and type(map.questIdFrames) == "table" and map or nil
end

local function questName(data)
    local q = data.QuestData
    return type(q) == "table" and (q.name or q.Name) or nil
end

local function fromQuestie(map)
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
                    p.pin.questID = questID
                    out[#out + 1] = { point = p, questID = questID, quest = quest, target = target, icon = data.Icon }
                end
            end
        end
    end
    return out
end

------------------------------------------------------------------------------------------------- the objectives

-- Where the objectives come from: "questiedb", "questie" or nil.
function ns.Questie_Source()
    if questieDB() then return "questiedb" end
    if questieMap() then return "questie" end
    return nil
end

function ns.Questie_Available()
    return ns.Questie_Source() ~= nil
end

-- Every spot of an objective still to do: { point (with .pin = { title, texture, size }), questID, quest = its
-- name, target = what to slay, loot or use there, icon = Questie's icon type }. Kept a second: the map asks once per
-- continent, and the search too.
local KEEP_SECONDS = 1
local last, lastAt
function ns.Questie_Objectives()
    if last and GetTime() - lastAt < KEEP_SECONDS then return last end
    local list
    if questieDB() then
        local ok, found = pcall(fromQuestieDB)
        list = ok and found or {}
        if not ok and not ns.questieError then -- said once, so the player can tell
            ns.questieError = tostring(found)
            print("|cff5fd3f0Navegao!!|r QuestieDB: " .. ns.questieError)
        end
    else
        local map = questieMap()
        list = map and fromQuestie(map) or {}
    end
    last, lastAt = list, GetTime()
    return list
end

------------------------------------------------------------------------------------------------- quests to take

-- The "!" Questie puts where a quest can be taken (its frames' data.Type "available"): Questie has already worked
-- out which quests the player can take (level, faction, class, chains done...), so Navegao shows just those.
local GIVER_ICON = "Interface\\GossipFrame\\AvailableQuestIcon"

local function giversFrom(map)
    local out = {}
    for questID, names in pairs(map.questIdFrames) do
        for _, name in pairs(names) do
            local f = _G[name]
            local data = f and f.data
            -- (pooled frames as for the objectives; a dungeon's starter drawn at its entrance is kept too)
            if data and not f.miniMapIcon and data.Id == questID and data.Type == "available" and f.UiMapID and f.x then
                local quest = questName(data) or ("#" .. questID)
                local p = ns.PointFromMap(f.UiMapID, f.x / 100, f.y / 100, quest)
                if p then
                    local level = type(data.QuestData) == "table" and tonumber(data.QuestData.level)
                    local title = level and ("[" .. level .. "] " .. quest) or quest
                    p.pin = { title = data.Name and (title .. "\n|cffffd100" .. data.Name .. "|r") or title,
                        texture = Questie.usedIcons[data.Icon] or GIVER_ICON, size = 16 }
                    p.pin.questID = questID
                    out[#out + 1] = { point = p, questID = questID, quest = quest, giver = data.Name }
                end
            end
        end
    end
    return out
end

function ns.Questie_GiversAvailable()
    return questieMap() ~= nil
end

-- Every spot where a quest can be taken: { point (with .pin), questID, quest = its name, giver = who gives it }.
-- Kept a second, as the objectives.
local givers, giversAt
function ns.Questie_Givers()
    if givers and GetTime() - giversAt < KEEP_SECONDS then return givers end
    local map = questieMap()
    local ok, found = false, nil
    if map then ok, found = pcall(giversFrom, map) end
    givers, giversAt = ok and found or {}, GetTime()
    return givers
end

------------------------------------------------------------------------------------------------- Alt-click on its icons

-- Questie's icon on the world map (OpenMap's too) under the cursor, or nil. Its icons are buttons that keep the
-- click from the map. Only looked at, never hooked: they are pooled, and Questie asks other addons to leave them alone.
local function iconUnderCursor()
    local f
    if GetMouseFoci then f = (GetMouseFoci() or {})[1] elseif GetMouseFocus then f = GetMouseFocus() end
    if type(f) ~= "table" or (f.IsForbidden and f:IsForbidden()) then return nil end
    local name = f.GetName and f:GetName()
    if type(name) ~= "string" or not name:find("^QuestieFrame%d+$") then return nil end
    return type(f.data) == "table" and not f.miniMapIcon and f.UiMapID and f.x and f.y and f or nil
end

-- A stop where the icon is, named as the same spot is on Navegao's own map (a quest to take by the quest, the rest
-- by who or what is there).
local function addIcon(f)
    local data = f.data
    local p = ns.PointFromMap(f.UiMapID, f.x / 100, f.y / 100)
    if not p then return false end
    local manual = type(data.ManualTooltipData) == "table" and data.ManualTooltipData.Title -- (townsfolk)
    local quest = questName(data)
    p.title = data.Type == "available" and quest or data.Name or manual or quest or ns.PointTitle(p)
    return ns.Route_Add(p)
end

-- The mouse's buttons, wherever they are pressed: a click is pressed and let go on the same icon, Alt held.
local pressed
function ns.Questie_Mouse(event, button)
    if button ~= "LeftButton" then return end
    local was = pressed
    pressed = nil
    if not (IsAltKeyDown() and WorldMapFrame and WorldMapFrame:IsShown()) then return end
    local ok, f = pcall(iconUnderCursor)
    if not (ok and f) then return end
    if event == "GLOBAL_MOUSE_DOWN" then pressed = f elseif was == f then addIcon(f) end
end

-- What each step finds, for /navegao objectives: the source, then a line per quest in the log.
function ns.Questie_Diagnose()
    local lines = {}
    local function say(fmt, ...) lines[#lines + 1] = fmt:format(...) end
    local lib = LibQuestieDB
    say("LibQuestieDB: %s, contract 4: %s, Questie: %s, source: %s", tostring(type(lib) == "table"),
        tostring(type(lib) == "table" and lib.RequireContract and lib.RequireContract(QUESTIEDB_CONTRACT)),
        tostring(questieMap() ~= nil), tostring(ns.Questie_Source()))
    if ns.questieError then say("error: %s", ns.questieError) end
    if not questieDB() then return lines end
    local n = 0
    mapOfArea(0) -- (builds the table)
    for _ in pairs(areaToMap or {}) do n = n + 1 end
    say("areas with a map: %d", n)
    for _, q in ipairs(questLog()) do
        local objectives = objectivesOf(q.id)
        local parts = {}
        for i, o in ipairs(objectives) do
            local ok, places = pcall(placesOf, o)
            parts[#parts + 1] = ("%s%s %s:%s"):format(o.type, finished(q.id, i) and "(done)" or "", tostring(o.id),
                ok and tostring(#places) or ("ERR " .. tostring(places)))
        end
        say("%d %s: %s", q.id, tostring(q.title), #parts > 0 and table.concat(parts, ", ") or "no objectives in QuestieDB")
    end
    if #questLog() == 0 then
        say("no quest read from the log (C_QuestLog.GetInfo: %s, GetQuestLogTitle: %s)",
            tostring(C_QuestLog ~= nil and C_QuestLog.GetInfo ~= nil), tostring(GetQuestLogTitle ~= nil))
    end
    return lines
end

-- Forgets what was worked out (the tests, a QuestieDB loaded late).
function ns.Questie_Reset()
    db, areaToMap, spots, last, givers = nil, nil, {}, nil, nil
end
