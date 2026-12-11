local addonName, ns = ...

-- Learns what the seed data does not have, from things you already do.
-- Data.lua always wins where it has a value: what is seen here only fills its
-- gaps, and a disagreement is kept for /wledger report, never shown instead.
--   bags       -> item IDs of writs and requested items, what you own, writ tiers
--   AH results -> item IDs of writs and requested items seen in any search
--   quest window (right-clicking a writ) -> requested count
--   quest log (accepted writ) -> turn-in point from the map marker
-- Everything learned is saved account-wide in WritsLedgerDB.

local IsSecret = ns.IsSecret
local PREFIX = ns.WRIT_PREFIX

local function Plain(value)
    if IsSecret(value) then return nil end
    return value
end

local function NameFromLink(link)
    link = Plain(link)
    if type(link) ~= "string" then return nil end
    return link:match("|h%[(.-)%]|h")
end

local function IDFromLink(link)
    link = Plain(link)
    if type(link) ~= "string" then return nil end
    return tonumber(link:match("item:(%d+)"))
end

-- Tooltip lines (left text) for an item ID.
local scanTooltip
local function TooltipLines(itemID)
    local lines = {}
    if C_TooltipInfo and C_TooltipInfo.GetItemByID then
        local ok, data = pcall(C_TooltipInfo.GetItemByID, itemID)
        if ok and type(data) == "table" and type(data.lines) == "table" then
            for _, line in ipairs(data.lines) do
                local text = Plain(line.leftText)
                if type(text) == "string" then lines[#lines + 1] = text end
            end
            return lines
        end
    end
    if not scanTooltip then
        scanTooltip = CreateFrame("GameTooltip", "WritsLedgerScanTooltip", UIParent, "GameTooltipTemplate")
    end
    scanTooltip:SetOwner(UIParent, "ANCHOR_NONE")
    scanTooltip:ClearLines()
    if not pcall(scanTooltip.SetHyperlink, scanTooltip, "item:" .. itemID) then return lines end
    for index = 1, scanTooltip:NumLines() do
        local region = _G["WritsLedgerScanTooltipTextLeft" .. index]
        local text = region and Plain(region:GetText())
        if type(text) == "string" then lines[#lines + 1] = text end
    end
    scanTooltip:Hide()
    return lines
end

-- The writ tooltip has the tier on its own line ("Expert").
local function LearnTier(item, writID)
    local learned = ns.Learned(item)
    if learned and learned.tier then return end
    for _, text in ipairs(TooltipLines(writID)) do
        if ns.TIER_ORDER[text] then
            ns.Learned(item, true).tier = text
            return
        end
    end
end

local changed = false

-- Item IDs worth a name lookup in AH results (see Interesting below).
local knownIDs, knownCount = {}, -1

-- Records an item seen anywhere (bags, AH). Returns the writ's requested item
-- name if it is a writ.
local function Consider(name, itemID)
    if type(name) ~= "string" or type(itemID) ~= "number" then return end
    ns.NoteID(itemID) -- one of ours: its name in this game language maps to ours
    name = ns.CanonicalName(name) -- our spelling (the game's may differ in capitals or language)
    if name:sub(1, #PREFIX) == PREFIX then
        local item = name:sub(#PREFIX + 1)
        if not ns.writsByItem[item] then
            ns.AddWrit(item)
            ns.Learned(item, true)
            changed = true
        end
        ns.RememberID(name, itemID)
        LearnTier(item, itemID)
        return item
    elseif ns.writsByItem[name] then
        ns.RememberID(name, itemID)
        -- A requested item's ID just learned: AH results with it count from now on.
        if not knownIDs[itemID] then knownCount = -1 end
    end
end

-- Names not cached yet: retried when the item data arrives.
local pendingIDs = {}

local function ItemNameByID(itemID)
    local name
    if C_Item and C_Item.GetItemNameByID then
        local ok, value = pcall(C_Item.GetItemNameByID, itemID)
        if ok then name = Plain(value) end
    end
    if not name then
        local getInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
        if getInfo then
            local ok, value = pcall(getInfo, itemID)
            if ok then name = Plain(value) end
        end
    end
    if not name then
        pendingIDs[itemID] = true
        if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, itemID) end
    end
    return name
end

-- Writ items are numbered 264000-264999; anything else is only worth a name
-- lookup if it is a requested item we already know. This keeps an AH-wide
-- scan (thousands of results) from loading item data for every item.
local WRIT_ID_MIN, WRIT_ID_MAX = 264000, 264999

local function Interesting(itemID)
    if itemID >= WRIT_ID_MIN and itemID <= WRIT_ID_MAX then return true end
    if knownCount ~= #ns.writs then
        knownIDs, knownCount = {}, #ns.writs
        for _, entry in ipairs(ns.writs) do
            local id = entry.itemID or ns.ItemID(entry.item)
            if id then knownIDs[id] = true end
        end
    end
    return knownIDs[itemID] == true
end

local function ConsiderID(itemID)
    if type(itemID) ~= "number" or not Interesting(itemID) then return end
    Consider(ItemNameByID(itemID), itemID)
end

-- Bags -------------------------------------------------------------------------

local BankContainers -- defined below (Bank)

-- Our names whose bag count could not be read at the last scan: on a
-- non-English client, the item's name had not loaded yet. Their last count is
-- kept, and the bags are read again when the name arrives (ported from PR #1
-- by Arkosh744).
local bagsPending = {}

local function ScanBags()
    if not C_Container or not C_Container.GetContainerNumSlots then return end
    local owned, pending = {}, {}
    local lastBag = (NUM_BAG_SLOTS or 4) + (NUM_REAGENTBAG_SLOTS or 1)
    -- The bag after the regular bags is the reagent bag where there is one; on
    -- a client without, it is the first bank bag (readable while the bank is
    -- open). Bank containers are never counted as bags, or a writ item in the
    -- bank would count twice (bags and bank).
    local bank = {}
    for _, id in ipairs(BankContainers()) do bank[id] = true end
    for bag = 0, lastBag do
        for slot = 1, (bank[bag] and 0 or C_Container.GetContainerNumSlots(bag) or 0) do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            if info then
                local link = info.hyperlink
                local id = Plain(info.itemID) or IDFromLink(link)
                if id and not ns.NoteID(id) then
                    pending[ns.KeyForID(id)] = true
                else
                    local name = ns.CanonicalName(NameFromLink(link))
                    if name and id then
                        Consider(name, id)
                        local count = Plain(info.stackCount)
                        owned[name] = (owned[name] or 0) + (type(count) == "number" and count or 1)
                    end
                end
            end
        end
    end
    for key in pairs(pending) do owned[key] = ns.owned[key] end -- the last count, until readable
    ns.owned = owned
    bagsPending = pending
    -- Bought items reaching the bags are no longer "in the mail". Not in the
    -- first seconds after login, while the bags may still be loading.
    if ns.bagsSettled then ns.UpdateOnWay(pending) end
    changed = true -- the Have column follows the bags
end

-- Auction House purchases ------------------------------------------------------
-- On Forever, bought items go to the mailbox, so the bags do not show them
-- yet. The server says "You won an auction for [Item]x10 for 3g 20s" in chat
-- (ERR_AUCTION_WON_S, plus Forever's price); commodity buys also fire
-- COMMODITY_PURCHASE_SUCCEEDED. Either one counts the purchase, once.

local CHAT_GRACE = 30 -- seconds after closing the AH that a purchase line still counts
local DUPLICATE_WINDOW = 10
local ahClosedAt
local recentBuys = {} -- name -> list of unmatched reports { t, n, via }, oldest first

-- Is this name a writ or a requested item?
local function Tracked(name)
    if type(name) ~= "string" then return false end
    name = ns.CanonicalName(name)
    if name:sub(1, #PREFIX) == PREFIX then return ns.writsByItem[name:sub(#PREFIX + 1)] ~= nil end
    return ns.writsByItem[name] ~= nil
end

-- Purchases read while item names were still loading (non-English client):
-- recorded once the names have arrived. Ported from PR #1 by Arkosh744.
local waitingPurchases = {}
local WAIT_LIMIT = 120 -- seconds; a name that never loads drops the purchase

local function RecordPurchase(name, count, via, itemID, at)
    if not ns.EnglishClient() then
        if itemID then ns.NoteID(itemID) end
        local key = itemID and ns.KeyForID(itemID)
        local waiting = (itemID and not ns.NoteID(itemID)) or (key and bagsPending[key])
            or (not Tracked(name) and ns.LocalNamesLoading())
        if waiting then
            if GetTime() - (at or GetTime()) < WAIT_LIMIT then
                waitingPurchases[#waitingPurchases + 1] = { name = name, count = count, via = via, itemID = itemID, at = at or GetTime() }
            end
            return
        end
    end
    name = ns.CanonicalName(name)
    if not Tracked(name) or type(count) ~= "number" or count < 1 then return end
    local now = at or GetTime()
    local reports = recentBuys[name] or {}
    recentBuys[name] = reports
    for index = #reports, 1, -1 do
        if now - reports[index].t >= DUPLICATE_WINDOW then table.remove(reports, index) end
    end
    -- The same purchase already reported the other way (oldest first, so two
    -- quick buys reported as A, A, B, B pair up correctly): count only what is new.
    for index, report in ipairs(reports) do
        if report.via ~= via then
            table.remove(reports, index)
            count = count - report.n
            if count <= 0 then return end
            ns.AddOnWay(name, count)
            changed = true
            return
        end
    end
    reports[#reports + 1] = { t = now, n = count, via = via }
    ns.AddOnWay(name, count)
    changed = true
end

local function RecordWaitingPurchases()
    if #waitingPurchases == 0 then return end
    local purchases = waitingPurchases
    waitingPurchases = {}
    for _, purchase in ipairs(purchases) do
        RecordPurchase(purchase.name, purchase.count, purchase.via, purchase.itemID, purchase.at)
    end
end

-- Bank ---------------------------------------------------------------------------
-- Readable only while the bank is open: every visit saves its writs and
-- requested items (ns.SetBankContents); the table reads that saved list.

local bankOpen = false

-- Container IDs of the bank: every Enum.BagIndex entry named "...Bank..."
-- (bank, bank bags or tabs, reagent bank), or the classic numbering.
function BankContainers()
    local ids, seen = {}, {}
    local function Add(id)
        if type(id) == "number" and not seen[id] then
            seen[id] = true
            ids[#ids + 1] = id
        end
    end
    if Enum and type(Enum.BagIndex) == "table" then
        for key, id in pairs(Enum.BagIndex) do
            if type(key) == "string" and key:lower():find("bank", 1, true) then Add(id) end
        end
    end
    if #ids == 0 then
        Add(BANK_CONTAINER or -1)
        local first = (NUM_BAG_SLOTS or 4) + (NUM_REAGENTBAG_SLOTS or 0) + 1
        for bag = first, first + (NUM_BANKBAGSLOTS or 7) - 1 do Add(bag) end
        if REAGENTBANK_CONTAINER then Add(REAGENTBANK_CONTAINER) end
    end
    return ids
end

local function ScanBank()
    if not bankOpen or not C_Container or not C_Container.GetContainerNumSlots then return end
    local counts, totalSlots, pending = {}, 0, false
    for _, bag in ipairs(BankContainers()) do
        local ok, slots = pcall(C_Container.GetContainerNumSlots, bag)
        slots = ok and type(Plain(slots)) == "number" and slots or 0
        totalSlots = totalSlots + slots
        for slot = 1, slots do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            if info then
                local link = info.hyperlink
                local id = Plain(info.itemID) or IDFromLink(link)
                if id and not ns.NoteID(id) then pending = true end -- read again when the name arrives
                local name = ns.CanonicalName(NameFromLink(link))
                if name and id then Consider(name, id) end
                if Tracked(name) then
                    local count = Plain(info.stackCount)
                    counts[name] = (counts[name] or 0) + (type(count) == "number" and count or 1)
                end
            end
        end
    end
    -- No slots at all: the bank is not loaded (yet). Keep the saved list
    -- rather than wipe it.
    if totalSlots == 0 or pending then return end
    ns.SetBankContents(counts)
    changed = true
end

local function Listening()
    return ns.ahOpen or (ahClosedAt ~= nil and GetTime() - ahClosedAt < CHAT_GRACE)
end

-- Item name and count from a "You won an auction for ..." line, or nil.
local function ParseAuctionWon(message)
    message = Plain(message)
    if type(message) ~= "string" then return nil end
    local format = type(ERR_AUCTION_WON_S) == "string" and ERR_AUCTION_WON_S or "You won an auction for %s"
    local lead = format:match("^(.-)%%s")
    if not lead or lead == "" then return nil end
    message = message:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    local at = message:find(lead, 1, true)
    if not at then return nil end
    local what = message:sub(at + #lead)
    local name, rest = what:match("^|H.-|h%[(.-)%]|h(.*)$")
    if not name then name, rest = what:match("^%[(.-)%](.*)$") end
    if not name then name, rest = what:match("^(.-)%s*([xX]%d+.*)$") end
    if not name then name, rest = what:match("^(.-)%s+for%s.*$") or what:gsub("%.$", ""), "" end
    local count = tonumber((rest or ""):match("^%s*[xX]%s*(%d+)")) or 1
    return strtrim(name), count
end

local pendingCommodity
if hooksecurefunc and C_AuctionHouse and C_AuctionHouse.ConfirmCommoditiesPurchase then
    hooksecurefunc(C_AuctionHouse, "ConfirmCommoditiesPurchase", function(itemID, quantity)
        pendingCommodity = type(itemID) == "number" and { itemID = itemID, n = quantity or 1 } or nil
    end)
end

-- Single items (writs, gear) are bought with C_AuctionHouse.PlaceBid at the
-- buyout price (Auctionator's buy dialog). The purchase counts when the AH
-- confirms it, or when your money drops right after.
local BID_WAIT = 5
local pendingBid
if hooksecurefunc and C_AuctionHouse and C_AuctionHouse.PlaceBid then
    hooksecurefunc(C_AuctionHouse, "PlaceBid", function(auctionID, price)
        pendingBid = nil
        if type(auctionID) ~= "number" or not C_AuctionHouse.GetAuctionInfoByID then return end
        local ok, info = pcall(C_AuctionHouse.GetAuctionInfoByID, auctionID)
        if not ok or type(info) ~= "table" then return end
        local buyout = Plain(info.buyoutAmount)
        if type(buyout) == "number" and type(price) == "number" and price < buyout then return end -- a bid, not a buy
        local keyID = IDFromLink(info.itemLink) or (info.itemKey and Plain(info.itemKey.itemID))
        local ready = ns.NoteID(keyID)
        local name = NameFromLink(info.itemLink)
        if not name and keyID then name = ItemNameByID(keyID) end
        -- Not ours, unless one of ours whose name is still loading (RecordPurchase waits for it).
        if not Tracked(name) and (ready or not ns.KeyForID(keyID)) then return end
        pendingBid = {
            -- One item per auction (Forever's `quantity` here is not the
            -- auction's size: see BuyNext.lua).
            auctionID = auctionID, name = name, itemID = keyID, n = 1,
            money = GetMoney and GetMoney() or 0, t = GetTime(),
        }
    end)
end

local function ConfirmBid(auctionID)
    local bid = pendingBid
    if not bid then return end
    if GetTime() - bid.t > BID_WAIT then
        pendingBid = nil
        return
    end
    if auctionID then
        if auctionID ~= bid.auctionID then return end
    elseif not GetMoney or GetMoney() >= bid.money then
        return
    end
    pendingBid = nil
    RecordPurchase(bid.name, type(bid.n) == "number" and bid.n or 1, "bid", bid.itemID)
end

-- The last "You won an auction" line and how it was read (/wledger lastbuy).
local lastWon
local secretLines = 0 -- system messages the client kept secret (unreadable)

-- A purchase line from the system-message event or from a chat window. On
-- Forever the line can reach the chat window without the event, so both are
-- read; one line shown by both (or in several windows) arrives in the same
-- frame and counts once.
local lastLine, lastLineAt
local Flush -- defined below (Events)
local function OnChatLine(text, source)
    if not Listening() then return end
    if IsSecret(text) then
        secretLines = secretLines + 1
        return
    end
    if type(text) ~= "string" then return end
    local name, count = ParseAuctionWon(text)
    if not name then return end
    local now = GetTime()
    if text == lastLine and now == lastLineAt then return end
    lastLine, lastLineAt = text, now
    lastWon = { text = text, name = name, count = count, tracked = Tracked(name), source = source }
    RecordPurchase(name, count, "chat", IDFromLink(text))
    Flush()
end

if hooksecurefunc then
    for index = 1, NUM_CHAT_WINDOWS or 10 do
        local chatFrame = _G["ChatFrame" .. index]
        if chatFrame and chatFrame.AddMessage then
            hooksecurefunc(chatFrame, "AddMessage", function(_, text)
                pcall(OnChatLine, text, "chat window")
            end)
        end
    end
end

-- Auction House results --------------------------------------------------------

-- Legacy AH: list results carry links (name and ID).
local function ScanLegacyResults()
    if not GetNumAuctionItems or not GetAuctionItemLink then return end
    local count = GetNumAuctionItems("list") or 0
    for index = 1, count do
        local link = GetAuctionItemLink("list", index)
        Consider(NameFromLink(link), IDFromLink(link))
    end
end

-- Modern AH: browse results carry item keys (ID only). RESULTS_ADDED passes
-- just the new page, so a paged AH-wide scan is read once, not once per page.
local function ScanBrowseResults(added)
    local results = added
    if type(results) ~= "table" then
        if not C_AuctionHouse or not C_AuctionHouse.GetBrowseResults then return end
        local ok, all = pcall(C_AuctionHouse.GetBrowseResults)
        if not ok or type(all) ~= "table" then return end
        results = all
    end
    for _, result in ipairs(results) do
        local key = result.itemKey
        local id = key and Plain(key.itemID)
        ConsiderID(id)
        -- Requested items: note random-suffix versions ("... of Agility") and
        -- the plain version's own lowest price (Auctionator mixes them: it
        -- keeps one price per item ID). Writs never have suffixes.
        if type(id) == "number" and (id < WRIT_ID_MIN or id > WRIT_ID_MAX) and Interesting(id) then
            ns.RecordBrowseKey(id, Plain(key.itemSuffix) or 0, Plain(result.minPrice))
        end
    end
end

-- Quest window: count ------------------------------------------------------------

-- The writ a quest is for: by quest ID (any game language), else by its
-- title ("Craftsman's Writ: <item>", English or a name the game gave us).
local function WritForQuest(title, questID)
    local entry = ns.EntryForQuest(questID)
    if entry then return entry.item end
    title = ns.CanonicalName(title)
    if type(title) ~= "string" or title:sub(1, #PREFIX) ~= PREFIX then return nil end
    return title:sub(#PREFIX + 1)
end

local function LearnFromQuestDetail()
    local questID = GetQuestID and Plain(GetQuestID())
    local item = WritForQuest(GetTitleText and Plain(GetTitleText()), questID)
    if not item then return end
    ns.AddWrit(item)
    local text = GetQuestText and Plain(GetQuestText())
    -- "...the note is requesting 1 Red Mageweave Pants, along with..."
    local count = type(text) == "string" and tonumber(text:match("requesting (%d+) "))
    if count then
        ns.Learned(item, true).count = count
        changed = true
    end
end

-- Quest log: turn-in point -------------------------------------------------------

local function ForEachQuest(callback)
    if C_QuestLog and C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetInfo then
        local count = C_QuestLog.GetNumQuestLogEntries() or 0
        for index = 1, count do
            local info = C_QuestLog.GetInfo(index)
            if info and not info.isHeader then callback(Plain(info.title), Plain(info.questID)) end
        end
    elseif GetNumQuestLogEntries and GetQuestLogTitle then
        local count = GetNumQuestLogEntries() or 0
        for index = 1, count do
            local title, _, _, isHeader, _, _, _, questID = GetQuestLogTitle(index)
            if not isHeader then callback(Plain(title), Plain(questID)) end
        end
    end
end

local function RootMap()
    if not C_Map or not C_Map.GetBestMapForUnit or not C_Map.GetMapInfo then return end
    local mapID = C_Map.GetBestMapForUnit("player")
    local guard = 0
    while mapID and guard < 10 do
        local info = C_Map.GetMapInfo(mapID)
        if not info or not info.parentMapID or info.parentMapID == 0 then break end
        mapID = info.parentMapID
        guard = guard + 1
    end
    return mapID
end

-- The quest's marker on one map, or nil.
local function MarkerOnMap(questID, mapID)
    local ok, quests = pcall(C_QuestLog.GetQuestsOnMap, mapID)
    if not ok or type(quests) ~= "table" then return end
    for _, quest in ipairs(quests) do
        if Plain(quest.questID) == questID then
            local x, y = Plain(quest.x), Plain(quest.y)
            -- Positions outside 0-1 are markers projected from another map
            -- (e.g. a Desolace turn-in seen from Mulgore), not on this one.
            if type(x) == "number" and type(y) == "number"
                and x >= 0 and x <= 1 and y >= 0 and y <= 1 then
                return x, y
            end
        end
    end
end

-- The turn-in is "the location marked on your map": find the quest's own map
-- marker. C_QuestLog.GetNextWaypoint is not used: it gives the next step of
-- the route there (a zone exit, a tram, a flight master), not the turn-in.
-- `expectedMapID` (the Data.lua turn-in map, if any) breaks ties.
local function FindQuestLocation(questID, expectedMapID)
    if not (C_QuestLog and C_QuestLog.GetQuestsOnMap) then return end
    -- The map Data.lua names, when the marker is on it.
    if expectedMapID then
        local x, y = MarkerOnMap(questID, expectedMapID)
        if x then return expectedMapID, x, y end
    end
    -- The map the game files the quest under, when the client says.
    if C_QuestLog.GetQuestUiMapID then
        local ok, questMap = pcall(C_QuestLog.GetQuestUiMapID, questID)
        questMap = ok and Plain(questMap)
        if type(questMap) == "number" and questMap > 0 then
            local x, y = MarkerOnMap(questID, questMap)
            if x then return questMap, x, y end
        end
    end
    if not C_Map or not C_Map.GetMapChildrenInfo then return end
    local root = RootMap()
    if not root then return end
    local ok, maps = pcall(C_Map.GetMapChildrenInfo, root, nil, true)
    if not ok or type(maps) ~= "table" then return end
    -- The most detailed map that shows the marker (zone or city over continent);
    -- among equally detailed maps, the one Data.lua expects.
    local best
    for _, map in ipairs(maps) do
        local x, y = MarkerOnMap(questID, map.mapID)
        if x then
            local rank = (map.mapType or 0) * 2 + (map.mapID == expectedMapID and 1 or 0)
            if not best or rank > best.rank then
                best = { mapID = map.mapID, rank = rank, x = x, y = y }
            end
        end
    end
    if best then return best.mapID, best.x, best.y end
end

local function LearnTurnIns()
    local active = {} -- writs in the quest log now (accepting a writ uses up the item)
    ForEachQuest(function(title, questID)
        if type(questID) ~= "number" then return end
        local item = WritForQuest(title, questID)
        if not item then return end
        active[item] = true
        ns.AddWrit(item)
        local learned = ns.Learned(item, true)
        local entry = ns.writsByItem[item]
        -- Remember the quest ID when Data.lua has none or a different one,
        -- so turn-ins and the done check find this writ.
        if entry and entry.quest ~= questID and learned.quest ~= questID then
            learned.quest = questID
        end
        if learned.turnIn then return end
        local expected = entry and entry.turnIn and entry.turnIn.mapID
        local mapID, x, y = FindQuestLocation(questID, expected)
        if mapID and x and y then
            local info = C_Map.GetMapInfo and C_Map.GetMapInfo(mapID)
            learned.turnIn = {
                mapID = mapID, x = x, y = y, zone = info and info.name or ("map " .. mapID),
                method = ns.TURN_IN_METHOD,
            }
            changed = true
            local _, source = ns.TurnIn(entry or { item = item })
            if source == "confirmed" then
                ns.Report(("confirmed the turn-in for %s: %s %.1f, %.1f"):format(item, learned.turnIn.zone, x * 100, y * 100))
            end
        end
    end)
    for item in pairs(active) do
        if not ns.activeWrits[item] then changed = true end
    end
    for item in pairs(ns.activeWrits) do
        if not active[item] then changed = true end
    end
    ns.activeWrits = active
end

-- Events -------------------------------------------------------------------------

-- Redraws the window once, a moment after the last change, instead of once
-- per event (AH scans and item-data loads fire many events in a burst).
local flushQueued = false
function Flush()
    if not changed or flushQueued then return end
    flushQueued = true
    C_Timer.After(0.3, function()
        flushQueued = false
        changed = false
        ns.RefreshWindow()
    end)
end

local questLogQueued = false
local function QueueQuestLogScan(delay)
    if questLogQueued then return end
    questLogQueued = true
    C_Timer.After(delay, function()
        questLogQueued = false
        LearnTurnIns()
        Flush()
    end)
end

local events = CreateFrame("Frame")
local function TryRegister(event)
    pcall(events.RegisterEvent, events, event)
end
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_LOGIN")
TryRegister("BAG_UPDATE_DELAYED")
TryRegister("AUCTION_HOUSE_SHOW")
TryRegister("AUCTION_HOUSE_CLOSED")
TryRegister("AUCTION_ITEM_LIST_UPDATE")
TryRegister("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
TryRegister("AUCTION_HOUSE_BROWSE_RESULTS_ADDED")
TryRegister("ITEM_SEARCH_RESULTS_UPDATED")
TryRegister("COMMODITY_SEARCH_RESULTS_UPDATED")
TryRegister("GET_ITEM_INFO_RECEIVED")
TryRegister("ITEM_DATA_LOAD_RESULT") -- some clients send this instead (itemID, success)
TryRegister("QUEST_DETAIL")
TryRegister("QUEST_ACCEPTED")
TryRegister("QUEST_LOG_UPDATE")
TryRegister("QUEST_TURNED_IN")
TryRegister("CHAT_MSG_SYSTEM")
TryRegister("COMMODITY_PURCHASE_SUCCEEDED")
TryRegister("COMMODITY_PURCHASE_FAILED")
TryRegister("AUCTION_HOUSE_PURCHASE_COMPLETED")
TryRegister("PLAYER_MONEY")
TryRegister("BANKFRAME_OPENED")
TryRegister("BANKFRAME_CLOSED")
TryRegister("PLAYERBANKSLOTS_CHANGED")
TryRegister("PLAYERREAGENTBANKSLOTS_CHANGED")

-- A writ was turned in: mark it done for good on this character.
local function OnQuestTurnedIn(questID)
    questID = Plain(questID)
    local entry = ns.EntryForQuest(questID)
    if not entry and type(questID) == "number" and C_QuestLog and C_QuestLog.GetTitleForQuestID then
        local ok, title = pcall(C_QuestLog.GetTitleForQuestID, questID)
        local item = WritForQuest(ok and Plain(title) or nil, nil)
        entry = item and ns.writsByItem[item]
    end
    if not entry then return end
    ns.MarkTurnedIn(entry.item)
    ns.activeWrits[entry.item] = nil
    -- Done with this writ: off the shopping list.
    if ns.InList(entry.item) then ns.SetInList(entry.item, false) end
    changed = true
end

events:SetScript("OnEvent", function(_, event, arg1, arg2)
    if event == "ADDON_LOADED" then
        if arg1 == addonName then ns.InitializeDatabase() end
        return
    elseif event == "PLAYER_LOGIN" then
        ns.Report("loaded. Type /wledger to open the writ table.")
        ns.RegisterPriceUpdates()
        ns.LoadLocalNames() -- non-English client: the game's names for our items
        ScanBags()
        QueueQuestLogScan(3)
        C_Timer.After(10, function()
            ns.bagsSettled = true
            ScanBags()
            Flush()
        end)
    elseif event == "BAG_UPDATE_DELAYED" then
        ScanBags()
        ScanBank() -- bank bags and tabs (only while the bank is open)
    elseif event == "BANKFRAME_OPENED" then
        bankOpen = true
        -- A moment later: the bank's slots fill in after the frame opens.
        C_Timer.After(0.5, function()
            ScanBank()
            Flush()
        end)
    elseif event == "BANKFRAME_CLOSED" then
        -- No last read: while closing, the bank can already read as empty.
        bankOpen = false
    elseif event == "PLAYERBANKSLOTS_CHANGED" or event == "PLAYERREAGENTBANKSLOTS_CHANGED" then
        ScanBank()
    elseif event == "AUCTION_HOUSE_SHOW" then
        ns.ahOpen = true
        ahClosedAt = nil
        changed = true -- enables Buy/Scan
        ns.ShowAHButton()
    elseif event == "AUCTION_HOUSE_CLOSED" then
        ns.ahOpen = false
        ahClosedAt = GetTime()
        pendingCommodity = nil
        changed = true
        ns.HideAHButton()
        C_Timer.After(BID_WAIT, function() pendingBid = nil end)
    elseif event == "CHAT_MSG_SYSTEM" then
        OnChatLine(arg1, "system message")
    elseif event == "AUCTION_HOUSE_PURCHASE_COMPLETED" then
        ConfirmBid(Plain(arg1))
    elseif event == "PLAYER_MONEY" then
        ConfirmBid(nil)
    elseif event == "COMMODITY_PURCHASE_SUCCEEDED" or event == "COMMODITY_PURCHASE_FAILED" then
        local pending = pendingCommodity
        pendingCommodity = nil
        if not pending or event == "COMMODITY_PURCHASE_FAILED" then return end
        RecordPurchase(ns.KeyForID(pending.itemID) or ItemNameByID(pending.itemID), pending.n, "commodity", pending.itemID)
    elseif event == "AUCTION_ITEM_LIST_UPDATE" then
        ScanLegacyResults()
    elseif event == "AUCTION_HOUSE_BROWSE_RESULTS_ADDED" then
        ScanBrowseResults(arg1)
    elseif event == "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED" then
        ScanBrowseResults()
    elseif event == "ITEM_SEARCH_RESULTS_UPDATED" then
        ConsiderID(type(arg1) == "table" and arg1.itemID or nil)
    elseif event == "COMMODITY_SEARCH_RESULTS_UPDATED" then
        ConsiderID(arg1)
    elseif event == "GET_ITEM_INFO_RECEIVED" or event == "ITEM_DATA_LOAD_RESULT" then
        if type(arg1) ~= "number" then return end
        -- One of ours loaded: its name in this game language (redraw to show
        -- it). Bags, bank and purchases that waited for it are read now.
        if arg2 ~= false and not ns.EnglishClient() and ns.KeyForID(arg1) then
            ns.NoteID(arg1)
            changed = true
            if next(bagsPending) then ScanBags() end
            ScanBank()
            RecordWaitingPurchases()
        end
        if not pendingIDs[arg1] then
            Flush()
            return
        end
        pendingIDs[arg1] = nil
        -- Failed loads (no such item) are not requested again.
        if arg2 ~= false then ConsiderID(arg1) end
    elseif event == "QUEST_DETAIL" then
        LearnFromQuestDetail()
    elseif event == "QUEST_ACCEPTED" then
        QueueQuestLogScan(1)
        return
    elseif event == "QUEST_LOG_UPDATE" then
        QueueQuestLogScan(5)
        return
    elseif event == "QUEST_TURNED_IN" then
        OnQuestTurnedIn(arg1)
    end
    Flush()
end)

-- What the last "You won an auction" line said and how it was read (/wledger lastbuy).
function ns.ReportLastBuy()
    if not lastWon then
        ns.Report(("no \"You won an auction\" line seen since login (%d unreadable system messages)."):format(secretLines))
        return
    end
    ns.Report(("last purchase line (from the %s): %s"):format(lastWon.source, (tostring(lastWon.text):gsub("|", "||"))))
    ns.Report(("read as: \"%s\" x%d, %s"):format(lastWon.name, lastWon.count,
        lastWon.tracked and "a writ or requested item" or "not a writ item"))
end

-- Re-reads the quest log on demand (/wledger learn).
function ns.LearnNow()
    ScanBags()
    LearnTurnIns()
    Flush()
end
