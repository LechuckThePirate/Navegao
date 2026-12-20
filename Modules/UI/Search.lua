local _, ns = ...
local L = ns.L

-- The search box at the top of Navegao's window: type a few letters of a place and go there. It finds the quests in
-- the log (where the game's map puts each one's current objective, or its turn-in), the flight masters of the
-- player's faction, the hearthstone's home, the boats' and zeppelins' docks, dungeon entrances and the map's points
-- of interest, the towns and other places drawn on the zone maps, and the zones. Enter (or a click) makes the route
-- just that place, Shift adds it as one more stop, Ctrl only shows it on the map.
--
-- Fast: what never moves (the places, the flight masters...) is gathered once; the quests and what the game's map
-- can change are gathered again only when older than REFRESH_SECONDS. Names are matched folded (lower case, no
-- accents), so "taurajo" finds "Campamento Taurajo" and "orgri" finds "Orgrimmar".

local REFRESH_SECONDS = 3
local MAX_RESULTS = 10
local ROW_H = 20

-- Which kind comes first among results that match equally well.
local KIND_RANK = { quest = 1, objective = 1, giver = 1.5, taxi = 2, home = 3, dock = 4, dungeon = 5, place = 6, zone = 7, poi = 8, pin = 9 }

local ICON_TRIM = ns.ICON_TRIM
local ICONS = {
    taxi = { texture = "Interface\\TaxiFrame\\UI-Taxi-Icon-Green" },
    taxiUnknown = { texture = "Interface\\TaxiFrame\\UI-Taxi-Icon-Gray" },
    home = { texture = "Interface\\Icons\\INV_Misc_Rune_01", coords = ICON_TRIM },
    dock = { texture = "Interface\\Icons\\INV_Misc_Spyglass_02", coords = ICON_TRIM },
    place = { texture = "Interface\\Icons\\Ability_Townwatch", coords = ICON_TRIM },
    zone = { texture = "Interface\\Icons\\INV_Misc_Map_01", coords = ICON_TRIM },
}

------------------------------------------------------------------------------------------------- matching

-- Accented letters (UTF-8) as plain ones: what the Spanish, French, German... clients' names have.
local FOLD = {
    ["á"] = "a", ["à"] = "a", ["â"] = "a", ["ä"] = "a", ["Á"] = "a", ["À"] = "a", ["Â"] = "a", ["Ä"] = "a",
    ["é"] = "e", ["è"] = "e", ["ê"] = "e", ["ë"] = "e", ["É"] = "e", ["È"] = "e", ["Ê"] = "e", ["Ë"] = "e",
    ["í"] = "i", ["ì"] = "i", ["î"] = "i", ["ï"] = "i", ["Í"] = "i", ["Ì"] = "i", ["Î"] = "i", ["Ï"] = "i",
    ["ó"] = "o", ["ò"] = "o", ["ô"] = "o", ["ö"] = "o", ["Ó"] = "o", ["Ò"] = "o", ["Ô"] = "o", ["Ö"] = "o",
    ["ú"] = "u", ["ù"] = "u", ["û"] = "u", ["ü"] = "u", ["Ú"] = "u", ["Ù"] = "u", ["Û"] = "u", ["Ü"] = "u",
    ["ñ"] = "n", ["Ñ"] = "n", ["ç"] = "c", ["Ç"] = "c", ["ß"] = "ss",
}

