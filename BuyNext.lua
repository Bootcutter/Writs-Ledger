local _, ns = ...
local L = ns.L -- the addon's own text in the player's language (Locales/)

-- "Buy next": one button on the shopping list that you click over and over.
-- Each click does one step, and the label always says what the next click
-- does. The game needs a real click for every search, buy and confirm, so
-- this never buys on its own.
--
--   Find: X (n)            -> browse search for X, then a search of its item key
--                             (exact name, no random suffix: see OnBrowse)
--   Buy: X - 2g 40s        -> gear/writs: PlaceBid on the cheapest buyout
--   Buy: X x3 - 1g 20s     -> stackables: StartCommoditiesPurchase (asks the server for the price)
--   Confirm: X x3 - 1g 22s -> stackables: ConfirmCommoditiesPurchase at that price
--   Not on AH: X - skip    -> moves on
--
-- Right-click skips the current item. Purchases are counted by Learn.lua (it
-- watches PlaceBid / ConfirmCommoditiesPurchase and the "You won" line).

local EXPENSIVE = 1.5 -- unit price above this times Auctionator's saved price: warn
local WAIT = 8        -- seconds to wait for the AH to answer
-- Seconds a new price is shown, button greyed, before Buy/Confirm takes a
-- click: longer than a double-click, so one never buys by accident.
local READ_TIME = 0.6
local ITEM_SORTS = { { sortOrder = 4, reverseSort = false } }      -- buyout (as Auctionator)
local COMMODITY_SORTS = { { sortOrder = 0, reverseSort = false } } -- unit price

local button, info     -- info: the price box above the button
local phaseAt = 0      -- GetTime() of the last phase change
local phase = "idle" -- idle, browsing, searching, ready, quoting, confirm, buying, none
local target          -- { name, itemID, quantity, usual, itemKey, commodity, auctionID, price, total }
local skipped = {}    -- names skipped since the AH opened
local message         -- short note shown on the button after a failure
local waitToken = 0   -- bumps on every phase change; stale timeouts check it
local events = CreateFrame("Frame")

local function Plain(value)
    if ns.IsSecret(value) then return nil end
    return value
end

local function Call(func, ...)
    if type(func) ~= "function" then return false end
    local ok, a, b = pcall(func, ...)
    if not ok then return false end
    return true, Plain(a), Plain(b)
end

local AH = C_AuctionHouse

-- Events are only listened to while a step waits for the AH (cheap otherwise).
local LISTEN = {
    "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", "AUCTION_HOUSE_BROWSE_RESULTS_ADDED", "ITEM_SEARCH_RESULTS_UPDATED",
    "COMMODITY_SEARCH_RESULTS_UPDATED", "COMMODITY_PRICE_UPDATED", "COMMODITY_PRICE_UNAVAILABLE",
    "COMMODITY_PURCHASE_SUCCEEDED", "COMMODITY_PURCHASE_FAILED", "AUCTION_HOUSE_PURCHASE_COMPLETED",
    "AUCTION_HOUSE_SHOW_ERROR", "AUCTION_HOUSE_THROTTLED_SYSTEM_READY",
    "ITEM_KEY_ITEM_INFO_RECEIVED", -- a result's name loaded: check it again
}
local listening = false
local function Listen(on)
    if on == listening then return end
    listening = on
    for _, event in ipairs(LISTEN) do
        if on then pcall(events.RegisterEvent, events, event)
        else pcall(events.UnregisterEvent, events, event) end
    end
end

local function Refresh()
    if ns.RefreshShoppingList then ns.RefreshShoppingList() end
end

local function SetPhase(newPhase, note)
    if (phase == "quoting" or phase == "confirm") and newPhase ~= "confirm" and newPhase ~= "buying" then
        Call(AH and AH.CancelCommoditiesPurchase) -- drop a price quote we will not use
    end
    phase = newPhase
    phaseAt = GetTime()
    message = note
    waitToken = waitToken + 1
    if newPhase == "idle" then target = nil end
    -- A new price: the button is greyed for READ_TIME, then lights up.
    if newPhase == "ready" or newPhase == "confirm" then
        local token = waitToken
        C_Timer.After(READ_TIME + 0.05, function()
            if token == waitToken then Refresh() end
        end)
    end
    Listen(newPhase == "browsing" or newPhase == "searching" or newPhase == "quoting" or newPhase == "buying")
    Refresh()
end

local function Timeout(note)
    local token = waitToken
    C_Timer.After(WAIT, function()
        if token == waitToken then SetPhase("idle", note) end
    end)
