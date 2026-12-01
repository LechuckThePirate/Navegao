local _, ns = ...
local L = ns.L

-- The route window (/navegao): what to do now and how long is left, the legs, and the stops in order, each with
-- buttons to move it up or down or take it out.

local WIDTH, LINE_H, MAX_LEGS = 320, 16, 10
local panel
local legLines, stopRows = {}, {}

local KIND_COLOR = { walk = "ffd100", fly = "6fb7ff", hearth = "c98cff" }
local KIND_NAME = { walk = L["On foot"], fly = L["Flight"], hearth = L["Hearthstone"] }

local function smallButton(parent, text, onClick)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(22, 18)
    b:SetText(text)
    b:SetScript("OnClick", onClick)
    return b
end

local function create()
    panel = CreateFrame("Frame", "NavegaoPanel", UIParent, "BackdropTemplate")
    panel:SetWidth(WIDTH)
    panel:SetFrameStrata("MEDIUM")
    panel:SetMovable(true)
    panel:EnableMouse(true)
    panel:SetClampedToScreen(true)
    panel:RegisterForDrag("LeftButton")
    panel:SetScript("OnDragStart", panel.StartMoving)
    panel:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, relPoint, x, y = self:GetPoint()
        ns.SetOption("panelPos", { point, relPoint, x, y })
    end)
    local pos = ns.Option("panelPos", nil)
    if pos then panel:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4]) else panel:SetPoint("RIGHT", -60, 60) end
    panel:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
    panel:SetBackdropColor(0.05, 0.05, 0.07, 0.92)
    panel:SetBackdropBorderColor(0.37, 0.83, 0.94, 1)
    tinsert(UISpecialFrames, "NavegaoPanel")

    panel.title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    panel.title:SetPoint("TOPLEFT", 12, -10)
    panel.title:SetText("|cff5fd3f0Navegao!!|r")
    local close = CreateFrame("Button", nil, panel, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", 0, 0)

    panel.now = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    panel.now:SetPoint("TOPLEFT", 12, -34)
    panel.now:SetWidth(WIDTH - 24)
    panel.now:SetJustifyH("LEFT")
    panel.now:SetWordWrap(true)
    panel.eta = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    panel.eta:SetJustifyH("LEFT")
    panel.hint = panel:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    panel.hint:SetWidth(WIDTH - 24)
    panel.hint:SetJustifyH("LEFT")
    panel.hint:SetWordWrap(true)

    panel.clear = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    panel.clear:SetSize(110, 22)
    panel.clear:SetText(L["Clear route"])
    panel.clear:SetScript("OnClick", function() ns.Route_Clear() end)
    panel.here = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    panel.here:SetSize(150, 22)
    panel.here:SetText(L["Add where I stand"])
    panel.here:SetScript("OnClick", function()
        local p = ns.PlayerPoint()
        if p then
            p.title = GetSubZoneText and GetSubZoneText() ~= "" and GetSubZoneText() or GetZoneText and GetZoneText() or nil
            ns.Route_Add(p)
        end
    end)
    panel.screen = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    panel.screen:SetSize(70, 20)
    panel.screen:SetText(L["Screen"])
    panel.screen:SetPoint("TOPRIGHT", -30, -8)
    panel.screen:SetScript("OnClick", function() ns.Screen_Toggle() end)
    panel:Hide()
end

local function legLine(i)
    local line = legLines[i]
    if not line then
        line = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        line:SetWidth(WIDTH - 24)
        line:SetJustifyH("LEFT")
        line:SetWordWrap(false)
        legLines[i] = line
    end
    return line
end

local function stopRow(i)
    local row = stopRows[i]
    if row then return row end
    row = CreateFrame("Frame", nil, panel)
    row:SetSize(WIDTH - 24, 20)
    row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.text:SetPoint("LEFT", 0, 0)
    row.text:SetPoint("RIGHT", -76, 0)
    row.text:SetJustifyH("LEFT")
    row.text:SetWordWrap(false)
    row.remove = smallButton(row, "x", function() ns.Route_Remove(row.index) end)
    row.remove:SetPoint("RIGHT", 0, 0)
    row.down = smallButton(row, "v", function() ns.Route_Move(row.index, 1) end)
    row.down:SetPoint("RIGHT", row.remove, "LEFT", -2, 0)
    row.up = smallButton(row, "^", function() ns.Route_Move(row.index, -1) end)
    row.up:SetPoint("RIGHT", row.down, "LEFT", -2, 0)
    stopRows[i] = row
    return row
end

-- Draws the window from the route (on every change, and while shown so the times stay current).
function ns.Panel_Refresh()
    if not (panel and panel:IsShown()) then return end
    local route, stops = ns.Route(), ns.Route_Stops()
    local y = -34
    if UnitOnTaxi("player") then
        panel.now:SetText(L["Flying..."])
    elseif #stops == 0 then
        panel.now:SetText(L["No route. Alt-click the world map to add a stop."])
    else
        panel.now:SetText(ns.Route_Instruction())
    end
    y = y - panel.now:GetStringHeight() - 6
    local left = ns.Route_SecondsLeft()
    panel.eta:ClearAllPoints()
    panel.eta:SetPoint("TOPLEFT", 12, y)
    panel.eta:SetText(left and #stops > 0 and L["About %s to go"]:format(ns.FormatTime(left)) or "")
    y = y - 18

    local legs = route and route.legs or {}
    for i = 1, MAX_LEGS do
        local line, leg = legLine(i), legs[i]
        if leg then
            local text = ns.Route_Instruction(leg)
            line:SetText(("|cff%s%s|r  %s  |cff999999%s|r"):format(KIND_COLOR[leg.kind], KIND_NAME[leg.kind], text,
                ns.FormatTime(leg.seconds)))
            line:ClearAllPoints()
            line:SetPoint("TOPLEFT", 12, y)
            line:Show()
            y = y - LINE_H
        else
            line:Hide()
        end
    end
    if #legs > MAX_LEGS then
        local line = legLine(MAX_LEGS)
        line:SetText(L["... and %d more"]:format(#legs - MAX_LEGS + 1))
    end
    y = y - 6

    for i = 1, math.max(#stops, #stopRows) do
        local stop = stops[i]
        local row = stopRow(i)
        if stop then
            row.index = i
            row.text:SetText(("%d. %s"):format(i, stop.title or L["stop"]))
            row.up:SetEnabled(i > 1)
            row.down:SetEnabled(i < #stops)
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", 12, y)
            row:Show()
            y = y - 22
        else
            row:Hide()
        end
    end

    local hint
    local here = ns.PlayerPoint()
    if route and route.failed then
        hint = L["No way there yet: another continent is only reached with the hearthstone for now (boats and zeppelins come soon)."]
    elseif here and not ns.TaxiSeen(here.c) then
        hint = L["Talk to a flight master once so Navegao learns which flights you know."]
    end
    panel.hint:ClearAllPoints()
    panel.hint:SetPoint("TOPLEFT", 12, y - 2)
    panel.hint:SetText(hint or "")
    if hint then y = y - panel.hint:GetStringHeight() - 8 end

    panel.clear:ClearAllPoints()
    panel.clear:SetPoint("TOPLEFT", 12, y - 4)
    panel.here:ClearAllPoints()
    panel.here:SetPoint("LEFT", panel.clear, "RIGHT", 6, 0)
    panel:SetHeight(-y + 36)
end

function ns.Panel_Toggle()
    if not panel then create() end
    panel:SetShown(not panel:IsShown())
    ns.Panel_Refresh()
end

function ns.Panel_Show()
    if not panel then create() end
    panel:Show()
    ns.Panel_Refresh()
end

function ns.Panel_Frame()
    return panel
end

local since = 0
local updater = CreateFrame("Frame")
updater:SetScript("OnUpdate", function(_, dt)
    since = since + dt
    if since < 1 then return end
    since = 0
    ns.Panel_Refresh()
end)
