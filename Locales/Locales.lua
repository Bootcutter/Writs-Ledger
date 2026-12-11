local _, ns = ...

-- The addon's own text in the player's language.
--
-- The keys are the English texts themselves: code writes L["Hide completed"]
-- or L["%d of %d done."]:format(...). A text a language file does not have
-- shows in English, so a partial translation is always safe.
--
-- Files in this folder:
--   Locales.lua  this file: ns.L and ns.NewLocale (load first)
--   enUS.lua     every text, as the list translators work from
--   deDE.lua ... one file per language: copy enUS.lua, rename it to the game's
--                locale code (GetLocale(): deDE, frFR, esES, zhTW, zhCN, ...),
--                and replace each `true` with the translation. Add the file to
--                WritsLedger.toc after enUS.lua.
--
-- Item and zone names do not belong here: they come from the game itself
-- (ns.LocalName in Core.lua).

local languages = {} -- locale code -> { [English text] = translation }
ns.languages = languages

-- Registers a language file. In enUS.lua the values are `true` (the key is the text).
function ns.NewLocale(code, texts)
    languages[code] = texts
end

-- The language the text is shown in: the one picked with /wledger locale
-- (saved, ns.textLocale) or the game's.
function ns.TextLocale()
    return ns.textLocale or (GetLocale and GetLocale()) or "enUS"
end

ns.L = setmetatable({}, {
    __index = function(_, key)
        local texts = languages[ns.TextLocale()]
        local text = texts and texts[key]
        if type(text) == "string" and text ~= "" then return text end
        return key
    end,
})

-- Lower case for searching and sorting. Lua's lower() only knows A-Z; this
-- also lowers Cyrillic (А-Я, Ё) and Latin-1 letters (Ä, Ö, Ü, É...), so
-- "сере" finds "Серебряная" and "äxte" finds "Äxte". Chinese has no case.
function ns.Lower(text)
    if type(text) ~= "string" then return text end
    text = text:lower()
    text = text:gsub("\208([\144-\159])", function(c) return "\208" .. string.char(c:byte() + 32) end) -- А-П
    text = text:gsub("\208([\160-\175])", function(c) return "\209" .. string.char(c:byte() - 32) end) -- Р-Я
    text = text:gsub("\208\129", "\209\145") -- Ё
    text = text:gsub("\195([\128-\150\152-\158])", function(c) return "\195" .. string.char(c:byte() + 32) end) -- À-Þ, not ×
    return text
end

-- How many of the texts in enUS.lua the active language has: translated, total.
function ns.TextCoverage()
    local english, texts = languages.enUS or {}, languages[ns.TextLocale()]
    local translated, total = 0, 0
    for key in pairs(english) do
        total = total + 1
        if ns.TextLocale():sub(1, 2) == "en" or (texts and type(texts[key]) == "string") then
            translated = translated + 1
        end
    end
    return translated, total
end
