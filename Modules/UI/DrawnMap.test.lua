dofile("setupTests.lua")

describe("DrawnMap", function()
    local ns

    -- Testland's continent map (1415) is Testland's size; its zones: Testland (100, the west half, with a drawn piece)
    -- and Eastland (101, the east half, none). The client's hit test answers by halves; Testland's shape is a texture.
    local function zones()
        WowMock.maps[1415] = { name = "Eastern Kingdoms", mapType = 2, c = 0, top = 0, left = 0, h = 2000, w = 2000 }
        WowMock.maps[101] = { name = "Eastland", mapType = 3, c = 0, top = 0, left = -1000, h = 2000, w = 1000 }
        C_Map.GetMapChildrenInfo = function(map) return map == 1415 and { { mapID = 100 }, { mapID = 101 } } or {} end
        C_Map.GetMapInfoAtPosition = function(map, u)
            if map ~= 1415 then return nil end
            return u < 0.5 and { mapID = 100 } or { mapID = 101 }
        end
        C_Map.GetMapHighlightInfoAtPosition = function(map, u)
            if map == 1415 and u < 0.5 then return 999, nil, 0.5, 0.75, 0.5, 1, 0, 0 end
            return 0
        end
        ns.MAP_OVERLAYS = { [100] = { { 256, 256, 245, 206, 77, { 11 } } } }
    end

    before_each(function()
        WowMock.Reset()
        ns = NewNavegao(0.25, 0.5)
        ns.DrawnMap_Reset()
        WowMock.playerMap = 100
    end)
    after_each(function()
        C_Map.GetMapInfoAtPosition, C_Map.GetMapHighlightInfoAtPosition, C_Map.GetMapChildrenInfo = nil, nil, nil
    end)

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

    it("puts a zone's name at the middle of its drawn pieces, or of its map when it has none", function()
        zones()
        local labels = ns.ZoneLabels(0)
        assert.are.equal(2, #labels)
        assert.are.equal("Testland", labels[1].name)
        local piece = ns.DrawnPieces(0)[1]
        assert.near(piece.x, labels[1].x, 1e-6)
        assert.near(piece.y, labels[1].y, 1e-6)
        assert.are.equal("Eastland", labels[2].name)
        assert.near(At(0.75, 0.5).y, labels[2].y, 1e-6)
        assert.near(At(0.75, 0.5).x, labels[2].x, 1e-6)
    end)

    it("a zone's shape is the texture the game lights it with on its continent's map, placed where it goes", function()
        zones()
        local shape = ns.ZoneShape(100)
        assert.are.same({ 0, 999, 0.5, 0.75 }, { shape.c, shape.file, shape.u, shape.v })
        -- the west half of the continent's map: its north-west corner at the map's, 1000 x 2000 yards
        assert.near(0, shape.x, 1e-6)
        assert.near(0, shape.y, 1e-6)
        assert.near(1000, shape.w, 1e-6)
        assert.near(2000, shape.h, 1e-6)
        assert.is_false(ns.ZoneShape(101)) -- the client gives Eastland none
    end)

    it("no shape when the client's hit test can't find the zone where it should be", function()
        zones()
        C_Map.GetMapInfoAtPosition = function() return { mapID = 101 } end
        assert.is_false(ns.ZoneShape(100))
    end)

    describe("on the screen", function()
        local function open(span)
            SlashCmdList.NAVEGAO("")
            local s = ns.Screen_Frame()
            s.map:SetSize(400, 400)
            ns.Screen_View().scale = 400 / (span or 3000)
            ns.Screen_Update()
            return s
        end

        it("lights the player's zone with its shape, and names the zones on the map", function()
            zones()
            local s = open()
            assert.is_true(s.zoneShape:IsShown())
            assert.are.equal(999, s.zoneShape._set.SetTexture[1])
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
            WowMock.playerMap = 101 -- the smaller zone's name wins, being the player's
            open(200000) -- far out: the two names fall on top of each other
            local shown = WowMock.FindAll(function(f) return f.zone and f.text and f:IsShown() end)
            assert.are.equal(1, #shown)
            assert.are.equal("Eastland", shown[1].text._text)
            ns.Screen_View().scale = 400 / 3000 -- closer in, there is room for both
            ns.Screen_Update()
            assert.are.equal(2, #WowMock.FindAll(function(f) return f.zone and f.text and f:IsShown() end))
        end)

        it("closer in, where the minimap shows, the places drawn on the map get names of their own", function()
            zones()
            -- two places, far from the zone's name (at the middle of both)
            ns.MAP_OVERLAYS = { [100] = { { 128, 128, 0, 0, 77, { 11 } }, { 128, 128, 600, 500, 78, { 12 } } } }
            C_Map.GetAreaInfo = function(area) return ({ [77] = "Goldmine", [78] = "Mill" })[area] end
            local function subzones()
                local out = {}
                for _, f in ipairs(WowMock.FindAll(function(f) return f.area and f.text and f:IsShown() end)) do
                    out[#out + 1] = f.text._text
                end
                return out
            end
            open(2000)
            local names = subzones()
            table.sort(names)
            assert.are.same({ "Goldmine", "Mill" }, names)
            assert.are.equal(1, WowMock.Find(function(f) return f.area and f:IsShown() end):GetAlpha())
            ns.Screen_View().scale = 400 / 3750 -- halfway: fading as the drawn map, with its own, fades in
            ns.Screen_Update()
            assert.near(0.5, WowMock.Find(function(f) return f.area and f:IsShown() end):GetAlpha(), 1e-9)
            ns.Screen_View().scale = 400 / 6000 -- the drawn map alone: its own names
            ns.Screen_Update()
            assert.are.same({}, subzones())
            C_Map.GetAreaInfo = nil
        end)
    end)
end)
