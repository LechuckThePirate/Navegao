local _, ns = ...

-- Flight masters. Where they are and which leg joins which comes from the client's own tables (Data/<Flavor>/Taxi.lua);
-- which ones the character knows is learnt from the game each time it opens a flight master's map (only there does
-- the game tell); how long a trip takes is worked out from the legs' length until it has been flown once, and from
-- then on it is what it took (measured here, kept for the account).

local FLIGHT_SPEED = 30 -- yards a second along the flight's path, until a trip has been measured
local HOP_TIME = 3      -- each stop on the way of a trip with several legs
ns.BOARD_TIME = 10      -- talking to the flight master and picking the destination

-- the uiMap of each continent (C_TaxiMap wants a map, the tables say a continent). Zephras Isle is a continent of its
-- own (2991) whose only map is a zone's.
local CONTINENT_MAPS = { [0] = 1415, [1] = 1414, [2991] = 2521 }
ns.CONTINENT_MAPS = CONTINENT_MAPS

local nodes, legs -- built from the data on first use: [id] = node; [from] = { { to, seconds } }
local function build()
    if nodes then return end
    nodes, legs = {}, {}
    for id, n in pairs(ns.TAXI_NODES or {}) do
        nodes[id] = { id = id, c = n[1], x = n[2], y = n[3], horde = n[4], alliance = n[5], englishName = n[6] }
    end
    for _, p in ipairs(ns.TAXI_PATHS or {}) do
        local from, to, len, delay = p[1], p[2], p[4], p[5] or 0
        if nodes[from] and nodes[to] then
            legs[from] = legs[from] or {}
            table.insert(legs[from], { to = to, seconds = len / FLIGHT_SPEED + delay })
        end
    end
end

function ns.TaxiNode(id)
    build()
    return nodes[id]
end

-- Names in the client's language, as its flight maps give them; the data's English one until then.
local names = {}
function ns.TaxiName(id)
    if names[id] then return names[id] end
    local n = ns.TaxiNode(id)
    return n and n.englishName or ("#" .. tostring(id))
end

function ns.Taxi_LoadNames()
    if not (C_TaxiMap and C_TaxiMap.GetTaxiNodesForMap) then return end
    for _, map in pairs(CONTINENT_MAPS) do
        local ok, list = pcall(C_TaxiMap.GetTaxiNodesForMap, map)
        for _, info in ipairs(ok and list or {}) do
            if info.nodeID and info.name then names[info.nodeID] = info.name end
        end
    end
end

function ns.TaxiUsable(id)
    local n = ns.TaxiNode(id)
    if not n then return false end
    local faction = UnitFactionGroup("player")
    if faction == "Horde" then return n.horde end
    if faction == "Alliance" then return n.alliance end
    return false
end

function ns.TaxiKnown(id)
    return ns.char ~= nil and ns.char.taxiKnown[id] == true
end

-- Whether a flight map of that continent was read once (until then the character's flights there are unknown).
function ns.TaxiSeen(c)
    return ns.char ~= nil and ns.char.taxiSeen[c] == true
end

-- The capitals' flight masters (Stormwind, Ironforge, Rut'theran for Darnassus; Orgrimmar, Thunder Bluff,
-- Undercity): nearly every character knows its faction's. On a continent whose flight map the character has not
-- opened yet (so nothing is known there), the planner takes them as known rather than send the player on foot.
ns.TAXI_CAPITALS = { [2] = true, [6] = true, [27] = true, [23] = true, [22] = true, [11] = true }

-- Whether the character can fly from or to this master: its faction's, and known (or a capital, as above).
function ns.TaxiFlyable(id)
    if not ns.TaxiUsable(id) then return false end
    if ns.TaxiKnown(id) then return true end
    local n = ns.TaxiNode(id)
    return ns.TAXI_CAPITALS[id] == true and not ns.TaxiSeen(n.c)
end

-- Whether a master counts as known only for being a capital's (its continent's flight map not opened yet).
function ns.TaxiAssumed(id)
    return ns.TaxiFlyable(id) and not ns.TaxiKnown(id)
end

