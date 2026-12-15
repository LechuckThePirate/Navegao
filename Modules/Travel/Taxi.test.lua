dofile("setupTests.lua")

describe("Taxi", function()
    local ns
    before_each(function()
        WowMock.Reset()
        ns = NewNavegao()
    end)

    it("knows no flight master until a flight map is opened", function()
        assert.are.same({}, ns.TaxiKnownNodes())
        assert.is_false(ns.TaxiSeen(0))
    end)

    it("learns the known masters from the flight map: current and reachable ones, not the unreachable", function()
        OpenFlightMap({ [3] = true }, 1)
        assert.is_true(ns.TaxiKnown(1))
        assert.is_false(ns.TaxiKnown(2))
        assert.is_true(ns.TaxiKnown(3))
        assert.is_true(ns.TaxiSeen(0))
        assert.are.equal("Node 1", ns.TaxiName(1)) -- the client's own name, once seen
    end)

    it("forgets a master the map now says is unreachable", function()
        OpenFlightMap({ [2] = true, [3] = true }, 1)
        OpenFlightMap({ [3] = true }, 1)
        assert.is_false(ns.TaxiKnown(2))
    end)

    it("takes its faction's capitals as known on a continent whose flight map it hasn't seen yet", function()
        ns.TAXI_CAPITALS = { [1] = true, [3] = true, [4] = true }
        ns.Taxi_Changed()
        assert.is_true(ns.TaxiFlyable(1))
        assert.is_true(ns.TaxiAssumed(1))
        assert.is_false(ns.TaxiKnown(1)) -- (the map's pins still say what is really known)
        assert.is_false(ns.TaxiFlyable(2)) -- not a capital
        assert.is_false(ns.TaxiFlyable(4)) -- the other faction's
        assert.is_not_nil(ns.TaxiTrip(1, 3))
        -- the flight map seen: from then on only what it says
        OpenFlightMap({ [2] = true }, 2)
        assert.is_false(ns.TaxiFlyable(1))
        assert.is_true(ns.TaxiFlyable(2))
        assert.is_nil(ns.TaxiTrip(1, 3))
    end)

    it("plans a flight between capitals before the flight map is seen", function()
        ns.TAXI_CAPITALS = { [1] = true, [3] = true }
        ns.Taxi_Changed()
        StandAt(0.1, 0.12)
        local legs = ns.Plan(ns.PlayerPoint(), At(0.9, 0.12), { hearth = false })
        local kinds = {}
        for i, l in ipairs(legs) do kinds[i] = l.kind end
        assert.are.same({ "walk", "fly", "walk" }, kinds)
    end)

    it("only uses the masters of the player's faction", function()
        assert.is_true(ns.TaxiUsable(1))
        assert.is_false(ns.TaxiUsable(4))
        WowMock.faction = "Horde"
        assert.is_false(ns.TaxiUsable(1))
        assert.is_true(ns.TaxiUsable(4))
    end)

    it("works trips out over known legs, through every stop on the way", function()
        OpenFlightMap({ [2] = true, [3] = true }, 1)
        local trip = ns.TaxiTrip(1, 2)
        assert.are.same({ 3, 2 }, trip.hops)
        assert.near(1600 / 30 * 2 + 3, trip.seconds, 1e-6) -- two legs and the stop between them
        assert.is_false(trip.measured)
    end)

    it("has no trip through a master the character doesn't know", function()
        OpenFlightMap({ [2] = true }, 1)
        assert.is_nil(ns.TaxiTrip(1, 2))
        assert.is_nil(ns.TaxiTrip(1, 1))
    end)

    it("draws a flight the way it really flies, and in the air from the player on", function()
        OpenFlightMap({ [2] = true, [3] = true }, 1)
        local a, c = At(0.1, 0.1), At(0.9, 0.1)
        -- leg 1-3 bows south on its way; leg 3-2 has no line in the data: straight
        ns.TAXI_LINES = { ["1-3"] = { a.x, a.y, At(0.5, 0.3).x, At(0.5, 0.3).y, c.x, c.y } }
        local leg = { kind = "fly", from = 1, hops = { 3, 2 } }
        local line = ns.FlightLine(leg)
        assert.are.equal(4, #line) -- Alpha, the bow, Charlie, Bravo
        assert.are.equal(At(0.5, 0.3).x, line[2].x)
        assert.are.equal(At(0.9, 0.9).x, line[4].x)
        local rest = ns.FlightLine(leg, At(0.55, 0.28)) -- past the bow
        assert.are.equal(At(0.55, 0.28).x, rest[1].x)
        assert.are.equal(c.x, rest[2].x) -- on to Charlie
        assert.are.equal(3, #rest)
    end)

    it("times a flight taken and uses that from then on", function()
        OpenFlightMap({ [2] = true, [3] = true }, 1)
        TakeTaxiNode(2) -- slot 2 is node 2
        WowMock.onTaxi = true
        Elapse(1)
        WowMock.time = 89.5 -- plus the half second of the tick below
        WowMock.onTaxi = false
        Elapse(0.5)
        assert.are.equal(90, NavegaoDB.flightTimes["1-2"])
        local trip = ns.TaxiTrip(1, 2)
        assert.are.equal(90, trip.seconds)
        assert.is_true(trip.measured)
    end)

    it("forgets a trip that never took off", function()
        OpenFlightMap({ [2] = true, [3] = true }, 1)
        TakeTaxiNode(2)
        Elapse(31)
        WowMock.onTaxi = true
        Elapse(1)
        WowMock.onTaxi = false
        Elapse(1)
        assert.is_nil(NavegaoDB.flightTimes["1-2"])
    end)
end)
