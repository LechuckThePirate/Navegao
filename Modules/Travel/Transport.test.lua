dofile("setupTests.lua")

describe("Transport", function()
    local ns
    before_each(function()
        WowMock.Reset()
        ns = NewNavegao(0.9, 0.5)
        TestBoat(ns)
    end)

    local function kinds(legs)
        local out = {}
        for i, leg in ipairs(legs) do out[i] = leg.kind end
        return out
    end

    it("has a dock per place; the other faction's are hostile and counted ten minutes slower", function()
        ns.TRANSPORTS[1][4] = false -- the Horde's only (a zeppelin)
        local docks = ns.TransportDocks()
        assert.are.equal(2, #docks)
        assert.are.equal(0, docks[1].c)
        assert.are.equal(1, docks[2].c)
        assert.is_true(ns.TransportHostile(docks[1].transport))
        local slow = ns.TransportTrip(docks[1], docks[2])
        WowMock.faction = "Horde"
        assert.is_false(ns.TransportHostile(docks[1].transport))
        assert.near(slow - 600, ns.TransportTrip(docks[1], docks[2]), 1e-6)
    end)

    it("a rogue slips aboard the other faction's boats: two minutes, not ten", function()
        ns.TRANSPORTS[1][4] = false
        local docks = ns.TransportDocks()
        local warrior = ns.TransportTrip(docks[1], docks[2])
        WowMock.class = "ROGUE"
        assert.near(warrior - 600 + 120, ns.TransportTrip(docks[1], docks[2]), 1e-6)
    end)

    it("takes the other faction's boat when nothing else gets there, and says so", function()
        ns.TRANSPORTS[1][4] = false
        ns.Route_Add(At(0.2, 0.5, 1))
        assert.is_true(ns.Route().legs[2].hostile)
        assert.matches("(enemy docks)", ns.Route_Instruction(), 1, true)
    end)

    it("never walks over the open sea, and the same coast is walked", function()
        -- land: Testland's tiles 32 to 35 each way, but sea in tile column X = 34 (map x 0.53 to 0.8), north half only
        ns.MINIMAP_TILES = { [0] = {} }
        for tx = 32, 35 do
            for ty = 32, 35 do
                if not (tx == 34 and ty <= 33) then ns.MINIMAP_TILES[0][tx * 100 + ty] = 1 end
            end
        end
        local function land(p) return ns.IsLand(p.c, p.x, p.y) end
        assert.is_true(land(At(0.1, 0.2)))
        assert.is_false(land(At(0.6, 0.2)))
        assert.is_false(ns.WalkableLine(At(0.1, 0.2), At(0.9, 0.2))) -- across 533 yards of sea
        assert.is_true(ns.WalkableLine(At(0.1, 0.9), At(0.9, 0.9)))  -- along the south, all land
        assert.is_nil(ns.Plan(At(0.1, 0.2), At(0.9, 0.2), { hearth = false })) -- no master or boat to go round by
    end)

    it("a trip is half the loop's wait, the ride and the loading screen between continents", function()
        local docks = ns.TransportDocks()
        local a, b = docks[1], docks[2]
        assert.near(320 / 2 + 3000 / 30 + 15, ns.TransportTrip(a, b), 1e-6)
        assert.is_nil(ns.TransportTrip(a, a))
    end)

    it("takes the boat to reach the other continent", function()
        local legs = ns.Plan(ns.PlayerPoint(), At(0.2, 0.5, 1))
        assert.are.same({ "walk", "boat", "walk" }, kinds(legs))
        assert.are.equal(legs[2], legs[1].dock)
        assert.are.equal(At(0.95, 0.5).x, legs[2].from.x)
        assert.are.equal("Farland", legs[2].to.title)
    end)

    it("calls a zeppelin a zeppelin", function()
        TestBoat(ns, "zeppelin")
        ns.Route_Add(At(0.2, 0.5, 1))
        assert.are.equal("Go to the zeppelin to Farland", ns.Route_Instruction())
    end)

    it("by the dock, the next thing is the boat, and the arrow points where it goes once aboard", function()
        StandAt(0.95, 0.5)
        ns.Route_Add(At(0.2, 0.5, 1))
        assert.are.equal("Take the boat to Farland", ns.Route_Instruction())
        assert.are.equal(1, ns.Route_Target().c)
        StandAt(0.9, 0.5) -- wandered off the pier: back to it
        assert.are.equal(0, ns.Route_Target().c)
    end)

    it("aboard, it doesn't plan from the sea; on landing it goes on", function()
        StandAt(0.95, 0.5)
        ns.Route_Add(At(0.2, 0.5, 1))
        StandAt(0.99, 0.5)
        Elapse(15)
        assert.are.equal("boat", ns.Route().legs[1].kind) -- no replan while aboard
        StandAt(0.07, 0.5, 1)
        Elapse(0.5)
        assert.are.same({ "walk" }, kinds(ns.Route().legs))
    end)

    it("knows the player boarded when they leave the dock faster than any mount, and keeps the ride", function()
        StandAt(0.9, 0.5)
        ns.Route_Add(At(0.2, 0.5, 1))
        assert.are.same({ "walk", "boat", "walk" }, kinds(ns.Route().legs))
        StandAt(0.95, 0.5) -- at the dock (the walk to it is still the first leg: no replan yet)
        Elapse(0.5)
        StandAt(0.99, 0.5) -- 80 yards in half a second: aboard
        Elapse(0.5)
        assert.is_true(ns.Route_Aboard())
        assert.are.same({ "boat", "walk" }, kinds(ns.Route().legs))
        assert.are.equal(1, ns.Route_Target().c) -- the arrow points where it goes, not back to the dock
        ns.Route_Replan() -- (a stop changed, a flight master learnt...)
        assert.are.same({ "boat", "walk" }, kinds(ns.Route().legs))
    end)

    it("after the loading screen, still aboard short of the dock, it keeps the ride", function()
        StandAt(0.9, 0.5)
        ns.Route_Add(At(0.2, 0.5, 1))
        StandAt(0.12, 0.5, 1) -- on the other continent, the dock 140 yards ahead
        FireEvent("PLAYER_ENTERING_WORLD")
        assert.are.same({ "boat", "walk" }, kinds(ns.Route().legs))
        StandAt(0.06, 0.5, 1) -- docked
        Elapse(0.5)
        assert.are.same({ "walk" }, kinds(ns.Route().legs))
    end)

    it("aboard but no longer moving like a ride, the player got off: planned again from there", function()
        StandAt(0.9, 0.5)
        ns.Route_Add(At(0.2, 0.5, 1))
        StandAt(0.95, 0.5)
        Elapse(0.5)
        StandAt(0.99, 0.5) -- aboard
        Elapse(0.5)
        assert.is_true(ns.Route_Aboard())
        for _ = 1, 10 do Elapse(0.5) end -- still moving with it, in the mock: on the same spot, but not long
        assert.is_true(ns.Route_Aboard())
        for _ = 1, 20 do Elapse(0.5) end -- ten seconds and more without moving like a ride
        assert.is_false(ns.Route_Aboard())
        assert.are.equal("walk", ns.Route().legs[1].kind)
    end)

    it("after the loading screen, got off short of the dock: walks from there, not boarded again", function()
        StandAt(0.9, 0.5)
        ns.Route_Add(At(0.2, 0.5, 1))
        StandAt(0.15, 0.5, 1) -- on the other continent, short of the dock
        FireEvent("PLAYER_ENTERING_WORLD")
        assert.are.same({ "boat", "walk" }, kinds(ns.Route().legs))
        for _ = 1, 30 do Elapse(0.5) end
        assert.are.same({ "walk" }, kinds(ns.Route().legs))
        assert.is_false(ns.Route_Aboard())
    end)

    it("the X on the ride under way says the player is off it", function()
        StandAt(0.9, 0.5)
        ns.Route_Add(At(0.2, 0.5, 1))
        StandAt(0.15, 0.5, 1)
        FireEvent("PLAYER_ENTERING_WORLD")
        ns.Panel_Show()
        local x = ns.Panel_Frame().leaveRide
        assert.is_true(x:IsShown())
        x:Click()
        assert.are.same({ "walk" }, kinds(ns.Route().legs))
        assert.is_false(x:IsShown())
    end)

    it("walking off the pier is not boarding: the arrow points back to it", function()
        StandAt(0.95, 0.5)
        ns.Route_Add(At(0.2, 0.5, 1))
        Elapse(0.5)
        StandAt(0.9, 0.5) -- 100 yards in ten seconds, on land
        Elapse(10)
        assert.is_false(ns.Route_Aboard())
        assert.are.equal(0, ns.Route_Target().c)
    end)

    it("draws the ride on the screen", function()
        StandAt(0.95, 0.5)
        ns.Route_Add(At(0.2, 0.5, 1))
        SlashCmdList.NAVEGAO("")
        local s = ns.Screen_Frame()
        local lines = WowMock.FindAll(function(f) return f._kind == "Line" and f._parent == s.overlay and f:IsShown() end)
        assert.is_true(#lines >= 1)
        assert.are.same({ 0.2, 0.9, 0.8, 0.95 }, lines[1]._set.SetColorTexture) -- the ride under way, solid
    end)
end)
