local _, ns = ...

-- The fastest way from one point to another, as a list of legs:
--   { kind = "walk", to = point, path }                  on foot or mounted, through path's points if any
--   { kind = "fly", from = nodeID, toNode = nodeID, to = point, hops }   a flight, from the master the walk before ended at
--   { kind = "boat" | "zeppelin", to = point, transport }  a boat or zeppelin, from the dock the walk before ended at
--   { kind = "hearth", to = point }                       the hearthstone
-- each with its `seconds`. A graph of the start, the goal, the flight masters the character knows and its home;
-- walking joins any two on the same continent when the straight line between them doesn't cross the open sea
-- (roads and mountains come later), flights join known
-- masters, boats and zeppelins join their docks, and the hearthstone goes home from the start. Dijkstra over it (a few dozen nodes).

ns.ARRIVE_YARDS = 15 -- closer than this to a leg's end, it is done
local HOME_YARDS = 200 -- closer than this to home, the hearthstone takes nowhere

-- A boat or zeppelin leg.
function ns.IsRide(leg)
    return leg ~= nil and (leg.kind == "boat" or leg.kind == "zeppelin")
end

-- Yards a second: running, or mounted from the level a mount can be ridden. The option "speed" sets it.
function ns.TravelSpeed()
    local forced = ns.Option("speed", nil)
    if forced then return forced end
    return (UnitLevel("player") or 1) >= 40 and 11.2 or 7
end

-- Whether a walk between two points stays on land, kept for the places that don't move (masters, docks, home): the
-- start and the goal are looked at each time.
local walkCache = {}
local function walkable(a, b, fixed)
    if not fixed then return ns.WalkableLine(a, b) end
    local key = ("%d:%d:%d>%d:%d"):format(a.c, math.floor(a.x), math.floor(a.y), math.floor(b.x), math.floor(b.y))
    local known = walkCache[key]
    if known == nil then
        known = ns.WalkableLine(a, b)
        walkCache[key] = known
    end
    return known
end

-- On foot, the walks from the start and into the goal go over the ground (Terrain.lua): round mountains and the sea
-- (and along roads, with "Follow roads"), carrying their way (leg.path). The fine grid is flooded FLOOD_REACH yards
-- round each end, the coarse one FAR_REACH (a whole continent) for what lies farther. Between the places in between
-- (masters, docks, home) a walk is a straight line, DETOUR times as long when the ground says it crosses something it
-- can't. With no way at all over the ground (a cliff with a lift, say), the plan is made again over straight lines.
local FLOOD_REACH = 2500
local FAR_REACH, FAR_MIN = 40000, 8000
local DETOUR = 1.4
-- Zephras Isle floats: between its docks the straight line goes over the void, and the way round is much longer.
local DETOURS = { [2991] = 3 }

-- Whether the straight line between two points crosses ground the terrain says can't be crossed (sampled every half
-- a chunk; the ends' own surroundings don't count).
local function blockedLine(a, b)
    if not (ns.TerrainKnown(a.c) and ns.Option("avoidMountains", true)) then return false end
    local d = ns.Distance(a, b)
    if not d then return false end
    local step = ns.TERRAIN_CHUNK / 2
    local n = math.floor(d / step)
    for i = 3, n - 3 do
        local t = i / n
        local gx, gy = ns.CellOf(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t)
        if ns.IsSteepCell(a.c, gx, gy) then return true end
    end
    return false
end

local plan
-- opts: hearth = false to leave the hearthstone out (it was used earlier in the route).
-- Returns legs, total seconds; nil when there is no way (different continents, no flight or hearth that bridges).
function ns.Plan(from, to, opts)
    opts = opts or {}
    if not (from and to) then return nil end
    local legs, seconds = plan(from, to, opts, true)
    if not legs then legs, seconds = plan(from, to, opts, false) end
    return legs, seconds
end

