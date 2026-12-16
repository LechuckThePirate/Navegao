local _, ns = ...
local L = ns.L

-- The route section, under the map in Navegao's window (Screen.lua): what to do now and how far, the time left, the
-- legs, and the stops in order, each with buttons to move it up or down or take it out. Its height follows what it
-- shows; the map above takes the rest of the window.

-- The legs show LEG_ROWS at a time and the stops STOP_ROWS; the mouse wheel over either list scrolls the rest
-- (legsFrom, stopsFrom: the first one shown).
local LINE_H, LEG_ROWS = 16, 6
local STOP_ROWS, STOP_H = 3, 22
local section
local legLines, stopRows = {}, {}
local legsFrom, stopsFrom = 1, 1

-- Makes the stop `index` one of those shown (after a move, the stop moved stays in sight).
local function showStop(index)
    if index < stopsFrom then stopsFrom = index end
    if index > stopsFrom + STOP_ROWS - 1 then stopsFrom = index - STOP_ROWS + 1 end
end

local function scrollStops(delta)
    stopsFrom = stopsFrom - delta
    ns.Panel_Refresh()
end

local function scrollLegs(delta)
    legsFrom = legsFrom - delta
    ns.Panel_Refresh()
end

local KIND_COLOR = { walk = "ffd100", fly = "6fb7ff", hearth = "c98cff", boat = "33e6cc", zeppelin = "ff8c33" }
local KIND_NAME = { walk = L["On foot"], fly = L["Flight"], hearth = L["Hearthstone"], boat = L["Boat"],
    zeppelin = L["Zeppelin"] }

local ICONS = {
    up = { texture = "Interface\\ChatFrame\\UI-ChatIcon-ScrollUp-Up", coords = { 0.2, 0.8, 0.2, 0.8 } },
    down = { texture = "Interface\\ChatFrame\\UI-ChatIcon-ScrollDown-Up", coords = { 0.2, 0.8, 0.2, 0.8 } },
    remove = { texture = "Interface\\Buttons\\UI-GroupLoot-Pass-Up" },
    clear = { texture = "Interface\\Icons\\Spell_Shadow_SacrificialShield", coords = ns.ICON_TRIM },
    overview = { texture = "Interface\\Icons\\INV_Misc_Map_01", coords = ns.ICON_TRIM },
}

-- A font string that spans the section from left to right, at `y` from its top.
local function across(fs, y)
    fs:ClearAllPoints()
    fs:SetPoint("TOPLEFT", section, "TOPLEFT", 8, y)
    fs:SetPoint("RIGHT", section, "RIGHT", -8, 0)
end

-- A thin scroll bar at the section's right edge, beside a list that shows only part of its items: the thumb says
-- where in the list the shown ones are. A click on the bar jumps there; the wheel over it scrolls. `onScroll(delta)`
-- scrolls by that many items, `onJump(first)` shows from that item on.
local BAR_W = 4
local function scrollBar(onScroll, onJump)
    local bar = CreateFrame("Frame", nil, section)
    bar:SetWidth(BAR_W)
    bar.track = bar:CreateTexture(nil, "BACKGROUND")
    bar.track:SetAllPoints()
    bar.track:SetColorTexture(0, 0, 0, 0.35)
    bar.thumb = bar:CreateTexture(nil, "ARTWORK")
    bar.thumb:SetWidth(BAR_W)
    bar.thumb:SetColorTexture(0.37, 0.83, 0.94, 0.8)
    bar:EnableMouse(true)
    bar:EnableMouseWheel(true)
    bar:SetScript("OnMouseWheel", function(_, delta) onScroll(delta) end)
    bar:SetScript("OnMouseDown", function(self)
        local top, h = self:GetTop(), self:GetHeight()
        local _, cy = GetCursorPosition()
        local scale = self:GetEffectiveScale()
        if not (top and h and h > 0 and cy and scale) then return end
        local at = math.max(0, math.min(1, (top - cy / scale) / h))
        onJump(math.floor(at * self.total - self.shown / 2 + 0.5) + 1)
    end)
    -- `y`: the list's top from the section's top; `first`, `shown`, `total`: the items shown and how many there are.
    function bar:Place(y, height, first, shown, total)
        self.shown, self.total = shown, total
        if total <= shown then
            self:Hide()
            return
        end
        self:ClearAllPoints()
        self:SetPoint("TOPRIGHT", section, "TOPRIGHT", -2, y)
        self:SetHeight(height)
        self.thumb:ClearAllPoints()
        self.thumb:SetPoint("TOP", self, "TOP", 0, -height * (first - 1) / total)
        self.thumb:SetHeight(math.max(6, height * shown / total))
        self:Show()
    end
    bar:Hide()
    return bar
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

    section.clear = ns.IconButton(section, 22, ICONS.clear, L["Clear route"], function() ns.Route_Clear() end)
    section.overview = ns.IconButton(section, 22, ICONS.overview, L["See the whole route"],
        function() ns.Screen_FitRoute() end)
    section.overview:SetPoint("LEFT", section.clear, "RIGHT", 6, 0)
    -- on the ride under way: got off it (or never on it), plan from here
    section.leaveRide = ns.IconButton(section, 14, ICONS.remove, L["Not on it any more: plan again from here"],
        function() ns.Route_LeaveRide() end)
    section.leaveRide:Hide()
    section.legsInfo = section:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    section.legsInfo:SetJustifyH("RIGHT")
    section.stopsInfo = section:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    section.stopsInfo:SetPoint("LEFT", section.overview, "RIGHT", 8, 0)
    section.stopsInfo:SetPoint("RIGHT", section, "RIGHT", -8, 0)
    section.stopsInfo:SetJustifyH("RIGHT")
    section.legsBar = scrollBar(function(delta) scrollLegs(delta) end, function(first)
        legsFrom = first
        ns.Panel_Refresh()
    end)
    section.stopsBar = scrollBar(function(delta) scrollStops(delta) end, function(first)
        stopsFrom = first
        ns.Panel_Refresh()
    end)
    return section
