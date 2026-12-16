local _, ns = ...
local L = ns.L

-- The route on the game's world map: a line per leg (gold on foot, blue in the air through each stop of the flight,
-- violet for the hearthstone) and a numbered mark on each stop, drawn on the map's canvas so they pan and zoom with
-- it; whatever falls on another continent than the one shown is left out. Alt-click on the map adds a stop there.

-- the legs other than the one under way are drawn this much fainter (and thinner)
local ROUTE_DIM = 0.6 -- (dashed besides: fainter, they could hardly be seen zoomed out)
local COLORS = { walk = { 1, 0.82, 0, 0.9 }, fly = { 0.43, 0.72, 1, 0.9 }, hearth = { 0.79, 0.55, 1, 0.6 },
    boat = { 0.2, 0.9, 0.8, 0.9 }, zeppelin = { 1, 0.55, 0.2, 0.9 } }

local overlay
local lines, marks = {}, {}

local function canvas()
    if not WorldMapFrame then return nil end
    return (WorldMapFrame.GetCanvas and WorldMapFrame:GetCanvas())
        or (WorldMapFrame.ScrollContainer and WorldMapFrame.ScrollContainer.Child)
end

local function shownMap()
    return WorldMapFrame and WorldMapFrame.GetMapID and WorldMapFrame:GetMapID()
end

local function ensure()
    if overlay then return overlay end
    local parent = canvas()
    if not parent then return nil end
    overlay = CreateFrame("Frame", nil, parent)
    overlay:SetAllPoints(parent)
    overlay:SetFrameLevel((parent.GetFrameLevel and parent:GetFrameLevel() or 1) + 50)
    return overlay
end

-- Where a point falls on the map shown, in the canvas' units; nil when it isn't on that map's continent. Under
-- OpenMap's stitched view, by world position (the view shows past the map underneath: outside 0-1 is kept).
local stitched = false
local function place(p, map, w, h)
    local x, y
    if stitched then
        x, y = ns.OpenMap_CanvasPos(p)
    else
        local _
        _, x, y = ns.MapFromPoint(p, map)
    end
    if not x then return nil end
    return x * w, y * h
end

local function line(i)
    local l = lines[i]
    if not l then
        l = overlay:CreateLine(nil, "OVERLAY")
        lines[i] = l
    end
    return l
end

local function mark(i)
    local m = marks[i]
    if not m then
        m = CreateFrame("Frame", nil, overlay)
        m:SetSize(18, 18)
        m.dot = m:CreateTexture(nil, "OVERLAY")
        m.dot:SetAllPoints()
        m.dot:SetTexture("Interface\\Buttons\\WHITE8x8")
        m.dot:SetVertexColor(0.37, 0.83, 0.94, 1)
        m.num = m:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        m.num:SetPoint("CENTER")
        m.num:SetTextColor(0, 0, 0)
        marks[i] = m
    end
    return m
end

