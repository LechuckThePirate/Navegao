local _, ns = ...

-- The ground, as a grid of the terrain's chunks (33.3 yards a side): where it is too steep to cross (ns.STEEP, from
-- the client's terrain heights) and where roads run (ns.ROAD_GRID, from its road textures), both generated
-- (tools/terrain_slopes.mjs, tools/terrain_roads.mjs). On foot the planner (Planner.lua) floods this grid from the
-- start and from the goal: a cell costs its yards, more off the roads with "Follow roads" on (OFFROAD), and steep
-- cells and the open sea can't be crossed with "Avoid mountains" on; the cells right round each end always can (a
-- quest on a hillside, a flight master on a cliff). Without the data for a continent, walking is a straight line.

local TILE = 1600 / 3
local CHUNK = TILE / 16
local ORIGIN = 32 * TILE
local OFFROAD = 1.3     -- off the roads, a yard counts this much (with "Follow roads")
local ROUGH = 3         -- over rough ground (a thin cliff band, a steep hillside: ns.ROUGH), a yard counts this much
local FREE_RADIUS = 2   -- cells round each end that are always crossable
local B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local B64V = {}
for i = 1, #B64 do B64V[B64:byte(i)] = i - 1 end

ns.TERRAIN_CHUNK = CHUNK

