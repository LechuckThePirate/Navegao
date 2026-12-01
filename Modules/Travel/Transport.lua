local _, ns = ...

-- Boats and zeppelins (Data/<Flavor>/Taxi.lua, ns.TRANSPORTS): each calls at its docks in turn, round a loop, stopping
-- a while at each. A trip from one dock to another is the wait (half the loop, on average: when the player gets there
-- is anyone's guess) plus the ride along the path and the stops on the way, plus a loading screen when it changes
-- continent. Speeds are the client's usual for transports; good enough to choose, not to the second.

local SPEED = 30        -- yards a second along the path
local LOAD_TIME = 15    -- the loading screen when the ride changes continent
local SAME_DOCK = 50    -- docks closer than this are one (a path calling twice at the same pier)
-- The other faction's boats and zeppelins can be boarded too, past its guards: counted this much slower, so they are
-- taken only when nothing else gets there (a Horde player bound for Teldrassil), and the route says so.
-- A rogue, in stealth, just walks aboard.
local HOSTILE_PENALTY, ROGUE_PENALTY = 600, 120

local transports -- built from the data on first use
local function build()
    if transports then return transports end
    transports = {}
    for _, t in ipairs(ns.TRANSPORTS or {}) do
        local docks, loop = {}, 0
        for i, d in ipairs(t[5]) do
            docks[i] = { c = d[1], x = d[2], y = d[3], next = d[4], stop = d[5] or 0 }
            loop = loop + d[4] / SPEED + (d[5] or 0)
        end
        transports[#transports + 1] = { id = t[1], kind = t[2], horde = t[3], alliance = t[4], docks = docks, loop = loop }
    end
    return transports
end

-- Whether the transport's docks are the other faction's.
function ns.TransportHostile(t)
    local faction = UnitFactionGroup("player")
    if faction == "Horde" then return not t.horde end
    if faction == "Alliance" then return not t.alliance end
    return false
end

-- Seconds riding from dock i to dock j of a transport (the stops on the way included).
local function ride(t, i, j)
    local seconds, k = 0, i
    while k ~= j do
        local d = t.docks[k]
        seconds = seconds + d.next / SPEED
        k = k % #t.docks + 1
        if k ~= j then seconds = seconds + t.docks[k].stop end
    end
    if t.docks[i].c ~= t.docks[j].c then seconds = seconds + LOAD_TIME end
    return seconds
end

-- The docks, one per place: { c, x, y, transport, indexes = { the transport's docks there } }.
function ns.TransportDocks()
    local out = {}
    for _, t in ipairs(build()) do
        local places = {}
        for i, d in ipairs(t.docks) do
            local same
            for _, p in ipairs(places) do
                if p.c == d.c and (p.x - d.x) ^ 2 + (p.y - d.y) ^ 2 < SAME_DOCK * SAME_DOCK then same = p break end
            end
            if same then
                table.insert(same.indexes, i)
            else
                places[#places + 1] = { c = d.c, x = d.x, y = d.y, transport = t, indexes = { i } }
            end
        end
        for _, p in ipairs(places) do out[#out + 1] = p end
    end
    return out
end

-- Seconds from one dock (place) to another of the same transport: the wait and the shortest ride between them.
function ns.TransportTrip(from, to)
    if from.transport ~= to.transport or from == to then return nil end
    local t = from.transport
    local best
    for _, i in ipairs(from.indexes) do
        for _, j in ipairs(to.indexes) do
            local s = ride(t, i, j)
            if not best or s < best then best = s end
        end
    end
    local penalty = 0
    if ns.TransportHostile(t) then
        local _, class = UnitClass("player")
        penalty = class == "ROGUE" and ROGUE_PENALTY or HOSTILE_PENALTY
    end
    return t.loop / 2 + best + penalty
end
