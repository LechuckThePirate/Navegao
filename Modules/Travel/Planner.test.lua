dofile("setupTests.lua")

describe("Planner", function()
    local ns
    local function kinds(legs)
        local out = {}
        for i, leg in ipairs(legs) do out[i] = leg.kind end
        return out
    end

    before_each(function()
        WowMock.Reset()
        ns = NewNavegao(0.1, 0.12)
    end)

    it("walks straight there when no flight is known", function()
        local legs, seconds = ns.Plan(ns.PlayerPoint(), At(0.9, 0.9))
        assert.are.same({ "walk" }, kinds(legs))
        assert.near(ns.Distance(At(0.1, 0.12), At(0.9, 0.9)) / 7, seconds, 1e-6)
        assert.is_true(legs[1].to.x == At(0.9, 0.9).x)
    end)

    it("is mounted from level 40, and the option sets the speed", function()
        assert.are.equal(7, ns.TravelSpeed())
        WowMock.level = 40
        assert.are.equal(11.2, ns.TravelSpeed())
        ns.SetOption("speed", 9)
        assert.are.equal(9, ns.TravelSpeed())
    end)

    it("flies when that is faster: walk to the master, the flight, walk from the landing", function()
        OpenFlightMap({ [2] = true, [3] = true }, 1)
        local legs = ns.Plan(ns.PlayerPoint(), At(0.88, 0.9))
        assert.are.same({ "walk", "fly", "walk" }, kinds(legs))
        assert.are.equal(1, legs[1].master)
        assert.are.equal(1, legs[2].from)
        assert.are.equal(2, legs[2].toNode)
        assert.are.same({ 3, 2 }, legs[2].hops)
    end)

    it("walks when the flight is no shorter", function()
        OpenFlightMap({ [2] = true, [3] = true }, 1)
        local legs = ns.Plan(ns.PlayerPoint(), At(0.2, 0.2))
        assert.are.same({ "walk" }, kinds(legs))
    end)

    it("uses the hearthstone when home is close to the goal, unless told not to", function()
        WowMock.bind = "Inn"
        StandAt(0.85, 0.85)
        FireEvent("CHAT_MSG_SYSTEM", "")
        StandAt(0.1, 0.1)
        local legs = ns.Plan(ns.PlayerPoint(), At(0.9, 0.9))
        assert.are.same({ "hearth", "walk" }, kinds(legs))
        legs = ns.Plan(ns.PlayerPoint(), At(0.9, 0.9), { hearth = false })
        assert.are.same({ "walk" }, kinds(legs))
        WowMock.time, WowMock.hearthCooldown = 10, { 5, 3600 }
        assert.are.same({ "walk" }, kinds((ns.Plan(ns.PlayerPoint(), At(0.9, 0.9)))))
    end)

    it("has no way to another continent without the hearthstone", function()
        assert.is_nil(ns.Plan(ns.PlayerPoint(), At(0.5, 0.5, 1)))
    end)

    it("reaches another continent when home is there", function()
        WowMock.bind = "Far Inn"
        StandAt(0.5, 0.5, 1)
        FireEvent("CHAT_MSG_SYSTEM", "")
        StandAt(0.1, 0.1)
        local legs = ns.Plan(ns.PlayerPoint(), At(0.6, 0.6, 1))
        assert.are.same({ "hearth", "walk" }, kinds(legs))
    end)
end)
