local _, ns = ...
local L = ns.L

-- The route: the stops the player wants to go through, in order (ns.char.stops, kept across sessions), and the legs
-- that get there from where the player is now. The legs are worked out again from the player's position whenever
-- something changes (a stop added, moved or reached, a flight landed, the hearthstone used, a flight master learnt)
-- and every few seconds on foot, so a detour or a different choice of the player's own never leaves it stale.

local REPLAN_SECONDS = 10
local RIDE_BOARD_YARDS = 60   -- this close to the dock, the player is waiting for the boat (or on it)
local RIDE_ARRIVE_YARDS = 80  -- this close to the other dock, the ride is over
local TICK = 0.5

local route        -- { legs = { ... }, seconds, failed = stop index with no way to it }
local listeners, addedListeners = {}, {}
local flying, lastPlan = false, 0

function ns.Route_OnChanged(f)
    listeners[#listeners + 1] = f
end

-- A stop was added (f(point)): the map shows it if it is out of sight.
function ns.Route_OnStopAdded(f)
    addedListeners[#addedListeners + 1] = f
end

local function added(point)
    for _, f in ipairs(addedListeners) do f(point) end
end

local function notify()
    for _, f in ipairs(listeners) do f(route) end
end

function ns.Route()
    return route
end

function ns.Route_Stops()
    return ns.char and ns.char.stops or {}
end

local function copyPoint(p)
    return { c = p.c, x = p.x, y = p.y, title = p.title }
end

-- Works the legs out again from where the player is. Inside an instance (no position) the last ones stay.
-- In the air: the game says so (UnitOnTaxi), or the leg under way is a flight and the player has left its master
-- behind and is not yet where it lands (UnitOnTaxi is not to be trusted alone). A player who walked off instead of
-- flying is let go once the flight would long have landed.
local LEFT_MASTER_YARDS, LANDED_YARDS = 60, 100

-- The flight about to be taken or under way: the first leg, or the second when the first only walks to its master
-- (boarded before the walk was planned away). Its index and the leg.
function ns.Route_FlightLeg()
    local legs = route and route.legs or {}
    if legs[1] and legs[1].kind == "fly" then return 1, legs[1] end
    if legs[1] and legs[1].master and legs[2] and legs[2].kind == "fly" then return 2, legs[2] end
    return nil
end

-- The flight master the player was last by (within LEFT_MASTER_YARDS of it), kept apart from the legs, which every
-- replan makes anew; and when the player last went faster than any mount (FAST yards a second): only a flight does.
-- In the air without the game saying so is: having been by this flight's master, and going that fast, lately.
local FAST, FAST_LATELY = 18, 10
local atMaster, lastFast

function ns.Route_InFlight()
    if UnitOnTaxi("player") then return true end
    local _, leg = ns.Route_FlightLeg()
    if not leg then return false end
    local here = ns.PlayerPoint()
    local n = ns.TaxiNode(leg.from)
    local fromMaster = n and ns.Distance(here, ns.Point(n.c, n.x, n.y))
    if fromMaster and fromMaster <= LEFT_MASTER_YARDS then
        atMaster = leg.from -- by the master: not in the air (yet)
        return false
    end
    local speed = ns.Plain(GetUnitSpeed and GetUnitSpeed("player") or 0) or 0 -- (secret in combat: unknown)
    if speed > FAST then lastFast = GetTime() end
    local toLanding = ns.Distance(here, leg.to)
    if atMaster ~= leg.from or not fromMaster or (toLanding and toLanding < LANDED_YARDS) then return false end
    return lastFast ~= nil and GetTime() - lastFast < FAST_LATELY
end

-- The boat or zeppelin about to be taken or under way: the first leg, or the second when the first walks to its dock.
-- Its index and the leg.
function ns.Route_RideLeg()
    local legs = route and route.legs or {}
    if legs[1] and ns.IsRide(legs[1]) then return 1, legs[1] end
    if legs[1] and legs[1].dock and legs[2] and ns.IsRide(legs[2]) then return 2, legs[2] end
    return nil
end

-- Aboard: the game doesn't say so (no UnitOnTaxi for transports), so it is learnt from the player's moves: having
-- been by the ride's dock and then leaving it faster than any mount, or out over the sea; or, after the loading
-- screen, being on the continent the ride goes to. It lasts till the other dock (RIDE_ARRIVE_YARDS) or till the ride
-- would long have ended. Each replan makes new legs, so the dock and the moment are kept apart from them.
local atDock      -- the dock (its key) the player was last by, with a ride ahead from it
local boarded     -- { dock = key, at = when } once aboard
local lastSpot, lastSpotAt, lastRideFast
local leftRide    -- the dock (its key) of a ride the player got off before its end: not boarded again from afar
local STILL = 10  -- aboard, this long without moving as fast as a ride: the player got off it

local function spotKey(p)
    return p and ("%d:%d:%d"):format(p.c, math.floor(p.x), math.floor(p.y))
end

function ns.Route_Aboard()
    local _, leg = ns.Route_RideLeg()
    if not (leg and boarded and boarded.dock == spotKey(leg.from)) then return false end
    local here = ns.PlayerPoint()
    local d = ns.Distance(here, leg.to)
    if d and d < RIDE_ARRIVE_YARDS then return false end
    return GetTime() - boarded.at < leg.seconds * 2 + 120
end

-- Off the ride before its end (jumped off, or never on it): the rest planned from here. By the X on the leg, or
-- by itself when the player stops moving like a ride. Returns whether there was a ride under way.
function ns.Route_LeaveRide()
    local _, leg = ns.Route_RideLeg()
    if not (leg and boarded) then return false end
    leftRide, boarded, atDock = spotKey(leg.from), nil, nil
    ns.Route_Replan()
    return true
end

-- Whether the player is aboard but stopped moving like a ride a while ago (STILL): off it.
local function offTheRide(now)
    return boarded and now - boarded.at > STILL and not (lastRideFast and now - lastRideFast < STILL)
end

-- Watched every tick: the player's speed over the ground (from where they were), and whether they just boarded.
local function watchBoarding(here)
    local now = GetTime()
    if here and lastSpot and lastSpot.c == here.c and now > lastSpotAt then
        if ns.Distance(here, lastSpot) / (now - lastSpotAt) > FAST then lastRideFast = now end
    end
    lastSpot, lastSpotAt = here, now
    local i, leg = ns.Route_RideLeg()
    if not (leg and here) or ns.Route_Aboard() then return end
    local key = spotKey(leg.from)
    local fromDock = ns.Distance(here, leg.from)
    local crossed = leg.from.c ~= leg.to.c and here.c == leg.to.c -- (the loading screen is behind)
    if fromDock and fromDock < RIDE_BOARD_YARDS then
        atDock, leftRide = key, nil
        return
    end
    if key == leftRide then return end
    local left = atDock == key and fromDock
        and ((lastRideFast and now - lastRideFast < FAST_LATELY) or not ns.IsLand(here.c, here.x, here.y))
    if not (left or crossed) then return end
    boarded = { dock = key, at = now }
    if i == 2 then -- the walk to the dock is done
        route.seconds = route.seconds - route.legs[1].seconds
        table.remove(route.legs, 1)
    end
    lastPlan = now
    notify()
end

local replan

-- The flight the player took at the master (Taxi.lua knows it from TakeTaxiNode), as a leg: in the air it is the
-- first leg whatever the legs said before (a plan made on the ground may have counted on another flight, or none).
local function takenFlight()
    local t = ns.Taxi_Taken and ns.Taxi_Taken()
    if not t then return nil end
    local trip = ns.TaxiTrip(t.from, t.to)
    local n = ns.TaxiNode(t.to)
    if not (trip and n) then return nil end
    local seconds = math.max(0, trip.seconds - (GetTime() - t.started))
    return { kind = "fly", from = t.from, toNode = t.to, hops = trip.hops, seconds = seconds,
        to = ns.Point(n.c, n.x, n.y, ns.TaxiName(n.id)) }
end

-- Works the legs out again now (something changed: a stop, a flight, the hearthstone), dropping a replan under way.
-- Every replan runs in slices (ns.Work_Start: its first slice at once, the rest a slice a frame), the old legs kept
-- till it is done: a whole plan at once stalled the game up to a second (on take-off, on landing, at a flight map).
-- A new one drops the one under way, which was planning from older stops or an older spot.
function ns.Route_Replan()
    ns.Work_Cancel()
    lastPlan = GetTime()
    ns.Work_Start(replan)
end

-- Works them out again a slice a frame (ns.Work_Start), the old legs kept till then: the check every few seconds
-- on foot, which would otherwise stall the game every time (the terrain makes a plan a tenth of a second or more).
local function replanInSlices()
    if ns.Work_Busy() then return end
    lastPlan = GetTime()
    ns.Work_Start(replan)
end

function replan()
    if not ns.char then return end
    lastPlan = GetTime()
    local stops = ns.char.stops
    if #stops == 0 then
        route = nil
        notify()
        return
    end
    local at = ns.PlayerPoint()
    if not at then return end
    if route then watchBoarding(at) end -- (after a loading screen this comes before any tick)
    local legs, total, hearthUsed = {}, 0, false
    -- in the air (or aboard), the rest is planned from where the flight lands (the ride docks), it kept as the first
    -- leg: never from where the player is up there, which would send them to whatever master is below
    local _, flight = ns.Route_FlightLeg()
    local _, ride = ns.Route_RideLeg()
    local inAir = ns.Route_InFlight()
    flight = inAir and (takenFlight() or flight) or nil
    if inAir and not flight then
        notify() -- in the air with no flight known: the route stays as it was till landing
        return
    end
    if flight then
        flight.last = false
        legs[1], total, at = flight, flight.seconds, flight.to
    elseif ride and ns.Route_Aboard() then
        ride.last = false
        legs[1], total, at = ride, ride.seconds, ride.to
    end
    local failed
    for i, stop in ipairs(stops) do
        local part, seconds = ns.Plan(at, stop, { hearth = not hearthUsed })
        if not part then
            failed = i
            break
        end
        for j, leg in ipairs(part) do
            leg.stop, leg.last = i, j == #part
            if leg.kind == "hearth" then hearthUsed = true end
            legs[#legs + 1] = leg
        end
        total = total + seconds
        at = stop
    end
    -- a walk to a flight master or a dock the player is already standing by is no leg
    while legs[1] and legs[1].kind == "walk" and not legs[1].last and legs[2]
        and (legs[2].kind == "fly" or ns.IsRide(legs[2])) do
        local d = ns.Distance(ns.PlayerPoint(), legs[1].to)
        if not d or d >= ns.ARRIVE_YARDS then break end
        total = total - legs[1].seconds
        table.remove(legs, 1)
    end
    route = { legs = legs, seconds = total, failed = failed }
    notify()
end

------------------------------------------------------------------------------------------------- stops

-- Adds a stop (a point) at the end, or at position `at`.
function ns.Route_Add(point, at)
    if not (point and point.c and point.x and point.y) then return false end
    local stops = ns.char.stops
    table.insert(stops, math.max(1, math.min(at or #stops + 1, #stops + 1)), copyPoint(point))
    ns.Route_Replan()
    added(point)
    return true
end

-- Forgets the route and goes to this one point.
function ns.Route_Set(point)
    if not (point and point.c and point.x and point.y) then return false end
    ns.char.stops = { copyPoint(point) }
    ns.Route_Replan()
    added(point)
    return true
end

function ns.Route_Remove(i)
    if not ns.char.stops[i] then return end
    table.remove(ns.char.stops, i)
    ns.Route_Replan()
end

-- Moves stop i up (delta -1) or down (+1).
function ns.Route_Move(i, delta)
    local stops = ns.char.stops
    local j = i + delta
    if not (stops[i] and stops[j]) then return end
    stops[i], stops[j] = stops[j], stops[i]
    ns.Route_Replan()
end

-- Forgets the route and goes through these points, in order: planned once, in slices (a stop added at a time
-- would plan the whole route again for each, all at once: seconds of stall for a dozen stops). Until the plan is
-- done the route has the stops and no legs yet. Returns how many points went in.
function ns.Route_SetAll(points)
    local stops = {}
    for _, p in ipairs(points or {}) do
        if p and p.c and p.x and p.y then stops[#stops + 1] = copyPoint(p) end
    end
    if #stops == 0 then return 0 end
    ns.char.stops = stops
    route = { legs = {}, seconds = 0, planning = true }
    notify()
    ns.Work_Cancel()
    replanInSlices()
    added(stops[1])
    return #stops
end

function ns.Route_Clear()
    ns.char.stops = {}
    ns.Route_Replan()
end

------------------------------------------------------------------------------------------------- following it

-- The leg being done now, and what the player should do, in words.
function ns.Route_CurrentLeg()
    return route and route.legs[1]
end

function ns.Route_Instruction(leg)
    leg = leg or ns.Route_CurrentLeg()
    if not leg then
        if route and route.failed then return L["No way found to the next stop."] end
        if route and route.planning then return L["Planning the route..."] end
        return ""
    end
    if leg.kind == "fly" then return L["Fly to %s"]:format(ns.TaxiName(leg.toNode)) end
    if leg.kind == "hearth" then return L["Use your hearthstone (%s)"]:format(leg.to.title or "") end
    local enemy = leg.hostile and ("  |cffff5555" .. L["(enemy docks)"] .. "|r") or ""
    if leg.kind == "boat" then return L["Take the boat to %s"]:format(leg.to.title or "") .. enemy end
    if leg.kind == "zeppelin" then return L["Take the zeppelin to %s"]:format(leg.to.title or "") .. enemy end
    if leg.master then return L["Go to the flight master: %s"]:format(ns.TaxiName(leg.master)) end
    if leg.dock then
        return (leg.dock.kind == "zeppelin" and L["Go to the zeppelin to %s"] or L["Go to the boat to %s"])
            :format(leg.dock.to.title or "") .. (leg.dock.hostile and ("  |cffff5555" .. L["(enemy docks)"] .. "|r") or "")
    end
    return L["Go to %s"]:format(leg.to.title or L["the next stop"])
end

-- Where the arrow points: the end of the walk being done, the master of the flight about to be taken, the dock of
-- the boat to wait for, or (aboard) where it is going.
-- A walk over the ground (leg.path) is followed point by point: the arrow points at the next one ahead, and moves
-- on as the player comes within PATH_REACH of it.
local PATH_REACH = 25

local function nextOnPath(leg)
    local path = leg.path
    if not (path and #path > 0) then return nil end
    leg.along = leg.along or 1
    local here = ns.PlayerPoint()
    while path[leg.along] do
        local d = ns.Distance(here, path[leg.along])
        if not d or d >= PATH_REACH then break end
        leg.along = leg.along + 1
    end
    return path[leg.along]
end

function ns.Route_Target()
    -- in the air: where the flight lands (not the master it left from)
    if ns.Route_InFlight() then
        local _, flight = ns.Route_FlightLeg()
        if flight then return flight.to end
    end
    local leg = ns.Route_CurrentLeg()
    if not leg then return nil end
    if leg.kind == "walk" then return nextOnPath(leg) or leg.to end
    if leg.kind == "fly" then
        local n = ns.TaxiNode(leg.from)
        return n and ns.Point(n.c, n.x, n.y, ns.TaxiName(n.id))
    end
    if ns.IsRide(leg) then
        if ns.Route_Aboard() then return leg.to end
        local d = ns.Distance(ns.PlayerPoint(), leg.from)
        if d and d < RIDE_BOARD_YARDS then return leg.to end
        return d and leg.from or leg.to
    end
    return nil
end

-- Yards to where the arrow points; in the air, along the way the flight flies (through its stops), not straight.
function ns.Route_DistanceToTarget()
    local here = ns.PlayerPoint()
    if ns.Route_InFlight() then
        local _, flight = ns.Route_FlightLeg()
        if flight and here then
            local line, yards = ns.FlightLine(flight, here), 0
            for k = 2, #line do yards = yards + (ns.Distance(line[k - 1], line[k]) or 0) end
            if #line >= 2 then return yards end
        end
    end
    local target = ns.Route_Target()
    return target and ns.Distance(here, target) or nil
end

-- Seconds left to the end of the route, the walk under way counted from where the player is.
function ns.Route_SecondsLeft()
    if not route then return nil end
    local total = route.seconds
    local leg = route.legs[1]
    if leg and leg.kind == "walk" then
        local d = ns.Distance(ns.PlayerPoint(), leg.to)
        if d then total = total - leg.seconds + d / ns.TravelSpeed() end
    end
    return math.max(0, total)
end

local function arrive()
    local stop = table.remove(ns.char.stops, 1)
    if stop then print("|cff5fd3f0Navegao!!|r " .. L["You have arrived: %s"]:format(stop.title or L["stop"])) end
    -- the legs to the next stops were planned already: they stand at once (less the ones to this stop), and are
    -- planned again from here in slices, not all at once (a stall of up to a second, the terrain's floods)
    if route and #ns.char.stops > 0 then
        local legs, total = {}, 0
        for _, leg in ipairs(route.legs) do
            if leg.stop and leg.stop > 1 then
                leg.stop = leg.stop - 1
                legs[#legs + 1] = leg
                total = total + (leg.seconds or 0)
            end
        end
        route = { legs = legs, seconds = total, failed = route.failed and route.failed > 1 and route.failed - 1 or nil }
        notify()
        ns.Work_Cancel()
        replanInSlices()
        return
    end
    ns.Route_Replan()
end

function ns.Route_Tick()
    ns.Taxi_Tick()
    if not route then return end
    watchBoarding(ns.PlayerPoint())
    if ns.Route_InFlight() then
        -- just took off: the flight taken becomes the first leg (the walk to its master is behind)
        if not flying then
            flying = true
            ns.Route_Replan()
        end
        return
    end
    if flying then -- just landed
        flying = false
        ns.Route_Replan()
        return
    end
    local leg = route.legs[1]
    local here = ns.PlayerPoint()
    if not (leg and here) then return end
    if leg.kind == "walk" then
        local d = ns.Distance(here, leg.to)
        if d and d < ns.ARRIVE_YARDS and leg.last then
            arrive()
            return
        end
    elseif ns.IsRide(leg) then
        -- aboard, the player crosses the sea: no plan from there until the ride ends (or it plainly never happened)
        if ns.Route_Aboard() and offTheRide(GetTime()) then
            ns.Route_LeaveRide()
            return
        end
        -- (once: a replan runs in slices, and starting it again at every tick would never let it end)
        local d = ns.Distance(here, leg.to)
        if not leg.ended and ((d and d < RIDE_ARRIVE_YARDS) or GetTime() - lastPlan > leg.seconds * 2 + 120) then
            leg.ended = true
            ns.Route_Replan()
        end
        return
    elseif leg.kind == "hearth" then
        local d = ns.Distance(here, leg.to)
        if d and d < 200 then
            if not leg.ended then -- (once, as above)
                leg.ended = true
                ns.Route_Replan()
            end
            return
        end
    end
    if GetTime() - lastPlan >= REPLAN_SECONDS then replanInSlices() end
end

local ticker = CreateFrame("Frame")
local elapsed = 0
ticker:SetScript("OnUpdate", function(_, dt)
    ns.Work_Step() -- a replan under way goes on every frame
    elapsed = elapsed + dt
    if elapsed < TICK then return end
    elapsed = 0
    ns.Route_Tick()
end)