function plan(from, to, opts, useGround)
    local speed = ns.TravelSpeed()
    local fromFlood = useGround and ns.TerrainFlood(from, FLOOD_REACH) or nil
    local toFlood = useGround and ns.TerrainFlood(to, FLOOD_REACH) or nil
    -- beyond them, the coarse grid (only when the fine one is flooded): twice as far as the goal lies, at least
    -- FAR_MIN; what lies beyond that is walked in a straight line
    local direct = ns.Distance(from, to)
    local farReach = math.min(FAR_REACH, math.max(FAR_MIN, (direct or FAR_REACH) * 2))
    local fromFar = fromFlood and ns.TerrainFlood(from, farReach, true) or nil
    local toFar = toFlood and ns.TerrainFlood(to, farReach, true) or nil

    local points = { from, to }
    local masters = {} -- index in points -> taxi node
    for _, n in ipairs(ns.TaxiKnownNodes()) do
        points[#points + 1] = ns.Point(n.c, n.x, n.y, ns.TaxiName(n.id))
        masters[#points] = n
    end
    local docks = {} -- index in points -> transport dock
    for _, d in ipairs(ns.TransportDocks()) do
        points[#points + 1] = ns.Point(d.c, d.x, d.y, ns.ZoneName(ns.Point(d.c, d.x, d.y)))
        docks[#points] = d
    end
    local home
    if opts.hearth ~= false and ns.HearthReady() then
        local h = ns.HearthPoint()
        if h then
            points[#points + 1] = h
            home = #points
        end
    end

    -- edges out of a node: { to, seconds, leg }
    local function edges(u)
        local list = {}
        local pu = points[u]
        for v = 2, #points do
            if v ~= u then
                local pv = points[v]
                local d = ns.Distance(pu, pv)
                if d and walkable(pu, pv, u > 2 and v > 2) then
                    -- over the ground near the start or the goal; a straight line elsewhere
                    local ground, flood
                    if u == 1 and fromFlood and pv.c == fromFlood.c then
                        ground, flood = ns.FloodCost(fromFlood, pv), fromFlood
                        if not ground and fromFar then ground, flood = ns.FloodCost(fromFar, pv), fromFar end
                    elseif v == 2 and toFlood and pu.c == toFlood.c then
                        ground, flood = ns.FloodCost(toFlood, pu), toFlood
                        if not ground and toFar then ground, flood = ns.FloodCost(toFar, pu), toFar end
                    end
                    if ground then
                        list[#list + 1] = { v, ground / speed, { kind = "walk", flood = flood, back = v == 2 and u ~= 1 } }
                    elseif d > farReach or not ((u == 1 and fromFlood) or (v == 2 and toFlood)) then
                        local yards = (useGround and blockedLine(pu, pv)) and d * (DETOURS[pu.c] or DETOUR) or d
                        list[#list + 1] = { v, yards / speed, { kind = "walk" } }
                    end
                end
            end
        end
        local mu = masters[u]
        if mu then
            for v, mv in pairs(masters) do
                local trip = v ~= u and ns.TaxiTrip(mu.id, mv.id)
                if trip then
                    list[#list + 1] = { v, ns.BOARD_TIME + trip.seconds,
                        { kind = "fly", from = mu.id, toNode = mv.id, hops = trip.hops } }
                end
            end
        end
        local du = docks[u]
        if du then
            for v, dv in pairs(docks) do
                local seconds = ns.TransportTrip(du, dv)
                if seconds then
                    list[#list + 1] = { v, seconds, { kind = du.transport.kind, transport = du.transport.id,
                        hostile = ns.TransportHostile(du.transport) or nil } }
                end
            end
        end
        -- (not from home itself: just come back by it, a plan made there sent the player home again)
        if u == 1 and home and (ns.Distance(points[1], points[home]) or math.huge) >= HOME_YARDS then
            list[#list + 1] = { home, ns.HEARTH_TIME, { kind = "hearth" } }
        end
        return list
    end

    local best, prev, done = { [1] = 0 }, {}, {}
    while true do
        local u, du
        for i, d in pairs(best) do
            if not done[i] and (not du or d < du) then u, du = i, d end
        end
        if not u or u == 2 then break end
        done[u] = true
        ns.Work_Yield()
        for _, e in ipairs(edges(u)) do
            local v, dv = e[1], du + e[2]
            if not best[v] or dv < best[v] then best[v], prev[v] = dv, { u, e[2], e[3] } end
        end
    end
    if not best[2] then return nil end

    local legs, at = {}, 2
    while at ~= 1 do
        local p = prev[at]
        local leg = {}
        for k, v in pairs(p[3]) do leg[k] = v end
        leg.to = points[at]
        leg.seconds = p[2]
        -- the way over the ground: from the start's flood, or into the goal's (walked backwards)
        if leg.flood and not leg.back then
            leg.path = ns.FloodPath(leg.flood, points[at])
        elseif leg.flood then
            local back = ns.FloodPath(leg.flood, points[p[1]]) or {}
            local path = {}
            for i = #back, 1, -1 do path[#path + 1] = back[i] end
            leg.path = path
        end
        -- a way found on the coarse grid is refined on the fine one, in a corridor round it
        if leg.path and leg.flood and leg.flood.scale > 1 then
            leg.path = ns.TerrainRefine(points[p[1]], points[at], leg.path) or leg.path
        end
        leg.flood, leg.back = nil, nil
        table.insert(legs, 1, leg)
        at = p[1]
    end
    -- two walks in a row are one (through a master or a dock passed by, often where the player already stands: a
    -- walk there of 0 yards was the first leg, never done, after every replan)
    for i = #legs - 1, 1, -1 do
        local a, b = legs[i], legs[i + 1]
        if a.kind == "walk" and b.kind == "walk" then
            local path = {}
            for _, p in ipairs(a.path or {}) do path[#path + 1] = p end
            path[#path + 1] = a.to
            for _, p in ipairs(b.path or {}) do path[#path + 1] = p end
            b.path, b.seconds = path, a.seconds + b.seconds
            table.remove(legs, i)
        end
    end
    -- a walk that ends at a flight master or a dock says so; a ride says where it leaves from
    for i, leg in ipairs(legs) do
        local nextLeg = legs[i + 1]
        if leg.kind == "walk" and nextLeg and nextLeg.kind == "fly" then leg.master = nextLeg.from end
        if leg.kind == "walk" and nextLeg and ns.IsRide(nextLeg) then leg.dock = nextLeg end
        if ns.IsRide(leg) then leg.from = i > 1 and legs[i - 1].to or from end
    end
    return legs, best[2]
end
