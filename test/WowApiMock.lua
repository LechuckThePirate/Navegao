-- Simulation of the game's API for the tests (busted or test/busted.lua). It doesn't try to be complete:
-- it covers what the addon uses. Frames are objects that accept any method: Set* stores its arguments
-- (in frame._set), Get*/Is* return what was stored or a sensible value, Create* creates children.
-- The "game" state lives in WowMock: level, faction, where the player stands, the maps, the flight masters, etc.
-- Compatible with Lua 5.1 (the game's version and CI's).

WowMock = {}
local unpackArgs = unpack or table.unpack -- luacheck: ignore 143 (Lua 5.1 lacks it; 5.2+ has it)

local function resetState()
    WowMock.level = 20
    WowMock.faction = "Alliance"
    WowMock.class = "WARRIOR"
    WowMock.locale = nil
    WowMock.cursor = { 0, 0 }
    WowMock.printed = {}
    WowMock.frames = {}
    WowMock.hooks = {}
    WowMock.time = 0
    WowMock.onTaxi = false
    WowMock.speed = 0
    WowMock.alt = false
    WowMock.mouseDown = true        -- IsMouseButtonDown (tests that drag only fire the scripts)
    WowMock.facing = 0
    -- the player's place: world coordinates (x north, y west) and continent; nil inside an instance
    WowMock.pos = { c = 0, x = 0, y = 0 }
    -- maps: [uiMapID] = { name, mapType, c = continent, top = world x at the map's top, left = world y at its left
    -- edge, h = yards from top to bottom, w = yards from left to right }
    WowMock.maps = {}
    WowMock.playerMap = nil
    WowMock.bind = nil              -- GetBindLocation
    WowMock.hearthstones = 1        -- GetItemCount(6948)
    WowMock.hearthCooldown = { 0, 0 } -- start, duration
    WowMock.taxiNodes = {}          -- [uiMapID] = what C_TaxiMap.GetAllTaxiNodes gives
    WowMock.taxiTaken = nil         -- the slot TakeTaxiNode was called with
end
resetState()
WowMock.Reset = resetState

