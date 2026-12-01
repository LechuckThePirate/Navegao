local _, ns = ...
local L = ns.L

-- The route section, under the map in Navegao's window (Screen.lua): what to do now and how far, the time left, the
-- legs, and the stops in order, each with buttons to move it up or down or take it out. Its height follows what it
-- shows; the map above takes the rest of the window.

local LINE_H, MAX_LEGS = 16, 8
local section
local legLines, stopRows = {}, {}

local KIND_COLOR = { walk = "ffd100", fly = "6fb7ff", hearth = "c98cff", boat = "33e6cc", zeppelin = "ff8c33" }
local KIND_NAME = { walk = L["On foot"], fly = L["Flight"], hearth = L["Hearthstone"], boat = L["Boat"],
    zeppelin = L["Zeppelin"] }

local function smallButton(parent, text, onClick)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(22, 18)
    b:SetText(text)
    b:SetScript("OnClick", onClick)
    return b
end

-- A font string that spans the section from left to right, at `y` from its top.
local function across(fs, y)
    fs:ClearAllPoints()
    fs:SetPoint("TOPLEFT", section, "TOPLEFT", 8, y)
    fs:SetPoint("RIGHT", section, "RIGHT", -8, 0)
end

-- Builds the section inside the window, along its bottom edge.
function ns.Panel_Attach(parent)
    section = CreateFrame("Frame", nil, parent)
    section:SetPoint("BOTTOMLEFT", 4, 4)
    section:SetPoint("BOTTOMRIGHT", -4, 4)
    section:SetHeight(120)
    section.bg = section:CreateTexture(nil, "BACKGROUND")
    section.bg:SetAllPoints()
    section.bg:SetColorTexture(0.04, 0.22, 0.28, 0.55)

    section.dist = section:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    section.dist:SetPoint("TOPRIGHT", -8, -8)
    section.now = section:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    section.now:SetJustifyH("LEFT")
    section.now:SetWordWrap(true)
    section.eta = section:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    section.eta:SetJustifyH("LEFT")
    section.hint = section:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    section.hint:SetJustifyH("LEFT")
    section.hint:SetWordWrap(true)

    section.clear = CreateFrame("Button", nil, section, "UIPanelButtonTemplate")
    section.clear:SetSize(110, 22)
    section.clear:SetText(L["Clear route"])
    section.clear:SetScript("OnClick", function() ns.Route_Clear() end)
    section.here = CreateFrame("Button", nil, section, "UIPanelButtonTemplate")
    section.here:SetSize(150, 22)
    section.here:SetText(L["Add where I stand"])
    section.here:SetScript("OnClick", function()
        local p = ns.PlayerPoint()
        if p then
            p.title = GetSubZoneText and GetSubZoneText() ~= "" and GetSubZoneText() or GetZoneText and GetZoneText() or nil
            ns.Route_Add(p)
        end
    end)
    return section
end

local function legLine(i)
    local line = legLines[i]
    if not line then
        line = section:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        line:SetJustifyH("LEFT")
        line:SetWordWrap(false)
        legLines[i] = line
    end
    return line
end

local function stopRow(i)
    local row = stopRows[i]
    if row then return row end
    row = CreateFrame("Frame", nil, section)
    row:SetHeight(20)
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

-- Draws the section from the route (called with the map's every redraw).
function ns.Panel_Refresh()
    if not (section and section:IsVisible()) then return end
    local route, stops = ns.Route(), ns.Route_Stops()
    local target = ns.Route_Target()
    section.dist:SetText(target and ns.FormatDistance(ns.Distance(ns.PlayerPoint(), target)) or "")
    local y = -8
    section.now:ClearAllPoints()
    section.now:SetPoint("TOPLEFT", 8, y)
    section.now:SetPoint("RIGHT", section.dist, "LEFT", -8, 0)
    if UnitOnTaxi("player") then
        section.now:SetText(L["Flying..."])
    elseif #stops == 0 then
        section.now:SetText(L["No route. Alt-click the map to add a stop."])
    else
        section.now:SetText(ns.Route_Instruction())
    end
    y = y - math.max(section.now:GetStringHeight(), 18) - 4
    local left = ns.Route_SecondsLeft()
    across(section.eta, y)
    section.eta:SetText(left and #stops > 0 and L["About %s to go"]:format(ns.FormatTime(left)) or "")
    if section.eta:GetText() ~= "" then y = y - 16 end

    local legs = route and route.legs or {}
    for i = 1, MAX_LEGS do
        local line, leg = legLine(i), legs[i]
        if leg then
            line:SetText(("|cff%s%s|r  %s  |cff999999%s|r"):format(KIND_COLOR[leg.kind], KIND_NAME[leg.kind],
                ns.Route_Instruction(leg), ns.FormatTime(leg.seconds)))
            across(line, y)
            line:Show()
            y = y - LINE_H
        else
            line:Hide()
        end
    end
    if #legs > MAX_LEGS then legLine(MAX_LEGS):SetText(L["... and %d more"]:format(#legs - MAX_LEGS + 1)) end
    if #legs > 0 then y = y - 4 end

    for i = 1, math.max(#stops, #stopRows) do
        local stop = stops[i]
        local row = stopRow(i)
        if stop then
            row.index = i
            row.text:SetText(("%d. %s"):format(i, stop.title or L["stop"]))
            row.up:SetEnabled(i > 1)
            row.down:SetEnabled(i < #stops)
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", section, "TOPLEFT", 8, y)
            row:SetPoint("RIGHT", section, "RIGHT", -8, 0)
            row:Show()
            y = y - 22
        else
            row:Hide()
        end
    end

    local hint
    local here = ns.PlayerPoint()
    if route and route.failed then
        hint = L["No way there: no flight, boat or zeppelin you can take reaches the next stop."]
    elseif here and not ns.TaxiSeen(here.c) then
        hint = L["Talk to a flight master once so Navegao learns which flights you know."]
    end
    across(section.hint, y - 2)
    section.hint:SetText(hint or "")
    if hint then y = y - section.hint:GetStringHeight() - 8 end

    section.clear:ClearAllPoints()
    section.clear:SetPoint("TOPLEFT", 8, y - 4)
    section.here:ClearAllPoints()
    section.here:SetPoint("LEFT", section.clear, "RIGHT", 6, 0)
    section:SetHeight(-y + 34)
end

-- The window (map and route) is Navegao's one window: these open it.
function ns.Panel_Toggle()
    ns.Screen_Toggle()
end

function ns.Panel_Show()
    ns.Screen_Show()
end

function ns.Panel_Frame()
    return section
end
