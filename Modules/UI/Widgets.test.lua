dofile("setupTests.lua")

describe("Widgets", function()
    local ns
    before_each(function()
        WowMock.Reset()
        ns = NewNavegao()
    end)

    it("an icon button shows its icon, says what it does on hover, and clicks", function()
        local clicked = 0
        local b = ns.IconButton(UIParent, 20, { texture = "Interface\\Icons\\Foo", coords = ns.ICON_TRIM }, "Do it",
            function() clicked = clicked + 1 end)
        assert.are.equal("Interface\\Icons\\Foo", b.icon._set.SetTexture[1])
        assert.are.same(ns.ICON_TRIM, { b.icon._set.SetTexCoord[1], b.icon._set.SetTexCoord[2], b.icon._set.SetTexCoord[3],
            b.icon._set.SetTexCoord[4] })
        b:Click()
        assert.are.equal(1, clicked)
        local shown
        GameTooltip.SetText = function(_, text) shown = text end
        WowMock.Fire(b, "OnEnter")
        assert.are.equal("Do it", shown)
    end)

    it("changes its icon and tooltip", function()
        local b = ns.IconButton(UIParent, 20, { texture = "A" }, "One")
        b:SetIcon({ texture = "B" })
        b:SetTip("Two", "how it stands")
        assert.are.equal("B", b.icon._set.SetTexture[1])
        assert.are.equal("Two", b.tip)
        assert.are.equal("how it stands", b.tipLine)
    end)

    it("is greyed out when disabled", function()
        local b = ns.IconButton(UIParent, 20, { texture = "A" }, "One")
        WowMock.Fire(b, "OnDisable")
        assert.is_true(b.icon._set.SetDesaturated[1])
    end)
end)
