dofile("setupTests.lua")

describe("MapOverlay", function()
    local ns, canvas, scroll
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
        ns = NewNavegao(0.5, 0.5)
    end)
    after_each(function()
        WorldMapFrame.GetCanvas, WorldMapFrame.ScrollContainer, WorldMapFrame.GetMapID = nil, nil, nil
        WorldMapFrame.GetNormalizedCursorPosition = nil
    end)

    local function shownLines()
        return WowMock.FindAll(function(f) return f._kind == "Line" and f:IsShown() end)
    end

    it("draws the route on the map when it opens, a line per leg and a mark per stop", function()
        ns.Route_Add(At(0.5, 0.2))
        ns.Route_Add(At(0.2, 0.2))
        WorldMapFrame:Show()
        local lines = shownLines()
        assert.are.equal(2, #lines)
        assert.are.same({ "TOPLEFT", lines[1]._parent, 500, -500 }, lines[1]._set.SetStartPoint)
        assert.are.same({ "TOPLEFT", lines[1]._parent, 500, -200 }, lines[1]._set.SetEndPoint)
        local marks = WowMock.FindAll(function(f) return f.num and f:IsShown() end)
        assert.are.equal(2, #marks)
    end)

    it("draws the leg under way bright and the next ones faint", function()
        ns.Route_Add(At(0.5, 0.2))
        ns.Route_Add(At(0.2, 0.2))
        WorldMapFrame:Show()
        local lines = shownLines()
        assert.are.equal(0.9, lines[1]._set.SetColorTexture[4])
        assert.near(0.9 * 0.35, lines[2]._set.SetColorTexture[4], 1e-9)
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
        assert.are.equal(3, #shownLines()) -- two flight legs and the last walk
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
