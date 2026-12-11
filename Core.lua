local addonName, ns = ...

-- Shared model for the writ table: the writ list (seed data merged with what
-- was learned in-game), item IDs by name, prices from Auctionator, and buying
-- through Auctionator's Shopping tab.
--
-- Auctionator's public extension API (Auctionator.API.v1) is used, plus its
-- Scan button entry point for the full scan (no public call exists). Every
-- call is guarded, so an Auctionator update cannot break this addon's window.

local CALLER = addonName

ns.WRIT_PREFIX = "Craftsman's Writ: "
ns.WRIT_SEARCH = "Craftsman's Writ"

ns.TIERS = { "Apprentice", "Journeyman", "Expert", "Artisan" }
ns.TIER_ORDER = { Apprentice = 1, Journeyman = 2, Expert = 3, Artisan = 4 }
ns.TIER_COLORS = {
    Apprentice = { 0.85, 0.85, 0.85 },
    Journeyman = { 0.12, 1.00, 0.00 },
    Expert     = { 0.00, 0.55, 1.00 },
    Artisan    = { 0.78, 0.40, 1.00 },
}
ns.UNKNOWN_COLOR = { 0.6, 0.6, 0.6 }
-- Base reputation per turn-in, before the Legacy perk Diplomat (+2% per rank,
-- up to +10%). Raised from 75/125/200 by the 2026-12-08 hotfix.
ns.TIER_REP = { Journeyman = 175, Expert = 225, Artisan = 300 }

function ns.IsSecret(value)
    return type(issecretvalue) == "function" and issecretvalue(value)
end

-- Saved data -------------------------------------------------------------------

-- WritsLedgerDB (account-wide):
--   ids[name]   = itemID, for writs and requested items, learned from bags and AH
--   writs[item] = { tier, profession, count, turnIn = { mapID, x, y, zone } }
local db

ns.writs = {}        -- list of seed entries (see Data.lua), plus writs learned in-game
ns.writsByItem = {}  -- requested item name -> entry
ns.owned = {}        -- item name -> count in your bags (writs by writ name)
ns.activeWrits = {}  -- requested item name -> true while that writ is in your quest log
ns.ahOpen = false

local seedIDs = {}   -- name -> item ID, from the seed data

-- Names can differ from the game's only in capitals (the data says
-- "Pearl-Handled Dagger", the game "Pearl-handled Dagger"). Everything that
-- reads a name from the game (bags, bank, purchases, quest log, AH) maps it
-- to our spelling with ns.CanonicalName, so lookups, saved data and the
-- shopping list all use one name. Only capitals are ignored: "X of Agility"
-- is still a different name from "X".
local byLower = {} -- lower-case name -> our spelling (requested items and writ names)

function ns.CanonicalName(name)
    if type(name) ~= "string" then return name end
    return byLower[name:lower()] or name
end

-- Game language ------------------------------------------------------------------
-- Our names (Data.lua, saved data, the shopping list) are the English ones and
-- stay the keys everywhere. On a client in another language the game's names
-- differ, so each item's name is read from the game by item ID:
--   * registered as an alias of our name, so everything that reads names from
--     the game (bags, AH, chat, tooltips) maps them to our name with
--     ns.CanonicalName, as it already does for capitals;
--   * shown in the table and sent to Auctionator searches (ns.LocalName).
-- On an English client nothing changes: our names are the game's names.
-- `/wledger lang test` makes an English client take the other path too.

local localNames = {} -- our name -> the game's name (non-English clients)

function ns.EnglishClient()
    if db and db.forceLocalNames then return false end
    local locale = GetLocale and GetLocale() or "enUS"
    return type(locale) ~= "string" or locale:sub(1, 2) == "en"
end

-- The game's name for item `itemID`, or nil while it is not loaded (asks the
-- game to load it; GET_ITEM_INFO_RECEIVED follows).
local function GameItemName(itemID)
    if type(itemID) ~= "number" then return nil end
    local name
    if C_Item and C_Item.GetItemNameByID then
        local ok, value = pcall(C_Item.GetItemNameByID, itemID)
        if ok and type(value) == "string" and not ns.IsSecret(value) and value ~= "" then name = value end
    end
    if not name and C_Item and C_Item.RequestLoadItemDataByID then
        pcall(C_Item.RequestLoadItemDataByID, itemID)
    end
    return name
end

-- Reads and registers the game's name for one of our names (a writ or a
-- requested item). Returns it, or nil while not loaded.
local function LearnLocalName(key)
    local name = localNames[key]
    if name then return name end
    name = GameItemName(ns.ItemID(key))
    if not name then return nil end
    localNames[key] = name
    if not byLower[name:lower()] then byLower[name:lower()] = key end
    return name
end

