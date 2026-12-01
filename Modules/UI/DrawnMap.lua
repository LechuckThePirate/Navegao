local _, ns = ...

-- The game's drawn map, laid over the world for Navegao's map (Screen.lua) to show when zoomed out, and the zones
-- themselves: where their borders run and where their names go.
--
-- The drawn map: each zone's map is a parchment with one piece per subzone on it (Data/<Flavor>/Overlays.lua, the
-- pieces exploring reveals), cut to the land's shape with clear edges. Each piece is placed where its zone map puts it
-- in the world, so it falls exactly over the minimap tiles; the parchment itself is left out, so the land floats on
-- the sea with the drawn coasts.
--
-- The zones: the client tells which zone is at any spot of its continent's map (C_Map.GetMapInfoAtPosition). Asked
-- once over a grid of the continent (RASTER cells a side, CELLS_PER_FRAME at a time), the
-- answers give each zone's cells: borders run between cells of two zones, a zone's name goes at the middle of its
-- cells. The grid is kept (NavegaoDB.zoneGrid) until the client's build changes.

local RASTER = 240        -- cells along each side of a continent's map
local CELLS_PER_FRAME = 2400 -- ten rows: about a second in all, the first time only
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

------------------------------------------------------------------------------------------------- the zones' grid

local grids = {}     -- [c] = { rows = { { zone of each cell } }, nw, se }, once built
local building = {}  -- [c] = { row, rows, map, nw, se } while being built
local function gridKey()
    return (ns.TAXI_BUILD or "?") .. ":" .. RASTER
end