end

-- Each leg is a line that can be clicked: the map shows just that leg.
local function legLine(i)
    local line = legLines[i]
    if not line then
        line = CreateFrame("Button", nil, section)
        line:SetHeight(LINE_H)
        line.text = line:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        line.text:SetAllPoints()
        line.text:SetJustifyH("LEFT")
        line.text:SetWordWrap(false)
        line.light = line:CreateTexture(nil, "HIGHLIGHT")
        line.light:SetAllPoints()
        line.light:SetColorTexture(0.37, 0.83, 0.94, 0.15)
        line:SetScript("OnClick", function(self) ns.Screen_FitRoute(self.legIndex) end)
        line:EnableMouseWheel(true)
        line:SetScript("OnMouseWheel", function(_, delta) scrollLegs(delta) end)
        line:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(L["Click to see this leg on the map"])
            GameTooltip:Show()
        end)
        line:SetScript("OnLeave", function() GameTooltip:Hide() end)
        function line:SetText(s) self.text:SetText(s) end
        legLines[i] = line
    end
    return line
end

local function stopRow(i)
    local row = stopRows[i]
    if row then return row end
    row = CreateFrame("Frame", nil, section)
    row:SetHeight(20)
    row:EnableMouseWheel(true)
    row:SetScript("OnMouseWheel", function(_, delta) scrollStops(delta) end)
    row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.text:SetPoint("LEFT", 0, 0)
    row.text:SetPoint("RIGHT", -76, 0)
    row.text:SetJustifyH("LEFT")
    row.text:SetWordWrap(false)
    row.remove = ns.IconButton(row, 18, ICONS.remove, L["Remove this stop"], function() ns.Route_Remove(row.index) end)
    row.remove:SetPoint("RIGHT", 0, 0)
    row.down = ns.IconButton(row, 18, ICONS.down, L["Move down"], function()
        showStop(row.index + 1)
        ns.Route_Move(row.index, 1)
    end)
    row.down:SetPoint("RIGHT", row.remove, "LEFT", -3, 0)
    row.up = ns.IconButton(row, 18, ICONS.up, L["Move up"], function()
        showStop(row.index - 1)
        ns.Route_Move(row.index, -1)
    end)
    row.up:SetPoint("RIGHT", row.down, "LEFT", -3, 0)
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
    if ns.Route_InFlight() then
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
    local rideIndex = ns.Route_Aboard() and ns.Route_RideLeg() or nil
    section.leaveRide:Hide()
    legsFrom = math.max(1, math.min(legsFrom, #legs - LEG_ROWS + 1))
    section.legsBar:Place(y, LEG_ROWS * LINE_H, legsFrom, LEG_ROWS, #legs)
    for slot = 1, LEG_ROWS do
        local i = legsFrom + slot - 1
        local line, leg = legLine(slot), legs[i]
        if leg then
            line:SetText(("|cff%s%s|r  %s  |cff999999%s|r"):format(KIND_COLOR[leg.kind], KIND_NAME[leg.kind],
                ns.Route_Instruction(leg), ns.FormatTime(leg.seconds)))
            line.legIndex = i
            across(line, y)
            line:Show()
            if i == rideIndex then
                section.leaveRide:ClearAllPoints()
                section.leaveRide:SetPoint("RIGHT", line, "RIGHT", 0, 0)
                section.leaveRide:Show()
            end
            y = y - LINE_H
        else
            line:Hide()
        end
    end
    -- more legs than lines: which ones are shown, and that the wheel shows the rest
    local legsScroll = #legs > LEG_ROWS
    across(section.legsInfo, y)
    section.legsInfo:SetText(legsScroll and L["Legs %d-%d of %d (mouse wheel)"]:format(legsFrom,
        legsFrom + LEG_ROWS - 1, #legs) or "")
    section.legsInfo:SetShown(legsScroll)
    if legsScroll then y = y - LINE_H end
    if #legs > 0 then y = y - 4 end

    stopsFrom = math.max(1, math.min(stopsFrom, #stops - STOP_ROWS + 1))
    section.stopsBar:Place(y, STOP_ROWS * STOP_H - 2, stopsFrom, STOP_ROWS, #stops)
    for slot = 1, math.max(STOP_ROWS, #stopRows) do
        local i = stopsFrom + slot - 1
        local stop = slot <= STOP_ROWS and stops[i]
        local row = stopRow(slot)
        if stop then
            row.index = i
            row.text:SetText(("%d. %s"):format(i, stop.title or L["stop"]))
            row.up:SetEnabled(i > 1)
            row.down:SetEnabled(i < #stops)
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", section, "TOPLEFT", 8, y)
            row:SetPoint("RIGHT", section, "RIGHT", -8, 0)
            row:Show()
            y = y - STOP_H
        else
            row:Hide()
        end
    end
    -- more stops than rows: which ones are shown, and that the wheel shows the rest
    local scrolls = #stops > STOP_ROWS
    section.stopsInfo:SetText(scrolls and L["Stops %d-%d of %d (mouse wheel)"]:format(stopsFrom,
        stopsFrom + STOP_ROWS - 1, #stops) or "")
    section.stopsInfo:SetShown(scrolls)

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
    section.clear:SetShown(#stops > 0)
    section.overview:SetShown(#stops > 0)
    section:SetHeight(-y + (#stops > 0 and 34 or 8))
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
