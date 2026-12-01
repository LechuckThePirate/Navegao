dofile("setupTests.lua")

-- The generated flight data (tools/wago_taxi.mjs), as the game will read it.
describe("Data", function()
    local ns
    before_each(function()
        WowMock.Reset()
        ns = LoadAddon()
    end)

    it("has every flight master on a continent, with a place and at least one faction", function()
        local count = 0
        for id, n in pairs(ns.TAXI_NODES) do
            count = count + 1
            assert.is_true(n[1] == 0 or n[1] == 1, "continent of " .. id)
            assert.is_true(type(n[2]) == "number" and type(n[3]) == "number", "place of " .. id)
            assert.is_true(n[4] or n[5], "faction of " .. id)
            assert.is_true(type(n[6]) == "string" and n[6] ~= "", "name of " .. id)
        end
        assert.is_true(count > 60)
    end)

    it("joins only masters it has, on the same continent, with a length", function()
        for _, p in ipairs(ns.TAXI_PATHS) do
            local a, b = ns.TAXI_NODES[p[1]], ns.TAXI_NODES[p[2]]
            assert.is_not_nil(a, "from " .. p[1])
            assert.is_not_nil(b, "to " .. p[2])
            assert.are.equal(a[1], b[1])
            assert.is_true(p[4] > 0)
        end
    end)

    it("has the way each leg flies, from one master to the other", function()
        for _, p in ipairs(ns.TAXI_PATHS) do
            local line = ns.TAXI_LINES[p[1] .. "-" .. p[2] ]
            assert.is_not_nil(line, p[1] .. "-" .. p[2])
            assert.is_true(#line >= 4 and #line % 2 == 0)
        end
    end)

    it("has the boats and zeppelins between the old ports, each with its docks", function()
        local byPath = {}
        for _, t in ipairs(ns.TRANSPORTS) do
            byPath[t[1]] = t
            assert.is_true(t[2] == "boat" or t[2] == "zeppelin")
            assert.is_true(#t[5] >= 2)
            for _, d in ipairs(t[5]) do assert.is_true(d[4] > 0) end
        end
        -- Ratchet and Booty Bay, a boat for everyone; Orgrimmar and Undercity, the Horde's zeppelin
        local rb, zep = byPath[241], byPath[302]
        assert.are.equal("boat", rb[2])
        assert.is_true(rb[3] and rb[4])
        assert.are.same({ 1, 0 }, { rb[5][1][1], rb[5][2][1] })
        assert.are.equal("zeppelin", zep[2])
        assert.is_true(zep[3])
        assert.is_false(zep[4])
    end)

    it("has the ground of both continents: where roads run and where it is too steep", function()
        for _, c in ipairs({ 0, 1 }) do
            assert.is_true(ns.TerrainKnown(c))
            assert.is_not_nil(ns.ROAD_GRID[c])
        end
        -- the crossroads at Goldshire, in Elwynn (world -9460, 60): a road within a chunk or two
        local gx, gy = ns.CellOf(-9460, 60)
        local road = false
        for dx = -2, 2 do for dy = -2, 2 do road = road or ns.IsRoadCell(0, gx + dx, gy + dy) end end
        assert.is_true(road)
        -- far out at sea, neither
        gx, gy = ns.CellOf(-6000, 9000)
        assert.is_false(ns.IsRoadCell(0, gx, gy))
        assert.is_false(ns.IsSteepCell(0, gx, gy))
    end)

    it("has the minimap tiles of both continents, by FileDataID", function()
        assert.are.equal(204493, ns.MINIMAP_TILES[0][32 * 100 + 48]) -- azeroth/map32_48, Elwynn
        assert.are.equal(208332, ns.MINIMAP_TILES[1][40 * 100 + 28]) -- kalimdor/map40_28, Orgrimmar
    end)

    it("knows the capitals' masters and whose they are", function()
        local org, sw = ns.TAXI_NODES[23], ns.TAXI_NODES[2]
        assert.are.equal("Orgrimmar, Durotar", org[6])
        assert.is_true(org[4])
        assert.is_false(org[5])
        assert.are.equal("Stormwind, Elwynn", sw[6])
        assert.is_true(sw[5])
    end)
end)
