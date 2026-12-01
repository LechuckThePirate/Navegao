dofile("setupTests.lua")

describe("Layers", function()
    local ns
    local saved = {}
    local GLOBALS = { "C_QuestLog", "C_Texture", "C_AreaPoiInfo", "C_EncounterJournal", "C_DeathInfo", "GetNumGroupMembers", "IsInRaid",
        "UnitIsUnit", "UnitClass", "GetPOITextureCoords", "GameTooltip" }

    before_each(function()
        WowMock.Reset()
        for _, g in ipairs(GLOBALS) do saved[g] = _G[g] end
        ns = NewNavegao(0.5, 0.5)
        -- the Eastern Kingdoms' map is Testland's size, and Testland (100) its only zone
        WowMock.maps[1415] = { name = "Eastern Kingdoms", mapType = 2, c = 0, top = 0, left = 0, h = 2000, w = 2000 }
        C_Map.GetMapChildrenInfo = function(map) return map == 1415 and { { mapID = 100 } } or {} end
        _G.C_QuestLog = {
            GetQuestsOnMap = function(map) return map == 100 and { { questID = 7, x = 0.5, y = 0.3 } } or {} end,
            ReadyForTurnIn = function(id) return id == 7 end,
            GetTitleForQuestID = function() return "Boars" end,
        }
        _G.C_AreaPoiInfo = {
            GetAreaPOIForMap = function() return { 3 } end,
            GetAreaPOIInfo = function() return { name = "Mill", position = CreateVector2D(0.6, 0.5), atlasName = "Mill" } end,
        }
        _G.C_EncounterJournal = nil
        _G.C_DeathInfo = nil
        _G.GetNumGroupMembers = function() return 1 end
        _G.IsInRaid = function() return false end
        _G.UnitIsUnit = function() return false end
        _G.UnitClass = function() return "Mage", "MAGE" end
        _G.GameTooltip = WowMock.NewFrame("GameTooltip", "GameTooltip")
        C_TaxiMap.GetTaxiNodesForMap = function()
            return {
                { nodeID = 1, name = "Alpha", faction = 2, position = CreateVector2D(0.1, 0.1) },
                { nodeID = 4, name = "Horde Post", faction = 1, position = CreateVector2D(0.9, 0.9) },
                { nodeID = 9, name = "Neutral", faction = 0, position = CreateVector2D(0.7, 0.7) },
            }
        end
    end)
    after_each(function()
        for _, g in ipairs(GLOBALS) do _G[g] = saved[g] end
        C_Map.GetMapChildrenInfo = nil
        C_TaxiMap.GetTaxiNodesForMap = function() return {} end
    end)

    local function byLayer(pins, key)
        local out = {}
        for _, p in ipairs(pins) do if p.layer == key then out[#out + 1] = p end end
        return out
    end

    it("collects what the game's map shows, as points of the continent", function()
        local pins = ns.Layers_Pins(0)
        local quest = byLayer(pins, "quests")[1]
        assert.are.equal("Boars", quest.pin.title)
        assert.are.equal(At(0.5, 0.3).x, quest.x)
        assert.matches("ActiveQuestIcon", quest.pin.texture, 1, true) -- ready to turn in: the "?"
        assert.are.equal("Mill", byLayer(pins, "poi")[1].pin.atlas)
    end)

    it("quests in progress get the game's round \"...\", ready ones the \"?\", its atlases when the client has them", function()
        _G.C_QuestLog.ReadyForTurnIn = function() return false end
        local quest = byLayer(ns.Layers_Pins(0), "quests")[1]
        assert.matches("IncompleteQuestIcon", quest.pin.texture, 1, true)
        assert.is_nil(quest.pin.atlas)
        _G.C_Texture = { GetAtlasInfo = function(name) return name == "QuestIncomplete" and {} or nil end }
        ns.Layers_Forget()
        quest = byLayer(ns.Layers_Pins(0), "quests")[1]
        assert.are.equal("QuestIncomplete", quest.pin.atlas)
    end)

    it("shows the flight masters of the player's faction and the neutral ones, known ones in green", function()
        OpenFlightMap({}, 1)
        local taxi = byLayer(ns.Layers_Pins(0), "taxi")
        assert.are.equal(2, #taxi)
        assert.matches("Green", taxi[1].pin.texture, 1, true)
        assert.matches("Gray", taxi[2].pin.texture, 1, true)
        assert.matches("not known", taxi[2].pin.title, 1, true)
    end)

    it("shows the group's members on the same continent", function()
        local original = UnitPosition
        _G.UnitPosition = function(unit)
            if unit == "party1" then return -500, -500, 0, 0 end
            return original(unit)
        end
        local group = byLayer(ns.Layers_Pins(0), "group")
        _G.UnitPosition = original
        assert.are.equal(1, #group)
        assert.are.equal("Tester", group[1].pin.title)
    end)

    it("a layer turned off gives nothing, and the choice is kept", function()
        ns.SetLayer("quests", false)
        assert.are.equal(0, #byLayer(ns.Layers_Pins(0), "quests"))
        assert.is_false(NavegaoCharDB.options.layers.quests)
        assert.is_true(ns.LayerOn("poi"))
    end)

    it("draws the pins on the map with their tooltips", function()
        SlashCmdList.NAVEGAO("")
        local s = ns.Screen_Frame()
        s.map:SetSize(400, 400)
        ns.Screen_View().scale = 400 / 1200
        ns.Screen_Update()
        local pin = WowMock.Find(function(f) return f.layer == "quests" and f:IsShown() end)
        assert.is_not_nil(pin)
        pin._scripts.OnEnter(pin)
        assert.are.equal("Boars", GameTooltip._text)
    end)

    it("zoomed far out, only the flight masters keep their pins", function()
        SlashCmdList.NAVEGAO("")
        local s = ns.Screen_Frame()
        s.map:SetSize(400, 400)
        ns.Screen_View().scale = 400 / 1200
        ns.Screen_Update()
        local function shown(key)
            return #WowMock.FindAll(function(f) return f.layer == key and f:IsShown() end)
        end
        assert.are.equal(1, shown("quests"))
        assert.is_true(shown("taxi") > 0)
        ns.Screen_View().scale = 400 / 9000
        ns.Layers_Forget()
        ns.Screen_Update()
        assert.are.equal(0, shown("quests"))
        assert.are.equal(0, shown("poi"))
        assert.is_true(shown("taxi") > 0)
    end)

    it("the Show drop-down turns layers on and off, greying out what this client lacks", function()
        SlashCmdList.NAVEGAO("")
        local s = ns.Screen_Frame()
        s.title.show:Click()
        local menu = ns.Layers_MenuFrame()
        assert.is_true(menu:IsShown())
        local quests, dungeons
        for _, check in ipairs(menu.checks) do
            if check.layer.key == "quests" then quests = check end
            if check.layer.key == "dungeons" then dungeons = check end
        end
        assert.is_true(quests:GetChecked())
        assert.is_false(dungeons:IsEnabled()) -- no C_EncounterJournal here
        assert.matches("not in this client", dungeons.label._text, 1, true)
        quests:SetChecked(false)
        quests:Click()
        assert.is_false(ns.LayerOn("quests"))
        s.title.show:Click()
        assert.is_false(menu:IsShown())
    end)
end)
