local _, ns = ...
local L = ns.L

-- Navegao's window: a sat-nav's map on top and the route under it (Panel.lua). The map is the world drawn from the
-- game's minimap tiles (Data/<Flavor>/Minimap.lua: the client loads them by id only), near or far; on it the route,
-- the stops, the player's arrow and what the game's world map shows (Layers.lua, each kind turned on or off in the
-- "Show" drop-down). It follows the player (north up, or turning with
-- them: "heading up") until dragged, then it is free to explore until "Center" is pressed. Mouse wheel zooms with no
-- limit worth the name (the whole world fits), Alt-click adds a stop.
--
-- The continents are drawn side by side, Kalimdor to the west of the Eastern Kingdoms as on the game's world map
-- (and Zephras Isle, which that map leaves out, in the open sea between them):
-- each continent's own world coordinates are moved by its ATLAS offset into one plane, the "atlas". A view is
-- { x, y = the atlas point at the map's center, scale = pixels per yard, angle = radians the world is turned
-- counterclockwise (0: north up; heading up: minus the player's facing) }. Screen coordinates are pixels from the
-- map's center, right and up.

local TILE = 1600 / 3 -- yards a minimap tile covers (the game's map grid: 64 x 64 tiles of 533.33 yards)
ns.TILE_YARDS = TILE
local TITLE_H = 26
local MIN_SPAN, MAX_SPAN = 150, 120000 -- yards across the map, zoomed in and out the most
local DEFAULT_SPAN = 1200
local BACKGROUND = { 0.11, 0.21, 0.27 } -- beyond the world's map (and the sea, when the client gives no such map)
-- Farther out than this (yards across the map) only the flight masters keep their pins: the rest would cover it.
local FAR_PINS_SPAN, FAR_PINS = 8000, { taxi = true }
-- the legs other than the one under way are drawn this much fainter (and thinner)
local ROUTE_DIM = 0.6 -- (dashed besides: fainter, they could hardly be seen zoomed out)
local SPINNER_DELAY, SPINNER_SPEED = 0.25, 5 -- seconds a replan goes on before it shows; radians a second
local ROUTE_DASH, ROUTE_GAP = 7, 6 -- and dashed: pixels of each dash and of the gap after it
local ROUTE_COLORS = { walk = { 1, 0.82, 0, 0.95 }, fly = { 0.43, 0.72, 1, 0.95 }, hearth = { 0.79, 0.55, 1, 0.7 },
    boat = { 0.2, 0.9, 0.8, 0.95 }, zeppelin = { 1, 0.55, 0.2, 0.95 } }
-- the buttons' icons
local ICONS = {
    show = { texture = "Interface\\Icons\\Spell_Holy_MindVision", coords = ns.ICON_TRIM },
    options = { texture = "Interface\\Icons\\INV_Misc_Gear_01", coords = ns.ICON_TRIM },
    zoomIn = { texture = "Interface\\Minimap\\UI-Minimap-ZoomInButton-Up" },
    zoomOut = { texture = "Interface\\Minimap\\UI-Minimap-ZoomOutButton-Up" },
    auto = { texture = "Interface\\Icons\\Ability_Hunter_EagleEye", coords = ns.ICON_TRIM },
    northUp = { texture = "Interface\\Minimap\\CompassNorthTag" },
    headingUp = { texture = "Interface\\Minimap\\MinimapArrow" },
    center = { texture = "Interface\\Cursor\\Crosshairs", color = { 1, 0.95, 0.75 } }, -- the circle with the cross
}
local SMART_TIPS = { on = L["On: the map frames the leg under way."], held = L["Held until the next leg (you zoomed)."],
    off = L["Off."] }

-- The game's map of the whole world, drawn under everything: its sea shows wherever the tiles don't. Its north-west
-- corner and size in atlas yards, worked out from where the client puts the Eastern Kingdoms on it (UiMapAssignment).
local WORLD_MAP, WORLD = 947, { x = 9895, y = 32601, w = 44688, h = 29795 }
local ART_TILE = 256 -- pixels of each of its pieces

-- Where each continent goes in the atlas (yards): Kalimdor where that map has it (at the same scale, near enough).
-- Zephras Isle floats off both, and that map doesn't show it: in the empty sea north of the Maelstrom.
local ISLE = 2991
local ATLAS = { [0] = { x = 0, y = 0 }, [1] = { x = -4869, y = 23920 }, [ISLE] = { x = 861, y = 9921 } }
local CONTINENTS = { 0, 1, ISLE }
-- How far from its own origin each continent's tiles reach, about (yards).
local REACH = { [0] = 17000, [1] = 17000, [ISLE] = 5500 }

------------------------------------------------------------------------------------------------- geometry

-- The tile a world point falls in: X grows to the east, Y to the south (the files' mapX_Y).
function ns.TileOf(x, y)
    return math.floor(32 - y / TILE), math.floor(32 - x / TILE)
end

-- A tile's north-west corner, in world coordinates.
function ns.TileCorner(tx, ty)
    return (32 - ty) * TILE, (32 - tx) * TILE
end

-- A point (of its continent) in the atlas, and back.
function ns.ToAtlas(p)
    local o = ATLAS[p.c]
    if not o then return nil end
    return p.x + o.x, p.y + o.y
end

-- The continent an atlas point belongs to: the one with a tile there, or else the one whose middle is nearest (not the
-- isle: the sea round it isn't its own).
function ns.FromAtlas(ax, ay)
    local best, bestD
    for _, c in ipairs(CONTINENTS) do
        local o = ATLAS[c]
        local x, y = ax - o.x, ay - o.y
        local tx, ty = ns.TileOf(x, y)
        local tiles = ns.MINIMAP_TILES and ns.MINIMAP_TILES[c]
        if tiles and tiles[tx * 100 + ty] then return ns.Point(c, x, y) end
        local d = x * x + y * y
        if c ~= ISLE and (not bestD or d < bestD) then best, bestD = c, d end
    end
    local o = ATLAS[best]
    return ns.Point(best, ax - o.x, ay - o.y)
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
-- The leg last fitted in the map by a click on it (while the map doesn't follow the player): it is the one drawn
-- bright then, instead of the leg under way.
local focusLeg
local lines, marks, pins = {}, {}, {}
local dragging
local gliding      -- the view on its way to show a stop: { fromX, fromY, toX, toY, t }
local GLIDE_SECONDS, REVEAL_MARGIN = 0.6, 30

local function size()
    return screen.map:GetWidth(), screen.map:GetHeight()
end

local function headingUp()
    return ns.Option("headingUp", false)
end

local function setScale(scale)
    local w = size()
    view.scale = math.max(w / MAX_SPAN, math.min(w / MIN_SPAN, scale))
    ns.SetOption("screenSpan", w / view.scale)
end

-- The tiles hang from a canvas (a child of the map) at fixed places: panning moves the canvas and zooming scales it,
-- so a far view of thousands of tiles costs no more a frame than a near one. A tile is created the first time it
-- is in view and kept. The canvas' units are re-chosen (and the tiles placed again) only when its scale would leave
-- [0.5, 2], so it never gets extreme. Heading up the tiles are turned one by one instead, each around its own
-- center, so that is done only for the few of a near view (a farther one shows north up).
local HEADING_MIN_PX = 24 -- heading up only while a tile is at least this big
-- ...and up to this many yards across: the drawn map (which doesn't turn) gives way to the tiles until then.
local HEADING_MAX_SPAN = 4000
-- The drawn map (DrawnMap.lua) takes over from the minimap as the map zooms out: from DRAWN_FROM yards across it
-- shows over the tiles, fading in, and from DRAWN_FULL it alone shows (the tiles, thousands far out, are hidden).
local DRAWN_FROM, DRAWN_FULL = 2500, 5000
local MY_ZONE = { 1, 0.82, 0, 0.35 } -- the player's zone, lit with its own shape (DrawnMap.lua, ns.ZoneShape)
local tileTex = {}        -- [c * 10000 + X * 100 + Y] = texture
local landMask = {}       -- [c] = the mask that cuts the open sea off the continent's tiles
local worldTex            -- the world map's pieces
local drawnTex = {}       -- [c] = { textures of the drawn pieces }, made the first time the continent is drawn far out
local shapeZone           -- the zone whose shape is lit
local continentsInView
local shown = {}          -- the keys shown now
local unit                -- canvas units per yard (nil: tiles to be placed again)
local lastRange           -- the tile ranges last shown, to skip the work when they haven't changed
local turning = false     -- tiles laid out turned (heading up)

local function tileTexture(key, id)
    local t = tileTex[key]
    if t then return t end
    t = screen.tilesLayer:CreateTexture(nil, "BACKGROUND", nil, 1)
    t:SetTexture(id)
    t:AddMaskTexture(landMask[math.floor(key / 10000)])
    t.fileID, t.key = id, key
    tileTex[key] = t
    return t
end

-- a tile's center in the atlas
local function tileCenter(key)
    local c, k = math.floor(key / 10000), key % 10000
    local x, y = ns.TileCorner(math.floor(k / 100), k % 100)
    local o = ATLAS[c]
    return x - TILE / 2 + o.x, y - TILE / 2 + o.y
end

-- Fixed place on the canvas, north up (east right, north up, in canvas units).
local function placeStill(t)
    local ax, ay = tileCenter(t.key)
    t:ClearAllPoints()
    t:SetPoint("CENTER", screen.canvas, "CENTER", -ay * unit, ax * unit)
    t:SetSize(TILE * unit + 1 / (view.scale / unit), TILE * unit + 1 / (view.scale / unit)) -- a pixel more: no seams
    t:SetRotation(0)
end

-- A drawn piece's fixed place on the canvas (its center and size in world yards, moved to the atlas).
local function placeDrawn(t)
    local p, o = t.piece, ATLAS[t.c]
    local seam = 1 / (view.scale / unit)
    t:ClearAllPoints()
    t:SetPoint("CENTER", screen.canvas, "CENTER", -(p.y + o.y) * unit, (p.x + o.x) * unit)
    t:SetSize(p.w * unit + seam, p.h * unit + seam)
end

-- The masks (Data/<Flavor>/Land<c>.png, tools/sea_mask.mjs: the minimap paints the open sea almost black): each covers
-- its continent's whole grid of 64 x 64 tiles, whose middle is the continent's origin.
local function makeMasks()
    for _, c in ipairs(CONTINENTS) do
        local m = screen.tilesLayer:CreateMaskTexture()
        m:SetTexture(("Interface\\AddOns\\Navegao\\Data\\Forever\\Land%d.png"):format(c), "CLAMPTOBLACKADDITIVE",
            "CLAMPTOBLACKADDITIVE")
        landMask[c] = m
    end
end

-- The world map's pieces, from the client (none: the plain background stays).
local function makeWorld()
    worldTex = {}
    local layers = C_Map.GetMapArtLayers and C_Map.GetMapArtLayers(WORLD_MAP)
    local l = layers and layers[1]
    local files = l and C_Map.GetMapArtLayerTextures and C_Map.GetMapArtLayerTextures(WORLD_MAP, 1)
    if not files then return end
    local tw, th = l.tileWidth or ART_TILE, l.tileHeight or ART_TILE
    local cols = math.ceil(l.layerWidth / tw)
    local across, down = WORLD.w / l.layerWidth, WORLD.h / l.layerHeight -- yards a pixel, across and down
    for i, file in ipairs(files) do
        local left, top = (i - 1) % cols * tw, math.floor((i - 1) / cols) * th
        local pw, ph = math.min(tw, l.layerWidth - left), math.min(th, l.layerHeight - top)
        if pw > 0 and ph > 0 then
            local t = screen.canvas:CreateTexture(nil, "BACKGROUND")
            t:SetTexture(file)
            -- its north-west corner, its size, and how much of the texture the map uses (the last row and column are cut)
            t.world = { x = WORLD.x - top * down, y = WORLD.y - left * across, w = tw * across, h = th * down,
                u = pw / tw, v = ph / th }
            worldTex[#worldTex + 1] = t
        end
    end
end

-- The world map and the masks on the canvas: fixed places north up (`turned` nil), or turned with the tiles, each
-- around its own center, in screen pixels.
local function placeSea(turned)
    local scale = turned and view.scale or unit
    local seam = turned and 1 or 1 / (view.scale / unit)
    local function place(t, ax, ay, w, h)
        local sx, sy = -ay * scale, ax * scale
        if turned then sx, sy = ns.ViewToScreen(view, ax, ay) end
        t:ClearAllPoints()
        t:SetPoint("CENTER", screen.canvas, "CENTER", sx, sy)
        t:SetSize(w * scale + seam, h * scale + seam)
        t:SetRotation(turned and view.angle or 0)
    end
    for _, t in ipairs(worldTex) do
        -- turned, a piece goes whole: turning a texture may undo its cut
        local p = t.world
        local u, v = turned and 1 or p.u, turned and 1 or p.v
        place(t, p.x - p.h * v / 2, p.y - p.w * u / 2, p.w * u, p.h * v)
        if not turned then t:SetTexCoord(0, u, 0, v) end
    end
    for c, m in pairs(landMask) do place(m, ATLAS[c].x, ATLAS[c].y, 64 * TILE, 64 * TILE) end
end

-- The player's zone lit with its shape: placed on the canvas like the pieces (its north-west corner, its size).
local function placeShape()
    local t, shape = screen.zoneShape, shapeZone and ns.ZoneShape(shapeZone)
    if not shape then t:Hide() return end
    local o = ATLAS[shape.c]
    t:SetTexture(shape.file)
    t:SetTexCoord(0, shape.u, 0, shape.v)
    t:ClearAllPoints()
    t:SetPoint("TOPLEFT", screen.canvas, "CENTER", -(shape.y + o.y) * unit, (shape.x + o.x) * unit)
    t:SetSize(shape.w * unit, shape.h * unit)
    t:Show()
end

local function makeDrawn(c)
    if drawnTex[c] then return end
    drawnTex[c] = {}
    for _, p in ipairs(ns.DrawnPieces(c)) do
        local t = screen.drawnLayer:CreateTexture(nil, "ARTWORK")
        t:SetTexture(p.file)
        t:SetTexCoord(0, p.u, 0, p.v)
        t.piece, t.c = p, c
        placeDrawn(t)
        table.insert(drawnTex[c], t)
    end
end


local function showRange(w, h)
    local wanted, sig = {}, {}
    for _, c in ipairs(CONTINENTS) do
        local list = ns.MINIMAP_TILES and ns.MINIMAP_TILES[c] or {}
        local o = ATLAS[c]
        local x1, x2, y1, y2 = ns.TilesInView({ x = view.x - o.x, y = view.y - o.y, scale = view.scale, angle = view.angle }, w, h)
        sig[#sig + 1] = ("%d,%d,%d,%d"):format(x1, x2, y1, y2)
        for tx = math.max(0, x1), math.min(63, x2) do
            for ty = math.max(0, y1), math.min(63, y2) do
                local id = list[tx * 100 + ty]
                if id then wanted[c * 10000 + tx * 100 + ty] = id end
            end
        end
    end
    return wanted, table.concat(sig, ";")
end

local function drawWorld(w, h)
    local canvas = screen.canvas
    local drawn = math.max(0, math.min(1, (w / view.scale - DRAWN_FROM) / (DRAWN_FULL - DRAWN_FROM)))
    local turn = view.angle ~= 0 and w / view.scale <= HEADING_MAX_SPAN and TILE * view.scale >= HEADING_MIN_PX
    if not turn and view.angle ~= 0 then view.angle = 0 end -- too far out to turn: north up
    if turn then
        -- heading up: every tile in view placed and turned around its own center, in screen pixels
        turning, unit, lastRange = true, nil, nil
        screen.tilesLayer:Show()
        screen.drawnLayer:Hide()
        screen.shapeLayer:Hide() -- (the shape doesn't turn)
        canvas:SetScale(1)
        canvas:ClearAllPoints()
        canvas:SetPoint("CENTER", screen.map, "CENTER", 0, 0)
        placeSea(true)
        local wanted = showRange(w, h)
        for key, id in pairs(wanted) do
            local t = tileTexture(key, id)
            local sx, sy = ns.ViewToScreen(view, tileCenter(key))
            t:ClearAllPoints()
            t:SetPoint("CENTER", canvas, "CENTER", sx, sy)
            t:SetSize(TILE * view.scale + 1, TILE * view.scale + 1)
            t:SetRotation(view.angle)
            t:Show()
        end
        for key in pairs(shown) do if not wanted[key] then tileTex[key]:Hide() end end
        shown = wanted
        return
    end
    local k = unit and view.scale / unit
    if turning or not k or k < 0.5 or k > 2 then
        turning, unit, lastRange = false, view.scale, nil
        k = 1
        placeSea()
        for _, t in pairs(tileTex) do placeStill(t) end
        for _, list in pairs(drawnTex) do for _, t in ipairs(list) do placeDrawn(t) end end
        placeShape()
    end
    canvas:SetScale(k)
    canvas:ClearAllPoints()
    canvas:SetPoint("CENTER", screen.map, "CENTER", view.y * unit, -view.x * unit) -- minus the center's east, north
    -- the drawn map over the tiles, fading in as the map zooms out; the player's zone lit over both
    local visible = continentsInView(w, h)
    screen.drawnLayer:SetShown(drawn > 0)
    screen.drawnLayer:SetAlpha(drawn)
    if drawn > 0 then for _, c in ipairs(visible) do makeDrawn(c) end end
    local mine = ns.PlayerZone()
    if mine ~= shapeZone then
        shapeZone = mine
        placeShape()
    end
    screen.shapeLayer:Show()
    screen.tilesLayer:SetShown(drawn < 1)
    if drawn >= 1 then return end
    local wanted, sig = showRange(w, h)
    if sig == lastRange then return end
    lastRange = sig
    for key, id in pairs(wanted) do
        local t = tileTex[key]
        if not t then
            t = tileTexture(key, id)
            placeStill(t)
        end
        t:Show()
    end
    for key in pairs(shown) do if not wanted[key] then tileTex[key]:Hide() end end
    shown = wanted
end

local function screenOf(p)
    local ax, ay = ns.ToAtlas(p)
    if not ax then return nil end
    return ns.ViewToScreen(view, ax, ay)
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
    local dim, phase = false, 0
    local w, h = size()
    local pieces
    local function piece(x1, y1, x2, y2, kind)
        n = n + 1
        local l = line(n)
        local color = ROUTE_COLORS[kind]
        l:SetColorTexture(color[1], color[2], color[3], color[4] * (dim and ROUTE_DIM or 1))
        l:SetThickness(dim and 3 or 4)
        l:SetStartPoint("CENTER", screen.map, x1, y1)
        l:SetEndPoint("CENTER", screen.map, x2, y2)
        l:Show()
    end
    -- the leg under way solid; the others faint and dashed (only the dashes on the map are drawn)
    local function segment(a, b, kind)
        if not (a and b) then return end
        local x1, y1 = screenOf(a)
        local x2, y2 = screenOf(b)
        if not (x1 and x2) then return end
        if not dim then return piece(x1, y1, x2, y2, kind) end
        pieces = {}
        phase = ns.Dashes(pieces, x1, y1, x2, y2, ROUTE_DASH, ROUTE_GAP, phase, -w / 2, -h / 2, w / 2, h / 2)
        for _, p in ipairs(pieces) do piece(p[1], p[2], p[3], p[4], kind) end
    end
    local route = ns.Route()
    local at = ns.PlayerPoint()
    -- in the air: straight from the player to where the flight lands (the walk to its master, if still there, is over)
    local flightIndex = ns.Route_InFlight() and ns.Route_FlightLeg() or nil
    -- the leg under way is drawn bright and the rest faint, so it is clear which way to go now
    local legs = route and route.legs or {}
    local bright = (not follow and focusLeg and legs[focusLeg]) or (flightIndex and legs[flightIndex]) or ns.Route_CurrentLeg()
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
end

local function placeMark(f, p, w, h)
    local sx, sy
    if p then sx, sy = screenOf(p) end
    if not sx or math.abs(sx) > w / 2 or math.abs(sy) > h / 2 then f:Hide() return end
    f:ClearAllPoints()
    f:SetPoint("CENTER", screen.map, "CENTER", sx, sy)
    f:Show()
end

local function showPinTooltip(self)
    if not self.title then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(self.title)
    if ns.Completao_Has(self.questID) then GameTooltip:AddLine(L["Click to open the quest in Completao!!"], 0.4, 0.8, 1) end
    GameTooltip:Show()
end

-- What the mouse does on a pin, the map under it does too (drag, Alt-click). Handed over here, not with
-- SetPropagateMouseClicks: that is protected in combat, and pins are created at any time.
local function passToMap(script, which)
    screen.map:GetScript(script)(screen.map, which)
end

-- A click on a quest's pin (not a drag of the map, which the press starts as well) opens the quest in Completao.
local CLICK_SLOP = 4 -- pixels the cursor may move between press and release
local function pinDown(self, which)
    if which == "LeftButton" then self.pressedAt = { GetCursorPosition() } end
    passToMap("OnMouseDown", which)
end
local function pinUp(self, which)
    passToMap("OnMouseUp", which)
    local at = self.pressedAt
    self.pressedAt = nil
    if which ~= "LeftButton" or not at or not self.questID then return end
    local x, y = GetCursorPosition()
    if math.abs(x - at[1]) <= CLICK_SLOP and math.abs(y - at[2]) <= CLICK_SLOP then
        ns.Completao_ShowQuest(self.questID)
    end
end

local function pinFrame(i)
    local f = pins[i]
    if f then return f end
    f = CreateFrame("Frame", nil, screen.overlay)
    f.icon = f:CreateTexture(nil, "ARTWORK")
    f.icon:SetAllPoints()
    f:EnableMouse(true)
    f:SetScript("OnEnter", showPinTooltip)
    f:SetScript("OnLeave", function() GameTooltip:Hide() end)
    f:SetScript("OnMouseDown", pinDown)
    f:SetScript("OnMouseUp", pinUp)
    pins[i] = f
    return f
end

-- The continents an atlas view touches (their pins are asked for).
function continentsInView(w, h)
    local out = {}
    local r = math.sqrt(w * w + h * h) / 2 / view.scale
    for _, c in ipairs(CONTINENTS) do
        local o = ATLAS[c]
        local reach = r + REACH[c]
        if math.abs(view.x - o.x) < reach and math.abs(view.y - o.y) < reach then out[#out + 1] = c end
    end
    return out
end

local function drawPins(w, h)
    local n = 0
    for _, c in ipairs(continentsInView(w, h)) do
        for _, p in ipairs(ns.Layers_Pins(c, w / view.scale > FAR_PINS_SPAN and FAR_PINS or nil)) do
            n = n + 1
            local f = pinFrame(n)
            local icon = p.pin
            f.title = icon.title
            f.questID = icon.questID
            f:SetSize(icon.size or 16, icon.size or 16)
            if icon.atlas and f.icon.SetAtlas then
                f.icon:SetTexCoord(0, 1, 0, 1)
                f.icon:SetAtlas(icon.atlas)
            else
                f.icon:SetTexture(icon.texture)
                local cd = icon.coords
                if cd then f.icon:SetTexCoord(cd[1], cd[2], cd[3], cd[4]) else f.icon:SetTexCoord(0, 1, 0, 1) end
            end
            local color = icon.color
            f.icon:SetVertexColor(color and color[1] or 1, color and color[2] or 1, color and color[3] or 1)
            f.layer = p.layer
            placeMark(f, p, w, h)
        end
    end
    for i = n + 1, #pins do pins[i]:Hide() end
end

-- The zones' names, at the middle of each (DrawnMap.lua), from LABELS_FROM yards across: closer in, the zone is
-- plain from the title bar. The player's zone in white, the others in gold.
local LABELS_FROM = 1800
local labels = {}
local LABEL_GAP = 4 -- pixels kept clear round each name
-- Also the subzones' names (the places the drawn map has written on it, DrawnMap.lua) while the minimap shows: they
-- fade as the drawn map, with its own, fades in.
local function drawLabels(w, h)
    local n = 0
    local placed = {} -- the boxes of the names shown so far: { left, right, bottom, top }
    local span = w / view.scale
    local subzones = math.max(0, math.min(1, (DRAWN_FULL - span) / (DRAWN_FULL - DRAWN_FROM)))
    local mine = ns.PlayerZone()
    -- the player's zone first, then the zones, then the subzones, the biggest first: a name that would overlap one
    -- already shown is left out, so zooming out shows the main ones and zooming in brings the rest as room is made
    local wanted = {}
    for _, c in ipairs(continentsInView(w, h)) do
        if span >= LABELS_FROM then
            for _, z in ipairs(ns.ZoneLabels(c)) do wanted[#wanted + 1] = { c = c, z = z, rank = z.zone == mine and 0 or 1 } end
        end
        if subzones > 0 then
            for _, z in ipairs(ns.SubzoneLabels(c)) do wanted[#wanted + 1] = { c = c, z = z, rank = 2 } end
        end
    end
    if #wanted > 0 then
        table.sort(wanted, function(p, q)
            if p.rank ~= q.rank then return p.rank < q.rank end
            return p.z.size > q.z.size
        end)
        for _, item in ipairs(wanted) do
            local z = item.z
            local ax, ay = ns.ToAtlas(ns.Point(item.c, z.x, z.y))
            local sx, sy = ns.ViewToScreen(view, ax, ay)
            if math.abs(sx) <= w / 2 and math.abs(sy) <= h / 2 then
                n = n + 1
                local f = labels[n]
                if not f then
                    f = CreateFrame("Frame", nil, screen.overlay)
                    f:SetSize(1, 1)
                    f:SetFrameLevel(screen.overlay:GetFrameLevel() + 1)
                    f.text = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
                    f.text:SetPoint("CENTER")
                    f.text:SetShadowOffset(1, -1)
                    labels[n] = f
                end
                f.text:SetFontObject(item.rank == 2 and "GameFontHighlightSmall" or "GameFontNormal")
                f.text:SetText(z.name)
                local half, tall = f.text:GetStringWidth() / 2 + LABEL_GAP, f.text:GetStringHeight() / 2 + LABEL_GAP
                local box = { sx - half, sx + half, sy - tall, sy + tall }
                local free = true
                for _, o in ipairs(placed) do
                    if box[1] < o[2] and o[1] < box[2] and box[3] < o[4] and o[3] < box[4] then free = false break end
                end
                if free then
                    placed[#placed + 1] = box
                    if item.rank == 2 then
                        f.text:SetTextColor(0.95, 0.9, 0.75)
                        f:SetAlpha(subzones)
                    else
                        if z.zone == mine then f.text:SetTextColor(1, 1, 1) else f.text:SetTextColor(1, 0.82, 0) end
                        f:SetAlpha(1)
                    end
                    f.zone, f.area = z.zone, z.area
                    f:ClearAllPoints()
                    f:SetPoint("CENTER", screen.map, "CENTER", sx, sy)
                    f:Show()
                else
                    n = n - 1
                end
            end
        end
    end
    for i = n + 1, #labels do labels[i]:Hide() end
end

local function drawMarks(w, h)
    local stops = ns.Route_Stops()
    for i = 1, math.max(#stops, #marks) do
        local m = marks[i]
        if not m then
            m = CreateFrame("Frame", nil, screen.overlay)
            m:SetSize(18, 18)
            m:SetFrameLevel(screen.overlay:GetFrameLevel() + 3)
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
end

-- Draws the map: where it is centered, the world, route, pins, stops and the player's arrow; then the route section.
-- Smart zoom (the "Auto" button; on until switched off): following the player on a route, the map frames the leg
-- under way, the player and where the leg ends (the flight master, the dock, the stop; in the air, the landing), the
-- middle between them in the middle of the map, with room round both. A leg too long to frame at SMART_MAX yards
-- across keeps the player SMART_EDGE of the map inside its edge, looking ahead along it. It glides there, never
-- jumps. Zooming by hand holds it until the next leg (or a click on "Auto").
local SMART_MIN, SMART_MAX = 300, 6000 -- yards across the map
local SMART_FIT = 1.5                  -- the map spans the leg's length this many times
local SMART_EDGE = 0.15
local SMART_SPEED = 3                  -- how fast it glides (a third of the way in about a tenth of a second)
local smartHeld                        -- the leg the player zoomed on by hand: smart zoom waits for the next one
local smartAt                          -- when it last moved the map (for the glide)

local function smartOn()
    return ns.Option("smartZoom", true)
end

-- Where the leg under way ends, and a name for it (to know when it is another leg).
local function smartTarget()
    local _, flight = ns.Route_FlightLeg()
    local target = (flight and ns.Route_InFlight()) and flight.to or ns.Route_Target()
    if not target then return nil end
    return target, ("%d:%d:%d"):format(target.c, math.floor(target.x), math.floor(target.y))
end

-- Moves the view toward the frame of the leg; false when there is no leg to frame (or it is held).
-- The spans are measured along the map's shorter side (a window wider than tall, or turning heading up): framed
-- along the longer one, a leg running down the short side put the player out of the map.
local function smartFrame(here, w, h)
    local target, key = smartTarget()
    if not target or target.c ~= here.c then return false end
    if smartHeld then
        if smartHeld == key then return false end
        smartHeld = nil -- another leg: back to framing
    end
    local hx, hy = ns.ToAtlas(here)
    local tx, ty = ns.ToAtlas(target)
    local d = math.sqrt((tx - hx) ^ 2 + (ty - hy) ^ 2)
    -- (heading up it stays near enough to turn)
    local most = headingUp() and math.min(SMART_MAX, HEADING_MAX_SPAN) or SMART_MAX
    local span = math.max(SMART_MIN, math.min(most, d * SMART_FIT))
    local reach = math.min(d / 2, span * (0.5 - SMART_EDGE))
    local cx, cy = hx, hy
    if d > 0 then cx, cy = hx + (tx - hx) / d * reach, hy + (ty - hy) / d * reach end
    local now = GetTime()
    local k = smartAt and (1 - math.exp(-(now - smartAt) * SMART_SPEED)) or 1
    smartAt = now
    local scale = math.min(w, h) / span
    view.x, view.y = view.x + (cx - view.x) * k, view.y + (cy - view.y) * k
    view.scale = math.exp(math.log(view.scale) + (math.log(scale) - math.log(view.scale)) * k)
    return true
end

-- "Auto": off -> on; held -> framing again; on -> off.
function ns.Screen_SmartZoom()
    if not smartOn() then
        ns.SetOption("smartZoom", true)
    elseif smartHeld then
        smartHeld = nil
    else
        ns.SetOption("smartZoom", false)
    end
    smartAt = nil
    ns.Screen_Update()
end

function ns.Screen_SmartState()
    if not smartOn() then return "off" end
    return smartHeld and "held" or "on"
end

function ns.Screen_Update()
    if not (screen and screen:IsShown()) then return end
    local here = ns.PlayerPoint()
    local facing = ns.PlayerFacing() or 0
    local w, h = size()
    if follow and here then
        if not (smartOn() and smartFrame(here, w, h)) then
            smartAt = nil
            local ax, ay = ns.ToAtlas(here)
            if ax then view.x, view.y = ax, ay end
        end
    end
    view.angle = (follow and headingUp()) and -facing or 0
    drawWorld(w, h)
    drawRoute()
    drawLabels(w, h)
    drawPins(w, h)
    drawMarks(w, h)
    local zone = here and ns.ZoneName(here)
    screen.title.text:SetText("|cff5fd3f0Navegao!!|r" .. (zone and ("  |cffffffff" .. zone .. "|r") or ""))
    if here then
        placeMark(screen.player, here, w, h)
        screen.player.arrow:SetRotation(facing + view.angle)
    else
        screen.player:Hide()
    end
    screen.controls.center:SetEnabled(not follow) -- (greyed out while it already follows the player)
    local heading = screen.controls.heading
    -- Heading up chosen but the map north up (exploring, or too far out): the button says so, in yellow.
    local why = headingUp() and not turning and (not follow and L["Turns again once centered on you."]
        or L["Turns again when zoomed in closer."]) or nil
    local state = (headingUp() and "up" or "north") .. (why or "")
    if heading.state ~= state then
        heading.state = state
        heading:SetIcon(headingUp() and ICONS.headingUp or ICONS.northUp)
        heading:SetTip(headingUp() and L["Heading up"] or L["North up"],
            why and ("|cffffd100" .. why .. "|r\n" .. L["Click to switch."]) or L["Click to switch."])
        heading.icon:SetVertexColor(1, why and 0.75 or 1, why and 0.2 or 1)
    end
    local smart = ns.Screen_SmartState()
    local auto = screen.controls.auto
    if auto.state ~= smart then
        auto.state = smart
        auto.icon:SetDesaturated(smart == "off")
        auto.icon:SetVertexColor(1, smart == "held" and 0.75 or 1, smart == "held" and 0.2 or 1)
        auto.edge:SetColorTexture(smart == "on" and 0.3 or 0.37, smart == "on" and 1 or 0.83, smart == "on" and 0.3 or 0.94,
            smart == "off" and 0.3 or 0.8)
        auto:SetTip(L["Smart zoom"], SMART_TIPS[smart])
    end
    ns.Panel_Refresh()
end

-- Where the cursor is, in pixels from the map's center (right, up).
local function cursorOffset()
    local cx, cy = GetCursorPosition()
    local s = screen.map:GetEffectiveScale()
    local mx, my = screen.map:GetCenter()
    return cx / s - mx, cy / s - my
end

-- A stop added out of sight: the view glides (eased, GLIDE_SECONDS) just far enough to show it REVEAL_MARGIN pixels
-- inside the edge, and stops following the player.
function ns.Screen_Reveal(p)
    if not (screen and screen:IsShown() and view and p) then return end
    if follow and smartOn() then return end -- smart zoom frames the route itself, and the map keeps following
    local ax, ay = ns.ToAtlas(p)
    if not ax then return end
    local sx, sy = ns.ViewToScreen(view, ax, ay)
    local w, h = size()
    local hw, hh = math.max(0, w / 2 - REVEAL_MARGIN), math.max(0, h / 2 - REVEAL_MARGIN)
    local dx = sx - math.max(-hw, math.min(hw, sx))
    local dy = sy - math.max(-hh, math.min(hh, sy))
    if dx == 0 and dy == 0 then return end
    local tx, ty = ns.ViewToWorld(view, dx, dy)
    follow = false
    gliding = { fromX = view.x, fromY = view.y, toX = tx, toY = ty, t = 0 }
end

local function glide(dt)
    gliding.t = math.min(1, gliding.t + dt / GLIDE_SECONDS)
    local k = 1 - (1 - gliding.t) ^ 3 -- eased out: fast, then slowing down
    view.x = gliding.fromX + (gliding.toX - gliding.fromX) * k
    view.y = gliding.fromY + (gliding.toY - gliding.fromY) * k
    if gliding.t >= 1 then gliding = nil end
end

-- Shows a place on the map (a search result): the view glides to put it in the middle and stops following.
function ns.Screen_LookAt(p)
    if not (screen and screen:IsShown() and view and p) then return end
    local ax, ay = ns.ToAtlas(p)
    if not ax then return end
    follow = false
    gliding = { fromX = view.x, fromY = view.y, toX = ax, toY = ay, t = 0 }
end

-- Shows the whole route: the player, every leg's way (flights as they fly, walks along their paths) and every stop,
-- fitted in the map with a margin, north up. It stops following the player (the crosshair brings that back).
-- The margin keeps it clear of the map's buttons: a column of them down each side (FIT_SIDE pixels) and room top
-- and bottom (FIT_ENDS), then a fifth more round the route.
-- `legIndex`: only that leg (a click on it under the map), shown at least LEG_MIN_SPAN yards across, so a leg of a
-- few steps (from a landing to the flight master beside it) doesn't zoom in on nothing.
local FIT_SIDE, FIT_ENDS, FIT_MARGIN, LEG_MIN_SPAN = 40, 24, 1.2, 250
function ns.Screen_FitRoute(legIndex)
    if not (screen and screen:IsShown() and view) then return false end
    local route = ns.Route()
    local legs = route and route.legs or {}
    if legIndex then
        if not legs[legIndex] then return false end
        legs = { legs[legIndex] }
    end
    local x1, x2, y1, y2
    local function add(p)
        if not p then return end
        local ax, ay = ns.ToAtlas(p) -- (not `p and ns.ToAtlas(p)`: `and` keeps only the first value)
        if not ax then return end
        x1, x2 = math.min(x1 or ax, ax), math.max(x2 or ax, ax)
        y1, y2 = math.min(y1 or ay, ay), math.max(y2 or ay, ay)
    end
    -- where the route (or the leg) starts: a leg's own `from` is only there when it isn't the previous leg's end
    if not legIndex or legIndex == 1 then
        add(ns.PlayerPoint())
    else
        add(route.legs[legIndex - 1].to)
    end
    for _, leg in ipairs(legs) do
        if leg.kind == "fly" then
            for _, p in ipairs(ns.FlightLine(leg)) do add(p) end
        else
            for _, p in ipairs(leg.path or {}) do add(p) end
            add(leg.from)
        end
        add(leg.to)
    end
    if not legIndex then
        for _, stop in ipairs(ns.Route_Stops()) do add(stop) end
    end
    if not x1 then return false end
    local w, h = size()
    local least = legIndex and LEG_MIN_SPAN or 1
    local across, down = math.max(y2 - y1, least) * FIT_MARGIN, math.max(x2 - x1, least) * FIT_MARGIN -- (east-west, north-south)
    follow, gliding, smartAt = false, nil, nil
    focusLeg = legIndex
    view.angle = 0
    setScale(math.min(math.max(w - 2 * FIT_SIDE, 40) / across, math.max(h - 2 * FIT_ENDS, 40) / down))
    view.x, view.y = (x1 + x2) / 2, (y1 + y2) / 2
    ns.Screen_Update()
    return true
end

-- Back to following the player.
function ns.Screen_Center()
    follow, gliding = true, nil
    ns.Screen_Update()
end

-- `atCursor`: the spot under the mouse stays under it (the wheel, when exploring). Following the player, the zoom
-- keeps them in the middle; the buttons zoom on the middle too.
function ns.Screen_Zoom(steps, atCursor)
    -- by hand, following on a route: smart zoom holds until the next leg
    if follow and smartOn() then
        local _, key = smartTarget()
        if key then smartHeld = key end
    end
    local sx, sy, ax, ay
    if atCursor and not follow then
        sx, sy = cursorOffset()
        ax, ay = ns.ViewToWorld(view, sx, sy)
    end
    setScale(view.scale * (1.25 ^ steps))
    if ax then
        local nx, ny = ns.ViewToWorld(view, sx, sy)
        view.x, view.y = view.x + ax - nx, view.y + ay - ny
    end
    ns.Screen_Update()
end

function ns.Screen_IsFollowing()
    return follow
end

function ns.Screen_View()
    return view
end

-- The point under the cursor.
local function cursorPoint()
    return ns.FromAtlas(ns.ViewToWorld(view, cursorOffset()))
end


local function create()
    screen = CreateFrame("Frame", "NavegaoScreen", UIParent, "BackdropTemplate")
    local saved = ns.Option("screenSize", nil)
    screen:SetSize(saved and saved[1] or 380, saved and saved[2] or 640)
    local pos = ns.Option("screenPos", nil)
    if pos then screen:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4]) else screen:SetPoint("LEFT", 60, 0) end
    screen:SetFrameStrata("MEDIUM")
    screen:SetMovable(true)
    screen:SetResizable(true)
    if screen.SetResizeBounds then screen:SetResizeBounds(300, 420, 1000, 1100) end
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

    -- the title bar: drag it to move the window
    local title = CreateFrame("Frame", nil, screen)
    title:SetPoint("TOPLEFT", 4, -4)
    title:SetPoint("TOPRIGHT", -4, -4)
    title:SetHeight(TITLE_H)
    title:EnableMouse(true)
    title:RegisterForDrag("LeftButton")
    title:SetScript("OnDragStart", function() screen:StartMoving() end)
    title:SetScript("OnDragStop", function() screen:StopMovingOrSizing() savePlace() end)
    title.text = title:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title.text:SetPoint("LEFT", 6, 0)
    title.text:SetText("|cff5fd3f0Navegao!!|r")
    local close = CreateFrame("Button", nil, title, "UIPanelCloseButton")
    close:SetPoint("RIGHT", 4, 0)
    close:SetScript("OnClick", function() ns.Screen_Toggle() end)
    title.show = ns.IconButton(title, 20, ICONS.show, L["Show"], function(self) ns.Layers_Menu(self) end)
    title.show:SetPoint("RIGHT", close, "LEFT", -2, 0)
    title.options = ns.IconButton(title, 20, ICONS.options, L["Options"], function(self) ns.Options_Menu(self) end)
    title.options:SetPoint("RIGHT", title.show, "LEFT", -4, 0)
    screen.title = title

    -- the search box under the title; the route at the bottom (its height follows its content); the map fills the rest
    local search = ns.Search_Attach(screen, title)
    screen.search = search
    local section = ns.Panel_Attach(screen)

    local map = CreateFrame("Frame", nil, screen)
    map:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -30)
    map:SetPoint("BOTTOMRIGHT", section, "TOPRIGHT", 0, 4)
    map:SetClipsChildren(true)
    map.bg = map:CreateTexture(nil, "BACKGROUND", nil, 0)
    map.bg:SetAllPoints()
    map.bg:SetColorTexture(BACKGROUND[1], BACKGROUND[2], BACKGROUND[3], 1)
    map:EnableMouse(true)
    map:EnableMouseWheel(true)
    map:SetScript("OnMouseWheel", function(_, delta) ns.Screen_Zoom(delta, true) end)
    map:SetScript("OnMouseDown", function(_, which)
        if which ~= "LeftButton" then return end
        if IsAltKeyDown and IsAltKeyDown() then
            local p = cursorPoint()
            p.title = ns.PointTitle(p)
            ns.Route_Add(p)
            return
        end
        local cx, cy = GetCursorPosition()
        gliding = nil
        dragging = { cx = cx, cy = cy, x = view.x, y = view.y }
    end)
    map:SetScript("OnMouseUp", function() dragging = nil end)
    screen.map = map
    local canvas = CreateFrame("Frame", nil, map)
    canvas:SetSize(1, 1)
    screen.canvas = canvas
    -- on the canvas, bottom to top: the world's map (the canvas' own textures), the minimap's tiles,
    -- the drawn map, the player's zone lit with its shape
    local function layer(level)
        local f = CreateFrame("Frame", nil, canvas)
        f:SetSize(1, 1)
        f:SetPoint("CENTER")
        f:SetFrameLevel(canvas:GetFrameLevel() + level)
        return f
    end
    screen.tilesLayer, screen.drawnLayer, screen.shapeLayer = layer(1), layer(2), layer(3)
    makeMasks()
    makeWorld()
    screen.zoneShape = screen.shapeLayer:CreateTexture(nil, "OVERLAY")
    screen.zoneShape:SetBlendMode("ADD")
    screen.zoneShape:SetVertexColor(MY_ZONE[1], MY_ZONE[2], MY_ZONE[3], MY_ZONE[4])
    screen.zoneShape:Hide()
    local overlay = CreateFrame("Frame", nil, map)
    overlay:SetAllPoints()
    overlay:SetFrameLevel(map:GetFrameLevel() + 5)
    screen.overlay = overlay

    local player = CreateFrame("Frame", nil, overlay)
    player:SetSize(28, 28)
    player:SetFrameLevel(overlay:GetFrameLevel() + 8)
    player.arrow = player:CreateTexture(nil, "OVERLAY")
    player.arrow:SetAllPoints()
    player.arrow:SetTexture("Interface\\Minimap\\MinimapArrow")
    screen.player = player

    -- the map's controls, over its corners
    local controls = CreateFrame("Frame", nil, map)
    controls:SetAllPoints()
    controls:SetFrameLevel(overlay:GetFrameLevel() + 10)
    controls.zoomIn = ns.IconButton(controls, 24, ICONS.zoomIn, L["Zoom in"], function() ns.Screen_Zoom(1) end)
    controls.zoomIn:SetPoint("TOPRIGHT", -6, -6)
    controls.zoomOut = ns.IconButton(controls, 24, ICONS.zoomOut, L["Zoom out"], function() ns.Screen_Zoom(-1) end)
    controls.zoomOut:SetPoint("TOP", controls.zoomIn, "BOTTOM", 0, -3)
    controls.auto = ns.IconButton(controls, 24, ICONS.auto, L["Smart zoom"], function() ns.Screen_SmartZoom() end)
    controls.auto:SetPoint("TOP", controls.zoomOut, "BOTTOM", 0, -3)
    controls.heading = ns.IconButton(controls, 24, ICONS.northUp, L["North up"], function()
        ns.SetOption("headingUp", not headingUp())
        ns.Screen_Update()
    end)
    controls.heading:SetPoint("TOPLEFT", 6, -6)
    controls.center = ns.IconButton(controls, 24, ICONS.center, L["Center on you"], function() ns.Screen_Center() end)
    controls.center:SetPoint("TOP", controls.auto, "BOTTOM", 0, -3)
    screen.controls = controls

    -- a replan under way in the background (Work.lua): a turning arrow and a word, bottom left, so a route that has
    -- not changed yet is known to be on its way; shown only past SPINNER_DELAY, so a quick one doesn't flicker
    local busy = CreateFrame("Frame", nil, controls)
    busy:SetSize(150, 22)
    busy:SetPoint("BOTTOMLEFT", 6, 6)
    busy.bg = busy:CreateTexture(nil, "BACKGROUND")
    busy.bg:SetAllPoints()
    busy.bg:SetColorTexture(0, 0, 0, 0.55)
    busy.spin = busy:CreateTexture(nil, "OVERLAY")
    busy.spin:SetSize(18, 18)
    busy.spin:SetPoint("LEFT", 3, 0)
    busy.spin:SetTexture("Interface\\Buttons\\UI-RefreshButton")
    busy.text = busy:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    busy.text:SetPoint("LEFT", busy.spin, "RIGHT", 4, 0)
    busy.text:SetText(L["Planning the route..."])
    busy:SetWidth(busy.text:GetStringWidth() + 32)
    busy.angle = 0
    busy:Hide()
    screen.busy = busy

    local grip = CreateFrame("Button", nil, screen)
    grip:SetSize(14, 14)
    grip:SetPoint("BOTTOMRIGHT", -2, 2)
    grip:SetFrameLevel(screen:GetFrameLevel() + 20)
    grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    grip:SetScript("OnMouseDown", function() screen:StartSizing("BOTTOMRIGHT") end)
    grip:SetScript("OnMouseUp", function()
        screen:StopMovingOrSizing()
        savePlace()
        ns.Screen_Update()
    end)

    view = { x = 0, y = 0, angle = 0 }
    view.scale = map:GetWidth() / ns.Option("screenSpan", DEFAULT_SPAN)

    local since = 0
    screen:SetScript("OnUpdate", function(_, dt)
        if gliding then glide(dt) end
        local age = ns.Work_Age()
        local spinner = screen.busy
        spinner:SetShown(age ~= nil and age >= SPINNER_DELAY)
        if spinner:IsShown() then
            spinner.angle = (spinner.angle - dt * SPINNER_SPEED) % (2 * math.pi)
            spinner.spin:SetRotation(spinner.angle)
        end
        -- (a pin hidden while pressed, dragged out of the map, may never tell of the release)
        if dragging and not IsMouseButtonDown("LeftButton") then dragging = nil end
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

-- Entering the world: the window comes back if it was open.
function ns.Screen_Restore()
    if ns.Option("screenShown", false) and not (screen and screen:IsShown()) then ns.Screen_Show() end
end