local function restore(c)
    local saved = ns.db and ns.db.zoneGrid
    if not (saved and saved.key == gridKey() and saved[c]) then return nil end
    -- saved row by row as runs: { zone, count, zone, count, ... }
    local rows = {}
    for r, runs in ipairs(saved[c].rows) do
        local row = {}
        for i = 1, #runs, 2 do
            for _ = 1, runs[i + 1] do row[#row + 1] = runs[i] end
        end
        rows[r] = row
    end
    return { rows = rows, nw = saved[c].nw, se = saved[c].se }
end

local function save(c, grid)
    if not ns.db then return end
    if not (ns.db.zoneGrid and ns.db.zoneGrid.key == gridKey()) then ns.db.zoneGrid = { key = gridKey() } end
    local rows = {}
    for r, row in ipairs(grid.rows) do
        local runs, last, count = {}, nil, 0
        for _, zone in ipairs(row) do
            if zone == last then
                count = count + 1
            else
                if last then runs[#runs + 1], runs[#runs + 2] = last, count end
                last, count = zone, 1
            end
        end
        if last then runs[#runs + 1], runs[#runs + 2] = last, count end
        rows[r] = runs
    end
    ns.db.zoneGrid[c] = { rows = rows, nw = grid.nw, se = grid.se }
end

local builder = CreateFrame("Frame")
builder:Hide()
builder:SetScript("OnUpdate", function(self)
    local any = false
    for c, b in pairs(building) do
        any = true
        local done = 0
        while b.row <= RASTER and done < CELLS_PER_FRAME do
            local row = {}
            local v = (b.row - 0.5) / RASTER
            for col = 1, RASTER do
                local info = C_Map.GetMapInfoAtPosition(b.map, (col - 0.5) / RASTER, v)
                local zone = info and info.mapID ~= b.map and info.mapID or 0
                row[col] = zone
            end
            b.rows[b.row] = row
            b.row = b.row + 1
            done = done + RASTER
        end
        if b.row > RASTER then
            building[c] = nil
            grids[c] = { rows = b.rows, nw = b.nw, se = b.se }
            save(c, grids[c])
            if ns.Screen_ZonesReady then ns.Screen_ZonesReady(c) end
        end
    end
    if not any then self:Hide() end
end)

-- The grid of continent c, or nil while it is being built (it starts then, and Screen_ZonesReady says when done).
function ns.ZoneGrid(c)
    if grids[c] then return grids[c] end
    local restored = restore(c)
    if restored then
        grids[c] = restored
        return restored
    end
    if building[c] or not C_Map.GetMapInfoAtPosition then return nil end
    local map = ns.CONTINENT_MAPS and ns.CONTINENT_MAPS[c]
    local nw, se = map and ns.PointFromMap(map, 0, 0), map and ns.PointFromMap(map, 1, 1)
    if not (nw and se) then return nil end
    building[c] = { row = 1, rows = {}, map = map, nw = { x = nw.x, y = nw.y }, se = { x = se.x, y = se.y } }
    builder:Show()
    return nil
end

-- A point of the continent's map grid (u across, v down, 0-1) in world yards.
local function gridPoint(grid, u, v)
    return grid.nw.x + (grid.se.x - grid.nw.x) * v, grid.nw.y + (grid.se.y - grid.nw.y) * u
end

local bordersCache = {}
-- The borders between zones of continent c: { x1, y1, x2, y2 (world yards), a, b (the zones on each side) }, runs of
-- cell edges joined into straight lines. Empty until the grid is ready.
function ns.ZoneBorders(c)
    if bordersCache[c] then return bordersCache[c] end
    local grid = ns.ZoneGrid(c)
    if not grid then return {} end
    local rows, out = grid.rows, {}
    local function add(u1, v1, u2, v2, a, b)
        local x1, y1 = gridPoint(grid, u1, v1)
        local x2, y2 = gridPoint(grid, u2, v2)
        out[#out + 1] = { x1 = x1, y1 = y1, x2 = x2, y2 = y2, a = a, b = b }
    end
    -- between columns col and col + 1: vertical runs
    for col = 1, RASTER - 1 do
        local start, pa, pb
        for r = 1, RASTER + 1 do
            local a, b = rows[r] and rows[r][col], rows[r] and rows[r][col + 1]
            local edge = a and b and a ~= 0 and b ~= 0 and a ~= b
            if start and not (edge and a == pa and b == pb) then
                add(col / RASTER, (start - 1) / RASTER, col / RASTER, (r - 1) / RASTER, pa, pb)
                start = nil
            end
            if edge and not start then start, pa, pb = r, a, b end
        end
    end
    -- between rows r and r + 1: horizontal runs
    for r = 1, RASTER - 1 do
        local start, pa, pb
        for col = 1, RASTER + 1 do
            local a, b = rows[r][col], rows[r + 1][col]
            local edge = a and b and a ~= 0 and b ~= 0 and a ~= b
            if start and not (edge and a == pa and b == pb) then
                add((start - 1) / RASTER, r / RASTER, (col - 1) / RASTER, r / RASTER, pa, pb)
                start = nil
            end
            if edge and not start then start, pa, pb = col, a, b end
        end
    end
    bordersCache[c] = out
    return out
end

local labelsCache = {}
-- Where each zone of continent c has its name: { zone = uiMapID, name, x, y (world yards) }, at the middle of its cells.
function ns.ZoneLabels(c)
    if labelsCache[c] then return labelsCache[c] end
    local grid = ns.ZoneGrid(c)
    if not grid then return {} end
    local sums = {}
    for r, row in ipairs(grid.rows) do
        for col, zone in ipairs(row) do
            if zone ~= 0 then
                local s = sums[zone] or { u = 0, v = 0, n = 0 }
                s.u, s.v, s.n = s.u + col, s.v + r, s.n + 1
                sums[zone] = s
            end
        end
    end
    local out = {}
    for zone, s in pairs(sums) do
        local info = C_Map.GetMapInfo(zone)
        if info and info.name then
            local x, y = gridPoint(grid, (s.u / s.n - 0.5) / RASTER, (s.v / s.n - 0.5) / RASTER)
            out[#out + 1] = { zone = zone, name = info.name, x = x, y = y, cells = s.n }
        end
    end
    table.sort(out, function(a, b) return a.zone < b.zone end)
    labelsCache[c] = out
    return out
end

-- The zone the player is in (uiMapID), as the grid says; nil when it can't tell.
function ns.ZoneAt(p)
    if not p then return nil end
    local grid = ns.ZoneGrid(p.c)
    if not grid then return nil end
    local v = (p.x - grid.nw.x) / (grid.se.x - grid.nw.x)
    local u = (p.y - grid.nw.y) / (grid.se.y - grid.nw.y)
    local row = grid.rows[math.floor(v * RASTER) + 1]
    local zone = row and row[math.floor(u * RASTER) + 1]
    return zone ~= 0 and zone or nil
end

-- Forgets what was worked out (the tests).
function ns.DrawnMap_Reset()
    piecesCache, grids, building, bordersCache, labelsCache = {}, {}, {}, {}, {}
end