-- Our name (key) for an item ID from Data.lua or learned in-game, or nil.
local keyByID
function ns.KeyForID(itemID)
    if type(itemID) ~= "number" or not db then return nil end -- not before the data is loaded
    if not keyByID then
        keyByID = {}
        for name, id in pairs(seedIDs) do keyByID[id] = name end
        for name, id in pairs(db and db.ids or {}) do
            if not keyByID[id] and (ns.writsByItem[name] or ns.writsByItem[name:sub(#ns.WRIT_PREFIX + 1)]) then
                keyByID[id] = name
            end
        end
    end
    return keyByID[itemID]
end

-- An item ID seen in the game (bags, AH, tooltip): if it is one of ours, make
-- sure its name in this language maps to ours before the name is read.
-- Returns false while it is one of ours and its name has not loaded yet
-- (the game was asked; GET_ITEM_INFO_RECEIVED follows), else true.
function ns.NoteID(itemID)
    if ns.EnglishClient() then return true end
    local key = ns.KeyForID(itemID)
    if not key then return true end
    return LearnLocalName(key) ~= nil
end

-- True while some of our items' names in this game language have not loaded.
function ns.LocalNamesLoading()
    if ns.EnglishClient() then return false end
    local loaded, total = ns.LoadLocalNames()
    return loaded < total
end

-- The name to show and to search for: the game's name on a non-English client
-- (our name until it has loaded), else our name.
function ns.LocalName(key)
    if type(key) ~= "string" or ns.EnglishClient() then return key end
    return LearnLocalName(key) or key
end

-- The name to search the Auction House for: the game's name, or nil on a
-- non-English client while it is still loading (asked for; try again in a
-- moment). Searching our English name there would find nothing.
-- Ported from PR #1 by Arkosh744.
function ns.SearchName(key)
    if type(key) ~= "string" or ns.EnglishClient() then return key end
    if not ns.ItemID(key) then return key end -- no ID to ask the game with: our name is all there is
    return LearnLocalName(key)
end

-- Search names for a list of our names, or nil when any is still loading.
local function SearchNames(keys)
    local names = {}
    for index, key in ipairs(keys) do
        names[index] = ns.SearchName(key)
        if not names[index] then return nil end
    end
    return names
end

-- Asks the game for every writ's and requested item's name (login, and after
-- `/wledger lang`). Returns how many are loaded and how many there are.
function ns.LoadLocalNames()
    if ns.EnglishClient() then return 0, 0 end
    local loaded, total = 0, 0
    for _, entry in ipairs(ns.writs) do
        for _, key in ipairs({ ns.WRIT_PREFIX .. entry.item, entry.item }) do
            if ns.ItemID(key) then
                total = total + 1
                if LearnLocalName(key) then loaded = loaded + 1 end
            end
        end
    end
    return loaded, total
end

-- /wledger lang: the game language and how many of our items' names in it
-- have loaded, with a few examples. `test` switches the non-English path on
-- for an English client (saved), to try it without another client.
function ns.LanguageCommand(argument)
    if argument == "test" and db then
        db.forceLocalNames = not db.forceLocalNames or nil
        wipe(localNames)
        ns.Report(db.forceLocalNames and "language test on: names are read from the game by item ID, as on a non-English client."
            or "language test off.")
    end
    local locale = GetLocale and GetLocale() or "?"
    local translated, texts = ns.TextCoverage()
    ns.Report(("addon text in %s%s: %d of %d texts translated (the rest show in English). /wledger locale <code> picks another."):format(
        ns.TextLocale(), ns.textLocale and " (picked)" or "", translated, texts))
    if ns.EnglishClient() then
        ns.Report(("game language %s: English names from the built-in data. /wledger lang test tries the other path."):format(locale))
        return
    end
    local loaded, total = ns.LoadLocalNames()
    ns.Report(("game language %s%s: %d of %d item names read from the game%s."):format(locale,
        db and db.forceLocalNames and " (test)" or "", loaded, total,
        loaded < total and "; the rest load in a moment, run it again" or ""))
    local shown = 0
    for _, entry in ipairs(ns.writs) do
        local name = localNames[entry.item]
        if name and shown < 3 then
            shown = shown + 1
            print(("  %s = %s; %s"):format(entry.item, name, localNames[ns.WRIT_PREFIX .. entry.item] or "writ not loaded"))
        end
    end
    if ns.RefreshWindow then ns.RefreshWindow() end
end

-- /wledger locale deDE: shows the addon's own text in another language
-- (saved; takes effect after /reload). /wledger locale auto: the game's.
function ns.LocaleCommand(code)
    if not db then return end
    if not code or code == "" then
        ns.Report(("addon text in %s. Available: %s. /wledger locale <code> or auto, then /reload."):format(
            ns.TextLocale(), table.concat(ns.AvailableLocales(), ", ")))
        return
    end
    if code:lower() == "auto" then
        db.textLocale = nil
        ns.Report("addon text follows the game language after /reload.")
        return
    end
    for _, available in ipairs(ns.AvailableLocales()) do
        if available:lower() == code:lower() then
            db.textLocale = available
            ns.Report(("addon text in %s after /reload. Item and zone names stay in the game's language."):format(available))
            return
        end
    end
    ns.Report(("no %s texts. Available: %s."):format(code, table.concat(ns.AvailableLocales(), ", ")))
end

function ns.AvailableLocales()
    local codes = {}
    for code in pairs(ns.languages) do codes[#codes + 1] = code end
    table.sort(codes)
    return codes
end

-- Zone names: the map's own name on a non-English client.
local function MapName(mapID)
    local info = C_Map and C_Map.GetMapInfo and mapID and C_Map.GetMapInfo(mapID)
    return info and info.name
end
ns.MapName = MapName

-- `seed` is a Data.lua entry, or just { item = name } for a writ learned in-game.
local function AddWrit(seed)
    if type(seed) == "string" then seed = { item = seed } end
    local existing = ns.writsByItem[seed.item] or ns.writsByItem[ns.CanonicalName(seed.item)]
    if existing then return existing end
    ns.writs[#ns.writs + 1] = seed
    ns.writsByItem[seed.item] = seed
    byLower[seed.item:lower()] = seed.item
    byLower[(ns.WRIT_PREFIX .. seed.item):lower()] = ns.WRIT_PREFIX .. seed.item
    if seed.writID then seedIDs[ns.WRIT_PREFIX .. seed.item] = seed.writID end
    if seed.itemID then seedIDs[seed.item] = seed.itemID end
    return seed
end
ns.AddWrit = AddWrit

function ns.InitializeDatabase()
    WritsLedgerDB = type(WritsLedgerDB) == "table" and WritsLedgerDB or {}
    db = WritsLedgerDB
    db.ids = type(db.ids) == "table" and db.ids or {}
    db.writs = type(db.writs) == "table" and db.writs or {}
    if db.openMap == nil then db.openMap = true end -- click a turn-in: open the map
    -- Text language picked with /wledger locale (nil: the game's).
    ns.textLocale = type(db.textLocale) == "string" and db.textLocale or nil
    -- Before 0.2.5 one "last scan" time was shared by every realm and faction,
    -- and any AH search counted as a scan; now it is kept per price database.
    db.lastScan = nil
    -- Before 0.8.0 writs were daily and turnedIn held today's turn-ins: those
    -- are stale now that a turn-in is for good (the quest flag still counts
    -- them). Done writs are hidden once, as they can't be done again.
    if db.doneVersion ~= 2 then
        db.turnedIn = nil
        if type(db.filters) == "table" then db.filters.hideDone = true end
        db.doneVersion = 2
    end
    for _, seed in ipairs(ns.SeedWrits or {}) do AddWrit(seed) end
    -- Before 0.5.0 a writ seen in-game with other capitals than ours
    -- ("Pearl-handled Dagger") was saved as a separate writ: merge what was
    -- learned under that spelling into ours.
    local renamed = {}
    for item in pairs(db.writs) do
        local canonical = ns.CanonicalName(item)
        if canonical ~= item then renamed[item] = canonical end
    end
    for item, canonical in pairs(renamed) do
        local from, into = db.writs[item], db.writs[canonical]
        if type(from) == "table" then
            if type(into) ~= "table" then
                db.writs[canonical] = from
            else
                for key, value in pairs(from) do
                    if into[key] == nil then into[key] = value end
                end
            end
        end
        db.writs[item] = nil
    end
    -- Writs learned in-game that the seed list does not have.
    for item in pairs(db.writs) do AddWrit(item) end
    ns.DropRouteTurnIns()
end

-- Turn-ins learned before 0.2.1 could be a step on the route (e.g. a point in
-- Dun Morogh for a Searing Gorge writ), and before 0.7.0 a marker projected
-- onto another map (Mulgore for a Desolace writ). Drop those that disagree with Data.lua;
-- they are learned again, correctly, the next time the writ is in your log.
ns.TURN_IN_METHOD = 3
function ns.DropRouteTurnIns()
    for item, learned in pairs(db.writs) do
        local turnIn = type(learned) == "table" and learned.turnIn
        if type(turnIn) == "table" and turnIn.method ~= ns.TURN_IN_METHOD then
            local seed = ns.writsByItem[item]
            local expected = seed and seed.turnIn and seed.turnIn.mapID
            if expected and turnIn.mapID ~= expected then
                learned.turnIn = nil
            end
        end
    end
end

-- What was learned about one writ (created on first write).
function ns.Learned(item, create)
    if not db then return nil end
    local learned = db.writs[item]
    if not learned and create then
        learned = {}
        db.writs[item] = learned
    end
    return learned
end

function ns.WritName(entry) return ns.WRIT_PREFIX .. entry.item end

function ns.Tier(entry)
    if entry.tier then return entry.tier end
    local learned = ns.Learned(entry.item)
    return learned and learned.tier
end

-- List of professions (some writs accept either of two), or an empty list.
function ns.Professions(entry)
    return entry.professions or {}
end

-- "Alchemy" or "Alchemy / Engineering"; nil when unknown. A key: filters,
-- sorting and saved data use it. ns.ProfessionText is the same in the text language.
function ns.Profession(entry)
    local professions = ns.Professions(entry)
    if #professions == 0 then return nil end
    return table.concat(professions, " / ")
end

function ns.ProfessionText(entry)
    local professions = ns.Professions(entry)
    if #professions == 0 then return nil end
    local texts = {}
    for index, profession in ipairs(professions) do texts[index] = ns.L[profession] end
    return table.concat(texts, " / ")
end

-- Requested count and whether it is known (seen in-game or in the data).
function ns.Count(entry)
    local learned = ns.Learned(entry.item)
    local count = entry.count or (learned and learned.count)
    return count, count ~= nil
end

-- Two turn-in points are the same: same map, within 3% of its width.
local function SameTurnIn(a, b)
    if a.mapID ~= b.mapID then return false end
    local dx, dy = (a.x or 0) - (b.x or 0), (a.y or 0) - (b.y or 0)
    return dx * dx + dy * dy <= 0.03 * 0.03
end

-- Turn-in point and its source. Data.lua always wins when it has a point;
-- what your quest log showed only fills gaps. Sources:
--   "confirmed" your quest log showed this point (agreeing with the data, or
--               for a writ the data has no point for)
--   "data"      from Data.lua, not seen in your quest log yet
--   "differs"   from Data.lua, but your quest log showed another point
--               (listed by /wledger report)
-- nil when not known.
function ns.TurnIn(entry)
    local learned = ns.Learned(entry.item)
    local seen = learned and learned.turnIn
    if entry.turnIn then
        if not seen then return entry.turnIn, "data" end
        return entry.turnIn, SameTurnIn(seen, entry.turnIn) and "confirmed" or "differs"
    end
    if seen then return seen, "confirmed" end
end

-- What the game showed that disagrees with Data.lua, and what it showed for
-- writs Data.lua knows nothing about. Each line: { item, what, data, seen }
-- (data is nil for a gap). Sorted by item.
local function PointText(turnIn)
    return ("%s %.1f, %.1f"):format(ns.ZoneName(turnIn), (turnIn.x or 0) * 100, (turnIn.y or 0) * 100)
end
function ns.Differences()
    local lines, checked = {}, 0
    for _, entry in ipairs(ns.writs) do
        local learned = ns.Learned(entry.item)
        if type(learned) == "table" then
            checked = checked + 1
            local function Compare(what, data, seen, same)
                if seen == nil then return end
                if data == nil then
                    lines[#lines + 1] = { item = entry.item, what = what, seen = seen }
                elseif not same then
                    lines[#lines + 1] = { item = entry.item, what = what, data = data, seen = seen }
                end
            end
            Compare("tier", entry.tier, learned.tier, entry.tier == learned.tier)
            Compare("count", entry.count and tostring(entry.count), learned.count and tostring(learned.count),
                entry.count == learned.count)
            if learned.quest and entry.quest ~= learned.quest then
                Compare("quest", entry.quest and tostring(entry.quest), tostring(learned.quest), false)
            end
            local seen = type(learned.turnIn) == "table" and learned.turnIn
            Compare("turn-in", entry.turnIn and PointText(entry.turnIn), seen and PointText(seen),
                seen and entry.turnIn and SameTurnIn(seen, entry.turnIn))
        end
    end
    table.sort(lines, function(a, b)
        if a.item ~= b.item then return a.item < b.item end
        return a.what < b.what
    end)
    return lines, checked
end

-- Zone name of a turn-in (saved, or from the map).
function ns.ZoneName(turnIn)
    if not ns.EnglishClient() then
        local name = ns.MapName(turnIn.mapID)
        if name then return name end
    end
    if turnIn.zone then return turnIn.zone end
    return ns.MapName(turnIn.mapID) or "?"
end

-- Done writs ------------------------------------------------------------------
-- Writs are one turn-in per character now (they were daily before 0.8.0):
-- once done, a writ is gone for good on that character.

-- Keyed by the character's GUID: on Forever, UnitName/GetRealmName gave "Lil-"
-- for every "Lil-..." character, so alts shared one list.
local function CharacterKey()
    local guid = UnitGUID and UnitGUID("player")
    if type(guid) == "string" and not ns.IsSecret(guid) and guid ~= "" then return guid end
    local name = UnitName("player")
    local realm = GetRealmName and GetRealmName() or ""
    return name and (name .. "-" .. realm) or nil
end
ns.CharacterKey = CharacterKey

-- Remembers that this character turned in the writ for `item` (at this time).
function ns.MarkTurnedIn(item)
    local key = CharacterKey()
    if not db or not key or not item then return end
    db.turnedIn = type(db.turnedIn) == "table" and db.turnedIn or {}
    db.turnedIn[key] = type(db.turnedIn[key]) == "table" and db.turnedIn[key] or {}
    db.turnedIn[key][item] = time()
end

local function TurnedIn(item)
    local key = CharacterKey()
    local byChar = db and type(db.turnedIn) == "table" and key and db.turnedIn[key]
    return type(byChar) == "table" and type(byChar[item]) == "number"
end

local function QuestFlagged(questID)
    if type(questID) ~= "number" then return nil end
    local check = (C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted) or IsQuestFlaggedCompleted
    if not check then return nil end
    local ok, done = pcall(check, questID)
    if ok and type(done) == "boolean" and not ns.IsSecret(done) then return done end
end

-- True when this character has turned in this writ: the game's completion
-- flag for the writ's quest ID (built in, or learned from the quest log), or
-- a turn-in this addon saw.
function ns.Done(entry)
    if TurnedIn(entry.item) then return true end
    local learned = ns.Learned(entry.item)
    return QuestFlagged(entry.quest) or QuestFlagged(learned and learned.quest) or false
end

-- How many writs this character has done, of how many.
function ns.DoneCount()
    local done = 0
    for _, entry in ipairs(ns.writs) do
        if ns.Done(entry) then done = done + 1 end
    end
    return done, #ns.writs
end

-- The writ entry whose quest has this ID, or nil.
function ns.EntryForQuest(questID)
    if type(questID) ~= "number" then return nil end
    for _, entry in ipairs(ns.writs) do
        local learned = ns.Learned(entry.item)
        if entry.quest == questID or (learned and learned.quest == questID) then return entry end
    end
end

-- Continent of a map (Kalimdor, Eastern Kingdoms, ...): walk up the map
-- parents to the continent-type map. Cached per map.
local continentByMap = {}
local function ContinentOfMap(mapID)
    if continentByMap[mapID] ~= nil then return continentByMap[mapID] or nil end
    local continentType = Enum and Enum.UIMapType and Enum.UIMapType.Continent or 2
    local name = false
    local current, guard = mapID, 0
    while current and current ~= 0 and guard < 10 and C_Map and C_Map.GetMapInfo do
        local info = C_Map.GetMapInfo(current)
        if not info then break end
        if info.mapType == continentType then
            name = info.name
            break
        end
        current, guard = info.parentMapID, guard + 1
    end
    continentByMap[mapID] = name
    return name or nil
end

-- Continent of the writ's turn-in point; nil while the turn-in is unknown.
function ns.Continent(entry)
    local turnIn = ns.TurnIn(entry)
    if not turnIn or not turnIn.mapID then return nil end
    return ContinentOfMap(turnIn.mapID)
end

function ns.TierColor(tier)
    return ns.TIER_COLORS[tier or ""] or ns.UNKNOWN_COLOR
end

-- Item IDs ---------------------------------------------------------------------

function ns.RememberID(name, itemID)
    if not db or type(name) ~= "string" or type(itemID) ~= "number" then return end
    if db.ids[name] ~= itemID then keyByID = nil end -- ns.KeyForID rebuilds
    db.ids[name] = itemID
end

-- Item ID for an item name: saved, or from the item cache (works once the game
-- has seen the item, e.g. in bags or AH results).
function ns.ItemID(name)
    if not db or not name then return nil end
    local id = db.ids[name] or seedIDs[name]
    if id then return id end
    local getInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    if getInfo then
        local ok, _, link = pcall(getInfo, name)
        if ok and type(link) == "string" and not ns.IsSecret(link) then
            id = tonumber(link:match("item:(%d+)"))
            if id then db.ids[name] = id end
        end
    end
    return id
end

-- "|T<icon>:14:14|t " for an item name (edges cropped), or "" while its ID or
-- icon is unknown. Item icons come from the game data, not the item cache.
function ns.IconText(name, size)
    local itemID = ns.ItemID(name)
    local getIcon = (C_Item and C_Item.GetItemIconByID) or GetItemIcon
    if not itemID or not getIcon then return "" end
    local ok, icon = pcall(getIcon, itemID)
    if not ok or not icon or ns.IsSecret(icon) then return "" end
    size = size or 14
    return ("|T%s:%d:%d:0:0:64:64:5:59:5:59|t "):format(tostring(icon), size, size)
end

-- Prices (Auctionator's saved price database; no AH searches) --------------------

local function API()
    return Auctionator and Auctionator.API and Auctionator.API.v1
end

-- Returns price in copper (or nil) and its age in days (or nil).
function ns.Price(itemID)
    local api = API()
    if not api or not itemID then return nil end
    local price, age
    if api.GetAuctionPriceByItemID then
        local ok, value = pcall(api.GetAuctionPriceByItemID, CALLER, itemID)
        if ok and type(value) == "number" then price = value end
    end
    if price and api.GetAuctionAgeByItemID then
        local ok, value = pcall(api.GetAuctionAgeByItemID, CALLER, itemID)
        if ok and type(value) == "number" then age = value end
    end
    return price, age
end

-- Price of one of `name` (a writ or a requested item), or nil. Requested
-- items with random-suffix versions use the plain item's own price.
function ns.UnitPrice(name)
    local itemID = ns.ItemID(name)
    if not itemID then return nil end
    if name:sub(1, #ns.WRIT_PREFIX) ~= ns.WRIT_PREFIX and ns.HasSuffixVersions(itemID) then
        return (ns.PlainPrice(itemID))
    end
    return (ns.Price(itemID))
end

-- Writ price, item price (for the requested count) and total. Missing parts
-- are nil; total is nil unless both are known.
function ns.Prices(entry)
    local writPrice, writAge = ns.Price(ns.ItemID(ns.WritName(entry)))
    local itemID = ns.ItemID(entry.item)
    local itemPrice, itemAge
    if itemID and ns.HasSuffixVersions(itemID) then
        -- Auctionator's price may be a suffixed one: use the plain item's own.
        itemPrice, itemAge = ns.PlainPrice(itemID)
    else
        itemPrice, itemAge = ns.Price(itemID)
    end
    local count = ns.Count(entry) or 1
    if itemPrice then itemPrice = itemPrice * count end
    local total = writPrice and itemPrice and (writPrice + itemPrice) or nil
    return writPrice, itemPrice, total, writAge, itemAge
end

-- Typical age in days of the prices in the table (the median over every writ
-- and requested item with a price), or nil when there are no prices.
function ns.TypicalPriceAge()
    local ages = {}
    for _, entry in ipairs(ns.writs) do
        local writPrice, itemPrice, _, writAge, itemAge = ns.Prices(entry)
        if writPrice then ages[#ages + 1] = writAge or 0 end
        if itemPrice then ages[#ages + 1] = itemAge or 0 end
    end
    if #ages == 0 then return nil end
    table.sort(ages)
    return ages[math.floor((#ages + 1) / 2)]
end

-- Shopping list (per character) ----------------------------------------------
--   db.lists[character][item]          = true: the writ for `item` is on the list
--   db.onWay[character][name] = { n, base }: n bought on the AH and on its way
--     by mail; base = how many were in your bags then. Arrived = bag count
--     above base.

local function CharacterTable(field)
    local key = CharacterKey()
    if not db or not key then return nil end
    db[field] = type(db[field]) == "table" and db[field] or {}
    db[field][key] = type(db[field][key]) == "table" and db[field][key] or {}
    return db[field][key]
end

-- A completed writ counts as off the list (it can't be turned in again), but
-- stays in the saved selection. Ported from PR #1 by Arkosh744.
function ns.InList(item)
    local list = CharacterTable("lists")
    if list == nil or list[item] ~= true then return false end
    local entry = ns.writsByItem[item]
    return not (entry and ns.Done(entry))
end

function ns.SetInList(item, on)
    local list = CharacterTable("lists")
    if not list then return end
    list[item] = on and true or nil
    if ns.ShoppingListChanged then ns.ShoppingListChanged(on) end
end

-- Puts several writs on the list or takes them off (one redraw).
function ns.SetManyInList(items, on)
    local list = CharacterTable("lists")
    if not list then return end
    for _, item in ipairs(items) do list[item] = on and true or nil end
    if ns.ShoppingListChanged then ns.ShoppingListChanged(on) end
end

-- Writ entries on the list, in table order (tier, then name).
function ns.ListEntries()
    local list, result = CharacterTable("lists"), {}
    if not list then return result end
    for _, entry in ipairs(ns.writs) do
        if list[entry.item] and not ns.Done(entry) then result[#result + 1] = entry end
    end
    table.sort(result, function(a, b)
        local ta = ns.TIER_ORDER[ns.Tier(a) or ""] or 99
        local tb = ns.TIER_ORDER[ns.Tier(b) or ""] or 99
        if ta ~= tb then return ta < tb end
        return a.item < b.item
    end)
    return result
end

function ns.ClearList()
    local list = CharacterTable("lists")
    if not list then return end
    for item in pairs(list) do list[item] = nil end
    local onWay = CharacterTable("onWay")
    if onWay then for name in pairs(onWay) do onWay[name] = nil end end
    if ns.ShoppingListChanged then ns.ShoppingListChanged(false) end
end

-- Bank (per character): db.bank[character] = { [name] = count }. Addons can
-- only read the bank while it is open, so Learn.lua saves its contents on
-- every bank visit and everything else reads this saved list (as
-- Auctionator's prices are read from its saved data).
function ns.BankCount(name)
    local bank = CharacterTable("bank")
    local count = bank and bank[name]
    return type(count) == "number" and count or 0
end

function ns.SetBankContents(counts)
    local bank = CharacterTable("bank")
    if not bank then return end
    for name in pairs(bank) do bank[name] = nil end
    for name, count in pairs(counts) do bank[name] = count end
end

-- How many of `name` were bought and are still in the mail.
function ns.OnWay(name)
    local onWay = CharacterTable("onWay")
    local pending = onWay and onWay[name]
    return type(pending) == "table" and pending.n or 0
end

function ns.AddOnWay(name, count)
    local onWay = CharacterTable("onWay")
    if not onWay then return end
    local pending = type(onWay[name]) == "table" and onWay[name] or nil
    if pending then
        pending.n = pending.n + count
    else
        onWay[name] = { n = count, base = ns.owned[name] or 0 }
    end
end

-- After a bag scan: what reached the bags is no longer on its way. Items
-- used up meanwhile lower the base, so a later delivery still counts.
-- `skip`: names whose bag count could not be read yet (name still loading).
function ns.UpdateOnWay(skip)
    local onWay = CharacterTable("onWay")
    if not onWay then return end
    for name, pending in pairs(onWay) do
        if skip and skip[name] then
            -- left as it is until the bags can be read
        elseif type(pending) ~= "table" then
            onWay[name] = nil
        else
            local bags = ns.owned[name] or 0
            if bags < pending.base then pending.base = bags end
            local arrived = bags - pending.base
            if arrived > 0 then
                pending.n = pending.n - arrived
                pending.base = bags
            end
            if pending.n <= 0 then onWay[name] = nil end
        end
    end
end

function ns.FormatMoney(copper)
    if not copper then return "|cff808080--|r" end
    copper = math.floor(copper + 0.5)
    local gold = math.floor(copper / 10000)
    local silver = math.floor(copper / 100) % 100
    local rest = copper % 100
    if gold > 0 then
        if silver > 0 then return ("%d|cffffd100g|r %d|cffc7c7cfs|r"):format(gold, silver) end
        return ("%d|cffffd100g|r"):format(gold)
    elseif silver > 0 then
        if rest > 0 then return ("%d|cffc7c7cfs|r %d|cffeda55fc|r"):format(silver, rest) end
        return ("%d|cffc7c7cfs|r"):format(silver)
    end
    return ("%d|cffeda55fc|r"):format(rest)
end

-- Buying and scanning (Auctionator's Shopping tab) -----------------------------

-- Clicking a turn-in opens the world map (true) or only sets a waypoint.
-- Window size (text and all), 0.8-1.5; saved account-wide.
ns.SCALE_MIN, ns.SCALE_MAX, ns.SCALE_STEP = 0.8, 1.5, 0.05

function ns.WindowScale()
    local scale = db and tonumber(db.scale)
    if not scale then return 1 end
    return math.min(ns.SCALE_MAX, math.max(ns.SCALE_MIN, scale))
end

-- Stores the size (rounded to a step, clamped) and returns it.
function ns.SetWindowScale(value)
    value = tonumber(value) or 1
    value = math.floor(value / ns.SCALE_STEP + 0.5) * ns.SCALE_STEP
    value = math.min(ns.SCALE_MAX, math.max(ns.SCALE_MIN, value))
    if db then db.scale = value end
    return value
end

-- Optional columns in the writ table (account-wide; all on by default):
--   profession = the Profession column
--   have       = the Have: Writ / Items columns
--   fullPrices = Buy: Writ / Item / Writ + item (off: one Price column, writ + item)
function ns.ColumnSetting(key)
    local columns = db and type(db.columns) == "table" and db.columns
    return not columns or columns[key] ~= false
end

-- The table's filters and sort order, kept between sessions (account-wide):
-- db.filters = { tiers, profession, zones, ownedOnly, bothOnAH, hideDone,
-- sort, ascending }. UI.lua reads it when the window opens and writes it on
-- every change.
function ns.SavedFilters()
    if not db then return nil end
    db.filters = type(db.filters) == "table" and db.filters or {}
    return db.filters
end

function ns.SetColumnSetting(key, on)
    if not db then return end
    db.columns = type(db.columns) == "table" and db.columns or {}
    db.columns[key] = on and true or false
end

-- Where the writ table was left (account-wide): { point, relativePoint, x, y }
-- relative to UIParent, or nil (centred).
function ns.WindowPosition()
    local position = db and db.position
    if type(position) ~= "table" or type(position.point) ~= "string"
        or type(position.x) ~= "number" or type(position.y) ~= "number" then
        return nil
    end
    return position
end

function ns.SetWindowPosition(point, relativePoint, x, y)
    if not db then return end
    if type(point) ~= "string" then
        db.position = nil
        return
    end
    db.position = { point = point, relativePoint = relativePoint or point, x = x or 0, y = y or 0 }
end

function ns.OpenMapOnClick()
    return not db or db.openMap ~= false
end

function ns.SetOpenMapOnClick(value)
    if db then db.openMap = value and true or false end
end

-- On/off options, all on by default (account-wide, db.options):
--   tooltipWrits = extra lines on Craftsman's Writ tooltips
--   tooltipItems = the "Writ item" note on items a writ asks for
--   minimap      = the minimap button
function ns.Option(key)
    local options = db and type(db.options) == "table" and db.options
    return not options or options[key] ~= false
end

function ns.SetOption(key, on)
    if not db then return end
    db.options = type(db.options) == "table" and db.options or {}
    db.options[key] = on and true or false
end

-- The minimap button's place: degrees around the minimap (0 = right, 90 = top).
function ns.MinimapAngle()
    local angle = db and db.minimapAngle
    return type(angle) == "number" and angle or 200
end

function ns.SetMinimapAngle(angle)
    if db then db.minimapAngle = angle end
end

-- Auctionator keeps one price database per AH (on Forever: ruleset + faction,
-- e.g. "PvE Horde") and picks it for the character you log in with. Scan
-- times are kept under the same key, so a Horde scan never shows as recent on
-- an Alliance character.
local function PriceDatabaseKey()
    local state = Auctionator and Auctionator.State
    local key = state and state.CurrentRealm
    if type(key) == "string" and key ~= "" then return key end
    return (GetRealmName and GetRealmName() or "?") .. " " .. (UnitFactionGroup and UnitFactionGroup("player") or "?")
end

-- Time (from time()) Auctionator last finished a scan of this AH, or nil.
function ns.LastScan()
    if not db or type(db.lastScans) ~= "table" then return nil end
    return db.lastScans[PriceDatabaseKey()]
end

-- Auctionator's day number for a time: its price ages count these days
-- (Auctionator's Database:GetPriceAge, days since SCAN_DAY_0).
local function AuctionatorDay(when)
    local day0 = Auctionator and Auctionator.Constants and Auctionator.Constants.SCAN_DAY_0
    if type(day0) ~= "number" then day0 = time({ year = 2020, month = 1, day = 1, hour = 0 }) end
    return math.floor((when - day0) / 86400)
end

-- Price age, in Auctionator days, of the last full scan: 0 when it ran today.
-- Without a recorded scan, today's prices count.
function ns.ScanAge()
    local last = ns.LastScan()
    if not last then return 0 end
    return math.max(0, AuctionatorDay(time()) - AuctionatorDay(last))
end

-- Random-suffix items. "Wild Leather Helmet of Agility" has the item ID of
-- "Wild Leather Helmet", and Auctionator keeps one price per item ID, so its
-- price for the plain item may come from a suffixed one. For requested items
-- seen with a suffix, Writs Ledger keeps the plain version's own lowest price
-- from the AH's search results (a full scan sends all of them):
--   db.suffixed[itemID] = true
--   db.plainPrices[price database][itemID] = { price, seen = time() }
local function PlainPrices()
    if not db then return nil end
    db.plainPrices = type(db.plainPrices) == "table" and db.plainPrices or {}
    local key = PriceDatabaseKey()
    db.plainPrices[key] = type(db.plainPrices[key]) == "table" and db.plainPrices[key] or {}
    return db.plainPrices[key]
end

function ns.RecordBrowseKey(itemID, suffix, minPrice)
    if not db or type(itemID) ~= "number" then return end
    if suffix ~= 0 then
        db.suffixed = type(db.suffixed) == "table" and db.suffixed or {}
        db.suffixed[itemID] = true
    elseif type(minPrice) == "number" and minPrice > 0 then
        PlainPrices()[itemID] = { price = minPrice, seen = time() }
    end
end

function ns.HasSuffixVersions(itemID)
    return db ~= nil and type(db.suffixed) == "table" and db.suffixed[itemID] == true
end

-- Lowest price of the plain version (no suffix) and its age in Auctionator
-- days, or nil when the plain one has not been seen.
function ns.PlainPrice(itemID)
    local record = PlainPrices() and PlainPrices()[itemID]
    if type(record) ~= "table" or not record.price or not record.seen then return nil end
    return record.price, math.max(0, AuctionatorDay(time()) - AuctionatorDay(record.seen))
end

-- Was it on the Auction House in the last scan? Auctionator only records
-- items it sees, so a price seen on the scan's day or later means yes. (An
-- item that sold out between two scans on the same day still counts.)
function ns.OnAH(price, age)
    return price ~= nil and (age or 0) <= ns.ScanAge()
end

-- Writ on the AH, requested item on the AH (both booleans).
function ns.OnAHParts(entry)
    local writPrice, itemPrice, _, writAge, itemAge = ns.Prices(entry)
    return ns.OnAH(writPrice, writAge), ns.OnAH(itemPrice, itemAge)
end

-- True while Auctionator's own scan is running. An AH search started then
-- (by the Buy buttons, or anyone) replaces the scan's results, and the scan
-- ends with "Finished processing 0 items".
function ns.AuctionatorScanning()
    local state = Auctionator and Auctionator.State
    if not state then return false end
    local summary, replicate = state.IncrementalScanFrameRef, state.FullScanFrameRef
    return (summary and summary.doingFullScan == true) or (replicate and replicate.inProgress == true) or false
end

-- Auctionator's scan progress, 0-1, while it scans; nil otherwise.
function ns.ScanProgress()
    if not ns.AuctionatorScanning() then
        ns.scanProgress = nil
        return nil
    end
    return ns.scanProgress or 0
end

local function Report(message)
    print("|cff33ff99Writs Ledger|r: " .. message)
end
ns.Report = Report

-- Opens Auctionator's Shopping tab with an exact search for each name (our
-- names; searched in the game's language). You buy from the results with
-- Auctionator as usual.
function ns.Buy(names)
    local api = API()
    if not ns.ahOpen then
        Report("open the Auction House to buy.")
        return
    end
    if ns.AuctionatorScanning() then
        Report("Auctionator is still scanning. Buy when it says \"Finished processing\"; a search now would cut the scan short.")
        return
    end
    if not api or not api.MultiSearchExact then
        Report("this Auctionator version has no search API.")
        return
    end
    local searches = SearchNames(names)
    if not searches then
        Report("item names in your game language are still loading; try again in a moment.")
        return
    end
    local ok, err = pcall(api.MultiSearchExact, CALLER, searches)
    if not ok then Report("search failed: " .. tostring(err)) end
end

ns.AUCTIONATOR_LIST = "Writs Ledger"

-- Saves the whole shopping list as an Auctionator shopping list ("Writs
-- Ledger", replaced each time) to keep as a favourite: one exact search per
-- item, with the quantity the writs need. `items` = { { name, quantity }, ... }.
-- At the Auction House, Auctionator starts searching the list right away.
function ns.ExportToAuctionator(items)
    local api = API()
    if not api or not api.CreateShoppingList or not api.ConvertToSearchString then
        Report("this Auctionator version cannot take shopping lists from addons.")
        return
    end
    if #items == 0 then
        Report("the shopping list is empty.")
        return
    end
    if ns.ahOpen and ns.AuctionatorScanning() then
        Report("Auctionator is still scanning. Save the list when it says \"Finished processing\"; it would search right away and cut the scan short.")
        return
    end
    local keys = {}
    for index, item in ipairs(items) do keys[index] = item.name end
    local names = SearchNames(keys)
    if not names then
        Report("item names in your game language are still loading; try again in a moment.")
        return
    end
    local searchStrings = {}
    for index, item in ipairs(items) do
        local ok, text = pcall(api.ConvertToSearchString, CALLER,
            { searchString = names[index], isExact = true, quantity = item.quantity })
        searchStrings[#searchStrings + 1] = ok and type(text) == "string" and text or names[index]
    end
    local ok, err = pcall(api.CreateShoppingList, CALLER, ns.AUCTIONATOR_LIST, searchStrings)
    if not ok then
        Report("saving to Auctionator failed: " .. tostring(err))
        return
    end
    Report(("saved %d item%s to Auctionator's shopping list \"%s\"."):format(
        #searchStrings, #searchStrings == 1 and "" or "s", ns.AUCTIONATOR_LIST))
end

-- Starts Auctionator's own Full Scan (one bulk request for the whole Auction
-- House, then a 15 minute server cooldown). Auctionator's public API has no
-- call for this, so this uses the same entry point as Auctionator's Scan
-- button, guarded: if Auctionator changes it, we only print a message.
-- Auctionator reports progress and the cooldown in chat itself.
function ns.Scan()
    if not ns.ahOpen then
        Report("open the Auction House to scan.")
        return
    end
    local mixin = AuctionatorScanButtonMixin
    if type(mixin) == "table" and type(mixin.OnClick) == "function" then
        -- Honours Auctionator's own setting (full or incremental scan).
        if pcall(mixin.OnClick, mixin) then return end
    end
    local frame = Auctionator and Auctionator.State and Auctionator.State.FullScanFrameRef
    if frame and type(frame.InitiateScan) == "function" then
        local ok, err = pcall(frame.InitiateScan, frame)
        if not ok then Report("full scan failed: " .. tostring(err)) end
        return
    end
    Report("could not start Auctionator's full scan. Use the Scan button on Auctionator's tab.")
end

-- Redraws the window when Auctionator's prices change, so they show without
-- reopening it. Auctionator also records prices from every AH search (not
-- only scans), so its public update callback cannot tell a scan apart. Scan
-- state ("scanning 42%", "Last scan") instead comes from Auctionator's scan
-- events (internal, guarded: if they change, the window only loses the
-- progress text and the "Last scan" time; ns.AuctionatorScanning still
-- greys out the buttons during a scan).
function ns.RegisterPriceUpdates()
    local api = API()
    if api and api.RegisterForDBUpdate then
        pcall(api.RegisterForDBUpdate, CALLER, function()
            if ns.RefreshWindow then ns.RefreshWindow() end
        end)
    end

    local bus = Auctionator and Auctionator.EventBus
    if not bus or type(bus.Register) ~= "function" then return end
    local kinds, events = {}, {}
    for _, name in ipairs({ "IncrementalScan", "FullScan" }) do -- summary and replicate scans
        local group = Auctionator[name]
        local names = type(group) == "table" and type(group.Events) == "table" and group.Events
        if names then
            for _, kind in ipairs({ "ScanStart", "ScanProgress", "ScanComplete", "ScanFailed" }) do
                if type(names[kind]) == "string" then
                    kinds[names[kind]] = kind
                    events[#events + 1] = names[kind]
                end
            end
        end
    end
    if #events == 0 then return end
    pcall(bus.Register, bus, {
        ReceiveEvent = function(_, eventName, progress)
            local kind = kinds[eventName]
            if kind == "ScanStart" then
                ns.scanProgress = 0
            elseif kind == "ScanProgress" then
                ns.scanProgress = type(progress) == "number" and progress or ns.scanProgress or 0
            elseif kind == "ScanComplete" then
                ns.scanProgress = nil
                if db then
                    db.lastScans = type(db.lastScans) == "table" and db.lastScans or {}
                    db.lastScans[PriceDatabaseKey()] = time()
                end
            elseif kind == "ScanFailed" then
                ns.scanProgress = nil
            end
            -- Progress fires often during a scan: only redraw the percentage.
            if kind == "ScanProgress" then
                if ns.RefreshScanStatus then ns.RefreshScanStatus() end
            elseif ns.RefreshWindow then
                ns.RefreshWindow()
            end
        end,
    }, events)
end
