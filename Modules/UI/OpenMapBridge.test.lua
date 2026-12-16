dofile("setupTests.lua")

describe("OpenMapBridge", function()
    local ns, canvas, scroll, om, toggle, callbacks, stitched

    before_each(function()
        WowMock.Reset()
        canvas = WowMock.NewFrame("Frame", nil, WorldMapFrame)
        canvas:SetSize(1000, 1000)
        scroll = WowMock.NewFrame("ScrollFrame", nil, WorldMapFrame)
        WorldMapFrame.GetCanvas = function() return canvas end
        WorldMapFrame.ScrollContainer = scroll
        WorldMapFrame.GetMapID = function() return 100 end
        WorldMapFrame.GetNormalizedCursorPosition = function() return 0.25, 0.75 end
        WorldMapFrame._shown = false
        toggle, callbacks, stitched = nil, {}, true
        -- a stitched view where Testland (map 100) takes the right half of the canvas, its top half
        om = {
            major = 1, version = 7,
            IsStitched = function() return stitched end,
            ArtTopLevel = function() return 2100 end,
            CanvasFromWorldPos = function(c, x, y)
                local _, mx, my = ns.MapFromPoint(ns.Point(c, x, y), 100)
                if not mx then return nil end
                return 0.5 + mx / 2, my / 2
            end,
            CursorPosition = function() return 0.3, 0.4 end,
            MapAt = function() return 100 end,
            MapFromWorld = function(_, u, v) return u, v end,
            RegisterCallback = function(_, event, f) callbacks[event] = f end,
            RegisterMenuToggle = function(owner, t) toggle = { owner = owner, t = t } end,
        }
        _G.OpenMapAPI = om
        ns = NewNavegao(0.5, 0.5)
    end)

    after_each(function()
        _G.OpenMapAPI = nil
        WorldMapFrame.GetCanvas, WorldMapFrame.ScrollContainer, WorldMapFrame.GetMapID = nil, nil, nil
        WorldMapFrame.GetNormalizedCursorPosition = nil
    end)

    local function shownLines()
        return WowMock.FindAll(function(f) return f._kind == "Line" and f:IsShown() end)
    end

    it("places the route by world position on OpenMap's stitched map", function()
        ns.Route_Add(At(0.5, 0.2))
        WorldMapFrame:Show()
        local l = shownLines()[1]
        assert.are.same({ "TOPLEFT", l._parent, 750, -250 }, l._set.SetStartPoint) -- the player, at Testland's middle
        assert.are.same({ "TOPLEFT", l._parent, 750, -100 }, l._set.SetEndPoint)
        assert.is_true(l._parent:GetFrameLevel() > 2100) -- above OpenMap's art
        local mark = WowMock.Find(function(f) return f.num and f:IsShown() end)
        assert.are.same({ "CENTER", mark._parent, "TOPLEFT", 750, -100 }, mark._set.SetPoint)
    end)

    it("on Blizzard's own map, places it as before", function()
        stitched = false
        ns.Route_Add(At(0.5, 0.2))
        WorldMapFrame:Show()
        local l = shownLines()[1]
        assert.are.same({ "TOPLEFT", l._parent, 500, -500 }, l._set.SetStartPoint)
    end)

    it("Alt-click takes the zone and the spot under the cursor from OpenMap", function()
        WorldMapFrame:Show()
        WowMock.alt = true
        WowMock.Fire(scroll, "OnMouseUp", "LeftButton")
        local s = ns.Route_Stops()[1]
        assert.are.equal("Testland (30, 40)", s.title)
        assert.are.equal(At(0.3, 0.4).x, s.x)
    end)

    it("has a switch in OpenMap's menu: the route on the map, and right-click the window", function()
        assert.are.equal("Navegao", toggle.owner)
        assert.are.equal("route", toggle.t.id)
        assert.is_true(toggle.t.get())
        ns.Route_Add(At(0.5, 0.2))
        WorldMapFrame:Show()
        assert.is_true(#shownLines() > 0)
        toggle.t.set(false)
        assert.is_false(ns.Option("mapRoute", true))
        assert.are.equal(0, #shownLines())
        toggle.t.set(true)
        assert.is_true(#shownLines() > 0)
        toggle.t.onRightClick()
        assert.is_true(ns.Screen_Frame():IsShown())
    end)

    it("draws again when OpenMap's view moves", function()
        ns.Route_Add(At(0.5, 0.2))
        WorldMapFrame:Show()
        stitched = false
        callbacks.OpenMap_ViewChanged()
        assert.are.same({ "TOPLEFT", shownLines()[1]._parent, 500, -500 }, shownLines()[1]._set.SetStartPoint)
    end)

    it("ignores an OpenMap of another major version", function()
        om.major = 2
        assert.is_nil(ns.OpenMap())
        assert.is_false(ns.OpenMap_Stitched())
    end)
end)
