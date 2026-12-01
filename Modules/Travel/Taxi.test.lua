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
