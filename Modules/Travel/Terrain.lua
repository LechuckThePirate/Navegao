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

function ns.IsRoadCell(c, gx, gy)
    return bit(ns.ROAD_GRID and ns.ROAD_GRID[c], gx, gy)
end

local function followRoads()
    return ns.Option("followRoads", false)
end

local function avoidMountains()
    return ns.Option("avoidMountains", true)
end

-- What a yard of the cell costs (nil: not crossable).
local function cellCost(c, gx, gy, free)
    if not free then
        if avoidMountains() and ns.IsSteepCell(c, gx, gy) then return nil end
        local x, y = ns.CellCenter(gx, gy)
        if not ns.IsLand(c, x, y) then return nil end
    end
    if followRoads() and not ns.IsRoadCell(c, gx, gy) then return OFFROAD end
    return 1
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

-- Floods the grid from a point, up to `reach` yards (as the cells cost them): { c, cost = { [cell] = yards },
-- prev = { [cell] = cell }, from = cell }; nil without terrain data for the continent.
function ns.TerrainFlood(p, reach)
    if not (p and ns.TerrainKnown(p.c)) then return nil end
    local c = p.c
    local sx, sy = ns.CellOf(p.x, p.y)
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
            for _, s in ipairs(STEPS) do
                local nx, ny = gx + s[1], gy + s[2]
                local nk = key(nx, ny)
                if not done[nk] then
                    local free = math.abs(nx - sx) <= FREE_RADIUS and math.abs(ny - sy) <= FREE_RADIUS
                    local unit = cellCost(c, nx, ny, free)
                    if unit then
                        local nd = d + s[3] * CHUNK * unit
                        if nd <= reach and (not cost[nk] or nd < cost[nk]) then
                            cost[nk], prev[nk] = nd, k
                            push(heap, nk, nd)
                        end
                    end
                end
            end
        end
    end
    return { c = c, cost = cost, prev = prev, from = start, x = p.x, y = p.y }
end

-- What reaching a point costs from a flood (yards), the cells right round it counting as it; nil when not reached.
function ns.FloodCost(flood, p)
    if not (flood and p and p.c == flood.c) then return nil end
    local gx, gy = ns.CellOf(p.x, p.y)
    local best
    for dy = -FREE_RADIUS, FREE_RADIUS do
        for dx = -FREE_RADIUS, FREE_RADIUS do
            local d = flood.cost[key(gx + dx, gy + dy)]
            if d then
                d = d + math.sqrt(dx * dx + dy * dy) * CHUNK
                if not best or d < best then best = d end
            end
        end
    end
    return best
end

-- The way from the flood's start to a point: the cells' middles between them, the straight runs left out (a point
-- is kept only where the way turns). nil when not reached.
function ns.FloodPath(flood, p)
    if not ns.FloodCost(flood, p) then return nil end
    local gx, gy = ns.CellOf(p.x, p.y)
    local k, best = nil, nil
    for dy = -FREE_RADIUS, FREE_RADIUS do
        for dx = -FREE_RADIUS, FREE_RADIUS do
            local kk = key(gx + dx, gy + dy)
            local d = flood.cost[kk]
            if d and (not best or d + math.sqrt(dx * dx + dy * dy) * CHUNK < best) then
                k, best = kk, d + math.sqrt(dx * dx + dy * dy) * CHUNK
            end
        end
    end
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
            local x, y = ns.CellCenter(ax, ay)
            out[#out + 1] = ns.Point(flood.c, x, y)
        end
        lastDx, lastDy = dx, dy
    end
    return out
end
