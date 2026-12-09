local root = arg[1] or "."
local ns, frame, queued = {}, nil, {}
local en = "Craftsman's Writ: Azure Silk Hood"
local ru = "Задание мастера: лазурный шелковый капюшон"
local key = { itemID = 264049, itemSuffix = 0 }
local suffix = { itemID = 264049, itemSuffix = 9 }
local other = { itemID = 99999, itemSuffix = 0 }
local locale, itemName = "ruRU", ru
local loaded = { [99901] = "Особый предмет" }
local queries, export, browse, selected = {}, nil, nil, nil
local listing
local function equal(expected, actual)
    assert(actual == expected, ("expected %s, got %s"):format(tostring(expected), tostring(actual)))
end
function GetLocale() return locale end
local clock = 1
function GetTime() return clock end
function UnitGUID() return "test-character" end
function CreateFrame()
    frame = { RegisterEvent = function() end, UnregisterEvent = function() end,
        SetScript = function(self, _, callback) self.callback = callback end }
    return frame
end
function wipe(t) for k in pairs(t) do t[k] = nil end end
C_Timer = { After = function() end }
C_Item = { GetItemNameByID = function(id) if id == 264049 then return itemName end return loaded[id] end,
    RequestLoadItemDataByID = function(id) queued[id] = true end }
