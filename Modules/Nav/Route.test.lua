dofile("setupTests.lua")

describe("Route", function()
    local ns
    before_each(function()
        WowMock.Reset()
        ns = NewNavegao(0.1, 0.12)
    end)

    local function stop(mx, my, title)
        local p = At(mx, my)
        p.title = title
        return p
    end

    it("has no route without stops", function()
        assert.is_nil(ns.Route())
        assert.are.equal("", ns.Route_Instruction())
    end)

    it("plans through every stop, in order, and keeps them across sessions", function()
        ns.Route_Add(stop(0.3, 0.3, "First"))
        ns.Route_Add(stop(0.5, 0.2, "Second"))
        local legs = ns.Route().legs
        assert.are.equal(2, #legs)
        assert.are.equal(1, legs[1].stop)
        assert.is_true(legs[1].last)
        assert.are.equal("Second", legs[2].to.title)
        assert.are.equal("Second", NavegaoCharDB.stops[2].title)
        assert.are.equal("Go to First", ns.Route_Instruction())
    end)

    it("adds a stop where it is told, moves stops and takes them out", function()
        ns.Route_Add(stop(0.3, 0.3, "A"))
        ns.Route_Add(stop(0.4, 0.4, "B"))
        ns.Route_Add(stop(0.2, 0.2, "First"), 1)
        local function titles()
            local out = {}
            for i, s in ipairs(ns.Route_Stops()) do out[i] = s.title end
            return out
        end
        assert.are.same({ "First", "A", "B" }, titles())
        ns.Route_Move(3, -1)
        assert.are.same({ "First", "B", "A" }, titles())
        ns.Route_Move(1, -1) -- already at the top
        assert.are.same({ "First", "B", "A" }, titles())
        ns.Route_Remove(1)
        assert.are.same({ "B", "A" }, titles())
        assert.are.equal("B", ns.Route().legs[1].to.title)
        ns.Route_Clear()
        assert.is_nil(ns.Route())
    end)

    it("works the route out again every few seconds a slice a frame, the old one kept till then", function()
        ns.Route_Add(stop(0.3, 0.3, "A"))
        local before = ns.Route()
        local clock = 0
        _G.debugprofilestop = function() -- a slow machine: 5 ms gone at every look at the clock
            clock = clock + 5
            return clock
        end
        StandAt(0.2, 0.25)
        Elapse(10.5)
        assert.is_true(ns.Work_Busy())
        assert.are.equal(before, ns.Route()) -- not yet: under way
        for _ = 1, 20 do Elapse(0.02) end
        _G.debugprofilestop = nil
        assert.is_false(ns.Work_Busy())
        assert.are_not.equal(before, ns.Route())
        -- a stop added meanwhile drops the slices under way and plans again (at once on a fast machine)
        _G.debugprofilestop = function() clock = clock + 5; return clock end
        Elapse(10.5)
        assert.is_true(ns.Work_Busy())
        _G.debugprofilestop = nil
        ns.Route_Add(stop(0.5, 0.5, "B"))
        assert.is_false(ns.Work_Busy())
        assert.are.equal(2, #ns.Route().legs)
    end)

    it("Set forgets the route and goes to one spot", function()
        ns.Route_Add(stop(0.3, 0.3, "A"))
        ns.Route_Set(stop(0.6, 0.6, "Only"))
        assert.are.equal(1, #ns.Route_Stops())
        assert.are.equal("Only", ns.Route_Stops()[1].title)
    end)

    it("refuses points with no place", function()
        assert.is_false(ns.Route_Add({ title = "nowhere" }))
        assert.is_false(ns.Route_Set(nil))
    end)

    it("reaching a stop takes it off and goes on to the next", function()
        ns.Route_Add(stop(0.3, 0.3, "A"))
        ns.Route_Add(stop(0.5, 0.5, "B"))
        StandAt(0.3, 0.302)
        Elapse(0.5)
        assert.are.equal(1, #ns.Route_Stops())
        assert.are.equal("B", ns.Route().legs[1].to.title)
        assert.matches("You have arrived: A", WowMock.printed[#WowMock.printed], 1, true)
    end)

    it("reaching a stop keeps the legs to the next at once, numbered from it, and plans them again in slices", function()
        ns.Route_Add(stop(0.3, 0.3, "A"))
        ns.Route_Add(stop(0.5, 0.5, "B"))
        local started
        local start = ns.Work_Start
        ns.Work_Start = function(f) started = true return start(f) end
        StandAt(0.3, 0.302)
        Elapse(0.5)
        ns.Work_Start = start
        assert.is_true(started)
        local legs = ns.Route().legs
        assert.are.equal(1, legs[1].stop)
        assert.are.equal("B", legs[#legs].to.title)
    end)

    it("never has two walks in a row (one through a master passed by is one walk)", function()
        OpenFlightMap({ [2] = true, [3] = true }, 1)
        StandAt(0.1, 0.1) -- at Node 1's master
        ns.Route_Add(stop(0.2, 0.3, "Near"))
        ns.Route_Add(stop(0.88, 0.9, "Far"))
        local legs = ns.Route().legs
        for i = 2, #legs do
            assert.is_false(legs[i - 1].stop == legs[i].stop and legs[i - 1].kind == "walk" and legs[i].kind == "walk")
        end
    end)

    it("the last stop reached leaves no route", function()
        ns.Route_Add(stop(0.3, 0.3, "A"))
        StandAt(0.3, 0.3)
        Elapse(0.5)
        assert.is_nil(ns.Route())
    end)

    it("by a flight master, the next thing to do is the flight", function()
        OpenFlightMap({ [2] = true, [3] = true }, 1)
        StandAt(0.1, 0.1)
        ns.Route_Add(stop(0.88, 0.9, "Far"))
        local leg = ns.Route_CurrentLeg()
        assert.are.equal("fly", leg.kind)
        assert.are.equal("Fly to Node 2", ns.Route_Instruction())
        local target = ns.Route_Target()
        assert.are.equal(At(0.1, 0.1).x, target.x) -- the arrow stays on the master
    end)

    it("in the air, the arrow and the yards are to where the flight lands, along the way it flies", function()
        OpenFlightMap({ [2] = true, [3] = true }, 1)
        StandAt(0.1, 0.1)
        ns.Route_Add(stop(0.88, 0.9, "Far"))
        TakeTaxiNode(2)
        WowMock.onTaxi = true
        Elapse(0.5)
        StandAt(0.5, 0.1) -- on the way, not where it left from
        local target = ns.Route_Target()
        assert.are.equal(At(0.9, 0.9).x, target.x) -- Node 2 lands there
        local line = ns.FlightLine(ns.Route().legs[1], ns.PlayerPoint())
        local yards = 0
        for k = 2, #line do yards = yards + ns.Distance(line[k - 1], line[k]) end
        assert.near(yards, ns.Route_DistanceToTarget(), 1e-6)
        assert.is_true(ns.Route_DistanceToTarget() > ns.Distance(ns.PlayerPoint(), target) - 1e-6)
    end)

    it("on the way to a flight master, says which", function()
        OpenFlightMap({ [2] = true, [3] = true }, 1)
        ns.Route_Add(stop(0.88, 0.9, "Far"))
        assert.are.equal("Go to the flight master: Node 1", ns.Route_Instruction())
    end)

    it("plans again when the flight lands", function()
        OpenFlightMap({ [2] = true, [3] = true }, 1)
        StandAt(0.1, 0.1)
        ns.Route_Add(stop(0.88, 0.9, "Far"))
        WowMock.onTaxi = true
        Elapse(0.5)
        StandAt(0.9, 0.9)
        WowMock.onTaxi = false
        Elapse(0.5)
        local legs = ns.Route().legs
        assert.are.equal(1, #legs)
        assert.are.equal("walk", legs[1].kind)
    end)

    it("in the air, the flight taken is the first leg and nothing is planned from up there", function()
        OpenFlightMap({ [2] = true, [3] = true }, 1)
        StandAt(0.1, 0.1)
        ns.Route_Add(stop(0.88, 0.9, "Far"))
        TakeTaxiNode(3) -- not the flight the plan said: the one taken counts
        WowMock.onTaxi = true
        Elapse(0.5)
        StandAt(0.5, 0.5) -- up in the air, over another master's land
        ns.Route_Add(stop(0.3, 0.3, "Later")) -- a change while flying plans again
        Elapse(30)
        local legs = ns.Route().legs
        assert.are.equal("fly", legs[1].kind)
        assert.are.equal(3, legs[1].toNode)
        assert.are.equal(1, legs[1].from)
        assert.is_true(ns.Route_InFlight())
    end)

    it("on take-off plans again in slices, the old route kept till then", function()
        OpenFlightMap({ [2] = true, [3] = true }, 1)
        StandAt(0.1, 0.1)
        ns.Route_Add(stop(0.88, 0.9, "Far"))
        local before = ns.Route()
        local clock = 0
        _G.debugprofilestop = function() clock = clock + 5 return clock end
        TakeTaxiNode(2)
        WowMock.onTaxi = true
        Elapse(0.5)
        assert.is_true(ns.Work_Busy())
        assert.are.equal(before, ns.Route())
        _G.debugprofilestop = nil
        for _ = 1, 5 do Elapse(0.02) end
        assert.is_false(ns.Work_Busy())
        assert.are.equal("fly", ns.Route().legs[1].kind)
    end)

    it("in the air with no flight known, the route stays as it was", function()
        ns.Route_Add(stop(0.3, 0.3, "Near"))
        local before = ns.Route()
        WowMock.onTaxi = true
        StandAt(0.9, 0.9)
        ns.Route_Replan()
        assert.are.equal(before, ns.Route())
    end)

    it("says when the next stop can't be reached", function()
        ns.Route_Add(stop(0.3, 0.3, "Near"))
        ns.Route_Add(At(0.5, 0.5, 1))
        local route = ns.Route()
        assert.are.equal(2, route.failed)
        assert.are.equal(1, #route.legs)
        ns.Route_Remove(1)
        assert.are.equal("No way found to the next stop.", ns.Route_Instruction())
    end)

    it("counts the time left from where the player is", function()
        ns.Route_Add(stop(0.1, 0.62, "South"))
        assert.near(1000 / 7, ns.Route_SecondsLeft(), 1e-6)
        StandAt(0.1, 0.37)
        assert.near(500 / 7, ns.Route_SecondsLeft(), 1e-6)
    end)

    it("home by the hearthstone, goes on to the next leg even when the plan takes many frames", function()
        WowMock.bind = "Inn"
        StandAt(0.85, 0.85)
        FireEvent("CHAT_MSG_SYSTEM", "")
        StandAt(0.1, 0.1)
        ns.Route_Add(stop(0.9, 0.9, "Goal"))
        assert.are.equal("hearth", ns.Route().legs[1].kind)
        WowMock.time, WowMock.hearthCooldown = 100, { 95, 3600 }
        StandAt(0.85, 0.851) -- home
        -- a plan that takes longer than a tick: started once, not again at every tick (which would never let it end)
        local starts, start = 0, ns.Work_Start
        ns.Work_Start = function() starts = starts + 1 end
        for _ = 1, 10 do Elapse(0.5) end
        ns.Work_Start = start
        assert.are.equal(1, starts)
        ns.Work_Cancel()
        ns.Route_Replan()
        assert.are.equal("walk", ns.Route().legs[1].kind)
    end)

    it("keeps the last legs inside an instance, where the game tells no position", function()
        ns.Route_Add(stop(0.3, 0.3, "A"))
        WowMock.pos = nil
        ns.Route_Replan()
        assert.are.equal(1, #ns.Route().legs)
        Elapse(0.5)
    end)

    it("comes back after a reload", function()
        ns.Route_Add(stop(0.3, 0.3, "A"))
        local saved = NavegaoCharDB
        local ns2 = LoadAddon()
        TestTaxi(ns2)
        StartAddon(ns2, nil, saved)
        assert.are.equal("A", ns2.Route().legs[1].to.title)
    end)

    describe("in the air", function()
        local function kinds()
            local out = {}
            for i, leg in ipairs(ns.Route().legs) do out[i] = leg.kind end
            return out
        end

        before_each(function()
            OpenFlightMap({ [2] = true, [3] = true }, 1)
            StandAt(0.1, 0.1)
            ns.Route_Add(stop(0.88, 0.9, "Far"))
            -- a home right by the goal: from mid-air, the hearthstone would look like the way
            WowMock.bind = "Inn"
            NavegaoCharDB.bind = { c = 0, x = At(0.85, 0.88).x, y = At(0.85, 0.88).y, name = "Inn" }
            WowMock.speed = 30 -- off the master, the flight goes faster than any mount
        end)

        it("never plans from the sky, even when the game doesn't say it is flying", function()
            SlashCmdList.NAVEGAO("") -- the window open
            StandAt(0.5, 0.1) -- off the master, on the way (UnitOnTaxi stays false)
            assert.is_true(ns.Route_InFlight())
            Elapse(15)
            assert.are.same({ "fly", "walk" }, kinds())
            assert.are.equal("Flying...", ns.Panel_Frame().now._text)
        end)

        it("a stop added in the air is planned from where the flight lands", function()
            StandAt(0.5, 0.1)
            ns.Route_Add(stop(0.9, 0.6, "Then"))
            local legs = ns.Route().legs
            assert.are.equal("fly", legs[1].kind)
            for i = 2, #legs do assert.are_not.equal("hearth", legs[i].kind) end
        end)

        it("on landing it goes on from there", function()
            StandAt(0.5, 0.1)
            Elapse(1)
            StandAt(0.9, 0.9) -- the landing master
            Elapse(0.5)
            assert.are.same({ "walk" }, kinds())
        end)

        it("on the way to the flight master, far from it, the player is not in the air", function()
            ns.Route_Clear()
            NavegaoCharDB.bind = nil -- (no hearthstone home by the goal here)
            WowMock.speed = 7 -- running
            StandAt(0.1, 0.35) -- 500 yards south of Alpha, walking to it (the route flies from there)
            ns.Route_Add(stop(0.88, 0.9, "Far"))
            assert.are.equal("walk", ns.Route_CurrentLeg().kind)
            assert.is_false(ns.Route_InFlight())
            StandAt(0.1, 0.25) -- closer, still on foot
            assert.is_false(ns.Route_InFlight())
            assert.matches("flight master", ns.Route_Instruction(), 1, true)
            StandAt(0.1, 0.1) -- at the master
            assert.is_false(ns.Route_InFlight())
            StandAt(0.4, 0.1) -- off the master, towards Charlie, fast: now in the air
            WowMock.speed = 30
            assert.is_true(ns.Route_InFlight())
        end)

        it("a player who walks off the master instead of flying is not in the air", function()
            WowMock.speed = 7
            StandAt(0.3, 0.1)
            assert.is_false(ns.Route_InFlight())
            WowMock.speed = 30 -- took off after all
            assert.is_true(ns.Route_InFlight())
            WowMock.speed = 0 -- landed somewhere and stood still a while
            Elapse(11)
            assert.is_false(ns.Route_InFlight())
        end)
    end)

    it("in combat, with the client keeping speed, facing and position secret, nothing breaks", function()
        local secret = setmetatable({}, { __lt = function() error("attempt to compare a secret value") end,
            __le = function() error("attempt to compare a secret value") end,
            __sub = function() error("attempt to do arithmetic on a secret value") end })
        local saved = { issecretvalue = _G.issecretvalue, GetUnitSpeed = _G.GetUnitSpeed,
            GetPlayerFacing = _G.GetPlayerFacing, UnitPosition = _G.UnitPosition }
        _G.issecretvalue = function(v) return v == secret end
        OpenFlightMap({ [2] = true, [3] = true }, 1)
        ns.Route_Add(stop(0.88, 0.9, "Far"))
        SlashCmdList.NAVEGAO("")
        _G.GetUnitSpeed = function() return secret end
        _G.GetPlayerFacing = function() return secret end
        _G.UnitPosition = function() return secret, secret, 0, secret end
        assert.has_no.errors(function()
            ns.Route_InFlight()
            Elapse(11)
            ns.Screen_Update()
        end)
        assert.is_nil(ns.PlayerPoint())
        for k, v in pairs(saved) do _G[k] = v end
    end)
end)
