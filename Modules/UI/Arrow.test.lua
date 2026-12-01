dofile("setupTests.lua")

describe("Arrow", function()
    local ns
    before_each(function()
        WowMock.Reset()
        _G.TomTom = nil
        ns = NewNavegao(0.5, 0.5)
    end)
    after_each(function() _G.TomTom = nil end)

    it("shows with a route, pointing the way and saying how far", function()
        assert.is_nil(ns.Arrow_Frame())
        local p = At(0.5, 0.2)
        p.title = "North"
        ns.Route_Add(p)
        local f = ns.Arrow_Frame()
        assert.is_true(f:IsShown())
        WowMock.facing = math.pi / 2 -- facing west: north is a quarter turn to the right
        Elapse(0.1)
        assert.near(-math.pi / 2, f.arrow._set.SetRotation[1], 1e-9)
        assert.are.equal("600 yd", f.dist._text)
        assert.are.equal("Go to North", f.text._text)
        ns.Route_Clear()
        assert.is_false(f:IsShown())
    end)

    it("says the player is flying, without an arrow", function()
        ns.Route_Add(At(0.5, 0.2))
        WowMock.onTaxi = true
        Elapse(0.1)
        local f = ns.Arrow_Frame()
        assert.is_false(f.arrow:IsShown())
        assert.are.equal("Flying...", f.text._text)
    end)

    describe("with TomTom", function()
        local waypoints, removed
        before_each(function()
            waypoints, removed = {}, {}
            _G.TomTom = {
                AddWaypoint = function(_, map, x, y, opts)
                    waypoints[#waypoints + 1] = { map = map, x = x, y = y, opts = opts }
                    return "uid" .. #waypoints
                end,
                RemoveWaypoint = function(_, uid) removed[#removed + 1] = uid end,
            }
        end)

        it("gives TomTom each leg's end instead of showing its own arrow", function()
            OpenFlightMap({ [2] = true, [3] = true }, 1)
            StandAt(0.1, 0.12)
            ns.Route_Add(At(0.88, 0.9))
            assert.is_nil(ns.Arrow_Frame())
            local w = waypoints[#waypoints]
            assert.are.equal(100, w.map)
            assert.near(0.1, w.x, 1e-9) -- the flight master first
            assert.near(0.1, w.y, 1e-9)
            assert.is_true(w.opts.crazy)
        end)

        it("moves TomTom's waypoint only when the leg changes, removing the old one", function()
            ns.Route_Add(At(0.5, 0.2))
            local count = #waypoints
            ns.Route_Replan()
            assert.are.equal(count, #waypoints)
            ns.Route_Set(At(0.2, 0.5))
            assert.are.equal(count + 1, #waypoints)
            assert.are.equal("uid" .. count, removed[#removed])
            ns.Route_Clear()
            assert.are.equal("uid" .. (count + 1), removed[#removed])
        end)

        it("the option can keep Navegao's own arrow", function()
            ns.SetOption("arrow", "own")
            ns.Route_Add(At(0.5, 0.2))
            assert.are.equal(0, #waypoints)
            assert.is_true(ns.Arrow_Frame():IsShown())
        end)
    end)
end)
