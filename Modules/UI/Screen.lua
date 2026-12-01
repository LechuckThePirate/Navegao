local _, ns = ...
local L = ns.L

-- The screen: a sat-nav's own map. The continent drawn from its minimap tiles (Data/<Flavor>/Minimap.lua: the
-- client loads them by id only), the route on it, the stops, the known flight masters and the player's arrow; a
-- banner with what to do now and how far, and a bar with the time left and the controls. It follows the player
-- (north up, or turning with them: "heading up") until dragged, then it is free to explore until "Center" is pressed.
-- Mouse wheel zooms, Alt-click adds a stop where clicked.
--
-- A view is { c = continent, x, y = the world point at the window's center, scale = pixels per yard, angle =
-- radians the world is turned counterclockwise (0: north up; heading up: minus the player's facing) }. Screen
-- coordinates are pixels from the center, right and up.

local TILE = 1600 / 3 -- yards a minimap tile covers (the game's map grid: 64 x 64 tiles of 533.33 yards)
ns.TILE_YARDS = TILE
local BANNER_H, BAR_H = 44, 28
local MIN_SPAN, MAX_SPAN = 150, 9000 -- yards across the window, zoomed in and out the most
local DEFAULT_SPAN = 1200
local BACKGROUND = { 0.05, 0.08, 0.12 }
local ROUTE_COLORS = { walk = { 1, 0.82, 0, 0.95 }, fly = { 0.43, 0.72, 1, 0.95 }, hearth = { 0.79, 0.55, 1, 0.7 } }

------------------------------------------------------------------------------------------------- geometry

-- The tile a world point falls in: X grows to the east, Y to the south (the files' mapX_Y).
function ns.TileOf(x, y)
    return math.floor(32 - y / TILE), math.floor(32 - x / TILE)
end

-- A tile's north-west corner, in world coordinates.
function ns.TileCorner(tx, ty)
    return (32 - ty) * TILE, (32 - tx) * TILE
end

function ns.ViewToScreen(view, x, y)
    local east, north = view.y - y, x - view.x
    local c, s = math.cos(view.angle), math.sin(view.angle)
    return (east * c - north * s) * view.scale, (east * s + north * c) * view.scale
end

function ns.ViewToWorld(view, sx, sy)
    local e, n = sx / view.scale, sy / view.scale
    local c, s = math.cos(view.angle), math.sin(view.angle)
    local east, north = e * c + n * s, -e * s + n * c
    return view.x + north, view.y - east
end

-- The tiles that can show in a view of that size (half the diagonal around the center, so turning never uncovers
-- a corner): their X and Y ranges.
function ns.TilesInView(view, w, h)
    local r = math.sqrt(w * w + h * h) / 2 / view.scale
    local x1, y2 = ns.TileOf(view.x - r, view.y + r)
    local x2, y1 = ns.TileOf(view.x + r, view.y - r)
    return x1, x2, y1, y2
end

------------------------------------------------------------------------------------------------- window

local screen       -- the window
local view         -- the view shown
local follow = true
local tiles, spare = {}, {}   -- [key] = texture in use; textures to reuse
local lines, marks, masters = {}, {}, {}
local dragging

local function size()
    return screen.map:GetWidth(), screen.map:GetHeight()
end

local function headingUp()
    return ns.Option("headingUp", false)
end

local function scaleBounds()
    local w = size()
    return w / MAX_SPAN, w / MIN_SPAN
end

local function setScale(scale)
    local lo, hi = scaleBounds()
    view.scale = math.max(lo, math.min(hi, scale))
    ns.SetOption("screenSpan", screen.map:GetWidth() / view.scale)
end

local function tileTexture(key)
    local t = tiles[key]
    if t then return t end
    t = table.remove(spare) or screen.map:CreateTexture(nil, "BACKGROUND", nil, 1)
    tiles[key] = t
    return t
end

local function drawTiles(w, h)
    local list = ns.MINIMAP_TILES and ns.MINIMAP_TILES[view.c] or {}
    local x1, x2, y1, y2 = ns.TilesInView(view, w, h)
    local wanted = {}
    local px = TILE * view.scale + 1 -- a pixel more, so no seam shows between tiles
    for tx = x1, x2 do
        for ty = y1, y2 do
            local key = tx * 100 + ty
            local id = list[key]
            if id then
                wanted[key] = true
                local t = tileTexture(key)
                if t.fileID ~= id then
                    t:SetTexture(id)
                    t.fileID = id
                end
                local cx, cy = ns.TileCorner(tx, ty)
                local sx, sy = ns.ViewToScreen(view, cx - TILE / 2, cy - TILE / 2)
                t:ClearAllPoints()
                t:SetPoint("CENTER", screen.map, "CENTER", sx, sy)
                t:SetSize(px, px)
                t:SetRotation(view.angle)
                t:Show()
            end
        end
    end
    for key, t in pairs(tiles) do
        if not wanted[key] then
            t:Hide()
            tiles[key] = nil
            spare[#spare + 1] = t
        end
    end
end

local function line(i)
    local l = lines[i]
    if not l then
        l = screen.overlay:CreateLine(nil, "OVERLAY")
        l:SetThickness(4)
        lines[i] = l
    end
    return l
end

local function drawRoute()
    local n = 0
    local function segment(a, b, kind)
        if not (a and b) or a.c ~= view.c or b.c ~= view.c then return end
        local x1, y1 = ns.ViewToScreen(view, a.x, a.y)
        local x2, y2 = ns.ViewToScreen(view, b.x, b.y)
        n = n + 1
        local l = line(n)
        local color = ROUTE_COLORS[kind]
        l:SetColorTexture(color[1], color[2], color[3], color[4])
        l:SetStartPoint("CENTER", screen.map, x1, y1)
        l:SetEndPoint("CENTER", screen.map, x2, y2)
        l:Show()
    end
    local route = ns.Route()
    local at = ns.PlayerPoint()
    for _, leg in ipairs(route and route.legs or {}) do
        if leg.kind == "fly" then
            local from = ns.TaxiNode(leg.from)
            local prev = from and ns.Point(from.c, from.x, from.y) or at
            for _, hop in ipairs(leg.hops or {}) do
                local nd = ns.TaxiNode(hop)
                local p = nd and ns.Point(nd.c, nd.x, nd.y)
                segment(prev, p, "fly")
                prev = p
            end
        else
            segment(at, leg.to, leg.kind)
        end
        at = leg.to
    end
    for i = n + 1, #lines do lines[i]:Hide() end
end

local function placeMark(f, p, w, h)
    if not p or p.c ~= view.c then f:Hide() return end
    local sx, sy = ns.ViewToScreen(view, p.x, p.y)
    if math.abs(sx) > w / 2 or math.abs(sy) > h / 2 then f:Hide() return end
    f:ClearAllPoints()
    f:SetPoint("CENTER", screen.map, "CENTER", sx, sy)
    f:Show()
end

local function drawMarks(w, h)
    local stops = ns.Route_Stops()
    for i = 1, math.max(#stops, #marks) do
        local m = marks[i]
        if not m then
            m = CreateFrame("Frame", nil, screen.overlay)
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
        if stops[i] then m.num:SetText(i) end
        placeMark(m, stops[i], w, h)
    end
    local known = ns.TaxiKnownNodes()
    for i = 1, math.max(#known, #masters) do
        local m = masters[i]
        if not m then
            m = CreateFrame("Frame", nil, screen.overlay)
            m:SetSize(14, 14)
            m.icon = m:CreateTexture(nil, "ARTWORK")
            m.icon:SetAllPoints()
            m.icon:SetTexture("Interface\\TaxiFrame\\UI-Taxi-Icon-Green")
            masters[i] = m
        end
        local n = known[i]
        placeMark(m, n and ns.Point(n.c, n.x, n.y), w, h)
    end
end

-- Draws the view: where it is centered, tiles, route, marks, the player's arrow and the texts.
function ns.Screen_Update()
    if not (screen and screen:IsShown()) then return end
    local here = ns.PlayerPoint()
    local facing = GetPlayerFacing and GetPlayerFacing() or 0
    if follow and here then
        view.c, view.x, view.y = here.c, here.x, here.y
    end
    if not view.c then
        screen.banner.text:SetText(L["No position here."])
        return
    end
    view.angle = (follow and headingUp()) and -facing or 0
    local w, h = size()
    drawTiles(w, h)
    drawRoute()
    drawMarks(w, h)
    if here and here.c == view.c then
        placeMark(screen.player, here, w, h)
        screen.player.arrow:SetRotation(facing + view.angle)
    else
        screen.player:Hide()
    end

    local leg = ns.Route_CurrentLeg()
    local target = ns.Route_Target()
    local text
    if UnitOnTaxi("player") then
        text = L["Flying..."]
    elseif #ns.Route_Stops() == 0 then
        text = L["No route. Alt-click the map to add a stop."]
    else
        text = ns.Route_Instruction(leg)
    end
    screen.banner.text:SetText(text)
    screen.banner.dist:SetText(target and ns.FormatDistance(ns.Distance(here, target)) or "")
    local left = ns.Route_SecondsLeft()
    screen.bar.eta:SetText(left and #ns.Route_Stops() > 0 and L["About %s to go"]:format(ns.FormatTime(left)) or "")
    screen.bar.center:SetShown(not follow)
    screen.bar.heading:SetText(headingUp() and L["Heading up"] or L["North up"])
end

-- Back to following the player.
function ns.Screen_Center()
    follow = true
    ns.Screen_Update()
end

function ns.Screen_Zoom(steps)
    setScale(view.scale * (1.25 ^ steps))
    ns.Screen_Update()
end

function ns.Screen_IsFollowing()
    return follow
end

function ns.Screen_View()
    return view
end

-- The world point under the cursor.
local function cursorWorld()
    local cx, cy = GetCursorPosition()
    local s = screen.map:GetEffectiveScale()
    local mx, my = screen.map:GetCenter()
    return ns.ViewToWorld(view, cx / s - mx, cy / s - my)
end

local function button(parent, text, w, onClick)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(w, 20)
    b:SetText(text)
    b:SetScript("OnClick", onClick)
    return b
end

local function create()
    screen = CreateFrame("Frame", "NavegaoScreen", UIParent, "BackdropTemplate")
    local saved = ns.Option("screenSize", nil)
    screen:SetSize(saved and saved[1] or 360, saved and saved[2] or 400)
    local pos = ns.Option("screenPos", nil)
    if pos then screen:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4]) else screen:SetPoint("LEFT", 60, 0) end
    screen:SetFrameStrata("MEDIUM")
    screen:SetMovable(true)
    screen:SetResizable(true)
    if screen.SetResizeBounds then screen:SetResizeBounds(240, 260, 900, 900) end
    screen:SetClampedToScreen(true)
    screen:EnableMouse(true)
    screen:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
    screen:SetBackdropColor(0.03, 0.03, 0.05, 0.95)
    screen:SetBackdropBorderColor(0.37, 0.83, 0.94, 1)
    local function savePlace()
        local point, _, relPoint, x, y = screen:GetPoint()
        ns.SetOption("screenPos", { point, relPoint, x, y })
        ns.SetOption("screenSize", { screen:GetWidth(), screen:GetHeight() })
    end

    -- the banner: drag it to move the window
    local banner = CreateFrame("Frame", nil, screen)
    banner:SetPoint("TOPLEFT", 4, -4)
    banner:SetPoint("TOPRIGHT", -4, -4)
    banner:SetHeight(BANNER_H)
    banner:EnableMouse(true)
    banner:RegisterForDrag("LeftButton")
    banner:SetScript("OnDragStart", function() screen:StartMoving() end)
    banner:SetScript("OnDragStop", function() screen:StopMovingOrSizing() savePlace() end)
    banner.bg = banner:CreateTexture(nil, "BACKGROUND")
    banner.bg:SetAllPoints()
    banner.bg:SetColorTexture(0.04, 0.22, 0.28, 0.95)
    banner.dist = banner:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    banner.dist:SetPoint("RIGHT", -26, 0)
    banner.text = banner:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    banner.text:SetPoint("LEFT", 8, 0)
    banner.text:SetPoint("RIGHT", banner.dist, "LEFT", -8, 0)
    banner.text:SetJustifyH("LEFT")
    banner.text:SetWordWrap(true)
    local close = CreateFrame("Button", nil, banner, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", 4, 4)
    close:SetScript("OnClick", function() ns.Screen_Toggle() end)
    screen.banner = banner

    -- the map, clipped to its area
    local map = CreateFrame("Frame", nil, screen)
    map:SetPoint("TOPLEFT", banner, "BOTTOMLEFT", 0, -2)
    map:SetPoint("BOTTOMRIGHT", screen, "BOTTOMRIGHT", -4, BAR_H + 6)
    map:SetClipsChildren(true)
    map.bg = map:CreateTexture(nil, "BACKGROUND", nil, 0)
    map.bg:SetAllPoints()
    map.bg:SetColorTexture(BACKGROUND[1], BACKGROUND[2], BACKGROUND[3], 1)
    map:EnableMouse(true)
    map:EnableMouseWheel(true)
    map:SetScript("OnMouseWheel", function(_, delta) ns.Screen_Zoom(delta) end)
    map:SetScript("OnMouseDown", function(_, which)
        if which ~= "LeftButton" then return end
        if IsAltKeyDown and IsAltKeyDown() then
            local x, y = cursorWorld()
            local p = ns.Point(view.c, x, y)
            p.title = ns.PointTitle(p)
            ns.Route_Add(p)
            return
        end
        local cx, cy = GetCursorPosition()
        dragging = { cx = cx, cy = cy, x = view.x, y = view.y }
    end)
    map:SetScript("OnMouseUp", function() dragging = nil end)
    screen.map = map
    local overlay = CreateFrame("Frame", nil, map)
    overlay:SetAllPoints()
    overlay:SetFrameLevel(map:GetFrameLevel() + 5)
    screen.overlay = overlay

    local player = CreateFrame("Frame", nil, overlay)
    player:SetSize(28, 28)
    player:SetFrameLevel(overlay:GetFrameLevel() + 5)
    player.arrow = player:CreateTexture(nil, "OVERLAY")
    player.arrow:SetAllPoints()
    player.arrow:SetTexture("Interface\\Minimap\\MinimapArrow")
    screen.player = player

    -- the bar: time left and the controls
    local bar = CreateFrame("Frame", nil, screen)
    bar:SetPoint("BOTTOMLEFT", 4, 4)
    bar:SetPoint("BOTTOMRIGHT", -4, 4)
    bar:SetHeight(BAR_H)
    bar.eta = bar:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    bar.eta:SetPoint("LEFT", 6, 0)
    bar.zoomIn = button(bar, "+", 22, function() ns.Screen_Zoom(1) end)
    bar.zoomIn:SetPoint("RIGHT", -18, 0)
    bar.zoomOut = button(bar, "-", 22, function() ns.Screen_Zoom(-1) end)
    bar.zoomOut:SetPoint("RIGHT", bar.zoomIn, "LEFT", -2, 0)
    bar.heading = button(bar, L["North up"], 74, function()
        ns.SetOption("headingUp", not headingUp())
        ns.Screen_Update()
    end)
    bar.heading:SetPoint("RIGHT", bar.zoomOut, "LEFT", -4, 0)
    bar.route = button(bar, L["Route"], 52, function() ns.Panel_Toggle() end)
    bar.route:SetPoint("RIGHT", bar.heading, "LEFT", -4, 0)
    bar.center = button(bar, L["Center"], 60, function() ns.Screen_Center() end)
    bar.center:SetPoint("BOTTOM", map, "BOTTOM", 0, 6)
    bar.center:SetFrameLevel(overlay:GetFrameLevel() + 10)
    screen.bar = bar

    local grip = CreateFrame("Button", nil, screen)
    grip:SetSize(14, 14)
    grip:SetPoint("BOTTOMRIGHT", -2, 2)
    grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    grip:SetScript("OnMouseDown", function() screen:StartSizing("BOTTOMRIGHT") end)
    grip:SetScript("OnMouseUp", function()
        screen:StopMovingOrSizing()
        savePlace()
        ns.Screen_Update()
    end)

    view = { angle = 0 }
    local w = screen.map:GetWidth()
    view.scale = w / ns.Option("screenSpan", DEFAULT_SPAN)

    local since = 0
    screen:SetScript("OnUpdate", function(_, dt)
        if dragging then
            local cx, cy = GetCursorPosition()
            local s = screen.map:GetEffectiveScale()
            local dx, dy = (cx - dragging.cx) / s, (cy - dragging.cy) / s
            if follow and (math.abs(dx) > 3 or math.abs(dy) > 3) then follow = false end
            if not follow then
                local start = { x = dragging.x, y = dragging.y, scale = view.scale, angle = view.angle }
                view.x, view.y = ns.ViewToWorld(start, -dx, -dy)
            end
        end
        since = since + dt
        if since < 0.03 then return end
        since = 0
        ns.Screen_Update()
    end)
    screen:Hide()
end

function ns.Screen_Toggle()
    if not screen then create() end
    screen:SetShown(not screen:IsShown())
    ns.SetOption("screenShown", screen:IsShown())
    ns.Screen_Update()
end

function ns.Screen_Show()
    if not screen then create() end
    screen:Show()
    ns.SetOption("screenShown", true)
    ns.Screen_Update()
end

function ns.Screen_Frame()
    return screen
end

-- Entering the world: the screen comes back if it was open.
function ns.Screen_Restore()
    if ns.Option("screenShown", false) and not (screen and screen:IsShown()) then ns.Screen_Show() end
end