end

-- The next shopping line still missing (and not skipped): name and how many.
local function NextLine()
    for _, line in ipairs(ns.ShoppingLines()) do
        if line.have < line.need and not skipped[line.name] then
            return line.name, line.need - line.have
        end
    end
end

local function SkippedCount()
    local count = 0
    for _ in pairs(skipped) do count = count + 1 end
    return count
end

-- Sends a query now, or as soon as the AH's throttle allows.
local pendingSend
local function Send(send)
    local ok, ready = Call(AH and AH.IsThrottledMessageSystemReady)
    if ok and ready == false then
        pendingSend = send
        return
    end
    pendingSend = nil
    send()
end

-- Steps ----------------------------------------------------------------------------

local function Find()
    local name, quantity = NextLine()
    if not name then
        if SkippedCount() > 0 then wipe(skipped) end -- "Retry skipped" click
        SetPhase("idle")
        return
    end
    local searchName = ns.SearchName(name)
    if not searchName then return SetPhase("idle", "names still loading; try again") end
    local itemID = ns.ItemID(name)
    -- "Usually": for items with random-suffix versions, the plain one's own price.
    local usual
    if itemID and ns.HasSuffixVersions(itemID) then usual = ns.PlainPrice(itemID) else usual = ns.Price(itemID) end
    target = { name = name, itemID = itemID, quantity = quantity, usual = usual }
    SetPhase("browsing")
    Timeout("no answer from the AH")
    Send(function()
        local ok = Call(AH and AH.SendBrowseQuery, {
            searchString = searchName, sorts = COMMODITY_SORTS, filters = {}, itemClassFilters = {},
        })
        if not ok then SetPhase("idle", "search failed") end
    end)
end

-- Names below are in our spelling (ns.CanonicalName): the game may write an
-- item with other capitals ("Pearl-handled" / "Pearl-Handled"), which is the
-- same item. Different words ("... of Agility") stay different names.
local function KeyName(itemKey)
    local ok, info = Call(AH and AH.GetItemKeyInfo, itemKey)
    local name = ok and type(info) == "table" and Plain(info.itemName) or nil
    return ns.CanonicalName(name), info
end

-- EXACT ITEM ONLY. Random-suffix items ("Wild Leather Helmet of Agility")
-- share the item ID of the plain item ("Wild Leather Helmet"), so the ID
-- alone never decides: the full name must be exactly the shopping line's
-- name, and the listing must have no suffix. A name that cannot be read
-- counts as no match.
local function NoSuffix(itemKey)
    return (Plain(itemKey and itemKey.itemSuffix) or 0) == 0
end

-- The listing's name in our spelling, or nil when it cannot be read or its
-- item ID is not the target's (the ID must match too, not just the name;
-- ported from PR #1 by Arkosh744).
local function ListingName(link)
    link = Plain(link)
    if type(link) ~= "string" then return nil end
    local id = tonumber(link:match("item:(%d+)"))
    if target and target.itemID and id ~= target.itemID then return nil end
    return ns.CanonicalName(link:match("|h%[(.-)%]|h"))
end

-- Browse results: find the exact item and search its listings.
local function OnBrowse()
    if phase ~= "browsing" or not target then return end
    local ok, results = Call(AH and AH.GetBrowseResults)
    if not ok or type(results) ~= "table" then return end
    local found, unread = nil, false
    for _, result in ipairs(results) do
        local key = result.itemKey
        local id = key and Plain(key.itemID)
        if id and NoSuffix(key) and (not target.itemID or id == target.itemID) then
            local name = KeyName(key)
            if name == target.name then
                found = key
                break
            elseif name == nil then
                unread = true -- item data still loading: ITEM_KEY_ITEM_INFO_RECEIVED retries
            end
        end
    end
    if not found then
        if unread then return end
        -- Only part of the results so far: ask for the rest before giving up.
        local _, full = Call(AH and AH.HasFullBrowseResults)
        if full == false and Call(AH and AH.RequestMoreBrowseResults) then return end
        SetPhase("none")
        return
    end
    target.itemKey = found
    target.itemID = target.itemID or Plain(found.itemID)
    local _, info = KeyName(found)
    target.commodity = type(info) == "table" and Plain(info.isCommodity) == true
    SetPhase("searching")
    Timeout("no answer from the AH")
    Send(function()
        local sent = Call(AH and AH.SendSearchQuery, found, target.commodity and COMMODITY_SORTS or ITEM_SORTS, false)
        if not sent then SetPhase("idle", "search failed") end
    end)