-- The cell a world point is in: gx grows to the east, gy to the south (the terrain's own chunk grid).
function ns.CellOf(x, y)
    return math.floor((ORIGIN - y) / CHUNK), math.floor((ORIGIN - x) / CHUNK)
end

-- A cell's middle, in world yards.
function ns.CellCenter(gx, gy)
    return ORIGIN - (gy + 0.5) * CHUNK, ORIGIN - (gx + 0.5) * CHUNK
end

-- A bit of one of the generated grids: { tileX, tileY, w, h, rows }.
local function bit(grid, gx, gy)
    if not grid then return false end
    local col, row = gx - grid[1] * 16, gy - grid[2] * 16
    if col < 0 or row < 0 or col >= grid[3] or row >= grid[4] then return false end
    local s = grid[5][row + 1]
    local v = s and B64V[s:byte(math.floor(col / 6) + 1)]
    if not v then return false end
    return math.floor(v / 2 ^ (col % 6)) % 2 == 1
end

function ns.TerrainKnown(c)
    return ns.STEEP ~= nil and ns.STEEP[c] ~= nil
end

function ns.IsSteepCell(c, gx, gy)
    return bit(ns.STEEP and ns.STEEP[c], gx, gy)
end

function ns.IsRoughCell(c, gx, gy)
    return bit(ns.ROUGH and ns.ROUGH[c], gx, gy)
end

function ns.IsRoadCell(c, gx, gy)
    return bit(ns.ROAD_GRID and ns.ROAD_GRID[c], gx, gy)
end

local function followRoads()
    return ns.Option("followRoads", false)
end

local function avoidMountains()
    return ns.Option("avoidMountains", true)
end

-- Two grids: the chunks themselves (scale 1), for near the start and the goal, and cells of COARSE x COARSE chunks
-- (133 yards), for the long way: a whole continent is some twenty thousand of them, so a flood over it all is quick.
-- A coarse cell costs more the more of its chunks can't be crossed (MOUNTAIN times as much, all of them), so the way
-- keeps to the valleys; it can't be crossed when most of them can't (COARSE_BLOCKED). It is
-- a road when any of its chunks is. The coarse way is then refined on the fine grid within a corridor round it
-- (ns.TerrainRefine).
local COARSE = 4
local MOUNTAIN = 6
local COARSE_BLOCKED = 10 -- of its 16 chunks: a pass two chunks wide (67 yards) through it stays open

-- What a yard of a chunk costs (nil: not crossable).
local function chunkCost(c, gx, gy, free)
    if not free then
        if avoidMountains() and ns.IsSteepCell(c, gx, gy) then return nil end
        local x, y = ns.CellCenter(gx, gy)
        if not ns.IsLand(c, x, y) then return nil end
    end
    local unit = 1
    if followRoads() and not ns.IsRoadCell(c, gx, gy) then unit = OFFROAD end
    if not free and avoidMountains() and ns.IsRoughCell(c, gx, gy) then unit = unit * ROUGH end
    return unit
end

local coarseCache, coarseKey = {}, nil
local function coarseCost(c, cx, cy)
    local settings = tostring(followRoads()) .. tostring(avoidMountains())
    if settings ~= coarseKey then coarseCache, coarseKey = {}, settings end
    local k = c * 2 ^ 32 + cy * 65536 + cx
    local v = coarseCache[k]
    if v == nil then
        local blocked, road = 0, false
        for dy = 0, COARSE - 1 do
            for dx = 0, COARSE - 1 do
                local gx, gy = cx * COARSE + dx, cy * COARSE + dy
                local unit = chunkCost(c, gx, gy, false)
                if not unit then blocked = blocked + 1 elseif unit >= ROUGH then blocked = blocked + 0.5 end
                road = road or ns.IsRoadCell(c, gx, gy)
            end
        end
        if blocked >= COARSE_BLOCKED then
            v = false
        else
            v = ((followRoads() and not road) and OFFROAD or 1) * (1 + MOUNTAIN * blocked / (COARSE * COARSE))
        end
        coarseCache[k] = v
    end
    return v or nil
end

-- What a yard of a cell of that scale costs (nil: not crossable).
local function cellCost(c, gx, gy, free, scale)
    if scale == 1 then return chunkCost(c, gx, gy, free) end
    if free then return (followRoads() and OFFROAD) or 1 end
    return coarseCost(c, gx, gy)
end

------------------------------------------------------------------------------------------------- the flood

-- A binary heap of { key, cost }, cheapest first.
local function push(h, key, cost)
    local n = #h + 1
    h[n] = { key, cost }
    while n > 1 do
        local p = math.floor(n / 2)
        if h[p][2] <= h[n][2] then break end
        h[p], h[n] = h[n], h[p]
        n = p
    end
end

local function pop(h)
    local top = h[1]
    local last = table.remove(h)
    if #h > 0 then
        h[1] = last
        local n = 1
        while true do
            local l, r, m = 2 * n, 2 * n + 1, n
            if h[l] and h[l][2] < h[m][2] then m = l end
            if h[r] and h[r][2] < h[m][2] then m = r end
            if m == n then break end
            h[m], h[n] = h[n], h[m]
            n = m
        end
    end
    return top
end

local function key(gx, gy) return gy * 65536 + gx end
local function unkey(k) return k % 65536, math.floor(k / 65536) end

local STEPS = { { 1, 0, 1 }, { -1, 0, 1 }, { 0, 1, 1 }, { 0, -1, 1 },
    { 1, 1, math.sqrt(2) }, { 1, -1, math.sqrt(2) }, { -1, 1, math.sqrt(2) }, { -1, -1, math.sqrt(2) } }

-- The cell of a world point at a scale, and a cell's middle.
local function cellAt(x, y, scale)
    local gx, gy = ns.CellOf(x, y)
    return math.floor(gx / scale), math.floor(gy / scale)
end
local function centerAt(gx, gy, scale)
    return ORIGIN - (gy + 0.5) * CHUNK * scale, ORIGIN - (gx + 0.5) * CHUNK * scale
end

-- Floods the grid of that scale (1, the default, or "coarse") from a point, up to `reach` yards (as the cells cost
-- them): { c, scale, cost = { [cell] = yards }, prev = { [cell] = cell } }; nil without terrain data for the continent.
function ns.TerrainFlood(p, reach, coarse, corridor)
    if not (p and ns.TerrainKnown(p.c)) then return nil end
    local c, scale = p.c, coarse and COARSE or 1
    local size = CHUNK * scale
    local sx, sy = cellAt(p.x, p.y, scale)
    local free = scale == 1 and FREE_RADIUS or 1
    local start = key(sx, sy)
    local cost, prev, done = { [start] = 0 }, {}, {}
    local heap = {}
    push(heap, start, 0)
    while #heap > 0 do
        local top = pop(heap)
        local k, d = top[1], top[2]
        if not done[k] then
            done[k] = true
            local gx, gy = unkey(k)
            for _, st in ipairs(STEPS) do
                local nx, ny = gx + st[1], gy + st[2]
                local nk = key(nx, ny)
                if not done[nk] and (not corridor or corridor[nk]) then
                    local near = math.abs(nx - sx) <= free and math.abs(ny - sy) <= free
                    local unit = cellCost(c, nx, ny, near, scale)
                    -- no cutting a corner between two cells that can't be crossed (a thin diagonal cliff)
                    if unit and st[1] ~= 0 and st[2] ~= 0 and not near
                        and not (cellCost(c, nx, gy, false, scale) or cellCost(c, gx, ny, false, scale)) then
                        unit = nil
                    end
                    if unit then
                        local nd = d + st[3] * size * unit
                        if nd <= reach and (not cost[nk] or nd < cost[nk]) then
                            cost[nk], prev[nk] = nd, k
                            push(heap, nk, nd)
                        end
                    end
                end
            end
        end
    end
    return { c = c, scale = scale, cost = cost, prev = prev, x = p.x, y = p.y }
end

-- The reached cell nearest in cost to a point (the cells right round it counting as it), and what it costs.
local function landing(flood, p)
    if not (flood and p and p.c == flood.c) then return nil end
    local scale = flood.scale
    local gx, gy = cellAt(p.x, p.y, scale)
    local r = scale == 1 and FREE_RADIUS or 1
    local bestK, best
    for dy = -r, r do
        for dx = -r, r do
            local kk = key(gx + dx, gy + dy)
            local d = flood.cost[kk]
            if d then
                d = d + math.sqrt(dx * dx + dy * dy) * CHUNK * scale
                if not best or d < best then bestK, best = kk, d end
            end
        end
    end
    return bestK, best
end

-- What reaching a point costs from a flood (yards); nil when not reached.
function ns.FloodCost(flood, p)
    local _, cost = landing(flood, p)
    return cost
end

-- The way from the flood's start to a point: the cells' middles between them, the straight runs left out (a point
-- is kept only where the way turns). nil when not reached.
function ns.FloodPath(flood, p)
    local k = landing(flood, p)
    if not k then return nil end
    local cells = {}
    while k do
        table.insert(cells, 1, k)
        k = flood.prev[k]
    end
    local out = {}
    local lastDx, lastDy
    for i = 2, #cells - 1 do
        local ax, ay = unkey(cells[i - 1])
        local bx, by = unkey(cells[i])
        local dx, dy = bx - ax, by - ay
        if lastDx and (dx ~= lastDx or dy ~= lastDy) then
            local x, y = centerAt(ax, ay, flood.scale)
            out[#out + 1] = ns.Point(flood.c, x, y)
        end
        lastDx, lastDy = dx, dy
    end
    return out
end

-- Refines a coarse way (points from a to b) on the fine grid: a flood from a kept within CORRIDOR chunks of the coarse
-- way, so it is quick, and follows the valleys the coarse cells blur. The fine way to b, or nil when the corridor has
-- none (then the coarse one stands).
local CORRIDOR = 6
function ns.TerrainRefine(a, b, path)
    if not (a and b and a.c == b.c and ns.TerrainKnown(a.c)) then return nil end
    local corridor = {}
    local points = { a }
    for _, p in ipairs(path or {}) do points[#points + 1] = p end
    points[#points + 1] = b
    for i = 2, #points do
        local x1, y1 = ns.CellOf(points[i - 1].x, points[i - 1].y)
        local x2, y2 = ns.CellOf(points[i].x, points[i].y)
        local n = math.max(math.abs(x2 - x1), math.abs(y2 - y1), 1)
        for s = 0, n do
            local cx, cy = math.floor(x1 + (x2 - x1) * s / n + 0.5), math.floor(y1 + (y2 - y1) * s / n + 0.5)
            for dy = -CORRIDOR, CORRIDOR do
                for dx = -CORRIDOR, CORRIDOR do corridor[key(cx + dx, cy + dy)] = true end
            end
        end
    end
    local flood = ns.TerrainFlood(a, math.huge, false, corridor)
    return ns.FloodPath(flood, b)
end
