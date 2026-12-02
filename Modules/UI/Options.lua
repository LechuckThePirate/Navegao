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
    { key = "arrow", label = L["Use TomTom's arrow"],
        tip = L["Give TomTom each leg's end instead of showing Navegao's own arrow."],
        available = function() return TomTom ~= nil and TomTom.AddWaypoint ~= nil end,
        get = function() return ns.Option("arrow", nil) ~= "own" end,
        set = function(on) ns.SetOption("arrow", on and "tomtom" or "own") end,
        changed = function() ns.Arrow_Refresh(ns.Route()) end },
}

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
        menu:SetSize(230, 12 + #ns.OPTIONS * 22)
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
