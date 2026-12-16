local _, ns = ...

-- Navegao's buttons are icons, each saying what it does in a tooltip: a square of dark glass with the icon inside,
-- lit under the mouse, pressed down a pixel, greyed out when disabled.
--
-- An icon is { texture = path | fileID, coords = { l, r, t, b }, atlas = name, rotation = radians, color = { r, g, b } }.

local ICON_TRIM = { 0.08, 0.92, 0.08, 0.92 } -- the border of the game's spell and item icons, cut off
ns.ICON_TRIM = ICON_TRIM

local function showTip(self)
    if not self.tip then return end
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOMLEFT")
    GameTooltip:SetText(self.tip, 1, 1, 1)
    if self.tipLine then GameTooltip:AddLine(self.tipLine, nil, nil, nil, true) end
    GameTooltip:Show()
end

local function setIcon(self, icon)
    local t = self.icon
    icon = icon or {}
    if icon.atlas and t.SetAtlas then
        t:SetTexCoord(0, 1, 0, 1)
        t:SetAtlas(icon.atlas)
    else
        t:SetTexture(icon.texture)
        local cd = icon.coords
        if cd then t:SetTexCoord(cd[1], cd[2], cd[3], cd[4]) else t:SetTexCoord(0, 1, 0, 1) end
    end
    t:SetRotation(icon.rotation or 0)
    local c = icon.color
    t:SetVertexColor(c and c[1] or 1, c and c[2] or 1, c and c[3] or 1)
    self.iconSpec = icon
end

-- The tooltip: its title and, under it, a line that can say how things stand ("on", "off"...).
local function setTip(self, tip, line)
    self.tip, self.tipLine = tip, line
    if GameTooltip:IsOwned(self) then showTip(self) end
end

-- A button `size` pixels square showing `icon`, saying `tip` on hover.
function ns.IconButton(parent, size, icon, tip, onClick)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(size, size)
    b.bg = b:CreateTexture(nil, "BACKGROUND")
    b.bg:SetAllPoints()
    b.bg:SetColorTexture(0.02, 0.06, 0.08, 0.7)
    b.edge = b:CreateTexture(nil, "BORDER")
    b.edge:SetPoint("TOPLEFT", -1, 1)
    b.edge:SetPoint("BOTTOMRIGHT", 1, -1)
    b.edge:SetColorTexture(0.37, 0.83, 0.94, 0.45)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetPoint("TOPLEFT", 2, -2)
    b.icon:SetPoint("BOTTOMRIGHT", -2, 2)
    b.light = b:CreateTexture(nil, "HIGHLIGHT")
    b.light:SetAllPoints()
    b.light:SetColorTexture(0.37, 0.83, 0.94, 0.25)
    b.SetIcon, b.SetTip = setIcon, setTip
    b:SetIcon(icon)
    b.tip = tip
    b:SetScript("OnEnter", showTip)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    b:SetScript("OnMouseDown", function(self)
        if self:IsEnabled() then self.icon:SetPoint("TOPLEFT", 3, -3) end
    end)
    b:SetScript("OnMouseUp", function(self) self.icon:SetPoint("TOPLEFT", 2, -2) end)
    b:SetScript("OnEnable", function(self) self.icon:SetDesaturated(false) self.icon:SetAlpha(1) end)
    b:SetScript("OnDisable", function(self) self.icon:SetDesaturated(true) self.icon:SetAlpha(0.4) end)
    b:SetScript("OnClick", onClick)
    return b
end

-- A dashed line: the pieces of the segment from (x1, y1) to (x2, y2) that are dashes `dash` long with `gap` between
-- them, only those inside the box (minX, minY)-(maxX, maxY), appended to `out` as { ax, ay, bx, by }. `phase`: how far
-- into a dash and its gap the segment starts, so a path of short segments keeps its rhythm; returns the phase at
-- its end. At most MAX_DASHES pieces a segment.
local MAX_DASHES = 300
function ns.Dashes(out, x1, y1, x2, y2, dash, gap, phase, minX, minY, maxX, maxY)
    local dx, dy = x2 - x1, y2 - y1
    local len = math.sqrt(dx * dx + dy * dy)
    local period = dash + gap
    if len == 0 or period <= 0 then return phase end
    -- the part of the segment inside the box (Liang-Barsky), as distances along it
    local t0, t1 = 0, 1
    for _, c in ipairs({ { -dx, x1 - minX }, { dx, maxX - x1 }, { -dy, y1 - minY }, { dy, maxY - y1 } }) do
        local p, q = c[1], c[2]
        if p == 0 then
            if q < 0 then t0 = 2 end
        else
            local r = q / p
            if p < 0 then t0 = math.max(t0, r) else t1 = math.min(t1, r) end
        end
    end
    local nextPhase = (phase + len) % period
    if t0 >= t1 then return nextPhase end
    local from, to = t0 * len, t1 * len
    local s = -phase + math.floor((from + phase) / period) * period
    local count = 0
    while s < to and count < MAX_DASHES do
        local a, b = math.max(s, from), math.min(s + dash, to)
        if b > a then
            out[#out + 1] = { x1 + dx * a / len, y1 + dy * a / len, x1 + dx * b / len, y1 + dy * b / len }
            count = count + 1
        end
        s = s + period
    end
    return nextPhase
end