end

local function SameKey(a, b)
    return type(a) == "table" and type(b) == "table" and Plain(a.itemID) == Plain(b.itemID)
        and (Plain(a.itemLevel) or 0) == (Plain(b.itemLevel) or 0)
        and (Plain(a.itemSuffix) or 0) == (Plain(b.itemSuffix) or 0)
end

-- Stackables: cheapest units first, up to the quantity still missing.
local function OnCommodityResults(itemID)
    if phase ~= "searching" or not target or Plain(itemID) ~= target.itemID then return end
    target.commodity = true
    local _, count = Call(AH.GetNumCommoditySearchResults, target.itemID)
    local want, quantity, total = target.quantity, 0, 0
    for index = 1, count or 0 do
        local _, row = Call(AH.GetCommoditySearchResultInfo, target.itemID, index)
        if type(row) == "table" then
            local unit = Plain(row.unitPrice)
            local available = (Plain(row.quantity) or 0) - (Plain(row.numOwnerItems) or 0)
            if unit and available > 0 then
                local take = math.min(available, want - quantity)
                quantity, total = quantity + take, total + take * unit
                if quantity >= want then break end
            end
        end
    end
    if quantity == 0 then
        SetPhase("none")
        return
    end
    target.quantity, target.total = quantity, total
    SetPhase("ready")
end

-- Gear and writs: the cheapest listing with a buyout that is not your own.
local function OnItemResults(itemKey)
    if phase ~= "searching" or not target or not SameKey(itemKey, target.itemKey) then return end
    target.commodity = false
    local _, count = Call(AH.GetNumItemSearchResults, target.itemKey)
    local best
    for index = 1, count or 0 do
        local _, row = Call(AH.GetItemSearchResultInfo, target.itemKey, index)
        -- Every listing is checked again: no suffix, exact name from its link.
        if type(row) == "table" and not Plain(row.containsOwnerItem)
            and NoSuffix(row.itemKey) and ListingName(row.itemLink) == target.name then
            local buyout = Plain(row.buyoutAmount)
            if buyout and buyout > 0 and (not best or buyout < best.price) then
                -- One item per auction: on Forever the result's `quantity`
                -- is not the auction's size (a writ read 4 with 3 on the
                -- whole market), so it is not used.
                best = { auctionID = Plain(row.auctionID), price = buyout, quantity = 1 }
            end
        end
    end
    if not best or not best.auctionID then
        SetPhase("none")
        return
    end
    target.auctionID, target.total, target.quantity = best.auctionID, best.price, best.quantity
    SetPhase("ready")
end

local function CanAfford(amount)
    return not GetMoney or (Plain(GetMoney()) or 0) >= amount
end

-- Right before paying: is this still needed? A turn-in, a bag change or an
-- edit of the list since the offer was found can make it unnecessary.
-- Ported from PR #1 by Arkosh744.
local function StillNeeded()
    for _, line in ipairs(ns.ShoppingLines()) do
        if line.name == target.name then return line.need - line.have >= (target.quantity or 1) end
    end
    return false
end

local function Buy()
    if not target or not target.total then return SetPhase("idle") end
    if not StillNeeded() then return SetPhase("idle", "list changed") end
    if not CanAfford(target.total) then
        ns.Report("not enough money for " .. ns.LocalName(target.name) .. ".")
        return
    end
    if target.commodity then
        local ok = Call(AH.StartCommoditiesPurchase, target.itemID, target.quantity)
        if not ok then return SetPhase("idle", "buy failed") end
        SetPhase("quoting")
        Timeout("no price from the AH")
    else
        -- Last check, right before paying: this exact auction must be the
        -- exact item. Anything else (or an unreadable auction) buys nothing.
        local _, auction = Call(AH.GetAuctionInfoByID, target.auctionID)
        local name = type(auction) == "table" and ListingName(auction.itemLink)
        if name ~= target.name or (type(auction) == "table" and not NoSuffix(auction.itemKey)) then
            ns.Report(("did not buy: that auction is %s, not %s."):format(
                name and ("\"" .. ns.LocalName(name) .. "\"") or "not readable", ns.LocalName(target.name)))
            return SetPhase("idle", "not the exact item")
        end
        local ok = Call(AH.PlaceBid, target.auctionID, target.total)
        if not ok then return SetPhase("idle", "buy failed") end
        SetPhase("buying")
        Timeout("purchase not confirmed: check chat")
    end
end

