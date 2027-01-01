local _, ns = ...
local L = ns.L

-- What the game's world map shows, on the screen's map too, each kind a layer the player turns on or off (the window's
-- "Show" drop-down; ns.char.options.layers). Every layer asks the client's own map API for the zones of the continent
-- shown and gives pins in world coordinates; a layer whose API this client lacks is listed but greyed out. What the
-- client answers is kept a few seconds (the zones of a continent are a few dozen).

local CACHE_SECONDS = 3
local POI_ICONS = "Interface\\Minimap\\POIIcons"

-- The zone maps of continent c (uiMapIDs).
local function zonesOf(c)
    local continent = ns.CONTINENT_MAPS[c]
    if continent and ns.IsZoneMap(continent) then return { continent } end
    if not (continent and C_Map.GetMapChildrenInfo) then return {} end
    local ok, list = pcall(C_Map.GetMapChildrenInfo, continent, Enum.UIMapType.Zone, true)
    local out = {}
    for _, info in ipairs(ok and list or {}) do out[#out + 1] = info.mapID end
    return out
end
ns.ContinentZones = zonesOf

-- A vector's x and y (nil, nil without one). Not `v and v:GetXY()`: `and` keeps only the first value.
local function xy(v)
    if not v then return nil, nil end
    return v:GetXY()
end

-- The first of these atlases the client has (nil for none): names change between clients.
local function atlasOf(names)
    if not (C_Texture and C_Texture.GetAtlasInfo) then return nil end
    for _, name in ipairs(names) do
        if C_Texture.GetAtlasInfo(name) then return name end
    end
    return nil
end

-- A quest in the log, as the game's map draws it: the round "..." while in progress, the "?" once ready to turn in
-- (the atlases, or the classic gossip icons where the client lacks them).
local QUEST_ICONS = {
    ready = { atlas = { "QuestTurnin", "quest-turnin" }, file = "Interface\\GossipFrame\\ActiveQuestIcon" },
    progress = { atlas = { "QuestIncomplete", "quest-incomplete" }, file = "Interface\\GossipFrame\\IncompleteQuestIcon" },
}
local function questIcon(ready)
    local spec = QUEST_ICONS[ready and "ready" or "progress"]
    return { atlas = atlasOf(spec.atlas), texture = spec.file, size = 18 }
end
ns.QuestIcon = questIcon

local function pin(p, title, icon)
    if not p then return nil end
    icon.title = title
    p.pin = icon
    return p
end

-- Each layer: key, label, whether the client has what it needs, and the pins of one continent:
-- { point with .pin = { title, texture | atlas, coords, size, color, desaturated, questID } }.
ns.LAYERS = {
    {
        key = "quests", label = L["Quests in your log"],
        available = function() return C_QuestLog and C_QuestLog.GetQuestsOnMap ~= nil end,
        collect = function(c)
            local out = {}
            for _, map in ipairs(zonesOf(c)) do
                local ok, list = pcall(C_QuestLog.GetQuestsOnMap, map)
                for _, q in ipairs(ok and list or {}) do
                    local ready = C_QuestLog.ReadyForTurnIn and C_QuestLog.ReadyForTurnIn(q.questID)
                    local title = C_QuestLog.GetTitleForQuestID and C_QuestLog.GetTitleForQuestID(q.questID)
                    local icon = questIcon(ready)
                    icon.questID = q.questID -- (a click opens it in Completao)
                    out[#out + 1] = pin(ns.PointFromMap(map, q.x, q.y), title or ("#" .. q.questID), icon)
                end
            end
            return out
        end,
    },
    {
        -- Questie's objective icons, when it is installed (QuestieBridge.lua)
        key = "questie", label = L["Quest objectives (Questie)"],
        available = function() return ns.Questie_Available() end,
        collect = function(c)
            local out = {}
            for _, o in ipairs(ns.Questie_Objectives()) do
                if o.point.c == c then out[#out + 1] = o.point end
            end
            return out
        end,
    },
    {
        -- Questie's "!": the quests the player can take (QuestieBridge.lua)
        key = "givers", label = L["Quests to take (Questie)"],
        available = function() return ns.Questie_GiversAvailable() end,
        collect = function(c)
            local out = {}
            for _, g in ipairs(ns.Questie_Givers()) do
                if g.point.c == c then out[#out + 1] = g.point end
            end
            return out
        end,
    },
    {
        key = "taxi", label = L["Flight masters"],
        available = function() return C_TaxiMap and C_TaxiMap.GetTaxiNodesForMap ~= nil end,
        collect = function(c)
            local out = {}
            local map = ns.CONTINENT_MAPS[c]
            local ok, list = pcall(C_TaxiMap.GetTaxiNodesForMap, map)
            local mine = UnitFactionGroup("player") == "Horde" and 1 or 2
            for _, n in ipairs(ok and list or {}) do
                if n.faction == 0 or n.faction == mine then
                    local x, y = xy(n.position)
                    local known = ns.TaxiKnown(n.nodeID)
                    out[#out + 1] = pin(x and ns.PointFromMap(map, x, y),
                        n.name .. (known and "" or ("  |cff999999(" .. L["not known"] .. ")|r")), {
                            texture = "Interface\\TaxiFrame\\UI-Taxi-Icon-" .. (known and "Green" or "Gray"),
                            size = known and 16 or 12,
                        })
                end
            end
            return out
        end,
    },
    {
        key = "poi", label = L["Points of interest"],
        available = function() return C_AreaPoiInfo and C_AreaPoiInfo.GetAreaPOIForMap ~= nil end,
        collect = function(c)
            local out = {}
            for _, map in ipairs(zonesOf(c)) do
                local ok, ids = pcall(C_AreaPoiInfo.GetAreaPOIForMap, map)
                for _, id in ipairs(ok and ids or {}) do
                    local info = C_AreaPoiInfo.GetAreaPOIInfo(map, id)
                    local x, y = xy(info and info.position)
                    if x then
                        local icon = { size = 16 }
                        if info.atlasName then
                            icon.atlas = info.atlasName
                        elseif info.textureIndex and GetPOITextureCoords then
                            icon.texture, icon.coords = POI_ICONS, { GetPOITextureCoords(info.textureIndex) }
                        else
                            icon.texture = POI_ICONS
                        end
                        out[#out + 1] = pin(ns.PointFromMap(map, x, y), info.name, icon)
                    end
                end
            end
            return out
        end,
    },
    {
        key = "dungeons", label = L["Dungeon entrances"],
        available = function() return C_EncounterJournal and C_EncounterJournal.GetDungeonEntrancesForMap ~= nil end,
        collect = function(c)
            local out = {}
            for _, map in ipairs(zonesOf(c)) do
                local ok, list = pcall(C_EncounterJournal.GetDungeonEntrancesForMap, map)
                for _, d in ipairs(ok and list or {}) do
                    local x, y = xy(d.position)
                    out[#out + 1] = pin(x and ns.PointFromMap(map, x, y), d.name,
                        { atlas = d.atlasName or atlasOf({ "Dungeon" }), texture = "Interface\\Minimap\\Dungeon", size = 18 })
                end
            end
            return out
        end,
    },
    {
        key = "group", label = L["Group members"],
        available = function() return GetNumGroupMembers ~= nil end,
        collect = function(c)
            local out = {}
            local raid = IsInRaid and IsInRaid()
            for i = 1, (GetNumGroupMembers() or 0) do
                local unit = raid and ("raid" .. i) or ("party" .. i)
                local x, y, _, instance = UnitPosition(unit)
                x, y, instance = ns.Plain(x), ns.Plain(y), ns.Plain(instance)
                if x and instance == c and not UnitIsUnit(unit, "player") then
                    local _, class = UnitClass(unit)
                    local color = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
                    out[#out + 1] = pin(ns.Point(c, x, y), UnitName(unit), {
                        texture = "Interface\\Buttons\\WHITE8x8", size = 8,
                        color = color and { color.r, color.g, color.b } or { 0.4, 0.8, 1 },
                    })
                end
            end
            return out
        end,
    },
    {
        key = "waypoint", label = L["Map pin"],
        available = function() return C_Map.GetUserWaypoint ~= nil end,
        collect = function()
            local w = C_Map.GetUserWaypoint()
            if not (w and w.uiMapID and w.position) then return {} end
            local x, y = w.position.x, w.position.y
            return { pin(ns.PointFromMap(w.uiMapID, x, y), L["Map pin"], { atlas = atlasOf({ "Waypoint-MapPin-Untracked" }),
                texture = "Interface\\Minimap\\POIIcons", coords = { 0, 0.125, 0.875, 1 }, size = 20 }) }
        end,
    },
    {
        key = "corpse", label = L["Your corpse"],
        available = function() return C_DeathInfo and C_DeathInfo.GetCorpseMapPosition ~= nil end,
        collect = function(c)
            for _, map in ipairs(zonesOf(c)) do
                local ok, pos = pcall(C_DeathInfo.GetCorpseMapPosition, map)
                local x, y = xy(ok and pos)
                if x then
                    return { pin(ns.PointFromMap(map, x, y), L["Your corpse"],
                        { texture = "Interface\\Minimap\\POIIcons", coords = { 0.5, 0.5625, 0, 0.0625 }, size = 16 }) }
                end
            end
            return {}
        end,
    },
}

function ns.LayerOn(key)
    local layers = ns.Option("layers", nil)
    if layers and layers[key] ~= nil then return layers[key] end
    return true -- every layer is on until turned off
end

function ns.SetLayer(key, on)
    local layers = ns.Option("layers", nil) or {}
    layers[key] = on and true or false
    ns.SetOption("layers", layers)
    ns.Layers_Forget()
end

local cache = {} -- [key] = { [continent] = { at, pins } }: several continents can be in view at once
function ns.Layers_Forget()
    cache = {}
end

-- Every pin of the layers that are on, for continent c; with `only` ({ [key] = true }), just those layers'.
function ns.Layers_Pins(c, only)
    local out = {}
    local now = GetTime()
    for _, layer in ipairs(ns.LAYERS) do
        if ns.LayerOn(layer.key) and (not only or only[layer.key]) and layer.available() then
            local byContinent = cache[layer.key] or {}
            cache[layer.key] = byContinent
            local entry = byContinent[c]
            if not (entry and now - entry.at < CACHE_SECONDS) then
                local ok, pins = pcall(layer.collect, c)
                entry = { at = now, pins = ok and pins or {} }
                byContinent[c] = entry
            end
            for _, p in ipairs(entry.pins) do
                p.layer = layer.key
                out[#out + 1] = p
            end
        end
    end
    return out
end

------------------------------------------------------------------------------------------------- the drop-down

local menu
-- The "Show" drop-down under `anchor`: a check per layer (greyed out when this client can't show it).
function ns.Layers_Menu(anchor)
    if not menu then
        menu = CreateFrame("Frame", "NavegaoLayersMenu", UIParent, "BackdropTemplate")
        menu:SetFrameStrata("DIALOG")
        menu:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            edgeSize = 12, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
        menu:SetBackdropColor(0.05, 0.05, 0.07, 0.97)
        menu:SetBackdropBorderColor(0.37, 0.83, 0.94, 1)
        menu:EnableMouse(true)
        menu.checks = {}
        for i, layer in ipairs(ns.LAYERS) do
            local check = CreateFrame("CheckButton", nil, menu, "UICheckButtonTemplate")
            check:SetSize(22, 22)
            check:SetPoint("TOPLEFT", 6, -6 - (i - 1) * 22)
            check.label = check:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            check.label:SetPoint("LEFT", check, "RIGHT", 2, 0)
            check.layer = layer
            check:SetScript("OnClick", function(self)
                ns.SetLayer(self.layer.key, self:GetChecked() and true or false)
                ns.Screen_Update()
            end)
            menu.checks[i] = check
        end
        menu:SetSize(200, 12 + #ns.LAYERS * 22)
        tinsert(UISpecialFrames, "NavegaoLayersMenu")
        menu:Hide()
    end
    if menu:IsShown() then menu:Hide() return end
    for _, check in ipairs(menu.checks) do
        local available = check.layer.available()
        check:SetChecked(ns.LayerOn(check.layer.key))
        check:SetEnabled(available)
        check.label:SetText(check.layer.label .. (available and "" or ("  |cff777777(" .. L["not in this client"] .. ")|r")))
    end
    menu:ClearAllPoints()
    menu:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -2)
    menu:Show()
end

function ns.Layers_MenuFrame()
    return menu
end