C_AuctionHouse = {
    SendBrowseQuery = function(q) browse = q.searchString end,
    GetBrowseResults = function() return { {itemKey = other}, {itemKey = suffix}, {itemKey = key} } end,
    GetItemKeyInfo = function() return { itemName = ru, isCommodity = false } end,
    SendSearchQuery = function(k) selected = k end,
    GetNumItemSearchResults = function() return #listing end,
    GetItemSearchResultInfo = function(_, i) return listing[i] end,
    PlaceBid = function() error("unexpected purchase") end,
}
Auctionator = { API = { v1 = {
    MultiSearchExact = function(_, names) queries[#queries + 1] = names[1] end,
    CreateShoppingList = function(_, _, items) export = items end,
    ConvertToSearchString = function(_, item) return item.searchString .. ":" .. item.quantity end,
} } }
local output = print
print = function() end
local function load(name) return assert(loadfile(root .. "/" .. name .. ".lua"))("WritsLedger", ns) end
load("Data")
load("Core")
WritsLedgerDB = { writs = { ["Custom item"] = {} }, ids = { ["Custom item"] = 99901 } }
ns.InitializeDatabase()
ns.ahOpen = true
ns.AuctionatorScanning = function() return false end
ns.SetInList("Azure Silk Hood", true)
ns.Buy({en})
equal(ru, queries[1])
ns.ExportToAuctionator({{name=en, quantity=2}})
equal(ru .. ":2", export[1])
equal("Azure Silk Hood", ns.ListEntries()[1].item)
equal(en, ns.CanonicalItemName(ru, 264049))
equal(ru, ns.CanonicalItemName(ru, 99999))
equal(ru .. " of Agility", ns.CanonicalItemName(ru .. " of Agility", 264049))
equal("Особый предмет", ns.LocalizedItemName("Custom item"))
equal("Custom item", ns.CanonicalItemName("Особый предмет", 99901))
local button, click
local function control()
    return setmetatable({SetText=function(self, text) self.text=text end}, {__index = function() return function() end end})
end
ns.CreateButton = function(_, text, _, handler)
    local c = control()
    c.GetFontString = control
    if text == "Buy next" then button, click = c, handler end
    return c
end
ns.SetSimpleTooltip = function() end
ns.ShoppingLines = function() return {{name=en, have=0, need=1}} end
load("BuyNext")
local event = frame.callback
ns.CreateBuyNextButton({CreateFontString=control}, 240)
ns.RefreshShoppingList = ns.UpdateBuyNext
local function results(auction)
    listing = auction
    click(nil, "LeftButton")
    equal(ru, browse)
    event(nil, "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
    equal(key, selected)
    event(nil, "ITEM_SEARCH_RESULTS_UPDATED", key)
end
local function row(id, itemKey, price)
    return {itemKey=itemKey, itemLink="|Hitem:"..id..":0|h["..ru.."]|h", buyoutAmount=price, auctionID=1}
end
results({row(99999, other, 1), row(264049, suffix, 2), row(264049, key, 100)})
assert(button.text:find("^Buy %-"), "localized exact result was not offered: " .. button.text)
ns.ResetBuyNext()
results({row(99999, other, 1), row(264049, suffix, 2)})
assert(button.text:find("Not on AH", 1, true), "wrong ID or suffix became buyable")
ns.ResetBuyNext()
browse, export = nil, nil
ns.ShoppingLines = function() return {{name="Azure Silk Hood", have=0, need=1}} end
click(nil, "LeftButton")
equal(nil, browse)
assert(queued[7048], "uncached item was not requested")
ns.ExportToAuctionator({{name="Azure Silk Hood", quantity=2}})
equal(nil, export)
queued = {}
ns.Buy({"Azure Silk Hood", "Elixir of Ogre's Strength"})
assert(queued[7048] and queued[3391], "all uncached names must be requested together")
loaded[7048], loaded[3391] = "Лазурный шелковый капюшон", "Эликсир силы огра"
ns.Buy({"Azure Silk Hood", "Elixir of Ogre's Strength"})
equal("Лазурный шелковый капюшон", queries[2])
locale, itemName = "enUS", en
ns.Buy({en})
equal(en, queries[3])
ns.ExportToAuctionator({{name=en, quantity=1}})
equal(en .. ":1", export[1])
Auctionator.API.v1.ConvertToSearchString = function() return nil end
ns.ExportToAuctionator({{name=en, quantity=1}})
equal(en, export[1])
locale = "enGB"
ns.Buy({en})
equal(en, queries[4])
ns.ShoppingLines = function() return {{name=en, have=0, need=1}} end
C_AuctionHouse.GetItemKeyInfo = function() return { itemName = en, isCommodity = false } end
local bids = 0
C_AuctionHouse.PlaceBid = function() bids = bids + 1 end
local auction
C_AuctionHouse.GetAuctionInfoByID = function() return auction end
listing = {{itemKey=key, itemLink="|Hitem:264049:0|h[" .. en .. "]|h", buyoutAmount=100, auctionID=1}}
local function offerEnglish()
    click(nil, "LeftButton")
    equal(en, browse)
    event(nil, "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
    event(nil, "ITEM_SEARCH_RESULTS_UPDATED", key)
    assert(button.text:find("^Buy %-"), "English exact result was not offered: " .. button.text)
    clock = clock + 1
end
auction = { itemKey = other, itemLink = "|Hitem:99999:0|h[" .. en .. "]|h" }
offerEnglish()
click(nil, "LeftButton")
equal(0, bids)
auction = { itemKey = suffix, itemLink = "|Hitem:264049:0|h[" .. en .. "]|h" }
offerEnglish()
click(nil, "LeftButton")
equal(0, bids)
auction = { itemKey = key, itemLink = "|Hitem:264049:0|h[" .. en .. "]|h" }
offerEnglish()
click(nil, "LeftButton")
equal(1, bids)
ns.ResetBuyNext()
offerEnglish()
ns.ShoppingLines = function() return {} end
click(nil, "LeftButton")
equal(1, bids)
ns.ShoppingLines = function() return {{name=en, have=0, need=1}} end
ns.ResetBuyNext()
-- A commodity quote must not be confirmed after the required quantity drops.
local have = 0
ns.ShoppingLines = function() return {{name=en, have=have, need=2}} end
C_AuctionHouse.GetItemKeyInfo = function() return {itemName=en, isCommodity=true} end
C_AuctionHouse.GetNumCommoditySearchResults = function() return 1 end
C_AuctionHouse.GetCommoditySearchResultInfo = function() return {unitPrice=100, quantity=2, numOwnerItems=0} end
C_AuctionHouse.StartCommoditiesPurchase = function() end
local confirms = 0
C_AuctionHouse.ConfirmCommoditiesPurchase = function() confirms = confirms + 1 end
click(nil, "LeftButton")
event(nil, "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
event(nil, "COMMODITY_SEARCH_RESULTS_UPDATED", 264049)
clock = clock + 1
click(nil, "LeftButton")
event(nil, "COMMODITY_PRICE_UPDATED", 264049, 200)
assert(button.text:find("^Confirm"), "commodity quote did not reach confirmation")
clock = clock + 1
have = 1
click(nil, "LeftButton")
equal(0, confirms)
ns.ResetBuyNext()
have = 0
click(nil, "LeftButton")
event(nil, "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
event(nil, "COMMODITY_SEARCH_RESULTS_UPDATED", 264049)
clock = clock + 1
click(nil, "LeftButton")
event(nil, "COMMODITY_PRICE_UPDATED", 264049, 200)
clock = clock + 1
click(nil, "LeftButton")
equal(1, confirms)
ns.ResetBuyNext()
ns.ShoppingLines = function() return {{name=en, have=0, need=1}} end
clock = 1
locale = "ruRU"
loaded[3390] = nil
function strtrim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
ERR_AUCTION_WON_S = "You won %s"
C_AuctionHouse.ConfirmCommoditiesPurchase = function() end
function hooksecurefunc(object, method, callback)
    local original = object[method]
    object[method] = function(...)
        original(...)
        callback(...)
    end
end
load("Learn")
local learnEvent = frame.callback
ns.ahOpen = true
ns.bagsSettled = true
ns.owned["Elixir of Lesser Agility"] = 1
ns.AddOnWay("Elixir of Lesser Agility", 1)
ns.SetBankContents({ ["Elixir of Lesser Agility"] = 1 })
local link = "|Hitem:3390:0:0:0:0:0:0:0|h[Эликсир ловкости]|h"
local link2 = "|Hitem:3388:0:0:0:0:0:0:0|h[Эликсир крови тролля]|h"
C_Container = {
    GetContainerNumSlots = function(bag) if bag == 0 then return 2 elseif bag == -1 then return 1 end return 0 end,
    GetContainerItemInfo = function(bag, slot)
        if bag == 0 and slot == 2 then return { hyperlink = link2, itemID = 3388, stackCount = 1 } end
        return { hyperlink = link, itemID = 3390, stackCount = 1 }
    end,
}
learnEvent(nil, "BAG_UPDATE_DELAYED")
learnEvent(nil, "BANKFRAME_OPENED")
learnEvent(nil, "PLAYERBANKSLOTS_CHANGED")
learnEvent(nil, "BANKFRAME_CLOSED")
equal(1, ns.BankCount("Elixir of Lesser Agility"))
equal(1, ns.owned["Elixir of Lesser Agility"])
learnEvent(nil, "CHAT_MSG_SYSTEM", "You won " .. link .. "x1")
clock = 2
C_AuctionHouse.ConfirmCommoditiesPurchase(3390, 1)
learnEvent(nil, "COMMODITY_PURCHASE_SUCCEEDED")
clock = 15
C_AuctionHouse.ConfirmCommoditiesPurchase(3390, 1)
learnEvent(nil, "COMMODITY_PURCHASE_SUCCEEDED")
equal(1, ns.OnWay("Elixir of Lesser Agility"))
learnEvent(nil, "ITEM_DATA_LOAD_RESULT", 3388, false)
loaded[3390] = "Эликсир ловкости"
learnEvent(nil, "ITEM_DATA_LOAD_RESULT", 3390, true)
equal(3, ns.OnWay("Elixir of Lesser Agility"))
loaded[3388] = "Эликсир крови тролля"
learnEvent(nil, "ITEM_DATA_LOAD_RESULT", 3388, true)
equal(1, ns.owned["Elixir of Lesser Agility"])
equal(3, ns.OnWay("Elixir of Lesser Agility"))
-- Localized quest titles must still mark known quest IDs as accepted.
local currentCharacter = "test-character"
function UnitGUID() return currentCharacter end
local completedByGame = false
C_QuestLog = {
    GetNumQuestLogEntries = function() return 1 end,
    GetInfo = function() return {title=ru, questID=94249, isHeader=false} end,
    IsQuestFlaggedCompleted = function(id) return id == 94249 and completedByGame end,
}
ns.RefreshWindow = function() end
ns.LearnNow()
assert(ns.activeWrits["Azure Silk Hood"], "localized active writ was not recognized")

-- A recognized turn-in stays completed across reload and is per character;
-- legacy daily records are not treated as one-time completions.
local entry = ns.writsByItem["Azure Silk Hood"]
WritsLedgerDB.turnedIn = { ["test-character"] = { ["Azure Silk Hood"] = 1 } }
equal(false, ns.IsCompleted(entry))
completedByGame = true
equal(true, ns.IsCompleted(entry))
completedByGame = false
learnEvent(nil, "QUEST_TURNED_IN", 94249)
equal(true, ns.IsCompleted(entry))
equal(nil, ns.activeWrits["Azure Silk Hood"])
equal(false, ns.InList("Azure Silk Hood"))
ns.InitializeDatabase()
equal(true, ns.IsCompleted(entry))
currentCharacter = "another-character"
equal(false, ns.IsCompleted(entry))
currentCharacter = "test-character"

-- Tooltip annotations use IDs but still reject random-suffix items.
local postTooltip
TooltipDataProcessor = { AddTooltipPostCall = function(_, callback) postTooltip = callback end }
Enum = { TooltipDataType = { Item = 1 } }
load("Tooltip")
local function tooltip(id, name)
    local lines = {}
    local tip = {
        GetItem = function() return name, "|Hitem:" .. id .. ":0|h[" .. name .. "]|h" end,
        AddLine = function(_, text) lines[#lines + 1] = text end,
        AddDoubleLine = function() end,
        HookScript = function() end,
        IsShown = function() return true end,
        Show = function() end,
    }
    postTooltip(tip, {id=id})
    return table.concat(lines, "\n")
end
itemName = ru
assert(tooltip(264049, ru):find("175 reputation", 1, true), "localized Journeyman tooltip or updated reputation missing")
assert(tooltip(264060, "Задание мастера: настой"):find("225 reputation", 1, true), "Expert reputation missing")
assert(tooltip(264124, "Задание мастера: огненная вода"):find("300 reputation", 1, true), "Artisan reputation missing")
ns.SetInList("Azure Silk Hood", true)
assert(not tooltip(7048, "Лазурный шелковый капюшон"):find("Writ item", 1, true), "completed writ still marked its item")
ns.SetInList("Wild Leather Helmet", true)
loaded[8214] = "Шлем из дикой кожи"
assert(tooltip(8214, "Шлем из дикой кожи"):find("Writ item", 1, true), "localized requested item tooltip missing")
assert(not tooltip(8214, "Шлем из дикой кожи ловкости"):find("Writ item", 1, true), "random-suffix item got a writ annotation")

-- A saved selection completed outside the addon remains saved but cannot
-- produce a shopping line or a repeat purchase.
ns.SetInList("Azure Silk Hood", true)
assert(ns.InList("Azure Silk Hood"))
ns.SetInList("Elixir of Ogre's Strength", true)
load("Shopping")
local foundUncompleted = false
for _, line in ipairs(ns.ShoppingLines()) do
    assert(line.entry.item ~= "Azure Silk Hood", "completed writ remained buyable")
    if line.entry.item == "Elixir of Ogre's Strength" then foundUncompleted = true end
end
assert(foundUncompleted, "uncompleted writ disappeared from shopping")
assert(ns.InList("Azure Silk Hood"), "completed selection was deleted")

-- A first hover can identify an English item not yet indexed by ID.
locale = "enUS"
ns.AddWrit("Custom new")
ns.SetInList("Custom new", true)
loaded[99903] = "Custom new"
assert(tooltip(99903, "Custom new"):find("Writ item", 1, true), "newly seen item has no tooltip")
assert(loadfile(root .. "/UI.lua"))
output("PASS: localized search, buying, inventory, quests, completion and tooltips")
