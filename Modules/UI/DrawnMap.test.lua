dofile("setupTests.lua")

describe("DrawnMap", function()
    local ns

    -- Testland's continent map (1415) is Testland's size; its west half is zone 100, its east half zone 101
    local function zones()
        WowMock.maps[1415] = { name = "Eastern Kingdoms", mapType = 2, c = 0, top = 0, left = 0, h = 2000, w = 2000 }
        WowMock.maps[101] = { name = "Eastland", mapType = 3, c = 0, top = 0, left = -1000, h = 2000, w = 1000 }
        C_Map.GetMapInfoAtPosition = function(map, u)
            if map ~= 1415 then return nil end
            return u < 0.5 and { mapID = 100 } or { mapID = 101 }
        end
    end

    local function build()
        for _ = 1, 30 do Elapse(0.02) end -- the grid is asked for a few rows a frame
    end

    before_each(function()
        WowMock.Reset()
        ns = NewNavegao(0.25, 0.5)
        ns.DrawnMap_Reset()
    end)
    after_each(function() C_Map.GetMapInfoAtPosition = nil end)

    it("places each piece of a zone's drawn map where the zone map puts it in the world", function()
        -- 512 x 256 pixels at (244, 0) of a 1002 x 668 map: two 256 x 256 textures side by side
        ns.MAP_OVERLAYS = { [100] = { { 512, 256, 244, 0, 77, { 11, 12 } } } }
        local pieces = ns.DrawnPieces(0)
        assert.are.equal(2, #pieces)
        local ew, nsy = 2000 / 1002, 2000 / 668 -- yards a map pixel
        assert.near(-128 * nsy, pieces[1].x, 1e-6)
        assert.near(-(244 + 128) * ew, pieces[1].y, 1e-6)
        assert.near(256 * ew, pieces[1].w, 1e-6)
        assert.near(-(244 + 384) * ew, pieces[2].y, 1e-6)
        assert.are.same({ 11, 1, 1 }, { pieces[1].file, pieces[1].u, pieces[1].v })
        assert.are.same({}, ns.DrawnPieces(1)) -- Testland is on continent 0
    end)

    it("a piece's last row and column show only their part of the texture file", function()
        ns.MAP_OVERLAYS = { [100] = { { 300, 100, 0, 0, 77, { 11, 12 } } } }
        local pieces = ns.DrawnPieces(0)
        assert.near(100 / 128, pieces[1].v, 1e-9) -- 100 pixels of a 128 file
        assert.near(44 / 64, pieces[2].u, 1e-9) -- 300 - 256 = 44 pixels of a 64 file
    end)

    it("asks the client for the zones over a grid, a few rows a frame, and keeps it", function()
        zones()
        assert.is_nil(ns.ZoneGrid(0))
        build()
        local grid = ns.ZoneGrid(0)
        assert.is_not_nil(grid)
        assert.are.equal(100, grid.rows[1][1])
        assert.are.equal(101, grid.rows[1][240])
        assert.is_not_nil(NavegaoDB.zoneGrid[0])
        -- after a reload it comes from the saved variables, without asking again
        ns.DrawnMap_Reset()
        C_Map.GetMapInfoAtPosition = function() error("asked again") end
        assert.are.equal(101, ns.ZoneGrid(0).rows[120][200])
    end)

    it("draws the borders between zones as straight runs, and puts each zone's name at its middle", function()
        zones()
        ns.ZoneGrid(0)
        build()
        local borders = ns.ZoneBorders(0)
        assert.are.equal(1, #borders) -- one straight line down the middle
        local b = borders[1]
        assert.are.same({ 100, 101 }, { b.a, b.b })
        assert.near(-1000, b.y1, 1e-6)
        assert.near(-1000, b.y2, 1e-6)
        assert.near(0, b.x1, 1e-6)
        assert.near(-2000, b.x2, 1e-6)
        local labels = ns.ZoneLabels(0)
        assert.are.equal(2, #labels)
        assert.are.equal("Testland", labels[1].name)
        assert.near(-500, labels[1].y, 1e-6)
        assert.near(-1000, labels[1].x, 1e-6)
        assert.are.equal(100, ns.ZoneAt(At(0.2, 0.3)))
        assert.are.equal(101, ns.ZoneAt(At(0.8, 0.3)))
    end)

    describe("on the screen", function()
        local function open()
            SlashCmdList.NAVEGAO("")
            local s = ns.Screen_Frame()
            s.map:SetSize(400, 400)
            ns.Screen_View().scale = 400 / 3000
            ns.Screen_Update()
            return s
        end

        it("the borders go on the canvas, the player's zone in gold, and the names on the map", function()
            zones()
            local s = open()
            build()
            ns.Screen_Update()
            local lines = WowMock.FindAll(function(f) return f._kind == "Line" and f._parent == s.bordersLayer end)
            assert.are.equal(1, #lines)
            assert.are.same({ 1, 0.82, 0, 1 }, lines[1]._set.SetColorTexture) -- the player is in Testland, on it
            local names = {}
            for _, f in ipairs(WowMock.FindAll(function(f) return f.zone and f.text and f:IsShown() end)) do
                names[#names + 1] = f.text._text
            end
            table.sort(names)
            assert.are.same({ "Eastland", "Testland" }, names)
        end)

        it("the title bar says the player's zone", function()
            local s = open()
            assert.matches("Testland", s.title.text._text, 1, true)
        end)

        it("names that would overlap are left out: the player's zone first, then the biggest", function()
            zones()
            local s = open()
            build()
            -- far out, the two names fall on top of each other
            ns.Screen_View().scale = 400 / 200000
            ns.Screen_Update()
            local shown = WowMock.FindAll(function(f) return f.zone and f.text and f:IsShown() end)
            assert.are.equal(1, #shown)
            assert.are.equal("Testland", shown[1].text._text) -- the player's
            -- closer in, there is room for both
            ns.Screen_View().scale = 400 / 3000
            ns.Screen_Update()
            assert.are.equal(2, #WowMock.FindAll(function(f) return f.zone and f.text and f:IsShown() end))
            assert.is_not_nil(s)
        end)
    end)
end)