-- Timers: run immediately by default (tests don't wait).
C_Timer = { After = function(_, f) f() end, NewTicker = function() return { Cancel = function() end } end }

---------------------------------------------------------------------------------------------------
-- Frames
---------------------------------------------------------------------------------------------------
local frameMethods = {}

local function fire(self, name, ...)
    local s = self._scripts[name]
    if s then s(self, ...) end
    for _, h in ipairs(self._hooks[name] or {}) do h(self, ...) end
end
WowMock.Fire = fire

function frameMethods:RegisterEvent(event)
    if WowMock.unknownEvents and WowMock.unknownEvents[event] then
        error("Frame:RegisterEvent(): Attempt to register unknown event \"" .. event .. "\"")
    end
    self._events = self._events or {}
    self._events[event] = true
end
function frameMethods:UnregisterEvent(event) if self._events then self._events[event] = nil end end
function frameMethods:IsEventRegistered(event) return self._events ~= nil and self._events[event] == true end
function frameMethods:SetScript(name, f) self._scripts[name] = f end
function frameMethods:GetScript(name) return self._scripts[name] end
function frameMethods:HookScript(name, f)
    self._hooks[name] = self._hooks[name] or {}
    table.insert(self._hooks[name], f)
end
function frameMethods:Show()
    local was = self._shown
    self._shown = true
    if not was then fire(self, "OnShow") end
end
function frameMethods:Hide()
    local was = self._shown
    self._shown = false
    if was then fire(self, "OnHide") end
end
function frameMethods:SetShown(v) if v then self:Show() else self:Hide() end end
function frameMethods:IsShown() return self._shown end
function frameMethods:IsVisible()
    local f = self
    while f do
        if not f._shown then return false end
        f = f._parent
    end
    return true
end
function frameMethods:GetParent() return self._parent end
function frameMethods:SetText(s) self._text = s end
function frameMethods:GetText() return self._text end
function frameMethods:SetFormattedText(fmt, ...) self._text = fmt:format(...) end
function frameMethods:GetStringWidth() return #(self._text or "") * 6 end
function frameMethods:GetStringHeight() return 14 end
function frameMethods:SetChecked(v) self._checked = v and true or false end
function frameMethods:GetChecked() return self._checked end
function frameMethods:SetEnabled(v) self._enabled = v and true or false end
function frameMethods:Enable() self._enabled = true end
function frameMethods:Disable() self._enabled = false end
function frameMethods:IsEnabled() return self._enabled ~= false end
function frameMethods:SetAlpha(a) self._alpha = a end
function frameMethods:GetAlpha() return self._alpha or 1 end
function frameMethods:SetSize(w, h) self._w, self._h = w, h end
function frameMethods:SetWidth(w) self._w = w end
function frameMethods:SetHeight(h) self._h = h end
function frameMethods:GetWidth() return self._w or 100 end
function frameMethods:GetHeight() return self._h or 20 end
function frameMethods:GetSize() return self:GetWidth(), self:GetHeight() end
function frameMethods:SetFrameLevel(l) self._level = l end
function frameMethods:GetFrameLevel() return self._level or 1 end
function frameMethods:SetScale(s) self._scale = s end
function frameMethods:GetScale() return self._scale or 1 end
function frameMethods:GetEffectiveScale() return 1 end
function frameMethods:SetAttribute(name, value) self._attrs = self._attrs or {}; self._attrs[name] = value end
function frameMethods:GetAttribute(name) return self._attrs and self._attrs[name] end
function frameMethods:SetPoint(...) self._points = self._points or {}; table.insert(self._points, { ... }); self._set.SetPoint = { ... } end
function frameMethods:ClearAllPoints() self._points = {} end
function frameMethods:GetPoint(i) local p = self._points and self._points[i or 1]; if p then return unpackArgs(p) end end
function frameMethods:GetNumPoints() return self._points and #self._points or 0 end
function frameMethods:GetLeft() return 0 end
function frameMethods:GetTop() return 0 end
function frameMethods:GetRight() return self:GetWidth() end
function frameMethods:GetBottom() return 0 end
function frameMethods:GetCenter() return 100, 100 end
function frameMethods:GetHorizontalScroll() return self._hs or 0 end
function frameMethods:GetVerticalScroll() return self._vs or 0 end
function frameMethods:SetHorizontalScroll(v) self._hs = v end
function frameMethods:SetVerticalScroll(v) self._vs = v end
function frameMethods:SetScrollChild(child) self._scrollChild = child end
function frameMethods:IsMouseOver() return self._mouseOver or false end
function frameMethods:EnableMouse(v) self._mouse = v and true or false end
function frameMethods:IsMouseEnabled() return self._mouse or false end
function frameMethods:EnableMouseWheel(v) self._wheel = v and true or false end
function frameMethods:IsMouseWheelEnabled() return self._wheel or false end
-- child frames (not textures or font strings), as the game's GetChildren returns them
function frameMethods:GetChildren()
    local list = {}
    for _, f in ipairs(WowMock.frames) do
        if f._parent == self and f._kind ~= "Texture" and f._kind ~= "FontString" and f._kind ~= "Line"
            and f._kind ~= "MaskTexture" and f._kind ~= "AnimationGroup" then
            list[#list + 1] = f
        end
    end
    return unpackArgs(list)
end
function frameMethods:GetFontString() self._fontString = self._fontString or WowMock.NewFrame("FontString", nil, self); return self._fontString end
function frameMethods:GetNormalTexture() self._normal = self._normal or WowMock.NewFrame("Texture", nil, self); return self._normal end
function frameMethods:GetHighlightTexture() self._highlight = self._highlight or WowMock.NewFrame("Texture", nil, self); return self._highlight end
function frameMethods:GetThumbTexture() self._thumb = self._thumb or WowMock.NewFrame("Texture", nil, self); return self._thumb end
function frameMethods:Click(...) fire(self, "OnClick", ...) end
function frameMethods:GetObjectType() return self._kind end

local function methodFor(self, k)
    if frameMethods[k] then return frameMethods[k] end
    -- only methods (they start with a verb); an undefined field or child (TitleContainer, CloseButton...)
    -- is nil, as in the game
    if type(k) ~= "string" then return nil end
    local verbs = { "Set", "Get", "Is", "Has", "Can", "Create", "Register", "Unregister", "Enable", "Disable",
        "Start", "Stop", "Lock", "Unlock", "Raise", "Lower", "Play", "Add", "Clear", "Hook", "Adjust", "Update" }
    local isMethod = false
    for _, v in ipairs(verbs) do
        if k:sub(1, #v) == v and (k:len() == #v or k:sub(#v + 1, #v + 1):match("%u")) then isMethod = true break end
    end
    if not isMethod then return nil end
    if k:match("^Create") then
        return function(owner, ...)
            local kind = k:sub(7)
            if kind == "Line" or kind == "Texture" or kind == "FontString" or kind == "MaskTexture" or kind == "AnimationGroup" then
                return WowMock.NewFrame(kind, nil, owner)
            end
            return WowMock.NewFrame(kind, nil, owner)
        end
    end
    if k:match("^Set") then
        return function(owner, ...) owner._set[k] = { ... } end
    end
    if k:match("^Get") then
        return function(owner) local v = owner._set["S" .. k:sub(2)]; if v then return unpackArgs(v) end end
    end
    if k:match("^Is") or k:match("^Has") or k:match("^Can") then return function() return false end end
    -- the rest (Register*, Enable*, Start*, Stop*, Play, Lock*, Raise...): do nothing
    return function() end
end

function WowMock.NewFrame(kind, name, parent, template)
    local f = { _kind = kind, _name = name, _parent = parent, _template = template, _scripts = {}, _hooks = {},
        _set = {}, _shown = true }
    setmetatable(f, { __index = function(t, k) return methodFor(t, k) end })
    table.insert(WowMock.frames, f)
    if name then _G[name] = f end
    return f
end

CreateFrame = function(kind, name, parent, template)
    if WowMock.missingTemplates and template and WowMock.missingTemplates[template] then
        error("template no disponible: " .. template)
    end
    return WowMock.NewFrame(kind, name, parent, template)
end

-- Finds created frames: by a predicate, or the first with that text.
function WowMock.Find(pred)
    for _, f in ipairs(WowMock.frames) do
        if pred(f) then return f end
    end
end
function WowMock.FindAll(pred)
    local list = {}
    for _, f in ipairs(WowMock.frames) do
        if pred(f) then list[#list + 1] = f end
    end
    return list
end
function WowMock.FindByText(text)
    return WowMock.Find(function(f) return f._text == text end)
end
-- A button by its label or, failing that, by its tooltip (.tip: the plates say one word and the whole action on hover).
function WowMock.FindButton(textPart)
    local function has(s) return type(s) == "string" and s:find(textPart, 1, true) ~= nil end
    return WowMock.Find(function(f) return has(f._text) and f._scripts.OnClick ~= nil end)
        or WowMock.Find(function(f) return has(f.tip) and f._scripts.OnClick ~= nil end)
end

UIParent = WowMock.NewFrame("Frame", "UIParent")
Minimap = WowMock.NewFrame("Frame", "Minimap")
WorldMapFrame = WowMock.NewFrame("Frame", "WorldMapFrame")
WorldMapFrame._shown = false
GameTooltip = WowMock.NewFrame("GameTooltip", "GameTooltip")
GameTooltip_Hide = function() end
UISpecialFrames = {}

---------------------------------------------------------------------------------------------------
-- The game's functions and tables
---------------------------------------------------------------------------------------------------
strtrim = function(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
tinsert = table.insert
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
-- hooksecurefunc("Global", f) or hooksecurefunc(table, "method", f): f runs after the original
hooksecurefunc = function(a, b, c)
    local tbl, name, f = _G, a, b
    if type(a) == "table" then tbl, name, f = a, b, c end
    local original = tbl[name]
    tbl[name] = function(...)
        local r = { original(...) }
        f(...)
        return unpackArgs(r)
    end
end
print = function(...)
    local parts = {}
    for i = 1, select("#", ...) do parts[#parts + 1] = tostring((select(i, ...))) end
    table.insert(WowMock.printed, table.concat(parts, " "))
end

GetLocale = function() return WowMock.locale or "enUS" end
UnitLevel = function() return WowMock.level end
UnitFactionGroup = function() return WowMock.faction end
UnitName = function() return "Tester" end
UnitClass = function() return "Class", WowMock.class or "WARRIOR" end
UnitOnTaxi = function() return WowMock.onTaxi or false end
GetUnitSpeed = function() return WowMock.speed or 0 end
UnitPosition = function()
    local p = WowMock.pos
    if not p then return nil end
    return p.x, p.y, 0, p.c
end
GetPlayerFacing = function() return WowMock.facing end
GetTime = function() return WowMock.time or 0 end
IsAltKeyDown = function() return WowMock.alt end
IsMouseButtonDown = function() return WowMock.mouseDown end
GetCursorPosition = function() return WowMock.cursor[1], WowMock.cursor[2] end
GetZoneText = function() return "Zone" end
GetSubZoneText = function() return "" end
ERR_DEATHBIND_SUCCESS_S = "%s is now your home."
GetBindLocation = function() return WowMock.bind end
GetItemCount = function(id) return id == 6948 and WowMock.hearthstones or 0 end
GetItemCooldown = function() return WowMock.hearthCooldown[1], WowMock.hearthCooldown[2] end
TakeTaxiNode = function(slot) WowMock.taxiTaken = slot end

-- Vectors with GetXY, like the game's.
CreateVector2D = function(x, y) return { x = x, y = y, GetXY = function(self) return self.x, self.y end } end

C_Map = {
    GetMapInfo = function(id) return WowMock.maps[id] end,
    GetBestMapForUnit = function() return WowMock.playerMap end,
    GetWorldPosFromMapPos = function(id, pos)
        local m = WowMock.maps[id]
        if not (m and m.c) then return nil end
        return m.c, CreateVector2D(m.top - pos.y * m.h, m.left - pos.x * m.w)
    end,
    -- with no map asked for, the first map of that continent that holds the point
    GetMapPosFromWorldPos = function(c, pos, mapID)
        local function on(id)
            local m = WowMock.maps[id]
            if not (m and m.c == c) then return nil end
            return CreateVector2D((m.left - pos.y) / m.w, (m.top - pos.x) / m.h)
        end
        if mapID then
            local v = on(mapID)
            if v then return mapID, v end
            return nil
        end
        local ids = {}
        for id in pairs(WowMock.maps) do ids[#ids + 1] = id end
        table.sort(ids)
        for _, id in ipairs(ids) do
            local v = on(id)
            if v and v.x >= 0 and v.x <= 1 and v.y >= 0 and v.y <= 1 then return id, v end
        end
        return nil
    end,
}
C_TaxiMap = {
    GetAllTaxiNodes = function(map) return WowMock.taxiNodes[map] or {} end,
    GetTaxiNodesForMap = function() return {} end,
}
Enum = { UIMapType = { Zone = 3, Continent = 2, World = 1 } }
SlashCmdList = {}
