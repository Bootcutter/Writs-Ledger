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
