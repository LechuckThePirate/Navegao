dofile("setupTests.lua")

describe("Screen", function()
    local ns
    local T = 1600 / 3

    before_each(function()
        WowMock.Reset()
        ns = NewNavegao(0.5, 0.5)
        -- tiles around Testland's middle (world x = -1000, y = -1000 is tile 33, 33)
        ns.MINIMAP_TILES = { [0] = {} }
        for tx = 31, 36 do
            for ty = 31, 36 do ns.MINIMAP_TILES[0][tx * 100 + ty] = 500000 + tx * 100 + ty end
        end
    end)

    local function open(w, h)
        ns.SetOption("smartZoom", false) -- (its own tests below)
        SlashCmdList.NAVEGAO("screen")
        local s = ns.Screen_Frame()
        s.map:SetSize(w or 400, h or 400)
        ns.Screen_View().scale = (w or 400) / 1200 -- 1200 yards across, the default
        ns.Screen_Update()
        return s
    end

    local function shownTiles(s)
        return WowMock.FindAll(function(f) return f._kind == "Texture" and f._parent == s.tilesLayer and f.fileID and f:IsShown() end)
    end

    describe("geometry", function()
        it("finds the tile of a world point as the game's files name them", function()
            assert.are.same({ 40, 28 }, { ns.TileOf(1801, -4330.4) }) -- Orgrimmar: kalimdor/map40_28
            local x, y = ns.TileCorner(40, 28)
            assert.near(32 - 28, x / T, 1e-9)
            assert.near(32 - 40, y / T, 1e-9)
        end)

        it("north up: north is up and east is right on the screen", function()
            local view = { x = 0, y = 0, scale = 2, angle = 0 }
            assert.are.same({ 0, 20 }, { ns.ViewToScreen(view, 10, 0) })  -- 10 yards north
            assert.are.same({ 20, 0 }, { ns.ViewToScreen(view, 0, -10) }) -- 10 yards east (west is +y)
        end)

        it("heading up: facing west, west is up", function()
            local view = { x = 0, y = 0, scale = 1, angle = -math.pi / 2 }
            local sx, sy = ns.ViewToScreen(view, 0, 10) -- 10 yards west
            assert.near(0, sx, 1e-9)
            assert.near(10, sy, 1e-9)
        end)

        it("goes back from the screen to the world", function()
            local view = { x = 120, y = -300, scale = 0.7, angle = 0.4 }
            local sx, sy = ns.ViewToScreen(view, 300, 50)
            local x, y = ns.ViewToWorld(view, sx, sy)
            assert.near(300, x, 1e-6)
            assert.near(50, y, 1e-6)
        end)

        it("asks for the tiles that cover the window's diagonal", function()
            local view = { x = -1000, y = -1000, scale = 400 / 1200, angle = 0 }
            local x1, x2, y1, y2 = ns.TilesInView(view, 400, 400)
            assert.are.same({ 32, 35, 32, 35 }, { x1, x2, y1, y2 }) -- 848 yards around (-1000, -1000)
        end)
    end)

    it("/navegao screen opens and closes it, and it comes back after a reload if it was open", function()
        local s = open()
        assert.is_true(s:IsShown())
        assert.is_true(NavegaoCharDB.options.screenShown)
        local saved = NavegaoCharDB
        local ns2 = LoadAddon()
        TestTaxi(ns2)
        StartAddon(ns2, nil, saved)
        assert.is_true(ns2.Screen_Frame():IsShown())
        SlashCmdList.NAVEGAO("screen")
        assert.is_false(ns2.Screen_Frame():IsShown())
    end)

    it("draws the minimap tiles around the player, each loaded by its id and placed where it belongs", function()
        local s = open()
        local tiles = shownTiles(s)
        assert.is_true(#tiles >= 9)
        local mine = WowMock.Find(function(f) return f.fileID == 500000 + 33 * 100 + 33 and f:IsShown() end)
        assert.are.equal(500000 + 3333, mine._set.SetTexture[1])
        -- tile 33_33's center is at world (-800, -800): 200 yards north and 200 west of the player; the tile hangs
        -- from the canvas, which is moved and scaled
        local scale = ns.Screen_View().scale
        local p, c = mine._set.SetPoint, s.canvas._set.SetPoint
        local k = s.canvas:GetScale()
        assert.near(-200 * scale, (p[4] + c[4]) * k, 1e-6)
        assert.near(200 * scale, (p[5] + c[5]) * k, 1e-6)
    end)

    it("reuses the tiles' textures as the player moves", function()
        local s = open()
        local before = #WowMock.FindAll(function(f) return f._kind == "Texture" and f._parent == s.tilesLayer end)
        StandAt(0.9, 0.9)
        ns.Screen_Update()
        local after = #WowMock.FindAll(function(f) return f._kind == "Texture" and f._parent == s.tilesLayer end)
        assert.is_true(after - before <= 12)
    end)

    it("shows the route, the stops and what to do now", function()
        local stop = At(0.5, 0.3)
        stop.title = "North"
        ns.Route_Add(stop)
        local s = open()
        local lines = WowMock.FindAll(function(f) return f._kind == "Line" and f._parent == s.overlay and f:IsShown() end)
        assert.are.equal(1, #lines)
        local panel = ns.Panel_Frame()
        assert.are.equal("Go to North", panel.now._text)
        assert.are.equal("400 yd", panel.dist._text)
        assert.matches("About", panel.eta._text, 1, true)
        local marks = WowMock.FindAll(function(f) return f.num and f._parent == s.overlay and f:IsShown() end)
        assert.are.equal(1, #marks)
    end)

    it("zooms with the wheel, within bounds", function()
        local s = open()
        local scale = ns.Screen_View().scale
        s.map._scripts.OnMouseWheel(s.map, 1)
        assert.near(scale * 1.25, ns.Screen_View().scale, 1e-9)
        for _ = 1, 40 do s.map._scripts.OnMouseWheel(s.map, 1) end
        assert.near(400 / 150, ns.Screen_View().scale, 1e-9)
        for _ = 1, 80 do s.map._scripts.OnMouseWheel(s.map, -1) end
        assert.near(400 / 120000, ns.Screen_View().scale, 1e-9) -- the whole world
    end)

    it("the route section's map button fits the whole route in the map, and stops following", function()
        ns.Route_Add(At(0.5, 0.1)) -- 800 yards north
        ns.Route_Add(At(0.1, 0.1)) -- then 800 west
        local s = open()
        ns.Panel_Frame().overview:Click()
        local view = ns.Screen_View()
        assert.is_false(ns.Screen_IsFollowing())
        assert.near((400 - 80) / (800 * 1.2), view.scale, 1e-6) -- clear of the buttons down each side
        assert.near(At(0.3, 0.3).x, view.x, 1e-6) -- the middle of the player and both stops
        assert.near(At(0.3, 0.3).y, view.y, 1e-6)
        assert.is_true(s.controls.center:IsEnabled())
    end)

    it("a click on a leg under the map fits just that leg in the map", function()
        ns.Route_Add(At(0.5, 0.1)) -- 800 yards north
        ns.Route_Add(At(0.1, 0.1)) -- then 800 west
        local s = open()
        local second = WowMock.Find(function(f) return f.legIndex == 2 and f:IsShown() end)
        assert.is_not_nil(second)
        second:Click()
        local view = ns.Screen_View()
        assert.is_false(ns.Screen_IsFollowing())
        assert.near((400 - 80) / (800 * 1.2), view.scale, 1e-6)
        assert.near(At(0.3, 0.1).x, view.x, 1e-6) -- the middle of that leg only, not the player's
        assert.near(At(0.3, 0.1).y, view.y, 1e-6)
        assert.is_true(s.controls.center:IsEnabled())
    end)

    it("a leg of a few steps is still shown with some ground round it", function()
        ns.Route_Add(At(0.5, 0.49)) -- 20 yards
        open()
        WowMock.Find(function(f) return f.legIndex == 1 and f:IsShown() end):Click()
        assert.is_true(ns.Screen_View().scale <= (400 - 80) / (250 * 1.2) + 1e-9)
    end)

    it("dragging stops following; Center follows again", function()
        local s = open()
        WowMock.cursor = { 100, 100 }
        s.map._scripts.OnMouseDown(s.map, "LeftButton")
        WowMock.cursor = { 140, 100 }
        Elapse(0.05)
        assert.is_false(ns.Screen_IsFollowing())
        assert.is_true(s.controls.center:IsEnabled())
        local view = ns.Screen_View()
        assert.near(-1000 + 40 / view.scale, view.y, 1e-6) -- dragged right: the view moved west (+y)
        s.map._scripts.OnMouseUp(s.map, "LeftButton")
        StandAt(0.6, 0.6)
        Elapse(0.05)
        assert.near(-1000 + 40 / view.scale, view.y, 1e-6) -- exploring: the player's moves don't move it
        s.controls.center:Click()
        assert.is_true(ns.Screen_IsFollowing())
        assert.is_false(s.controls.center:IsEnabled()) -- following: nothing to center
        assert.are.equal(At(0.6, 0.6).y, ns.Screen_View().y)
    end)

    it("Alt-click adds a stop where clicked, named after its zone", function()
        local s = open()
        WowMock.alt = true
        WowMock.cursor = { 100, 100 } -- the map's center (the simulation puts every frame's center there)
        s.map._scripts.OnMouseDown(s.map, "LeftButton")
        local stop = ns.Route_Stops()[1]
        assert.are.equal("Testland (50, 50)", stop.title)
        assert.are.equal(At(0.5, 0.5).x, stop.x)
    end)

    it("heading up turns the map with the player; the arrow then points up", function()
        local s = open()
        WowMock.facing = 1
        s.controls.heading:Click()
        ns.Screen_Update()
        assert.are.equal(-1, ns.Screen_View().angle)
        assert.are.equal(0, s.player.arrow._set.SetRotation[1])
        assert.are.equal("Heading up", s.controls.heading.tip)
        assert.are.equal("Interface\\Minimap\\MinimapArrow", s.controls.heading.iconSpec.texture)
        s.controls.heading:Click()
        ns.Screen_Update()
        assert.are.equal(1, s.player.arrow._set.SetRotation[1])
    end)

    it("inside an instance it keeps the last view", function()
        local s = open()
        WowMock.pos = nil
        ns.Screen_Update()
        assert.is_true(s:IsShown())
        assert.are.equal(At(0.5, 0.5).x, ns.Screen_View().x)
    end)

    describe("both continents", function()
        it("puts Kalimdor west of the Eastern Kingdoms, and finds a point's continent back", function()
            local ex, ey = ns.ToAtlas(At(0.5, 0.5))
            local kx, ky = ns.ToAtlas(At(0.5, 0.5, 1))
            assert.is_true(ky > ey + 20000) -- west is +y
            ns.MINIMAP_TILES[1] = { [3333] = 1 }
            local p = ns.FromAtlas(kx, ky)
            assert.are.equal(1, p.c)
            assert.near(At(0.5, 0.5, 1).x, p.x, 1e-6)
            assert.are.equal(0, ns.FromAtlas(ex, ey).c)
        end)

        it("draws the other continent's tiles when the view reaches it", function()
            ns.MINIMAP_TILES[1] = { [3333] = 777 }
            local s = open()
            local kx, ky = ns.ToAtlas(At(0.5, 0.5, 1))
            WowMock.cursor = { 0, 0 }
            s.map._scripts.OnMouseDown(s.map, "LeftButton")
            -- drag the view all the way to Kalimdor
            local view = ns.Screen_View()
            WowMock.cursor = { (ky - view.y) * view.scale, (view.x - kx) * view.scale } -- drag right (west) and up (south)
            Elapse(0.05)
            s.map._scripts.OnMouseUp(s.map, "LeftButton")
            assert.is_not_nil(WowMock.Find(function(f) return f.fileID == 777 and f:IsShown() end))
            assert.is_nil(WowMock.Find(function(f) return f.fileID == 503333 and f:IsShown() end))
            assert.near(kx, view.x, 1e-6)
        end)

        it("draws the hearthstone's jump to the other continent", function()
            StandAt(0.5, 0.5, 1)
            BindHere("Far Inn")
            StandAt(0.5, 0.5)
            ns.Route_Add(At(0.5, 0.4, 1))
            local s = open()
            local lines = WowMock.FindAll(function(f) return f._kind == "Line" and f._parent == s.overlay and f:IsShown() end)
            assert.are.same({ 0.79, 0.55, 1, 0.7 }, lines[1]._set.SetColorTexture) -- the jump home, solid; the walk after it faint
        end)

        it("zoomed out, the drawn map takes over from the tiles; the canvas is moved and scaled, not each piece", function()
            ns.MAP_OVERLAYS = { [100] = { { 256, 256, 373, 206, 77, { 11 } } } }
            local s = open()
            s.map._scripts.OnMouseWheel(s.map, -3) -- 2344 yards across: tiles only
            assert.is_false(s.drawnLayer:IsShown())
            s.map._scripts.OnMouseWheel(s.map, -2) -- 3662: the drawn map fading in over the tiles
            assert.is_true(s.drawnLayer:IsShown())
            assert.is_true(s.tilesLayer:IsShown())
            local alpha = s.drawnLayer:GetAlpha()
            assert.is_true(alpha > 0 and alpha < 1)
            for _ = 1, 20 do s.map._scripts.OnMouseWheel(s.map, -1) end
            assert.are.equal(1, s.drawnLayer:GetAlpha())
            assert.is_false(s.tilesLayer:IsShown()) -- thousands of tiles far out: not drawn at all
            local piece = WowMock.Find(function(f) return f.piece and f._parent == s.drawnLayer end)
            assert.is_not_nil(piece)
            local k = s.canvas:GetScale()
            assert.is_true(k >= 0.5 and k <= 2)
            -- panning moves only the canvas: the piece keeps its place on it
            local tile = piece
            local placed = { tile._set.SetPoint[4], tile._set.SetPoint[5] }
            local canvasBefore = s.canvas._set.SetPoint[4]
            WowMock.cursor = { 0, 0 }
            s.map._scripts.OnMouseDown(s.map, "LeftButton")
            WowMock.cursor = { 30, 0 }
            Elapse(0.05)
            s.map._scripts.OnMouseUp(s.map, "LeftButton")
            assert.are.same(placed, { tile._set.SetPoint[4], tile._set.SetPoint[5] })
            assert.are_not.equal(canvasBefore, s.canvas._set.SetPoint[4])
        end)

        it("places Zephras Isle in the sea between them, off their tiles", function()
            local ax, ay = ns.ToAtlas(ns.Point(2991, 3100, 1450))
            ns.MINIMAP_TILES = LoadAddon().MINIMAP_TILES -- the real ones
            local p = ns.FromAtlas(ax, ay)
            assert.are.equal(2991, p.c)
            assert.near(3100, p.x, 1e-6)
            assert.near(1450, p.y, 1e-6)
            for k in pairs(ns.MINIMAP_TILES[2991]) do
                local x, y = ns.TileCorner(math.floor(k / 100), k % 100)
                for _, d in ipairs({ 1, 532 }) do
                    assert.are.equal(2991, ns.FromAtlas(ns.ToAtlas(ns.Point(2991, x - d, y - d))).c)
                end
            end
            -- the open sea round it belongs to the old continents, never to the isle
            assert.are_not.equal(2991, ns.FromAtlas(ax - 6000, ay).c)
        end)

        it("lays the world's map under the tiles, and cuts the open sea off them", function()
            C_Map.GetMapArtLayers = function() return { { layerWidth = 1002, layerHeight = 668, tileWidth = 256, tileHeight = 256 } } end
            C_Map.GetMapArtLayerTextures = function()
                local files = {}
                for i = 1, 12 do files[i] = 900 + i end
                return files
            end
            local s = open()
            C_Map.GetMapArtLayers, C_Map.GetMapArtLayerTextures = nil, nil
            local pieces = WowMock.FindAll(function(f) return f.world and f._parent == s.canvas end)
            assert.are.equal(12, #pieces)
            assert.are.same({ 0, 234 / 256, 0, 156 / 256 }, pieces[12]._set.SetTexCoord) -- the corner, cut short
            assert.near(9895 - 29795, pieces[12].world.x - pieces[12].world.h * pieces[12].world.v, 1e-6)
            local masks = WowMock.FindAll(function(f) return f._kind == "MaskTexture" and f._parent == s.tilesLayer end)
            assert.are.equal(3, #masks) -- Zephras Isle's too
            -- turning with the player, the sea turns with the tiles
            WowMock.facing = 1
            s.controls.heading:Click()
            ns.Screen_Update()
            assert.are.equal(-1, pieces[1]._set.SetRotation[1])
            assert.are.equal(-1, masks[1]._set.SetRotation[1])
        end)

        it("far out, heading up gives way to north up", function()
            local s = open()
            WowMock.facing = 1
            s.controls.heading:Click()
            ns.Screen_Update()
            assert.are.equal(-1, ns.Screen_View().angle)
            for _ = 1, 20 do s.map._scripts.OnMouseWheel(s.map, -1) end
            assert.are.equal(0, ns.Screen_View().angle)
            assert.are.equal(1, s.player.arrow._set.SetRotation[1])
            assert.matches("zoomed in closer", s.controls.heading.tipLine, 1, true)
        end)

    end)

    describe("zoom", function()
        it("exploring, the wheel zooms on the spot under the mouse", function()
            local s = open()
            -- leave the player: drag a little
            WowMock.cursor = { 100, 100 }
            s.map._scripts.OnMouseDown(s.map, "LeftButton")
            WowMock.cursor = { 110, 100 }
            Elapse(0.05)
            s.map._scripts.OnMouseUp(s.map, "LeftButton")
            assert.is_false(ns.Screen_IsFollowing())
            -- the mouse 120 px right and 60 px up of the map's center (the simulation puts every center at 100, 100)
            WowMock.cursor = { 220, 160 }
            local view = ns.Screen_View()
            local bx, by = ns.ViewToWorld(view, 120, 60)
            s.map._scripts.OnMouseWheel(s.map, 1)
            local ax, ay = ns.ViewToWorld(view, 120, 60)
            assert.near(bx, ax, 1e-6)
            assert.near(by, ay, 1e-6)
            s.map._scripts.OnMouseWheel(s.map, -2)
            ax, ay = ns.ViewToWorld(view, 120, 60)
            assert.near(bx, ax, 1e-6)
            assert.near(by, ay, 1e-6)
        end)

        it("following, the wheel keeps the player in the middle", function()
            local s = open()
            WowMock.cursor = { 220, 160 }
            s.map._scripts.OnMouseWheel(s.map, 1)
            assert.is_true(ns.Screen_IsFollowing())
            assert.are.equal(At(0.5, 0.5).x, ns.Screen_View().x)
            assert.are.equal(At(0.5, 0.5).y, ns.Screen_View().y)
        end)
    end)

    describe("a stop added out of sight", function()
        local function onScreen(p)
            local ax, ay = ns.ToAtlas(p)
            return ns.ViewToScreen(ns.Screen_View(), ax, ay)
        end

        it("glides the map just far enough to show it, easing to a stop", function()
            open()
            local far = At(0.95, 0.5) -- 900 yards east: 300 px at 1/3 px a yard, past the 200 px half width
            NavegaoAPI.AddStop(100, 0.95, 0.5, "East")
            Elapse(0.1)
            local midway = onScreen(far)
            assert.is_true(midway < 300 and midway > 170)
            Elapse(0.6)
            local sx, sy = onScreen(far)
            assert.near(200 - 30, sx, 1e-6) -- 30 px inside the edge
            assert.near(0, sy, 1e-6)
            assert.is_false(ns.Screen_IsFollowing())
            assert.is_true(ns.Screen_Frame().controls.center:IsEnabled())
        end)

        it("leaves the map alone when the stop is in sight", function()
            open()
            NavegaoAPI.AddStop(100, 0.55, 0.5, "Near")
            Elapse(0.7)
            assert.is_true(ns.Screen_IsFollowing())
            assert.are.equal(At(0.5, 0.5).y, ns.Screen_View().y)
        end)

        it("a drag or Center stops the glide", function()
            local s = open()
            NavegaoAPI.AddStop(100, 0.95, 0.5, "East")
            s.controls.center:Click()
            Elapse(0.7)
            assert.is_true(ns.Screen_IsFollowing())
            assert.are.equal(At(0.5, 0.5).y, ns.Screen_View().y)
        end)
    end)

    it("the leg under way is drawn bright and solid, the others faint and dashed; a leg clicked to look at is the bright one", function()
        ns.Route_Add(At(0.5, 0.1)) -- 800 yards north
        ns.Route_Add(At(0.1, 0.1)) -- then 800 west
        local s = open()
        -- the lines drawn: how many solid (bright) and dashed (faint), and the first one's
        local function drawn()
            local solid, dashes, first = 0, 0, nil
            for _, l in ipairs(WowMock.FindAll(function(f) return f._kind == "Line" and f._parent == s.overlay and f:IsShown() end)) do
                local alpha = l._set.SetColorTexture[4]
                if alpha == 0.95 then
                    assert.are.equal(4, l._set.SetThickness[1])
                    solid = solid + 1
                else
                    assert.near(0.95 * 0.6, alpha, 1e-9)
                    assert.are.equal(3, l._set.SetThickness[1])
                    dashes = dashes + 1
                end
                first = first or alpha
            end
            return solid, dashes, first
        end
        ns.Panel_Frame().overview:Click() -- the whole route in sight
        local solid, dashes, first = drawn()
        assert.are.equal(1, solid) -- the walk north
        assert.is_true(dashes > 5) -- the walk west, in dashes
        assert.are.equal(0.95, first)
        WowMock.Find(function(f) return f.legIndex == 2 and f:IsShown() end):Click()
        solid, dashes, first = drawn()
        assert.are.equal(1, solid)
        assert.is_true(dashes > 5)
        assert.near(0.95 * 0.6, first, 1e-9) -- the walk north is the faint one now
        s.controls.center:Click() -- following again: the leg under way
        _, _, first = drawn()
        assert.are.equal(0.95, first)
    end)

    it("in the air, the blue line goes from the player to where the flight lands", function()
        OpenFlightMap({ [2] = true, [3] = true }, 1)
        StandAt(0.1, 0.12)
        local far = At(0.88, 0.9)
        ns.Route_Add(far)
        StandAt(0.5, 0.1) -- flying (UnitOnTaxi or not)
        WowMock.onTaxi = true
        local s = open()
        local lines = WowMock.FindAll(function(f) return f._kind == "Line" and f._parent == s.overlay and f:IsShown() end)
        local solid = 0
        for _, l in ipairs(lines) do if l._set.SetThickness[1] == 4 then solid = solid + 1 end end
        assert.are.equal(2, solid) -- the flight's rest (on to Charlie, then down to Bravo); the last walk is dashed
        local start = lines[1]._set.SetStartPoint
        assert.are.same({ 0, 0 }, { start[3], start[4] }) -- the player, in the middle
        assert.are.same({ 0.43, 0.72, 1, 0.95 }, lines[1]._set.SetColorTexture)
    end)

    it("shows a turning arrow while a replan goes on in the background, past a quarter of a second", function()
        local s = open()
        local left = 10
        ns.Work_Start(function() -- a long one: ten frames
            while left > 0 do
                left = left - 1
                coroutine.yield()
            end
        end)
        Elapse(0.1)
        assert.is_false(s.busy:IsShown()) -- not yet: it may be quick
        Elapse(0.2)
        assert.is_true(ns.Work_Busy())
        assert.is_true(s.busy:IsShown())
        assert.are.equal("Planning the route...", s.busy.text:GetText())
        for _ = 1, 10 do Elapse(0.05) end
        assert.is_false(ns.Work_Busy())
        assert.is_false(s.busy:IsShown())
    end)

    describe("smart zoom", function()
        local function settle()
            for _ = 1, 100 do Elapse(0.05) end
        end
        local function openSmart()
            SlashCmdList.NAVEGAO("screen")
            local s = ns.Screen_Frame()
            s.map:SetSize(400, 400)
            settle()
            return s
        end
        local function span() return 400 / ns.Screen_View().scale end

        it("frames the leg under way: the player and its end, the middle between them in the middle", function()
            ns.Route_Add(At(0.5, 0.3)) -- 400 yards north
            local s = openSmart()
            assert.near(600, span(), 1e-3)                   -- 400 yards, half as much again round them
            assert.near(At(0.5, 0.4).x, ns.Screen_View().x, 1e-3) -- 200 yards north of the player
            assert.near(At(0.5, 0.5).y, ns.Screen_View().y, 1e-6)
            assert.are.equal("on", s.controls.auto.state)
            assert.are.equal("Smart zoom", s.controls.auto.tip)
        end)

        it("heading up, a long leg is framed near enough for the map to turn", function()
            ns.SetOption("headingUp", true)
            WowMock.facing = 1
            for tx = 25, 45 do -- land all the way
                for ty = 25, 45 do ns.MINIMAP_TILES[0][tx * 100 + ty] = 500000 + tx * 100 + ty end
            end
            local s = openSmart()
            ns.Route_Set({ c = 0, x = -4000, y = -1000, title = "Far" }) -- 3000 yards south
            settle()
            assert.near(4000, span(), 1)
            assert.are.equal(-1, ns.Screen_View().angle)
            assert.is_nil(s.controls.heading.tipLine:find("|cffffd100", 1, true))
        end)

        it("a short leg is not zoomed in past 300 yards across", function()
            ns.Route_Add(At(0.5, 0.48))
            openSmart()
            assert.near(300, span(), 1e-3)
        end)

        it("a leg too long keeps the player near the edge, looking ahead", function()
            ns.MINIMAP_TILES = {} -- (land everywhere: the walk is not over the sea)
            NavegaoCharDB.stops = { { c = 0, x = -1000 + 20000, y = -1000, title = "Far north" } }
            ns.Route_Replan()
            openSmart()
            assert.near(6000, span(), 0.1)
            assert.near(-1000 + 6000 * 0.35, ns.Screen_View().x, 0.1) -- the player 15% of the map inside its edge
        end)

        it("on a map wider than tall, a long leg down the short side keeps the player in sight", function()
            ns.MINIMAP_TILES = {}
            NavegaoCharDB.stops = { { c = 0, x = -1000 - 20000, y = -1000, title = "Far south" } }
            ns.Route_Replan()
            SlashCmdList.NAVEGAO("screen")
            local s = ns.Screen_Frame()
            s.map:SetSize(460, 300)
            settle()
            local view = ns.Screen_View()
            local halfDown = 300 / 2 / view.scale -- yards from the middle to the top edge
            local playerX = -1000
            assert.is_true(math.abs(playerX - view.x) < halfDown * 0.8)
        end)

        it("glides to the new frame, never jumps", function()
            ns.Route_Add(At(0.5, 0.3))
            openSmart()
            ns.Route_Set(At(0.5, 0.1)) -- now 800 yards north: 1200 across
            Elapse(0.05)
            local mid = span()
            assert.is_true(mid > 600 and mid < 1200)
            settle()
            assert.near(1200, span(), 1)
        end)

        it("zooming by hand holds it until the next leg; Auto resumes it, and switches it off", function()
            ns.Route_Add(At(0.5, 0.3))
            ns.Route_Add(At(0.9, 0.3))
            local s = openSmart()
            s.map._scripts.OnMouseWheel(s.map, 2)
            local held = span()
            Elapse(1)
            assert.near(held, span(), 1e-6)
            assert.are.equal("held", s.controls.auto.state)
            s.controls.auto:Click()
            settle()
            assert.near(600, span(), 1)
            s.controls.auto:Click()
            assert.is_false(NavegaoCharDB.options.smartZoom)
            Elapse(0.05)
            assert.are.equal(At(0.5, 0.5).x, ns.Screen_View().x) -- off: centred on the player
            -- held, then the next leg: framing again
            s.controls.auto:Click()
            s.map._scripts.OnMouseWheel(s.map, 2)
            StandAt(0.5, 0.3) -- the first stop reached: the next leg
            Elapse(0.5)
            settle()
            assert.near(1200, span(), 1) -- the next leg, 800 yards east, framed
        end)

        it("without a route it just follows the player", function()
            openSmart()
            assert.are.equal(At(0.5, 0.5).x, ns.Screen_View().x)
        end)
    end)
end)
