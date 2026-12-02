dofile("setupTests.lua")

describe("MinimapButton", function()
    local ns, button

    before_each(function()
        WowMock.Reset()
        ns = NewNavegao(0.2, 0.3)
        button = _G.NavegaoMinimapButton
    end)

    it("is made on entering the world, shown, at its angle, with Navegao's icon", function()
        assert.is_not_nil(button)
        assert.is_true(button:IsShown())
        assert.are.equal(190, ns.char.minimap.angle)
        assert.are.equal("Interface\\AddOns\\Navegao\\Icons\\Navegao.png", button.icon:GetTexture())
    end)

    it("a click shows and hides the window", function()
        local function shown() return ns.Screen_Frame() ~= nil and ns.Screen_Frame():IsShown() end
        local before = shown()
        button:Click("LeftButton")
        assert.are_not.equal(before, shown())
        button:Click("LeftButton")
        assert.are.equal(before, shown())
    end)

    it("a right click opens the options under it, and closes them", function()
        button:Click("RightButton")
        assert.is_true(ns.Options_MenuFrame():IsShown())
        assert.are.equal("TOPRIGHT", ns.Options_MenuFrame():GetPoint(1))
        button:Click("RightButton")
        assert.is_false(ns.Options_MenuFrame():IsShown())
    end)

    it("its tooltip says what to do now and what the clicks do", function()
        ns.Route_Add(At(0.6, 0.6))
        local lines = {}
        GameTooltip.AddLine = function(_, text) lines[#lines + 1] = text end
        button._scripts.OnEnter(button)
        assert.are.same({ ns.Route_Instruction(), "Left-click: show or hide the window", "Right-click: options",
            "Drag: move" }, lines)
    end)

    it("dragging moves it round the rim, and the angle is kept", function()
        WowMock.cursor = { 200, 100 } -- east of the minimap's middle (100, 100)
        button._scripts.OnDragStart(button)
        button._scripts.OnUpdate(button)
        button._scripts.OnDragStop(button)
        assert.near(0, NavegaoCharDB.minimap.angle, 0.001)
    end)

    it("/navegao minimap hides and shows it, for the character", function()
        SlashCmdList.NAVEGAO("minimap")
        assert.is_false(button:IsShown())
        assert.is_true(NavegaoCharDB.minimap.hide)
        assert.is_false(ns.Minimap_IsShown())
        SlashCmdList.NAVEGAO("minimap")
        assert.is_true(button:IsShown())
    end)
end)