local function Confirm()
    if not target or not target.total then return SetPhase("idle") end
    if not StillNeeded() then return SetPhase("idle", "list changed") end
    if not CanAfford(target.total) then
        ns.Report("not enough money for " .. ns.LocalName(target.name) .. ".")
        return SetPhase("idle")
    end
    local ok = Call(AH.ConfirmCommoditiesPurchase, target.itemID, target.quantity)
    if not ok then return SetPhase("idle", "buy failed") end
    SetPhase("buying")
    Timeout("purchase not confirmed: check chat")
end

events:SetScript("OnEvent", function(_, event, arg1, arg2)
    -- An Auctionator scan started meanwhile: its results are not ours, and a
    -- search now would cut the scan short. Stop (a quote is cancelled).
    if phase ~= "buying" and ns.AuctionatorScanning() then
        SetPhase("idle", "stopped for Auctionator's scan")
        return
    end
    if event == "AUCTION_HOUSE_THROTTLED_SYSTEM_READY" then
        local send = pendingSend
        pendingSend = nil
        if send then send() end
    elseif event == "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED" or event == "AUCTION_HOUSE_BROWSE_RESULTS_ADDED"
        or event == "ITEM_KEY_ITEM_INFO_RECEIVED" then
        OnBrowse()
    elseif event == "COMMODITY_SEARCH_RESULTS_UPDATED" then
        OnCommodityResults(arg1)
    elseif event == "ITEM_SEARCH_RESULTS_UPDATED" then
        OnItemResults(arg1)
    elseif event == "COMMODITY_PRICE_UPDATED" then
        if phase ~= "quoting" or not target then return end
        local total = Plain(arg2)
        if total then target.total = total end
        SetPhase("confirm")
    elseif event == "COMMODITY_PRICE_UNAVAILABLE" then
        if phase == "quoting" then SetPhase("idle", "price no longer available") end
    elseif event == "COMMODITY_PURCHASE_SUCCEEDED" or event == "AUCTION_HOUSE_PURCHASE_COMPLETED" then
        if phase == "buying" then SetPhase("idle") end
    elseif event == "COMMODITY_PURCHASE_FAILED" then
        if phase == "buying" then SetPhase("idle", "purchase failed") end
    elseif event == "AUCTION_HOUSE_SHOW_ERROR" then
        if phase == "buying" or phase == "quoting" then SetPhase("idle", "purchase failed") end
    end
end)

-- Button -------------------------------------------------------------------------------

local RED, GREY = "|cffff5050", "|cff9a9a9a"

