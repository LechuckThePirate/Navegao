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
