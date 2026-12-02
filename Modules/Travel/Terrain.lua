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
local OFFROAD = 1.5     -- off the roads, a yard counts this much (with "Follow roads")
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

-- The ways out of a rough chunk (ns.EXITS, from its 8 x 8 cells' slopes: a narrow ramp between cliffs is a way, a
-- cliff band is none): bits in the order of the flood's STEPS; nil for a chunk with no entry (open every way, or, when
-- steep, not crossable at all). Each row is decoded the first time it is looked at.
local exitRows = setmetatable({}, { __mode = "k" })
function ns.ChunkExits(c, gx, gy)
    local grid = ns.EXITS and ns.EXITS[c]
    if not grid then return nil end
    local row = gy - grid[2] * 16
    if row < 0 or row >= grid[4] then return nil end
    local rows = exitRows[grid]
    if not rows then
        rows = {}
        exitRows[grid] = rows
    end
    local r = rows[row]
    if not r then
        r = {}
        local s = grid[5][row + 1] or ""
        for i = 1, #s - 3, 4 do
            r[B64V[s:byte(i)] + B64V[s:byte(i + 1)] * 64] = B64V[s:byte(i + 2)] + B64V[s:byte(i + 3)] * 64
        end
        rows[row] = r
    end
    return r[gx - grid[1] * 16]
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

-- What a yard of a chunk costs (nil: not crossable), with "Follow roads" (roads) and "Avoid mountains" (mountains).
local function chunkCost(c, gx, gy, free, roads, mountains)
    if not free then
        if mountains then
            local ways = ns.ChunkExits(c, gx, gy)
            if ways == 0 or (ways == nil and ns.IsSteepCell(c, gx, gy)) then return nil end
        end
        local x, y = ns.CellCenter(gx, gy)
        if not ns.IsLand(c, x, y) then return nil end
    end
    local unit = 1
    if roads and not ns.IsRoadCell(c, gx, gy) then unit = OFFROAD end
    if not free and mountains and ns.IsRoughCell(c, gx, gy) then unit = unit * ROUGH end
    return unit
end

-- How many ways out a chunk has (8: no entry).
local function waysCount(ways)
    if ways == nil then return 8 end
    local n = 0
    while ways > 0 do
        n = n + ways % 2
        ways = math.floor(ways / 2)
    end
    return n
end

local coarseCache, coarseKey = {}, nil
local function coarseCost(c, cx, cy, roads, mountains)
    local settings = tostring(roads) .. tostring(mountains) .. tostring(ns.STEEP) .. tostring(ns.ROUGH)
        .. tostring(ns.EXITS) .. tostring(ns.ROAD_GRID)
    if settings ~= coarseKey then coarseCache, coarseKey = {}, settings end
    local k = c * 2 ^ 32 + cy * 65536 + cx
    local v = coarseCache[k]
    if v == nil then
        local blocked, road = 0, false
        for dy = 0, COARSE - 1 do
            for dx = 0, COARSE - 1 do
                local gx, gy = cx * COARSE + dx, cy * COARSE + dy
                local unit = chunkCost(c, gx, gy, false, roads, mountains)
                -- a steep chunk with a way through it (two ways out at least) only slows; else it blocks
                if unit and mountains and ns.IsSteepCell(c, gx, gy) and waysCount(ns.ChunkExits(c, gx, gy)) < 2 then
                    unit = nil
                end
                if not unit then blocked = blocked + 1 elseif unit >= ROUGH then blocked = blocked + 0.5 end
                road = road or ns.IsRoadCell(c, gx, gy)
            end
        end
        if blocked >= COARSE_BLOCKED then
            v = false
        else
            v = ((roads and not road) and OFFROAD or 1) * (1 + MOUNTAIN * blocked / (COARSE * COARSE))
        end
        coarseCache[k] = v
    end
    return v or nil
end

-- What a yard of a cell of that scale costs (nil: not crossable).
local function cellCost(c, gx, gy, free, scale, roads, mountains)
    if scale == 1 then return chunkCost(c, gx, gy, free, roads, mountains) end
    if free then return (roads and OFFROAD) or 1 end
    return coarseCost(c, gx, gy, roads, mountains)
end

------------------------------------------------------------------------------------------------- the flood

-- A binary heap of keys and their costs (two arrays, and how many: no table an entry), cheapest first.
local function push(h, key, cost)
    local keys, costs = h.keys, h.costs
    local n = h.n + 1
    h.n = n
    while n > 1 do
        local p = math.floor(n / 2)
        if costs[p] <= cost then break end
        keys[n], costs[n] = keys[p], costs[p]
        n = p
    end
    keys[n], costs[n] = key, cost
end

local function pop(h)
    local keys, costs = h.keys, h.costs
    local topKey, topCost = keys[1], costs[1]
    local count = h.n
    local lastKey, lastCost = keys[count], costs[count]
    keys[count], costs[count] = nil, nil
    count = count - 1
    h.n = count
    if count > 0 then
        local n = 1
        while true do
            local l = 2 * n
            if l > count then break end
            if l < count and costs[l + 1] < costs[l] then l = l + 1 end
            if costs[l] >= lastCost then break end
            keys[n], costs[n] = keys[l], costs[l]
            n = l
        end
        keys[n], costs[n] = lastKey, lastCost
    end
    return topKey, topCost
