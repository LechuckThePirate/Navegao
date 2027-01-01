dofile("setupTests.lua")

describe("Geo", function()
    local ns
    before_each(function()
        WowMock.Reset()
        ns = NewNavegao()
    end)

    it("turns a map's spot into a world point and back", function()
        local p = ns.PointFromMap(100, 0.25, 0.75, "Here")
        assert.are.same({ c = 0, x = -1500, y = -500, title = "Here" }, p)
        local map, x, y = ns.MapFromPoint(p)
        assert.are.equal(100, map)
        assert.near(0.25, x, 1e-9)
        assert.near(0.75, y, 1e-9)
    end)

    it("can't place a spot on a map the client doesn't know", function()
        assert.is_nil(ns.PointFromMap(999, 0.5, 0.5))
        assert.is_nil(ns.PointFromMap(nil, 0.5, 0.5))
    end)

    it("the player is nowhere inside an instance", function()
        WowMock.pos = nil
        assert.is_nil(ns.PlayerPoint())
    end)

    it("measures distances only on the same continent", function()
        assert.are.equal(1000, ns.Distance(At(0, 0), At(0.5, 0)))
        assert.is_nil(ns.Distance(At(0, 0), At(0, 0, 1)))
    end)

    it("gives bearings as the player's facing counts them: north 0, west a quarter turn left", function()
        local here = At(0.5, 0.5)
        assert.near(0, ns.Bearing(here, At(0.5, 0.2)), 1e-9)          -- up the map: north
        assert.near(math.pi / 2, ns.Bearing(here, At(0.2, 0.5)), 1e-9) -- left on the map: west
        assert.is_nil(ns.Bearing(here, here))
    end)

    it("writes distances in yards on US realms and meters on the others, or as the option says", function()
        _G.GetCurrentRegion = function() return 1 end -- US
        WowMock.locale = "esES"
        assert.are.equal("500 yd", ns.FormatDistance(500))
        assert.are.equal("1.5k yd", ns.FormatDistance(1500))
        _G.GetCurrentRegion = function() return 3 end -- EU
        WowMock.locale = "enGB"
        assert.are.equal("457 m", ns.FormatDistance(500))
        assert.are.equal("1.4 km", ns.FormatDistance(1500))
        ns.SetOption("units", "yd")
        assert.are.equal("500 yd", ns.FormatDistance(500))
        ns.SetOption("units", nil)
        _G.GetCurrentRegion = nil -- the region unknown: by the language
        WowMock.locale = "enGB"
        assert.are.equal("500 yd", ns.FormatDistance(500))
        WowMock.locale = "esES"
        assert.are.equal("457 m", ns.FormatDistance(500))
    end)

    it("writes times in seconds, minutes or hours", function()
        assert.are.equal("45 s", ns.FormatTime(45))
        assert.are.equal("3 min", ns.FormatTime(170))
        assert.are.equal("1 h 05 min", ns.FormatTime(3900))
    end)

    it("names a point after its zone, not its continent: the client tells which zone is at that spot", function()
        -- a continent that is a single zone (Zephras Isle): its map is the zone
        WowMock.maps[2521] = { name = "Zephras Isle", mapType = 3, c = 2991, top = 5000, left = 4200, h = 3700, w = 5500 }
        local isle, ix, iy = ns.ZoneOf(ns.Point(2991, 5000 - 370, 4200 - 1100))
        assert.are.equal(2521, isle)
        assert.near(0.2, ix, 1e-6)
        assert.near(0.1, iy, 1e-6)
        assert.are.equal("Zephras Isle", ns.ZoneName(ns.Point(2991, 4000, 2000)))
        assert.are.same({ 2521 }, ns.ContinentZones(2991))
        WowMock.maps[1415] = { name = "Eastern Kingdoms", mapType = 2, c = 0, top = 4000, left = 4000, h = 8000, w = 8000 }
        local asked
        C_Map.GetMapInfoAtPosition = function(map, x, y)
            asked = { map, x, y }
            return { mapID = 100, name = "Testland" }
        end
        local p = At(0.25, 0.75)
        assert.are.equal("Testland (25, 75)", ns.PointTitle(p))
        assert.are.equal("Testland", ns.ZoneName(p))
        assert.are.equal(1415, asked[1])
        C_Map.GetMapInfoAtPosition = nil
    end)
end)