-- A text as it is compared: lower case, no accents, no colour codes, the punctuation as spaces, one space between words.
function ns.Search_Fold(s)
    s = (s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    s = s:gsub("[\195][\128-\191]", FOLD):lower()
    s = s:gsub("[%p%c]", function(ch) return ch == "'" and "" or " " end)
    return (s:gsub("%s+", " "):gsub("^ ", ""):gsub(" $", ""))
end

-- How well a folded name matches the folded words typed: 0 the whole name, 1 its start, 2 the start of a word, 3
-- somewhere inside, 4 every word somewhere; nil not at all.
local function score(name, query, words)
    if name == query then return 0 end
    local at = name:find(query, 1, true)
    if at == 1 then return 1 end
    if at and name:sub(at - 1, at - 1) == " " then return 2 end
    if at then return 3 end
    if #words < 2 then return nil end
    for _, w in ipairs(words) do
        if not name:find(w, 1, true) then return nil end
    end
    return 4
end

------------------------------------------------------------------------------------------------- what can be found

local static, dynamic, dynamicAt

local function entry(list, kind, name, p, icon, detail)
    if not (p and name and name ~= "") then return end
    list[#list + 1] = { kind = kind, name = name, key = ns.Search_Fold(name), point = ns.Point(p.c, p.x, p.y, name),
        icon = icon, detail = detail }
end

local function continents()
    local out = {}
    for c in pairs(ns.CONTINENT_MAPS or {}) do out[#out + 1] = c end
    table.sort(out)
    return out
end

-- The other docks a transport calls at, by their zone's name: where it goes.
local function dockName(dock, docks)
    local to, seen = {}, {}
    for _, other in ipairs(docks) do
        if other.transport == dock.transport and other ~= dock then
            local name = ns.ZoneName(ns.Point(other.c, other.x, other.y))
            if name and not seen[name] then
                seen[name] = true
                to[#to + 1] = name
            end
        end
    end
    if #to == 0 then return nil end
    local fmt = dock.transport.kind == "zeppelin" and L["Zeppelin to %s"] or L["Boat to %s"]
    return fmt:format(table.concat(to, ", "))
end

-- What never moves: the places and zones, the flight masters, the docks.
local function gatherStatic()
    local list = {}
    for _, c in ipairs(continents()) do
        for _, z in ipairs(ns.ZoneLabels(c)) do entry(list, "zone", z.name, ns.Point(c, z.x, z.y), ICONS.zone, L["Zone"]) end
        for _, z in ipairs(ns.SubzoneLabels(c)) do entry(list, "place", z.name, ns.Point(c, z.x, z.y), ICONS.place) end
    end
    for id in pairs(ns.TAXI_NODES or {}) do
        if ns.TaxiUsable(id) then
            local node = ns.TaxiNode(id)
            local known = ns.TaxiKnown(id)
            entry(list, "taxi", ns.TaxiName(id), node, known and ICONS.taxi or ICONS.taxiUnknown,
                L["Flight master"] .. (known and "" or ("  |cff999999(" .. L["not known"] .. ")|r")))
        end
    end
    local docks = ns.TransportDocks()
    for _, d in ipairs(docks) do
        if not ns.TransportHostile(d.transport) then entry(list, "dock", dockName(d, docks), d, ICONS.dock) end
    end
    return list
end

-- The quests in the log where the game's map shows them: the spot of the objective under way, or of the turn-in.
local function gatherQuests(list)
    if not (C_QuestLog and C_QuestLog.GetQuestsOnMap) then return end
    local seen = {}
    for _, c in ipairs(continents()) do
        for _, map in ipairs(ns.ContinentZones(c)) do
            local ok, quests = pcall(C_QuestLog.GetQuestsOnMap, map)
            for _, q in ipairs(ok and quests or {}) do
                if q.questID and not seen[q.questID] then
                    seen[q.questID] = true
                    local ready = C_QuestLog.ReadyForTurnIn and C_QuestLog.ReadyForTurnIn(q.questID)
                    local title = C_QuestLog.GetTitleForQuestID and C_QuestLog.GetTitleForQuestID(q.questID)
                    entry(list, "quest", title or ("#" .. q.questID), ns.PointFromMap(map, q.x, q.y), ns.QuestIcon(ready),
                        ready and ("|cff33ff33" .. L["ready to turn in"] .. "|r") or nil)
                end
            end
        end
    end
end

-- Questie's objectives (QuestieBridge.lua), when it is installed: one result for each quest's target (what to
-- slay, loot or use), at its spot nearest the player; found by the target's name or the quest's.
local function gatherObjectives(list)
    local here = ns.PlayerPoint()
    local best = {}
    for _, o in ipairs(ns.Questie_Objectives()) do
        local key = o.questID .. ":" .. o.target
        local d = ns.Distance(here, o.point) or math.huge
        if not best[key] or d < best[key].d then best[key] = { o = o, d = d } end
    end
    for _, b in pairs(best) do
        local o = b.o
        entry(list, "objective", o.target, o.point, o.point.pin, o.quest)
        local e = list[#list]
        if e and o.quest then e.key = e.key .. " " .. ns.Search_Fold(o.quest) end
    end
end

-- The quests one can take (Questie's "!", QuestieBridge.lua): each once, where it is taken nearest the player;
-- found by the quest's name or the giver's.
local function gatherGivers(list)
    local here = ns.PlayerPoint()
    local best = {}
    for _, g in ipairs(ns.Questie_Givers()) do
        local d = ns.Distance(here, g.point) or math.huge
        if not best[g.questID] or d < best[g.questID].d then best[g.questID] = { g = g, d = d } end
    end
    for _, b in pairs(best) do
        local g = b.g
        entry(list, "giver", g.quest, g.point, g.point.pin, g.giver or L["Quest to take"])
        local e = list[#list]
        if e and g.giver then e.key = e.key .. " " .. ns.Search_Fold(g.giver) end
    end
end

-- What can change: the quests, Questie's objectives and quests to take, the home, and from the game's map the dungeon entrances, its points of interest,
-- the map pin and the corpse (whatever layers this client has, shown or not).
local LAYER_KINDS = { dungeons = "dungeon", poi = "poi", waypoint = "pin", corpse = "pin" }
local function gatherDynamic()
    local list = {}
    gatherQuests(list)
    gatherObjectives(list)
    gatherGivers(list)
    local home = ns.HearthPoint()
    if home then entry(list, "home", home.title, home, ICONS.home, L["Hearthstone"]) end
    for _, layer in ipairs(ns.LAYERS or {}) do
        local kind = LAYER_KINDS[layer.key]
        if kind and layer.available() then
            for _, c in ipairs(continents()) do
                local ok, pins = pcall(layer.collect, c)
                for _, p in ipairs(ok and pins or {}) do
                    local icon = p.pin or {}
                    entry(list, kind, icon.title, p, icon, layer.label)
                end
                if layer.key == "waypoint" then break end -- (one pin, whatever the continent)
            end
        end
    end
    return list
end

-- Everything that can be found; `fresh` gathers it all again (a flight master learnt, a new home...).
function ns.Search_Entries(fresh)
    local now = GetTime()
    if fresh or not static then static = gatherStatic() end
    if fresh or not dynamic or now - dynamicAt >= REFRESH_SECONDS then dynamic, dynamicAt = gatherDynamic(), now end
    return static, dynamic
end

function ns.Search_Forget()
    static, dynamic = nil, nil
end

-- The best matches for what was typed, at most `max`: the better match first, then by kind (quests, flight
-- masters...), then the nearer. Nothing typed: the quests in the log, the nearest first.
function ns.Search_Find(text, max)
    max = max or MAX_RESULTS
    local query = ns.Search_Fold(text)
    local words = {}
    for w in query:gmatch("%S+") do words[#words + 1] = w end
    local here = ns.PlayerPoint()
    local found = {}
    local seen = {}
    local function consider(e)
        local s
        if query == "" then
            s = e.kind == "quest" and 0 or nil
        else
            s = score(e.key, query, words)
        end
        if not s then return end
        -- the same name at the same spot once (a flight master that is also a POI, a place in two zones' maps)
        local id = ("%s:%d:%d"):format(e.key, math.floor(e.point.x / 50), math.floor(e.point.y / 50))
        if seen[id] then return end
        seen[id] = true
        found[#found + 1] = { entry = e, score = s, distance = ns.Distance(here, e.point) or math.huge }
    end
    local a, b = ns.Search_Entries()
    for _, e in ipairs(b) do consider(e) end
    for _, e in ipairs(a) do consider(e) end
    table.sort(found, function(p, q)
        if p.score ~= q.score then return p.score < q.score end
        local rp, rq = KIND_RANK[p.entry.kind] or 99, KIND_RANK[q.entry.kind] or 99
        if rp ~= rq then return rp < rq end
        if p.distance ~= q.distance then return p.distance < q.distance end
        return p.entry.key < q.entry.key
    end)
    local out = {}
    for i = 1, math.min(max, #found) do out[i] = found[i].entry end
    return out
end

-- Goes to a result: the route becomes that place, or (asStop) it is added as one more stop, or (look) the map only
-- shows it.
function ns.Search_Go(e, how)
    if not e then return end
    local p = ns.Point(e.point.c, e.point.x, e.point.y, e.name)
    if how == "look" then
        ns.Screen_LookAt(p)
    elseif how == "stop" then
        ns.Route_Add(p)
    else
        ns.Route_Set(p)
    end
end

------------------------------------------------------------------------------------------------- the box

local bar, results
local rows = {}
local shownResults = {}
local selected = 1

-- What a click or Enter does, by the modifier held.
local function how()
    if IsShiftKeyDown and IsShiftKeyDown() then return "stop" end
    if IsControlKeyDown and IsControlKeyDown() then return "look" end
    return "go"
end

local function setIcon(tex, icon)
    icon = icon or {}
    if icon.atlas and tex.SetAtlas then
        tex:SetTexCoord(0, 1, 0, 1)
        tex:SetAtlas(icon.atlas)
    else
        tex:SetTexture(icon.texture or "Interface\\Icons\\INV_Misc_QuestionMark")
        local cd = icon.coords
        if cd then tex:SetTexCoord(cd[1], cd[2], cd[3], cd[4]) else tex:SetTexCoord(0, 1, 0, 1) end
    end
    local color = icon.color
    tex:SetVertexColor(color and color[1] or 1, color and color[2] or 1, color and color[3] or 1)
end

-- The second line of a result: what it is, and the zone it is in (worked out for the few shown only).
local function detailOf(e)
    if e.zoneName == nil then
        e.zoneName = e.kind ~= "zone" and ns.ZoneName(e.point) or false
    end
    local parts = {}
    if e.detail then parts[#parts + 1] = e.detail end
    if e.zoneName and e.zoneName ~= e.name then parts[#parts + 1] = e.zoneName end
    return table.concat(parts, " - ")
end

local function close()
    if results then results:Hide() end
end

local function choose(i, mode)
    local e = shownResults[i]
    if not e then return end
    ns.Search_Go(e, mode or how())
    bar.box:SetText("")
    bar.box:ClearFocus()
    close()
end

local function highlight()
    for i, row in ipairs(rows) do row.selected:SetShown(i == selected and row:IsShown()) end
end

local function row(i)
    if rows[i] then return rows[i] end
    local r = CreateFrame("Button", nil, results)
    r:SetHeight(ROW_H)
    r:SetPoint("TOPLEFT", 4, -4 - (i - 1) * ROW_H)
    r:SetPoint("RIGHT", results, "RIGHT", -4, 0)
    r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    r.selected = r:CreateTexture(nil, "BACKGROUND")
    r.selected:SetAllPoints()
    r.selected:SetColorTexture(0.37, 0.83, 0.94, 0.25)
    r.selected:Hide()
    r.icon = r:CreateTexture(nil, "ARTWORK")
    r.icon:SetSize(16, 16)
    r.icon:SetPoint("LEFT", 2, 0)
    r.dist = r:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    r.dist:SetPoint("RIGHT", -2, 0)
    r.dist:SetJustifyH("RIGHT")
    r.name = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.name:SetPoint("LEFT", r.icon, "RIGHT", 4, 0)
    r.name:SetJustifyH("LEFT")
    r.name:SetWordWrap(false)
    r.detail = r:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    r.detail:SetPoint("LEFT", r.name, "RIGHT", 6, 0)
    r.detail:SetPoint("RIGHT", r.dist, "LEFT", -6, 0)
    r.detail:SetJustifyH("LEFT")
    r.detail:SetWordWrap(false)
    r:SetScript("OnEnter", function(self)
        selected = self.index
        highlight()
    end)
    r:SetScript("OnClick", function(self, button)
        choose(self.index, button == "RightButton" and "look" or nil)
    end)
    rows[i] = r
    return r
end

-- Shows the matches for what is in the box.
function ns.Search_Refresh()
    if not bar then return end
    local text = bar.box:GetText() or ""
    bar.placeholder:SetShown(text == "" and not bar.box:HasFocus())
    bar.clear:SetShown(text ~= "")
    if not bar.box:HasFocus() then close() return end
    shownResults = ns.Search_Find(text)
    if #shownResults == 0 and text == "" then close() return end
    selected = math.max(1, math.min(selected, #shownResults))
    local here = ns.PlayerPoint()
    local w = results:GetWidth()
    for i = 1, math.max(#shownResults, #rows) do
        local e = shownResults[i]
        local r = row(i)
        if e then
            r.index = i
            setIcon(r.icon, e.icon)
            r.name:SetText(e.name)
            -- the name gets what it needs, up to two thirds of the row; the detail the rest
            r.name:SetWidth(math.min(r.name:GetStringWidth() + 2, w * 0.66))
            r.detail:SetText(detailOf(e))
            local d = ns.Distance(here, e.point)
            r.dist:SetText(d and ns.FormatDistance(d) or "")
            r:Show()
        else
            r:Hide()
        end
    end
    results.empty:SetShown(#shownResults == 0)
    results.hint:ClearAllPoints()
    results.hint:SetPoint("TOPLEFT", 8, -4 - math.max(1, #shownResults) * ROW_H - 2)
    results.hint:SetPoint("RIGHT", -8, 0)
    results:SetHeight(math.max(1, #shownResults) * ROW_H + 26)
    results:Show()
    highlight()
end

local function move(delta)
    if #shownResults == 0 then return end
    selected = (selected - 1 + delta) % #shownResults + 1
    highlight()
end

-- Builds the search bar under `anchor` (the window's title bar), across `parent`.
function ns.Search_Attach(parent, anchor)
    bar = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    bar:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 2, -2)
    bar:SetPoint("TOPRIGHT", anchor, "BOTTOMRIGHT", -2, -2)
    bar:SetHeight(24)
    bar:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        edgeSize = 10, insets = { left = 2, right = 2, top = 2, bottom = 2 } })
    bar:SetBackdropColor(0, 0, 0, 0.6)
    bar:SetBackdropBorderColor(0.37, 0.83, 0.94, 0.8)

    bar.glass = bar:CreateTexture(nil, "ARTWORK")
    bar.glass:SetSize(14, 14)
    bar.glass:SetPoint("LEFT", 7, 0)
    bar.glass:SetTexture("Interface\\Common\\UI-Searchbox-Icon")
    bar.glass:SetVertexColor(0.6, 0.9, 1)

    bar.clear = CreateFrame("Button", nil, bar)
    bar.clear:SetSize(16, 16)
    bar.clear:SetPoint("RIGHT", -5, 0)
    bar.clear:SetNormalTexture("Interface\\FriendsFrame\\ClearBroadcastIcon")
    bar.clear:SetHighlightTexture("Interface\\FriendsFrame\\ClearBroadcastIcon", "ADD")
    bar.clear.tip = L["Clear the search"]
    bar.clear:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOMLEFT")
        GameTooltip:SetText(self.tip, 1, 1, 1)
        GameTooltip:Show()
    end)
    bar.clear:SetScript("OnLeave", function() GameTooltip:Hide() end)
    bar.clear:SetScript("OnClick", function()
        bar.box:SetText("")
        bar.box:SetFocus()
    end)
    bar.clear:Hide()

    local box = CreateFrame("EditBox", nil, bar)
    box:SetPoint("LEFT", bar.glass, "RIGHT", 5, 0)
    box:SetPoint("RIGHT", bar.clear, "LEFT", -2, 0)
    box:SetHeight(20)
    box:SetAutoFocus(false)
    box:SetFontObject("ChatFontNormal")
    box:SetMaxLetters(60)
    bar.box = box
    bar.placeholder = bar:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    bar.placeholder:SetPoint("LEFT", box, "LEFT", 1, 0)
    bar.placeholder:SetText(L["Search: places, flights, quests..."])

    results = CreateFrame("Frame", "NavegaoSearchResults", parent, "BackdropTemplate")
    results:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, -1)
    results:SetPoint("TOPRIGHT", bar, "BOTTOMRIGHT", 0, -1)
    results:SetFrameStrata("DIALOG")
    results:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        edgeSize = 12, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
    results:SetBackdropColor(0.03, 0.05, 0.07, 0.97)
    results:SetBackdropBorderColor(0.37, 0.83, 0.94, 1)
    results:EnableMouse(true)
    results.empty = results:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    results.empty:SetPoint("TOPLEFT", 10, -8)
    results.empty:SetText(L["Nothing found."])
    results.hint = results:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    results.hint:SetJustifyH("LEFT")
    results.hint:SetText(L["Enter: go  -  Shift: add a stop  -  Ctrl or right-click: show on the map"])
    results:Hide()

    box:SetScript("OnTextChanged", function()
        selected = 1
        ns.Search_Refresh()
    end)
    box:SetScript("OnEditFocusGained", function() ns.Search_Refresh() end)
    -- (later: a click on a result takes the focus away before it lands)
    box:SetScript("OnEditFocusLost", function()
        C_Timer.After(0.2, function() if not box:HasFocus() then ns.Search_Refresh() end end)
    end)
    box:SetScript("OnEnterPressed", function() choose(selected) end)
    box:SetScript("OnEscapePressed", function(self)
        if (self:GetText() or "") ~= "" then self:SetText("") else self:ClearFocus() end
    end)
    box:SetScript("OnArrowPressed", function(_, key)
        if key == "UP" then move(-1) elseif key == "DOWN" then move(1) end
    end)
    box:SetScript("OnTabPressed", function() move((IsShiftKeyDown and IsShiftKeyDown()) and -1 or 1) end)
    -- a hidden box would keep the keyboard
    parent:HookScript("OnHide", function()
        box:ClearFocus()
        close()
    end)
    ns.Search_Refresh()
    return bar
end

-- Puts the cursor in the box (/navegao search).
function ns.Search_Focus(text)
    if not bar then return end
    bar.box:SetFocus()
    if text then bar.box:SetText(text) end
end

function ns.Search_Bar()
    return bar, results, rows
end
