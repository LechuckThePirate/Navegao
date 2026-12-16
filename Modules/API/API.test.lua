dofile("setupTests.lua")

describe("NavegaoAPI", function()
    local ns
    before_each(function()
        WowMock.Reset()
        ns = NewNavegao(0.5, 0.5)
    end)

    it("navigates to a map's spot, with 0-1 or 0-100 coordinates", function()
        assert.are.equal(1, NavegaoAPI.version)
        assert.is_true(NavegaoAPI.NavigateTo(100, 0.25, 0.75, "Quest"))
        assert.is_true(NavegaoAPI.IsNavigating())
        assert.are.same({ { title = "Quest" } }, NavegaoAPI.GetStops())
        assert.is_true(NavegaoAPI.AddStop(100, 50, 20, "Next"))
        assert.are.same({ { title = "Quest" }, { title = "Next" } }, NavegaoAPI.GetStops())
        assert.are.equal(At(0.5, 0.2).x, ns.Route_Stops()[2].x)
        NavegaoAPI.NavigateTo(100, 10, 10, "Only")
        assert.are.equal(1, #NavegaoAPI.GetStops())
    end)

    it("navigates through several spots at once, planned once and in slices", function()
        NavegaoAPI.NavigateTo(100, 0.9, 0.9, "Old")
        local starts, start = 0, ns.Work_Start
        ns.Work_Start = function(f)
            starts = starts + 1
            assert.are.equal("Planning the route...", ns.Route_Instruction())
            return start(f)
        end
        local n = NavegaoAPI.NavigateThrough({
            { 100, 0.25, 0.75, "A" }, { 999, 0.5, 0.5, "nowhere" }, { 100, 50, 20, "B" }, "junk",
        })
        ns.Work_Start = start
        assert.are.equal(2, n)
        assert.are.equal(1, starts)
        assert.are.same({ { title = "A" }, { title = "B" } }, NavegaoAPI.GetStops())
        assert.are.equal("B", ns.Route().legs[#ns.Route().legs].to.title)
        assert.are.equal(0, NavegaoAPI.NavigateThrough({}))
        assert.are.equal(2, #NavegaoAPI.GetStops()) -- nothing given: the route stays
    end)

    it("refuses what can't be placed", function()
        assert.is_false(NavegaoAPI.NavigateTo(999, 0.5, 0.5))
        assert.is_false(NavegaoAPI.AddStop("x", 0.5, 0.5))
        assert.is_false(NavegaoAPI.IsNavigating())
    end)

    it("clears the route and opens the window", function()
        NavegaoAPI.NavigateTo(100, 0.25, 0.75)
        NavegaoAPI.Clear()
        assert.is_false(NavegaoAPI.IsNavigating())
        NavegaoAPI.ShowPanel()
        assert.is_true(ns.Panel_Frame():IsShown())
        NavegaoAPI.ShowScreen()
        assert.is_true(ns.Screen_Frame():IsShown())
        assert.is_true(ns.Panel_Frame():IsVisible()) -- one window: the map and the route under it
    end)
end)
