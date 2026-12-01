local _, ns = ...

-- The game's drawn map, laid over the world for Navegao's map (Screen.lua) to show when zoomed out, and the zones:
-- where their names go and the shape of the player's.
--
-- The drawn map: each zone's map is a parchment with one piece per subzone on it (Data/<Flavor>/Overlays.lua, the
-- pieces exploring reveals), cut to the land's shape with clear edges. Each piece is placed where its zone map puts it
-- in the world, so it falls exactly over the minimap tiles; the parchment itself is left out, so the land floats on
-- the sea with the drawn coasts.
--
-- The zones: a zone's name goes at the middle of its pieces (or of its map, for one with none). Its shape is the
-- texture the game lights it with on the continent's map when the mouse is over it (C_Map.GetMapHighlightInfoAtPosition),
-- placed where that texture goes on the continent. (Which zone the client says is at a spot of the continent's map
-- goes by rectangles that overlap: no good for borders, only for finding a spot that is surely the zone's.)

local TILE = 256           -- a piece's texture tiles

------------------------------------------------------------------------------------------------- the drawn pieces

local function layerSize(map)
    if C_Map.GetMapArtLayers then
        local ok, layers = pcall(C_Map.GetMapArtLayers, map)
        local l = ok and layers and layers[1]
        if l and l.layerWidth and l.layerHeight then return l.layerWidth, l.layerHeight end
    end
    return 1002, 668 -- the classic zone maps' size
end

-- The size of the file a piece's texture lies in: a power of two from 16 up (the last row and column are cut short).
local function fileSize(pixels)
    local size = 16
    while size < pixels do size = size * 2 end
    return size
end

local piecesCache = {}
-- Every drawn piece of continent c: { key, file, x, y (its center, in world yards), w, h (yards), u, v (how much of
-- its texture it shows) }.
function ns.DrawnPieces(c)
    if piecesCache[c] then return piecesCache[c] end
    local out = {}
    for map, list in pairs(ns.MAP_OVERLAYS or {}) do
        local nw, se = ns.PointFromMap(map, 0, 0), ns.PointFromMap(map, 1, 1)
        if nw and se and nw.c == c and se.c == c then
            local lw, lh = layerSize(map)
            local ewYards, nsYards = (nw.y - se.y) / lw, (nw.x - se.x) / lh -- yards a map pixel, across and down
            for i, o in ipairs(list) do
                local w, h, ox, oy, files = o[1], o[2], o[3], o[4], o[6]
                local cols = math.ceil(w / TILE)
                for k, file in ipairs(files) do
                    local col, row = (k - 1) % cols, math.floor((k - 1) / cols)
                    local pw = math.min(TILE, w - col * TILE)
                    local ph = math.min(TILE, h - row * TILE)
                    local px, py = ox + col * TILE + pw / 2, oy + row * TILE + ph / 2
                    out[#out + 1] = {
                        key = ("%d:%d:%d"):format(map, i, k), file = file,
                        x = nw.x - py * nsYards, y = nw.y - px * ewYards,
                        w = pw * ewYards, h = ph * nsYards,
                        u = pw / fileSize(pw), v = ph / fileSize(ph),
                    }
                end
            end
        end
    end
    piecesCache[c] = out
    return out
end

------------------------------------------------------------------------------------------------- the zones

-- The zone maps of continent c (uiMapIDs).
local function zonesOf(c)
    local continent = ns.CONTINENT_MAPS and ns.CONTINENT_MAPS[c]
    if not (continent and C_Map.GetMapChildrenInfo) then return {} end
    local ok, list = pcall(C_Map.GetMapChildrenInfo, continent, Enum.UIMapType.Zone, true)
    local out = {}
    for _, info in ipairs(ok and list or {}) do out[#out + 1] = info.mapID end
    return out
end

local labelsCache = {}
-- Where each zone of continent c has its name: { zone = uiMapID, name, x, y (world yards), size (how big it is, to
-- choose among names that would overlap) }: the middle of its drawn pieces, weighted by their size, or of its map.
function ns.ZoneLabels(c)
    if labelsCache[c] then return labelsCache[c] end
    local out = {}
    local byMap = {}
    for _, p in ipairs(ns.DrawnPieces(c)) do
        local map = tonumber(p.key:match("^(%d+):"))
        local s = byMap[map] or { x = 0, y = 0, area = 0 }
        local area = p.w * p.h
        s.x, s.y, s.area = s.x + p.x * area, s.y + p.y * area, s.area + area
        byMap[map] = s
    end
    for _, zone in ipairs(zonesOf(c)) do
        local info = C_Map.GetMapInfo(zone)
        local s = byMap[zone]
        local x, y, size
        if s and s.area > 0 then
            x, y, size = s.x / s.area, s.y / s.area, s.area
        else
            local nw, se, mid = ns.PointFromMap(zone, 0, 0), ns.PointFromMap(zone, 1, 1), ns.PointFromMap(zone, 0.5, 0.5)
            if mid and nw and se and mid.c == c then x, y, size = mid.x, mid.y, (nw.x - se.x) * (nw.y - se.y) * 0.25 end
        end
        if info and info.name and x then out[#out + 1] = { zone = zone, name = info.name, x = x, y = y, size = size } end
    end
    table.sort(out, function(p, q) return p.zone < q.zone end)
    labelsCache[c] = out
    return out
end

local subzonesCache = {}
-- The subzones of continent c (the places drawn on the zone maps, which go when the drawn map fades out): { area =
-- AreaTable id, name (the client's), x, y (the middle of its piece, world yards), size }, the biggest piece of each.
function ns.SubzoneLabels(c)
    if subzonesCache[c] then return subzonesCache[c] end
    local best = {}
    for map, list in pairs(ns.MAP_OVERLAYS or {}) do
        local nw, se = ns.PointFromMap(map, 0, 0), ns.PointFromMap(map, 1, 1)
        if nw and se and nw.c == c and se.c == c then
            local lw, lh = layerSize(map)
            local ewYards, nsYards = (nw.y - se.y) / lw, (nw.x - se.x) / lh
            for _, o in ipairs(list) do
                local area = o[5]
                local size = o[1] * ewYards * o[2] * nsYards
                if area and area > 0 and not (best[area] and best[area].size >= size) then
                    best[area] = { area = area, size = size,
                        x = nw.x - (o[4] + o[2] / 2) * nsYards, y = nw.y - (o[3] + o[1] / 2) * ewYards }
                end
            end
        end
    end
    local out = {}
    for area, l in pairs(best) do
        local name = C_Map.GetAreaInfo and C_Map.GetAreaInfo(area)
        if name and name ~= "" then
            l.name = name
            out[#out + 1] = l
        end
    end
    table.sort(out, function(p, q) return p.area < q.area end)
    subzonesCache[c] = out
    return out
end

-- The zone the player is in (uiMapID), as the game says.
function ns.PlayerZone()
    return C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player") or nil
end

local highlights = {}
-- The shape of a zone (uiMapID) on its continent: { c, file, u, v (how much of the texture it uses), x, y (its
-- north-west corner, world yards), w, h (yards) }, or false when the client gives none.
function ns.ZoneShape(zone)
    if highlights[zone] ~= nil then return highlights[zone] end
    highlights[zone] = false
    if not (C_Map.GetMapHighlightInfoAtPosition and C_Map.GetMapInfoAtPosition) then return false end
    local mid = ns.PointFromMap(zone, 0.5, 0.5)
    local continent = mid and ns.CONTINENT_MAPS and ns.CONTINENT_MAPS[mid.c]
    if not continent then return false end
    local cnw, cse = ns.PointFromMap(continent, 0, 0), ns.PointFromMap(continent, 1, 1)
    if not (cnw and cse) then return false end
    -- a spot of the continent's map that is surely this zone's: its middle, else the middle of its drawn pieces
    local spots = { mid }
    for _, l in ipairs(ns.ZoneLabels(mid.c)) do
        if l.zone == zone then spots[#spots + 1] = ns.Point(mid.c, l.x, l.y) end
    end
    for _, p in ipairs(spots) do
        local _, u, v = ns.MapFromPoint(p, continent)
        local info = u and C_Map.GetMapInfoAtPosition(continent, u, v)
        if info and info.mapID == zone then
            local file, atlas, pu, pv, w, h, left, top = C_Map.GetMapHighlightInfoAtPosition(continent, u, v)
            if file and file > 0 and not atlas and w and w > 0 and h and h > 0 then
                local cw, ch = cnw.y - cse.y, cnw.x - cse.x -- the continent map's yards across and down
                highlights[zone] = {
                    c = mid.c, file = file, u = pu or 1, v = pv or 1,
                    x = cnw.x - top * ch, y = cnw.y - left * cw, w = w * cw, h = h * ch,
                }
            end
            break
        end
    end
    return highlights[zone]
end

-- Forgets what was worked out (the tests).
function ns.DrawnMap_Reset()
    piecesCache, labelsCache, highlights, subzonesCache = {}, {}, {}, {}
end
