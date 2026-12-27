-- luacheck: Lua 5.1, the game's version. Runs in CI; locally:
--   luacheck Navegao.lua Localization Modules Data/Data.test.lua Navegao.test.lua test setupTests.lua
std = "lua51"
max_line_length = 160
codes = true

exclude_files = {
    "Data/*/Taxi.lua", -- generated
    "Data/*/Minimap.lua", -- generated
    "Data/*/Overlays.lua", -- generated
    "Data/*/Steep.lua", -- generated
    "Data/*/RoadGrid.lua", -- generated
    "tools/",
    ".github/",
}

-- what the addon defines as globals
globals = {
    "NavegaoDB", "NavegaoCharDB", "NavegaoAPI",
    "SlashCmdList", "SLASH_NAVEGAO1", "SLASH_NAVEGAO2",
    "UISpecialFrames",
}

-- the game's API and frames it uses
read_globals = {
    "C_Container", "C_Map", "C_TaxiMap", "C_Timer", "CreateFrame", "CreateVector2D", "Enum", "GetCursorPosition",
    "ERR_DEATHBIND_SUCCESS_S", "GetBindLocation", "GetCurrentRegion", "GetItemCooldown", "GetItemCount", "GetLocale", "GetMouseFoci", "GetMouseFocus", "GetPlayerFacing", "GetSubZoneText", "GetTime",
    "GetZoneText", "GetUnitSpeed", "IsAltKeyDown", "IsControlKeyDown", "IsMouseButtonDown", "IsShiftKeyDown", "TakeTaxiNode", "TomTom", "UIParent", "UnitFactionGroup", "UnitLevel", "UnitOnTaxi",
    "GetCVar", "GetScreenHeight", "GetScreenWidth", "HideUIPanel", "Screenshot", "SetCVar", "ShowUIPanel", "time",
    "UnitPosition", "WorldMapFrame", "debugprofilestop", "geterrorhandler", "hooksecurefunc", "issecretvalue", "strtrim",
    "tinsert",
    "C_AreaPoiInfo", "C_DeathInfo", "C_Texture", "C_EncounterJournal", "C_QuestLog", "GameTooltip", "GetNumGroupMembers",
    "GetPOITextureCoords", "IsInRaid", "Questie", "QuestieLoader", "CompletaoAPI", "LibQuestieDB", "GetNumQuestLogEntries", "GetQuestLogTitle", "RAID_CLASS_COLORS", "UnitClass", "UnitIsUnit", "UnitName",
}

-- tests (busted): they define and change the simulated game's globals on purpose
files["**/*.test.lua"] = { std = "+busted", globals = { "_G" }, allow_defined_top = true, ignore = { "111", "112", "113", "121", "122" } }
files["setupTests.lua"] = { std = "+busted", allow_defined_top = true, ignore = { "111", "112", "113", "121", "122" } }
files["test/"] = { std = "+busted", allow_defined_top = true, ignore = { "111", "112", "113", "121", "122", "131", "212" } }
