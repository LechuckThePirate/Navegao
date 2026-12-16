dofile("setupTests.lua")

describe("Options", function()
    local ns

    before_each(function()
        WowMock.Reset()
        ns = NewNavegao(0.2, 0.3)
        _G.NavegaoOptionsMenu = nil
    end)

    after_each(function()
        _G.GetCurrentRegion = nil
    end)

    it("the distance units go Automatic, Meters, Yards and back with a click, saying which", function()
        _G.GetCurrentRegion = function() return 3 end -- EU: meters when automatic
        ns.Options_Menu(UIParent)
        local units = ns.Options_MenuFrame().units
        assert.are.equal("Distance units: Automatic (Meters)", units.text:GetText())
        assert.are.equal("457 m", ns.FormatDistance(500))
        units:Click()
        assert.are.equal("m", ns.Option("units", nil))
        assert.are.equal("Distance units: Meters", units.text:GetText())
        units:Click()
        assert.are.equal("Distance units: Yards", units.text:GetText())
        assert.are.equal("500 yd", ns.FormatDistance(500))
        units:Click()
        assert.is_nil(ns.Option("units", nil))
        assert.are.equal("Distance units: Automatic (Meters)", units.text:GetText())
    end)
end)
