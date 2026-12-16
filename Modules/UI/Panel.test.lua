dofile("setupTests.lua")

describe("Panel", function()
    local ns
    before_each(function()
        WowMock.Reset()
        ns = NewNavegao(0.5, 0.5)
    end)

    local function stop(mx, my, title)
        local p = At(mx, my)
        p.title = title
        return p
    end

    local function shownRows()
        return WowMock.FindAll(function(f) return f.index and f.up and f:IsShown() end)
    end

    it("opens and closes with /navegao, saying how to start when there is no route", function()
        SlashCmdList.NAVEGAO("")
        local panel = ns.Panel_Frame()
        assert.is_true(panel:IsVisible())
        assert.matches("Alt-click", panel.now._text, 1, true)
        SlashCmdList.NAVEGAO("")
        assert.is_false(panel:IsVisible())
    end)

    it("shows what to do now, the time left, the legs and the stops", function()
        ns.Route_Add(stop(0.5, 0.2, "North"))
        ns.Route_Add(stop(0.2, 0.2, "West"))
        ns.Panel_Show()
        local panel = ns.Panel_Frame()
        assert.are.equal("Go to North", panel.now._text)
        assert.matches("About", panel.eta._text, 1, true)
        assert.are.equal(2, #shownRows())
        assert.are.equal("1. North", shownRows()[1].text._text)
    end)

    it("shows three stops at a time, the wheel scrolls the rest, and a moved stop stays in sight", function()
        for i = 1, 5 do ns.Route_Add(stop(0.1 * i, 0.2, "S" .. i)) end
        ns.Panel_Show()
        local panel = ns.Panel_Frame()
        local function titles()
            local out = {}
            for _, r in ipairs(shownRows()) do out[#out + 1] = r.text._text end
            table.sort(out)
            return table.concat(out, ",")
        end
        assert.are.equal("1. S1,2. S2,3. S3", titles())
        assert.are.equal("Stops 1-3 of 5 (mouse wheel)", panel.stopsInfo._text)
        local row = shownRows()[1]
        row._scripts.OnMouseWheel(row, -1)
        assert.are.equal("2. S2,3. S3,4. S4", titles())
        for _ = 1, 5 do row._scripts.OnMouseWheel(row, -1) end
        assert.are.equal("3. S3,4. S4,5. S5", titles()) -- no further than the last
        -- moving the third shown (stop 5) up keeps it in sight; moving stop 3 up takes the list up with it
        local first = WowMock.Find(function(f) return f.index == 3 and f.up and f:IsShown() end)
        first.up:Click()
        assert.are.equal("S3", ns.Route_Stops()[2].title)
        assert.are.equal("2. S3,3. S2,4. S4", titles())
        for _ = 1, 5 do row._scripts.OnMouseWheel(row, 1) end
        assert.are.equal("1. S1,2. S3,3. S2", titles())
    end)

    it("shows six legs at a time and the wheel scrolls through all of them", function()
        for i = 1, 9 do ns.Route_Add(stop(0.05 + 0.1 * (i % 2), 0.1 * i, "S" .. i)) end
        ns.Panel_Show()
        local panel = ns.Panel_Frame()
        local legs = #ns.Route().legs
        assert.is_true(legs > 6)
        local function shownLegs()
            local out = {}
            for _, l in ipairs(WowMock.FindAll(function(f) return f.legIndex and f:IsShown() end)) do out[#out + 1] = l.legIndex end
            table.sort(out)
            return out
        end
        assert.are.same({ 1, 2, 3, 4, 5, 6 }, shownLegs())
        assert.are.equal(("Legs 1-6 of %d (mouse wheel)"):format(legs), panel.legsInfo._text)
        local line = WowMock.Find(function(f) return f.legIndex == 1 end)
        for _ = 1, 50 do line._scripts.OnMouseWheel(line, -1) end
        assert.are.equal(legs, shownLegs()[6])
        -- the line shown now fits its own leg
        local last = WowMock.Find(function(f) return f.legIndex == legs and f:IsShown() end)
        assert.is_not_nil(last)
    end)

    it("a thin scroll bar beside each long list shows where the items shown are, and a click on it jumps", function()
        for i = 1, 6 do ns.Route_Add(stop(0.1 * i, 0.2, "S" .. i)) end
        ns.Panel_Show()
        local panel = ns.Panel_Frame()
        local bar = panel.stopsBar
        assert.is_true(bar:IsShown())
        local h = bar:GetHeight()
        assert.near(h / 2, bar.thumb:GetHeight(), 1e-9) -- three of six
        assert.are.same({ "TOP", bar, "TOP", 0, -0 }, bar.thumb._set.SetPoint)
        -- a click at the bottom of the bar shows the last stops
        bar.GetTop = function() return 500 end
        bar.GetEffectiveScale = function() return 1 end
        WowMock.cursor = { 0, 500 - h }
        bar._scripts.OnMouseDown(bar, "LeftButton")
        assert.are.equal("Stops 4-6 of 6 (mouse wheel)", panel.stopsInfo._text)
        assert.near(-h / 2, bar.thumb._set.SetPoint[5], 1e-9)
        bar._scripts.OnMouseWheel(bar, 1)
        assert.are.equal("Stops 3-5 of 6 (mouse wheel)", panel.stopsInfo._text)
    end)

    it("no scroll bar when every item fits", function()
        ns.Route_Add(stop(0.5, 0.2, "North"))
        ns.Panel_Show()
        assert.is_false(ns.Panel_Frame().stopsBar:IsShown())
        assert.is_false(ns.Panel_Frame().legsBar:IsShown())
    end)

    it("with three stops or fewer there is nothing to scroll", function()
        ns.Route_Add(stop(0.5, 0.2, "North"))
        ns.Panel_Show()
        assert.is_false(ns.Panel_Frame().stopsInfo:IsShown())
    end)

    it("the stops' buttons move them and take them out", function()
        ns.Route_Add(stop(0.5, 0.2, "North"))
        ns.Route_Add(stop(0.2, 0.2, "West"))
        ns.Panel_Show()
        local rows = shownRows()
        assert.is_false(rows[1].up:IsEnabled())
        assert.is_false(rows[2].down:IsEnabled())
        rows[1].down:Click()
        assert.are.equal("West", ns.Route_Stops()[1].title)
        shownRows()[1].remove:Click()
        assert.are.equal(1, #ns.Route_Stops())
        assert.are.equal("1. North", shownRows()[1].text._text)
    end)

    it("asks to talk to a flight master until one was seen on this continent", function()
        ns.Route_Add(stop(0.5, 0.2, "North"))
        ns.Panel_Show()
        assert.matches("flight master", ns.Panel_Frame().hint._text, 1, true)
        OpenFlightMap({}, 1)
        ns.Panel_Refresh()
        assert.are.equal("", ns.Panel_Frame().hint._text)
    end)

    it("says why a stop on another continent can't be reached", function()
        OpenFlightMap({}, 1)
        ns.Route_Add(At(0.5, 0.5, 1))
        ns.Panel_Show()
        assert.matches("boat", ns.Panel_Frame().hint._text, 1, true)
    end)

    it("its button clears the route, and shows only when there is one", function()
        ns.Panel_Show()
        assert.is_false(ns.Panel_Frame().clear:IsShown())
        assert.is_false(ns.Panel_Frame().overview:IsShown())
        ns.Route_Add(stop(0.5, 0.2, "North"))
        ns.Panel_Refresh()
        assert.is_true(ns.Panel_Frame().clear:IsShown())
        assert.are.equal("Clear route", ns.Panel_Frame().clear.tip)
        assert.is_true(ns.Panel_Frame().overview:IsShown())
        ns.Panel_Frame().clear:Click()
        assert.are.equal(0, #ns.Route_Stops())
    end)
end)