-- Draws the route on the map shown (when it is open).
function ns.Map_Refresh()
    if not (WorldMapFrame and WorldMapFrame:IsShown()) then return end
    if not ensure() then return end
    local map = shownMap()
    local w, h = overlay:GetParent():GetWidth(), overlay:GetParent():GetHeight() -- the canvas's own size
    local route, stops = ns.Route(), ns.Route_Stops()
    stitched = ns.OpenMap_Stitched()
    -- switched off (the options, or OpenMap's tray): nothing drawn
    if not ns.Option("mapRoute", true) then route, stops = nil, {} end
    -- the dashes are cut to what can be seen: the canvas, or round it under OpenMap's view
    local minX, minY, maxX, maxY = 0, 0, w, h
    if stitched then minX, minY, maxX, maxY = -w, -h, 2 * w, 2 * h end
    -- above OpenMap's art, which would hide it otherwise
    local artTop = stitched and ns.OpenMap_ArtTop()
    if artTop and overlay:GetFrameLevel() <= artTop then overlay:SetFrameLevel(artTop + 1) end
    local thickness = math.max(2, w / 350)
    local n, dim, phase = 0, false, 0
    local function piece(x1, y1, x2, y2, kind)
        n = n + 1
        local l = line(n)
        local color = COLORS[kind]
        l:SetColorTexture(color[1], color[2], color[3], color[4] * (dim and ROUTE_DIM or 1))
        l:SetThickness(dim and thickness * 0.7 or thickness)
        l:SetStartPoint("TOPLEFT", overlay, x1, -y1)
        l:SetEndPoint("TOPLEFT", overlay, x2, -y2)
        l:Show()
    end
    -- the leg under way solid; the others faint and dashed (dashes a few times as long as the line is thick)
    local function segment(a, b, kind)
        if not ((map or stitched) and a and b) then return end
        local x1, y1 = place(a, map, w, h)
        local x2, y2 = place(b, map, w, h)
        if not (x1 and x2) then return end
        if not dim then return piece(x1, y1, x2, y2, kind) end
        local pieces = {}
        phase = ns.Dashes(pieces, x1, y1, x2, y2, thickness * 3, thickness * 2.5, phase, minX, minY, maxX, maxY)
        for _, p in ipairs(pieces) do piece(p[1], p[2], p[3], p[4], kind) end
    end
    local at = ns.PlayerPoint()
    -- in the air: straight from the player to where the flight lands (the walk to its master, if still there, is over)
    local flightIndex = ns.Route_InFlight() and ns.Route_FlightLeg() or nil
    -- the leg under way bright (in the air, the flight), the rest faint
    local bright = flightIndex and route and route.legs[flightIndex] or ns.Route_CurrentLeg()
    for i, leg in ipairs(route and route.legs or {}) do
        if not (flightIndex and i < flightIndex) then -- (what comes before the flight in the air is done)
            dim, phase = leg ~= bright, 0
            if leg.kind == "fly" then
                -- the way it really flies; in the air, from the player on
                local points = ns.FlightLine(leg, i == flightIndex and at or nil)
                for k = 2, #points do segment(points[k - 1], points[k], "fly") end
            else
                -- a walk over the ground goes through its path's points (the ones still ahead)
                local prev = at
                for k = (leg.along or 1), #(leg.path or {}) do
                    segment(prev, leg.path[k], leg.kind)
                    prev = leg.path[k]
                end
                segment(prev, leg.to, leg.kind)
            end
            at = leg.to
        end
    end
    for i = n + 1, #lines do lines[i]:Hide() end

    local shown = 0
    for i, stop in ipairs(stops) do
        local x, y
        if map or stitched then x, y = place(stop, map, w, h) end
        if x then
            shown = shown + 1
            local m = mark(shown)
            m:ClearAllPoints()
            m:SetPoint("CENTER", overlay, "TOPLEFT", x, -y)
            m:SetScale(math.max(1, w / 1000))
            m.num:SetText(i)
            m:Show()
        end
    end
    for i = shown + 1, #marks do marks[i]:Hide() end
end

-- Alt-click on the map: a stop there, named after the map and the spot.
function ns.Map_Clicked(button)
    if button ~= "LeftButton" or not (IsAltKeyDown and IsAltKeyDown()) then return false end
    -- under OpenMap's stitched view the map underneath is only the zone in the middle: it says what is under the cursor
    local map, x, y = ns.OpenMap_CursorMapPos()
    if not map then
        map = shownMap()
        if not (map and WorldMapFrame.GetNormalizedCursorPosition) then return false end
        x, y = WorldMapFrame:GetNormalizedCursorPosition()
    end
    if not (x and y) or x < 0 or x > 1 or y < 0 or y > 1 then return false end
    local info = C_Map.GetMapInfo(map)
    local title = ("%s (%.0f, %.0f)"):format(info and info.name or L["Map"], x * 100, y * 100)
    local p = ns.PointFromMap(map, x, y, title)
    if not p then return false end
    ns.Route_Add(p)
    return true
end

-- Hooks into the world map once it exists: redraw on open, on map change and every second while open.
local hooked = false
function ns.Map_Hook()
    if hooked or not WorldMapFrame then return end
    hooked = true
    WorldMapFrame:HookScript("OnShow", function() ns.Map_Refresh() end)
    if WorldMapFrame.OnMapChanged then hooksecurefunc(WorldMapFrame, "OnMapChanged", function() ns.Map_Refresh() end) end
    local scroll = WorldMapFrame.ScrollContainer
    if scroll and scroll.HookScript then
        scroll:HookScript("OnMouseUp", function(_, button) ns.Map_Clicked(button) end)
    end
    local since = 0
    WorldMapFrame:HookScript("OnUpdate", function(_, dt)
        since = since + dt
        if since < 1 then return end
        since = 0
        ns.Map_Refresh()
    end)
end
