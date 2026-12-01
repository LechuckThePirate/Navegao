dofile("setupTests.lua")

-- Every text the code shows (L["..."]) is translated in every locale file, and no locale file keeps a text the code
-- no longer uses.
describe("Locale", function()
    local function codeKeys()
        local keys = {}
        for _, f in ipairs(TocFiles()) do
            if not f:match("^Localization/") and not f:match("^Data/") then
                local h = assert(io.open(f))
                local text = h:read("*a")
                h:close()
                for key in text:gmatch('L%["(.-)"%]') do keys[key] = f end
            end
        end
        return keys
    end

    local LOCALES = { esES = "Localization/esES.lua" }

    for locale, file in pairs(LOCALES) do
        it(locale .. " translates every string the code uses, and only those", function()
            local strings
            _G.GetLocale = function() return locale end
            local ns = {}
            assert(loadfile("Localization/Locale.lua"))("Navegao", ns)
            local original = ns.AddLocale
            ns.AddLocale = function(locales, s) strings = s; return original(locales, s) end
            assert(loadfile(file))("Navegao", ns)
            _G.GetLocale = function() return WowMock.locale or "enUS" end
            local missing, unused = {}, {}
            local keys = codeKeys()
            for key, where in pairs(keys) do
                if not strings[key] then missing[#missing + 1] = key .. "  (" .. where .. ")" end
            end
            for key in pairs(strings) do
                if not keys[key] then unused[#unused + 1] = key end
            end
            table.sort(missing)
            table.sort(unused)
            assert.are.same({}, missing)
            assert.are.same({}, unused)
        end)
    end
end)
