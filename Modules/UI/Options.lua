local _, ns = ...
local L = ns.L

-- The options drop-down (the window's "Options" button): a check per setting, kept for the character.

ns.OPTIONS = {
    { key = "followRoads", default = false, label = L["Follow roads"],
        tip = L["On foot, prefer the roads the ground has painted on it, even if a little longer."],
        changed = function() ns.Route_Replan() end },
    { key = "avoidMountains", default = true, label = L["Avoid mountains and cliffs"],
        tip = L["On foot, go round the ground too steep to climb and the open sea."],
        changed = function() ns.Route_Replan() end },
    { key = "smartZoom", default = true, label = L["Smart zoom"],
        tip = L["While following you on a route, the map frames the leg under way."],
        changed = function() ns.Screen_Update() end },
    { key = "mapRoute", default = true, label = L["Route on the world map"],
        tip = L["Draw the route and its stops on the game's world map (OpenMap's too)."],
        changed = function() ns.Map_Refresh() end },
    { key = "arrow", label = L["Use TomTom's arrow"],
        tip = L["Give TomTom each leg's end instead of showing Navegao's own arrow."],
        available = function() return TomTom ~= nil and TomTom.AddWaypoint ~= nil end,
        get = function() return ns.Option("arrow", nil) ~= "own" end,
        set = function(on) ns.SetOption("arrow", on and "tomtom" or "own") end,
        changed = function() ns.Arrow_Refresh(ns.Route()) end },
}

-- Distance units, under the checks: a click goes Automatic -> Meters -> Yards (the option "units", Geo.lua).
local UNITS = { { value = nil, name = L["Automatic"] }, { value = "m", name = L["Meters"] }, { value = "yd", name = L["Yards"] } }

local function unitsLabel()
    local unit, shown = ns.Option("units", nil), L["Automatic"]
    for _, u in ipairs(UNITS) do if u.value == unit then shown = u.name end end
    if not unit then shown = shown .. " (" .. (ns.UseMetric() and L["Meters"] or L["Yards"]) .. ")" end
    return L["Distance units: %s"]:format(shown)
end

function ns.Options_NextUnits()
    local unit, at = ns.Option("units", nil), 1
    for i, u in ipairs(UNITS) do if u.value == unit then at = i end end
    ns.SetOption("units", UNITS[at % #UNITS + 1].value)
    if ns.Screen_Update then ns.Screen_Update() end
    if ns.Arrow_Refresh then ns.Arrow_Refresh(ns.Route()) end
end

local function get(o)
    if o.get then return o.get() end
    return ns.Option(o.key, o.default)
end

local function set(o, on)
    if o.set then o.set(on) else ns.SetOption(o.key, on) end
    if o.changed then o.changed() end
end

local menu
-- Opens (or closes) the drop-down under `anchor`, its left edges lined up, or its right ones with `alignRight` (the
-- minimap button, by the screen's right edge).
function ns.Options_Menu(anchor, alignRight)
    if not menu then
        menu = CreateFrame("Frame", "NavegaoOptionsMenu", UIParent, "BackdropTemplate")
        menu:SetFrameStrata("DIALOG")
        menu:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            edgeSize = 12, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
        menu:SetBackdropColor(0.05, 0.05, 0.07, 0.97)
        menu:SetBackdropBorderColor(0.37, 0.83, 0.94, 1)
        menu:EnableMouse(true)
        menu.checks = {}
        for i, o in ipairs(ns.OPTIONS) do
            local check = CreateFrame("CheckButton", nil, menu, "UICheckButtonTemplate")
            check:SetSize(22, 22)
            check:SetPoint("TOPLEFT", 6, -6 - (i - 1) * 22)
            check.label = check:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            check.label:SetPoint("LEFT", check, "RIGHT", 2, 0)
            check.option = o
            check:SetScript("OnClick", function(self) set(self.option, self:GetChecked() and true or false) end)
            check:SetScript("OnEnter", function(self)
                GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                GameTooltip:SetText(self.option.tip, nil, nil, nil, nil, true)
                GameTooltip:Show()
            end)
            check:SetScript("OnLeave", function() GameTooltip:Hide() end)
            menu.checks[i] = check
        end
        local units = CreateFrame("Button", nil, menu)
        units:SetSize(218, 20)
        units:SetPoint("TOPLEFT", 8, -8 - #ns.OPTIONS * 22)
        units.text = units:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        units.text:SetPoint("LEFT", 2, 0)
        units.light = units:CreateTexture(nil, "HIGHLIGHT")
        units.light:SetAllPoints()
        units.light:SetColorTexture(0.37, 0.83, 0.94, 0.15)
        units:SetScript("OnClick", function(self)
            ns.Options_NextUnits()
            self.text:SetText(unitsLabel())
        end)
        units:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(L["Automatic: meters, except on US realms. Click to change."], nil, nil, nil, nil, true)
            GameTooltip:Show()
        end)
        units:SetScript("OnLeave", function() GameTooltip:Hide() end)
        menu.units = units
        menu:SetSize(230, 14 + #ns.OPTIONS * 22 + 22)
        tinsert(UISpecialFrames, "NavegaoOptionsMenu")
        menu:Hide()
    end
    if menu:IsShown() then menu:Hide() return end
    for _, check in ipairs(menu.checks) do
        local available = not check.option.available or check.option.available()
        check:SetChecked(get(check.option))
        check:SetEnabled(available)
        check.label:SetText(check.option.label .. (available and "" or ("  |cff777777(" .. L["not installed"] .. ")|r")))
    end
    menu.units.text:SetText(unitsLabel())
    menu:ClearAllPoints()
    if alignRight then
        menu:SetPoint("TOPRIGHT", anchor, "BOTTOMRIGHT", 0, -2)
    else
        menu:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -2)
    end
    menu:Show()
end

function ns.Options_MenuFrame()
    return menu
end
