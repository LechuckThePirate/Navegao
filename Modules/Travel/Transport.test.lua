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

    it("has a dock per place, for the transports of the player's faction", function()
        ns.TRANSPORTS[1][4] = false -- the Horde's only (a zeppelin)
        assert.are.equal(0, #ns.TransportDocks())
        WowMock.faction = "Horde"
        local docks = ns.TransportDocks()
        assert.are.equal(2, #docks)
        assert.are.equal(0, docks[1].c)
        assert.are.equal(1, docks[2].c)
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

    it("draws the ride on the screen", function()
        StandAt(0.95, 0.5)
        ns.Route_Add(At(0.2, 0.5, 1))
        SlashCmdList.NAVEGAO("")
        local s = ns.Screen_Frame()
        local lines = WowMock.FindAll(function(f) return f._kind == "Line" and f._parent == s.overlay and f:IsShown() end)
        assert.are.equal(2, #lines)
        assert.are.same({ 0.2, 0.9, 0.8, 0.95 }, lines[1]._set.SetColorTexture)
    end)
end)
