dofile("setupTests.lua")

describe("CompletaoBridge", function()
    local ns
    local saved
    local shown

    before_each(function()
        WowMock.Reset()
        saved = _G.CompletaoAPI
        shown = {}
        _G.CompletaoAPI = {
            version = 1,
            HasQuest = function(id) return id == 7 end,
            ShowQuest = function(id) shown[#shown + 1] = id; return true end,
        }
        ns = NewNavegao(0.5, 0.5)
    end)
    after_each(function() _G.CompletaoAPI = saved end)

    it("opens a quest Completao knows", function()
        assert.is_true(ns.Completao_Has(7))
        assert.is_true(ns.Completao_ShowQuest(7))
        assert.are.same({ 7 }, shown)
    end)

    it("leaves alone a quest it doesn't know, and does nothing without Completao", function()
        assert.is_false(ns.Completao_ShowQuest(8))
        _G.CompletaoAPI = nil
        assert.is_false(ns.Completao_Has(7))
        assert.is_false(ns.Completao_ShowQuest(7))
        assert.are.same({}, shown)
    end)

    describe("on the map", function()
        local function openWithPin()
            ns.Layers_Pins = function(c)
                if c ~= 0 then return {} end
                local p = At(0.5, 0.5)
                p.pin = { title = "The Boar Hunt", texture = "x", questID = 7 }
                return { p }
            end
            SlashCmdList.NAVEGAO("screen")
            local s = ns.Screen_Frame()
            s.map:SetSize(400, 400)
            ns.Screen_Update()
            local f = WowMock.FindAll(function(f) return f.questID == 7 and f:IsShown() end)[1]
            assert.is_not_nil(f)
            return f
        end

        it("a click on a quest's pin opens it in Completao, and its tooltip says so", function()
            local f = openWithPin()
            WowMock.cursor = { 100, 100 }
            WowMock.Fire(f, "OnMouseDown", "LeftButton")
            WowMock.Fire(f, "OnMouseUp", "LeftButton")
            assert.are.same({ 7 }, shown)
            local lines = {}
            local addLine = GameTooltip.AddLine
            GameTooltip.AddLine = function(_, text) lines[#lines + 1] = text end
            WowMock.Fire(f, "OnEnter")
            GameTooltip.AddLine = addLine
            assert.matches("Completao", table.concat(lines, "\n"), 1, true)
        end)

        it("dragging the map from a pin opens nothing", function()
            local f = openWithPin()
            WowMock.cursor = { 100, 100 }
            WowMock.Fire(f, "OnMouseDown", "LeftButton")
            WowMock.cursor = { 140, 100 }
            WowMock.Fire(f, "OnMouseUp", "LeftButton")
            assert.are.same({}, shown)
        end)

        it("a press on a pin drags the map under it, without the call the game blocks in combat", function()
            local f = openWithPin()
            assert.is_nil(f._set.SetPropagateMouseClicks)
            WowMock.cursor = { 100, 100 }
            WowMock.Fire(f, "OnMouseDown", "LeftButton")
            WowMock.cursor = { 140, 100 }
            Elapse(0.05)
            assert.is_false(ns.Screen_IsFollowing())
            local y = ns.Screen_View().y
            WowMock.Fire(f, "OnMouseUp", "LeftButton")
            WowMock.cursor = { 180, 100 }
            Elapse(0.05)
            assert.are.equal(y, ns.Screen_View().y) -- let go: the map stays
        end)

        it("the drag ends with the button even if the pin never tells", function()
            local f = openWithPin()
            WowMock.cursor = { 100, 100 }
            WowMock.Fire(f, "OnMouseDown", "LeftButton")
            WowMock.cursor = { 140, 100 }
            Elapse(0.05)
            local y = ns.Screen_View().y
            WowMock.mouseDown = false
            WowMock.cursor = { 180, 100 }
            Elapse(0.05)
            assert.are.equal(y, ns.Screen_View().y)
        end)
    end)
end)
