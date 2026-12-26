dofile("setupTests.lua")

describe("MapOverlay", function()
    local ns, canvas, scroll
    before_each(function()
        WowMock.Reset()
        canvas = WowMock.NewFrame("Frame", nil, WorldMapFrame)
        canvas:SetSize(1000, 1000)
        scroll = WowMock.NewFrame("ScrollFrame", nil, WorldMapFrame)
        scroll:SetSize(1000, 1000)
        WorldMapFrame.GetCanvas = function() return canvas end
        WorldMapFrame.ScrollContainer = scroll
        WorldMapFrame.GetMapID = function() return 100 end
        WorldMapFrame.GetNormalizedCursorPosition = function() return 0.25, 0.75 end
        WorldMapFrame._shown = false
        ns = NewNavegao(0.5, 0.5)
    end)
    after_each(function()
        WorldMapFrame.GetCanvas, WorldMapFrame.ScrollContainer, WorldMapFrame.GetMapID = nil, nil, nil
        WorldMapFrame.GetNormalizedCursorPosition = nil
    end)

    local function shownLines()
        return WowMock.FindAll(function(f) return f._kind == "Line" and f:IsShown() end)
    end
    -- the solid ones: the leg under way (the others are drawn in faint dashes)
    local function solidLines()
        return WowMock.FindAll(function(f) return f._kind == "Line" and f:IsShown() and f._set.SetColorTexture[4] >= 0.6 end)
    end

    it("draws the route on the map when it opens, a line per leg and a mark per stop", function()
        ns.Route_Add(At(0.5, 0.2))
        ns.Route_Add(At(0.2, 0.2))
        WorldMapFrame:Show()
        local lines = shownLines()
        assert.are.equal(1, #solidLines())
        assert.are.same({ "TOPLEFT", lines[1]._parent, 500, -500 }, lines[1]._set.SetStartPoint)
        assert.are.same({ "TOPLEFT", lines[1]._parent, 500, -200 }, lines[1]._set.SetEndPoint)
        local marks = WowMock.FindAll(function(f) return f.num and f:IsShown() end)
        assert.are.equal(2, #marks)
    end)

    it("draws the leg under way bright and solid, the next ones faint and dashed", function()
        ns.Route_Add(At(0.5, 0.2))
        ns.Route_Add(At(0.2, 0.2)) -- 300 of the canvas's 1000 west
        WorldMapFrame:Show()
        local lines = shownLines()
        assert.are.equal(0.9, lines[1]._set.SetColorTexture[4])
        local thick = 4
        local period = thick * 5.5
        assert.are.equal(math.ceil(300 / period), #lines - 1) -- dashes along the walk west
        for i = 2, #lines do
            assert.near(0.9 * 0.6, lines[i]._set.SetColorTexture[4], 1e-9)
            local a, b = lines[i]._set.SetStartPoint, lines[i]._set.SetEndPoint
            assert.is_true(math.abs(b[3] - a[3]) <= thick * 3 + 1e-9)
        end
    end)

    it("keeps its size on the screen when the map is zoomed in, the dashes only round the view", function()
        canvas.GetEffectiveScale = function() return 8 end -- the view: 125 of the canvas's 1000, at its top left
        ns.Route_Add(At(0.1, 0.5))
        ns.Route_Add(At(0.1, 0.1))
        WorldMapFrame:Show()
        local lines = shownLines()
        assert.are.equal(4 / 8, lines[1]._set.SetThickness[1])
        assert.is_true(#lines > 1)
        for i = 2, #lines do
            assert.are.equal(3 / 8, lines[i]._set.SetThickness[1])
            assert.is_true(-lines[i]._set.SetStartPoint[4] <= 250 + 1e-6)
        end
        local mark = WowMock.Find(function(f) return f.num and f:IsShown() end)
        assert.are.equal(1 / 8, mark:GetScale())
        assert.near(800, mark._set.SetPoint[4], 1e-6) -- 100 of the canvas, in the mark's own scale
        assert.near(-4000, mark._set.SetPoint[5], 1e-6)
    end)

    it("leaves out what is on another continent", function()
        ns.Route_Add(At(0.5, 0.2))
        ns.Route_Add(At(0.5, 0.5, 1)) -- no way there: no legs to it either
        WorldMapFrame:Show()
        assert.are.equal(1, #shownLines())
    end)

    it("draws a flight through each of its stops", function()
        OpenFlightMap({ [2] = true, [3] = true }, 1)
        StandAt(0.1, 0.1)
        ns.Route_Add(At(0.88, 0.9))
        WorldMapFrame:Show()
        assert.are.equal(2, #solidLines()) -- two flight legs (the last walk, dashed)
    end)

    it("Alt-click on the map adds a stop there", function()
        WorldMapFrame:Show()
        WowMock.alt = true
        WowMock.Fire(scroll, "OnMouseUp", "LeftButton")
        local s = ns.Route_Stops()[1]
        assert.are.equal("Testland (25, 75)", s.title)
        assert.are.equal(At(0.25, 0.75).x, s.x)
    end)

    it("a plain click adds nothing", function()
        WorldMapFrame:Show()
        WowMock.Fire(scroll, "OnMouseUp", "LeftButton")
        assert.are.equal(0, #ns.Route_Stops())
    end)
end)
