local ADDON, ns = ...
local L = ns.L

-- Entry point: the saved variables on load, what the game tells as it happens (flight maps, the hearthstone, the
-- world entered), the route redrawn wherever it shows, and /navegao.

local function print2(text)
    print("|cff5fd3f0Navegao!!|r " .. text)
end

ns.Route_OnChanged(function(route)
    ns.Arrow_Refresh(route)
    ns.Panel_Refresh()
    ns.Map_Refresh()
    ns.Screen_Update()
end)

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
for _, name in ipairs({ "TAXIMAP_OPENED", "CHAT_MSG_SYSTEM", "UNIT_SPELLCAST_SUCCEEDED" }) do
    pcall(events.RegisterEvent, events, name)
end
events:SetScript("OnEvent", function(_, event, arg1, _, arg3)
    if event == "ADDON_LOADED" then
        if arg1 ~= ADDON then return end
        ns.InitSettings()
        if TakeTaxiNode then hooksecurefunc("TakeTaxiNode", function(slot) ns.Taxi_Took(slot) end) end
    elseif event == "PLAYER_ENTERING_WORLD" then
        ns.Taxi_LoadNames()
        ns.Hearth_EnteredWorld()
        ns.Map_Hook()
        ns.Route_Replan()
        ns.Screen_Restore()
    elseif event == "TAXIMAP_OPENED" then
        ns.Taxi_MapOpened()
    elseif event == "CHAT_MSG_SYSTEM" then
        ns.Hearth_SystemMessage()
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
        ns.Hearth_SpellSucceeded(arg1, arg3)
    end
end)

local function help()
    print2(L["Commands:"])
    print("  /navegao  -  " .. L["show or hide the route window"])
    print("  /navegao screen  -  " .. L["show or hide the screen (the sat-nav's map)"])
    print("  /navegao add <x> <y> [name]  -  " .. L["add a stop on the map you are on"])
    print("  /navegao clear  -  " .. L["clear the route"])
    print("  /navegao arrow own|tomtom  -  " .. L["which arrow to use"])
    print("  " .. L["Alt-click the world map to add a stop."])
end

SLASH_NAVEGAO1 = "/navegao"
SLASH_NAVEGAO2 = "/ngo"
SlashCmdList.NAVEGAO = function(msg)
    msg = strtrim(msg or "")
    local cmd, rest = msg:match("^(%S*)%s*(.-)$")
    cmd = (cmd or ""):lower()
    if cmd == "" then
        ns.Panel_Toggle()
    elseif cmd == "screen" then
        ns.Screen_Toggle()
    elseif cmd == "clear" then
        ns.Route_Clear()
        print2(L["Route cleared."])
    elseif cmd == "add" then
        local x, y, title = rest:match("^([%d%.]+)[%s,]+([%d%.]+)%s*(.-)$")
        local map = C_Map.GetBestMapForUnit("player")
        local p = x and map and ns.PointFromMap(map, tonumber(x) / 100, tonumber(y) / 100,
            title ~= "" and title or ("%s (%s, %s)"):format((C_Map.GetMapInfo(map) or {}).name or L["Map"], x, y))
        if p and ns.Route_Add(p) then
            print2(L["Stop added: %s"]:format(p.title))
            ns.Panel_Show()
        else
            print2(L["Usage: /navegao add <x> <y> [name], with the coordinates of the map you are on."])
        end
    elseif cmd == "arrow" and (rest == "own" or rest == "tomtom") then
        ns.SetOption("arrow", rest)
        ns.Arrow_Refresh(ns.Route())
        print2(L["Arrow: %s"]:format(rest))
    else
        help()
    end
end