end

local function key(gx, gy) return gy * 65536 + gx end
local function unkey(k) return k % 65536, math.floor(k / 65536) end

local STEPS = { { 1, 0, 1 }, { -1, 0, 1 }, { 0, 1, 1 }, { 0, -1, 1 },
    { 1, 1, math.sqrt(2) }, { 1, -1, math.sqrt(2) }, { -1, 1, math.sqrt(2) }, { -1, -1, math.sqrt(2) } }
local BACK = { 2, 1, 4, 3, 8, 7, 6, 5 } -- the step the other way
local BIT = { 1, 2, 4, 8, 16, 32, 64, 128 }
-- the step of (dx, dy), straight
local function straight(dx, dy)
    if dy == 0 then return dx > 0 and 1 or 2 end
    return dy > 0 and 3 or 4
end

-- The cell of a world point at a scale, and a cell's middle.
local function cellAt(x, y, scale)
    local gx, gy = ns.CellOf(x, y)
    return math.floor(gx / scale), math.floor(gy / scale)
end
local function centerAt(gx, gy, scale)
    return ORIGIN - (gy + 0.5) * CHUNK * scale, ORIGIN - (gx + 0.5) * CHUNK * scale
end

-- The last floods made (FLOOD_CACHE of them), by where from, how far and with which options and data: a replan every
-- few seconds floods again round the same stops (the goal's end does not move).
local FLOOD_CACHE = 8
local floods = {}

local function floodKey(c, sx, sy, reach, scale, roads, mountains)
    return table.concat({ c, sx, sy, reach, scale, tostring(roads), tostring(mountains),
        tostring(ns.STEEP and ns.STEEP[c]), tostring(ns.ROUGH and ns.ROUGH[c]), tostring(ns.ROAD_GRID and ns.ROAD_GRID[c]),
        tostring(ns.EXITS and ns.EXITS[c]),
        tostring(ns.MINIMAP_TILES and ns.MINIMAP_TILES[c]) }, ":")
end

-- Floods the grid of that scale (1, the default, or "coarse") from a point, up to `reach` yards (as the cells cost
-- them): { c, scale, cost = { [cell] = yards }, prev = { [cell] = cell } }; nil without terrain data for the continent.
-- Gives way now and then (ns.Work_Yield) when run in slices.
function ns.TerrainFlood(p, reach, coarse, corridor)
    if not (p and ns.TerrainKnown(p.c)) then return nil end
    local c, scale = p.c, coarse and COARSE or 1
    local roads, mountains = followRoads(), avoidMountains()
    local size = CHUNK * scale
    local sx, sy = cellAt(p.x, p.y, scale)
    local cacheKey = not corridor and floodKey(c, sx, sy, reach, scale, roads, mountains)
    if cacheKey then
        for i, f in ipairs(floods) do
            if f.key == cacheKey then
                table.remove(floods, i)
                table.insert(floods, 1, f)
                return { c = c, scale = scale, cost = f.cost, prev = f.prev, x = p.x, y = p.y }
            end
        end
    end
    local free = scale == 1 and FREE_RADIUS or 1
    -- what a yard of a cell costs away from the ends (false: not crossable), worked out once a cell
    local units = {}
    local function unitAt(gx, gy, k)
        local v = units[k]
        if v == nil then
            v = cellCost(c, gx, gy, false, scale, roads, mountains) or false
            units[k] = v
        end
        return v
    end
    -- a chunk's ways out (ns.ChunkExits; false: open every way), worked out once a chunk; only the fine grid has them
    local useWays = mountains and scale == 1 and ns.EXITS ~= nil and ns.EXITS[c] ~= nil
    local waysMemo = {}
    local function waysAt(gx, gy, k)
        local v = waysMemo[k]
        if v == nil then
            v = ns.ChunkExits(c, gx, gy) or false
            waysMemo[k] = v
        end
        return v
    end
    -- whether the ground lets one step from a cell to the next (step i): out of the one, into the other
    local function passes(gx, gy, i)
        if not useWays then return true end
        local st = STEPS[i]
        local nx, ny = gx + st[1], gy + st[2]
        local a, b = waysAt(gx, gy, key(gx, gy)), waysAt(nx, ny, key(nx, ny))
        return (not a or math.floor(a / BIT[i]) % 2 == 1) and (not b or math.floor(b / BIT[BACK[i]]) % 2 == 1)
    end
    local start = key(sx, sy)
    local cost, prev, done = { [start] = 0 }, {}, {}
    local heap = { keys = {}, costs = {}, n = 0 }
    push(heap, start, 0)
    local popped = 0
    while heap.n > 0 do
        local k, d = pop(heap)
        popped = popped + 1
        if popped % 256 == 0 then ns.Work_Yield() end
        if not done[k] then
            done[k] = true
            local gx, gy = unkey(k)
            for i = 1, 8 do
                local st = STEPS[i]
                local nx, ny = gx + st[1], gy + st[2]
                local nk = key(nx, ny)
                if not done[nk] and (not corridor or corridor[nk]) then
                    local near = math.abs(nx - sx) <= free and math.abs(ny - sy) <= free
                    local unit
                    if near then
                        unit = cellCost(c, nx, ny, true, scale, roads, mountains)
                    else
                        unit = unitAt(nx, ny, nk)
                        if unit and not passes(gx, gy, i) then unit = false end
                        -- no cutting a corner: a diagonal step needs a way round it by one of the two cells beside
                        -- (a thin diagonal cliff has none)
                        if unit and i > 4 then
                            local ix, iy = straight(st[1], 0), straight(0, st[2])
                            if not ((unitAt(nx, gy, key(nx, gy)) and passes(gx, gy, ix) and passes(nx, gy, iy))
                                or (unitAt(gx, ny, key(gx, ny)) and passes(gx, gy, iy) and passes(gx, ny, ix))) then
                                unit = false
                            end
                        end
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
    if cacheKey then
        table.insert(floods, 1, { key = cacheKey, cost = cost, prev = prev })
        floods[FLOOD_CACHE + 1] = nil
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

-- Whether one can walk straight from the middle of cell a to that of cell b (fine grid) for no more than `budget`
-- yards as the cells cost them: every cell the line passes over crossable (a 4-connected run of them: no corner
-- cut), every step between two of them one the ways out let (ns.EXITS). Cells within FREE_RADIUS of (fx, fy) are free.
local function straightWalk(c, ax, ay, bx, by, budget, fx, fy, roads, mountains)
    local useWays = mountains and ns.EXITS ~= nil and ns.EXITS[c] ~= nil
    local function unitOf(gx, gy)
        local free = math.abs(gx - fx) <= FREE_RADIUS and math.abs(gy - fy) <= FREE_RADIUS
        return chunkCost(c, gx, gy, free, roads, mountains)
    end
    local function stepOK(px, py, qx, qy)
        if not useWays then return true end
        local i = straight(qx - px, qy - py)
        local a, b = ns.ChunkExits(c, px, py), ns.ChunkExits(c, qx, qy)
        return (not a or math.floor(a / BIT[i]) % 2 == 1) and (not b or math.floor(b / BIT[BACK[i]]) % 2 == 1)
    end
    local dx, dy = bx - ax, by - ay
    local n = (math.abs(dx) + math.abs(dy)) * 2
    local sum, count = 0, 0
    local px, py = ax, ay
    for s = 1, n do
        local qx = math.floor(ax + 0.5 + dx * s / n)
        local qy = math.floor(ay + 0.5 + dy * s / n)
        if qx ~= px or qy ~= py then
            if qx ~= px and qy ~= py then -- a diagonal: through one of the two cells beside it
                local ux, uy = unitOf(qx, py), unitOf(px, qy)
                if ux and stepOK(px, py, qx, py) and stepOK(qx, py, qx, qy) then
                    sum, count = sum + ux, count + 1
                elseif uy and stepOK(px, py, px, qy) and stepOK(px, qy, qx, qy) then
                    sum, count = sum + uy, count + 1
                else
                    return false
                end
            elseif not stepOK(px, py, qx, qy) then
                return false
            end
            local u = unitOf(qx, qy)
            if not u then return false end
            sum, count = sum + u, count + 1
            px, py = qx, qy
        end
    end
    local yards = math.sqrt(dx * dx + dy * dy) * CHUNK
    return yards * (count > 0 and sum / count or 1) <= budget + 1
end

-- The way from the flood's start to a point: the cells' middles between them where the way turns. On the fine grid
-- the way is pulled straight wherever a straight line costs no more (see straightWalk): the flood steps in 8
-- directions only, so a road or a valley at another angle would otherwise come out as a zigzag of chunks. nil when
-- not reached.
function ns.FloodPath(flood, p)
    local k = landing(flood, p)
    if not k then return nil end
    local cells = {}
    while k do
        table.insert(cells, 1, k)
        k = flood.prev[k]
    end
    if flood.scale == 1 then
        local roads, mountains = followRoads(), avoidMountains()
        local fx, fy = cellAt(flood.x, flood.y, 1)
        local out, i = {}, 1
        while i < #cells do
            local ax, ay = unkey(cells[i])
            local best = i + 1
            for j = i + 2, #cells do
                local bx, by = unkey(cells[j])
                local budget = flood.cost[cells[j]] - flood.cost[cells[i]]
                if straightWalk(flood.c, ax, ay, bx, by, budget, fx, fy, roads, mountains) then
                    best = j
                elseif j - best > 6 then
                    break -- (long past the last straight run: no use looking farther)
                end
            end
            i = best
            if i < #cells then
                local gx, gy = unkey(cells[i])
                local x, y = centerAt(gx, gy, 1)
                out[#out + 1] = ns.Point(flood.c, x, y)
            end
        end
        return out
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