-- The flight masters the character can fly from or to, as a list of nodes.
function ns.TaxiKnownNodes()
    build()
    local list = {}
    for id, n in pairs(nodes) do
        if ns.TaxiFlyable(id) then list[#list + 1] = n end
    end
    table.sort(list, function(a, b) return a.id < b.id end)
    return list
end

------------------------------------------------------------------------------------------------- trips

local trips = {} -- [from] = { [to] = { seconds, hops } }, for the known set it was worked out with

function ns.Taxi_Changed()
    trips = {}
    if ns.Search_Forget then ns.Search_Forget() end -- (a master learnt is no longer "not known" there)
    if ns.Route_Replan then ns.Route_Replan() end
end

-- Every trip from `from` over known legs (Dijkstra; a few dozen masters per continent).
local function tripsFrom(from)
    if trips[from] then return trips[from] end
    build()
    local best, prev, done = { [from] = 0 }, {}, {}
    while true do
        local u, du
        for id, d in pairs(best) do
            if not done[id] and (not du or d < du) then u, du = id, d end
        end
        if not u then break end
        done[u] = true
        for _, leg in ipairs(legs[u] or {}) do
            local v = leg.to
            if ns.TaxiFlyable(v) then
                local dv = du + leg.seconds + (u ~= from and HOP_TIME or 0)
                if not best[v] or dv < best[v] then best[v], prev[v] = dv, u end
            end
        end
    end
    local out = {}
    for id, d in pairs(best) do
        if id ~= from then
            local hops, at = {}, id
            while at and at ~= from do
                table.insert(hops, 1, at)
                at = prev[at]
            end
            local measured = ns.db and ns.db.flightTimes[from .. "-" .. id]
            out[id] = { seconds = measured or d, hops = hops, measured = measured ~= nil }
        end
    end
    trips[from] = out
    return out
end

-- The trip from one known master to another: { seconds, hops = { node ids after `from` }, measured }; nil when the
-- character can't fly it (a master unknown, or no known legs join them).
function ns.TaxiTrip(from, to)
    if from == to or not (ns.TaxiFlyable(from) and ns.TaxiFlyable(to)) then
        return nil
    end
    return tripsFrom(from)[to]
end

------------------------------------------------------------------------------------------------- the way they fly

local lines = {}
-- The way a direct leg flies (the client's own, Data/<Flavor>/Taxi.lua, ns.TAXI_LINES): its points, or the straight
-- line between the two masters when the data has none.
local function legLine(from, to)
    local key = from .. "-" .. to
    if lines[key] then return lines[key] end
    local out = {}
    local a, b = ns.TaxiNode(from), ns.TaxiNode(to)
    local data = ns.TAXI_LINES and ns.TAXI_LINES[key]
    if data and a then
        for i = 1, #data - 1, 2 do out[#out + 1] = ns.Point(a.c, data[i], data[i + 1]) end
    elseif a and b then
        out = { ns.Point(a.c, a.x, a.y), ns.Point(b.c, b.x, b.y) }
    end
    lines[key] = out
    return out
end

-- The way a flight leg flies, all its legs one after the other: a list of points. With `here` (the player, in the air),
-- from there on: the player, then the points still ahead (after the one nearest them).
function ns.FlightLine(leg, here)
    local out, prev = {}, leg.from
    for _, hop in ipairs(leg.hops or {}) do
        for i, p in ipairs(legLine(prev, hop)) do
            if i > 1 or #out == 0 then out[#out + 1] = p end
        end
        prev = hop
    end
    if not here or #out == 0 then return out end
    local nearest, best = 1, nil
    for i, p in ipairs(out) do
        local d = ns.Distance(here, p)
        if d and (not best or d < best) then nearest, best = i, d end
    end
    local rest = { here }
    for i = nearest + 1, #out do rest[#rest + 1] = out[i] end
    if #rest == 1 then rest[2] = out[#out] end
    return rest
end

------------------------------------------------------------------------------------------------- learning

local slots, current = {}, nil -- the open flight map: [slot] = nodeID, and the master the player is at
local pending                  -- the trip just taken: { from, to, started, flying }

local function playerContinent()
    local p = ns.PlayerPoint()
    return p and p.c
end

-- TAXIMAP_OPENED: which masters of this continent the character knows, and the slots of this map.
function ns.Taxi_MapOpened()
    if not (C_TaxiMap and C_TaxiMap.GetAllTaxiNodes) then return end
    local c = playerContinent()
    local map = c and CONTINENT_MAPS[c]
    if not map then return end
    local ok, list = pcall(C_TaxiMap.GetAllTaxiNodes, map)
    if not ok or type(list) ~= "table" then return end
    slots, current = {}, nil
    local changed = not ns.char.taxiSeen[c]
    for _, info in ipairs(list) do
        local id = info.nodeID
        if id then
            if info.name then names[id] = info.name end
            if info.slotIndex then slots[info.slotIndex] = id end
            local known = info.state == 0 or info.state == 1 or nil -- Current, Reachable; 2 is Unreachable
            if info.state == 0 then current = id end
            if ns.char.taxiKnown[id] ~= known then
                ns.char.taxiKnown[id] = known
                changed = true
            end
        end
    end
    ns.char.taxiSeen[c] = true
    if changed then ns.Taxi_Changed() end
end

-- TakeTaxiNode(slot) (hooked): the trip starts, to be timed.
function ns.Taxi_Took(slot)
    local to = slots[slot]
    if current and to then pending = { from = current, to = to, started = GetTime() } end
end

-- The flight under way, as it was taken at the master (TakeTaxiNode): { from, to, started }; nil on the ground, or in
-- the air without it known (taken before a /reload, or through another addon).
function ns.Taxi_Taken()
    if not pending then return nil end
    if pending.flying or UnitOnTaxi("player") then return pending end
    return nil
end

-- Called often (Route.lua's ticker): when the flight that was taken ends, how long it took is kept.
function ns.Taxi_Tick()
    if not pending then return end
    local flying = UnitOnTaxi("player")
    if flying then
        pending.flying = true
    elseif pending.flying then
        local seconds = GetTime() - pending.started
        if seconds > 5 then
            ns.db.flightTimes[pending.from .. "-" .. pending.to] = math.floor(seconds + 0.5)
            trips[pending.from] = nil
        end
        pending = nil
    elseif GetTime() - pending.started > 30 then
        pending = nil -- never took off (the map was closed)
    end
end