local function Money(copper)
    return (ns.FormatMoney(copper):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

local function Expensive()
    if not target or not target.usual or not target.total or not target.quantity or target.quantity < 1 then return false end
    return target.total / target.quantity > target.usual * EXPENSIVE
end

local function Amount()
    return target.quantity and target.quantity > 1 and (" x" .. target.quantity) or ""
end

-- The price box: what the button is about to buy, and for how much. The button
-- label stays short so the price is never cut off; the full detail is here.
local function InfoText()
    if not ns.ahOpen or not target then return "" end -- the button shows any note
    local name = "|cffffffff" .. ns.LocalName(target.name) .. Amount() .. "|r"
    if phase == "browsing" or phase == "searching" then return name .. "\n" .. GREY .. L["searching..."] .. "|r" end
    if phase == "none" then return name .. "\n" .. RED .. L["not on the Auction House"] .. "|r" end
    if not target.total then return name end
    local usual = target.usual and target.quantity
        and (GREY .. "  " .. L["(usually %s)"]:format(Money(target.usual * target.quantity)) .. "|r") or ""
    local price
    if phase == "ready" and target.commodity then
        price = L["about %s"]:format(Money(target.total)) .. GREY .. L[", exact price next"] .. "|r"
    elseif phase == "confirm" then
        price = L["exact price %s"]:format(Money(target.total))
    else
        price = Money(target.total)
    end
    if Expensive() then
        return name .. "\n" .. RED .. price:gsub("|r", "|r" .. RED) .. "|r" .. usual
            .. "\n" .. RED .. L["Expensive: over 1.5x the usual price"] .. "|r"
    end
    return name .. "\n" .. "|cffffd100" .. price .. "|r" .. usual
end

local function Label()
    if not ns.ahOpen then return GREY .. L["Buy next (open the Auction House)"] .. "|r", false end
    if ns.AuctionatorScanning() then return GREY .. L["Buy next (paused while Auctionator scans)"] .. "|r", false end
    if phase == "browsing" or phase == "searching" then return L["Searching..."], false end
    if phase == "quoting" then return L["Getting the exact price..."], false end
    if phase == "buying" then return L["Buying..."], false end
    if phase == "none" then return RED .. L["Not on AH"] .. "|r - " .. L["skip"], true end
    -- Just shown: greyed (no click yet) until the price has been seen.
    local reading = GetTime() - phaseAt < READ_TIME
    if phase == "ready" then
        local text = L["Buy - %s"]:format(Money(target.total))
        if reading then return text, false end
        return (Expensive() and RED .. text .. "|r" or text), true
    end
    if phase == "confirm" then
        local text = L["Confirm - %s"]:format(Money(target.total))
        if reading then return text, false end
        return (Expensive() and RED .. text .. "|r" or text), true
    end
    local name, quantity = NextLine()
    local note = message and (GREY .. " (" .. L[message] .. ")|r") or ""
    if name then
        return L["Find: %s"]:format(ns.LocalName(name)) .. ("%s%s"):format(quantity > 1 and (" (" .. quantity .. ")") or "", note), true
    end
    local skippedCount = SkippedCount()
    if skippedCount > 0 then return L["Retry %d skipped"]:format(skippedCount) .. note, true end
    return GREY .. L["All bought"] .. "|r", false
end

-- Skips the current item (or the next one, before Find): no purchase, and a
-- price quote is dropped. "Retry N skipped" brings skipped items back.
local function Skip()
    if not ns.ahOpen or ns.AuctionatorScanning() then return end
    local name = target and target.name or NextLine()
    if name then skipped[name] = true end
    SetPhase("idle")
end

local function CanSkip()
    return ns.ahOpen and not ns.AuctionatorScanning() and phase ~= "buying"
        and (target ~= nil or NextLine() ~= nil)
end

local function OnClick(_, mouseButton)
    if not ns.ahOpen or ns.AuctionatorScanning() then return end
    if mouseButton == "RightButton" then
        Skip()
        return
    end
    -- A new price needs a moment to be read: a double-click must not buy.
    if (phase == "ready" or phase == "confirm") and GetTime() - phaseAt < READ_TIME then return end
    if phase == "idle" then
        Find()
    elseif phase == "none" then
        if target then skipped[target.name] = true end
        SetPhase("idle")
    elseif phase == "ready" then
        Buy()
    elseif phase == "confirm" then
        Confirm()
    end
end

local SKIP_WIDTH = 52
local skipButton

function ns.CreateBuyNextButton(parent, fullWidth)
    -- Buy next, with a small Skip button right of it.
    local width = fullWidth - SKIP_WIDTH - 4
    button = ns.CreateButton(parent, L["Buy next"], width, OnClick)
    button:SetHeight(22)
    button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    button:SetMotionScriptsWhileDisabled(true)
    local text = button:GetFontString()
    if text then
        text:SetWidth(width - 16)
        text:SetWordWrap(false)
    end
    -- Below the button: above it, the tooltip would cover the shopping list.
    ns.SetSimpleTooltip(button, L["Buy next"],
        L["Click again and again: Find, then Buy (stackable items: Buy, then Confirm). Red: over 1.5x the usual price. Skip (or right-click): leave this item for now."], "ANCHOR_BOTTOM")

    skipButton = ns.CreateButton(parent, L["Skip"], SKIP_WIDTH, Skip)
    skipButton:SetHeight(22)
    skipButton:SetPoint("LEFT", button, "RIGHT", 4, 0)
    skipButton:SetMotionScriptsWhileDisabled(true)
    ns.SetSimpleTooltip(skipButton, L["Skip"],
        L["Don't buy this one: moves on to the next missing item. Nothing is bought, and a price already asked for is dropped. At the end, \"Retry N skipped\" tries the skipped ones again."],
        "ANCHOR_BOTTOM")

    info = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    info:SetPoint("BOTTOMLEFT", button, "TOPLEFT", 2, 4)
    info:SetWidth(fullWidth - 4)
    info:SetJustifyH("LEFT")
    info:SetJustifyV("BOTTOM")
    info:SetSpacing(2)
    return button
end

function ns.UpdateBuyNext()
    if not button then return end
    local text, enabled = Label()
    button:SetText(text)
    button:SetEnabled(enabled)
    if skipButton then skipButton:SetEnabled(CanSkip()) end
    if info then info:SetText(InfoText()) end
end

-- Leaving the AH (or a scan starting) drops whatever was in progress.
function ns.ResetBuyNext()
    pendingSend = nil
    wipe(skipped)
    if phase ~= "idle" then SetPhase("idle") end
end
