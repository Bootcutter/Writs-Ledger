local _, ns = ...

-- "Buy next": one button on the shopping list that you click over and over.
-- Each click does one step, and the label always says what the next click
-- does. The game needs a real click for every search, buy and confirm, so
-- this never buys on its own.
--
--   Find: X (n)            -> browse search for X, then a search of its item key
--   Buy: X - 2g 40s        -> gear/writs: PlaceBid on the cheapest buyout
--   Buy: X x3 - 1g 20s     -> stackables: StartCommoditiesPurchase (asks the server for the price)
--   Confirm: X x3 - 1g 22s -> stackables: ConfirmCommoditiesPurchase at that price
--   Not on AH: X - skip    -> moves on
--
-- Right-click skips the current item. Purchases are counted by Learn.lua (it
-- watches PlaceBid / ConfirmCommoditiesPurchase and the "You won" line).

local EXPENSIVE = 1.5 -- unit price above this times Auctionator's saved price: warn
local WAIT = 8        -- seconds to wait for the AH to answer
local READ_TIME = 1   -- seconds a new price is shown before Buy/Confirm accepts a click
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
    local itemID = ns.ItemID(name)
    target = { name = name, itemID = itemID, quantity = quantity, usual = ns.Price(itemID) }
    SetPhase("browsing")
    Timeout("no answer from the AH")
    Send(function()
        local ok = Call(AH and AH.SendBrowseQuery, {
            searchString = name, sorts = COMMODITY_SORTS, filters = {}, itemClassFilters = {},
        })
        if not ok then SetPhase("idle", "search failed") end
    end)
end

local function KeyName(itemKey)
    local ok, info = Call(AH and AH.GetItemKeyInfo, itemKey)
    return ok and type(info) == "table" and Plain(info.itemName) or nil, info
end

-- Browse results: find the exact item and search its listings.
local function OnBrowse()
    if phase ~= "browsing" or not target then return end
    local ok, results = Call(AH and AH.GetBrowseResults)
    if not ok or type(results) ~= "table" then return end
    local found
    for _, result in ipairs(results) do
        local key = result.itemKey
        local id = key and Plain(key.itemID)
        if id and (id == target.itemID or (not target.itemID and KeyName(key) == target.name)) then
            found = key
            break
        end
    end
    if not found then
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
        if type(row) == "table" and not Plain(row.containsOwnerItem) then
            local buyout = Plain(row.buyoutAmount)
            if buyout and buyout > 0 and (not best or buyout < best.price) then
                best = { auctionID = Plain(row.auctionID), price = buyout, quantity = Plain(row.quantity) or 1 }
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

local function Buy()
    if not target or not target.total then return SetPhase("idle") end
    if not CanAfford(target.total) then
        ns.Report("not enough money for " .. target.name .. ".")
        return
    end
    if target.commodity then
        local ok = Call(AH.StartCommoditiesPurchase, target.itemID, target.quantity)
        if not ok then return SetPhase("idle", "buy failed") end
        SetPhase("quoting")
        Timeout("no price from the AH")
    else
        local ok = Call(AH.PlaceBid, target.auctionID, target.total)
        if not ok then return SetPhase("idle", "buy failed") end
        SetPhase("buying")
        Timeout("purchase not confirmed: check chat")
    end
end

local function Confirm()
    if not target or not target.total then return SetPhase("idle") end
    if not CanAfford(target.total) then
        ns.Report("not enough money for " .. target.name .. ".")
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
    elseif event == "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED" or event == "AUCTION_HOUSE_BROWSE_RESULTS_ADDED" then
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
    local name = "|cffffffff" .. target.name .. Amount() .. "|r"
    if phase == "browsing" or phase == "searching" then return name .. "\n" .. GREY .. "searching...|r" end
    if phase == "none" then return name .. "\n" .. RED .. "not on the Auction House|r" end
    if not target.total then return name end
    local usual = target.usual and target.quantity
        and (GREY .. "  (usually " .. Money(target.usual * target.quantity) .. ")|r") or ""
    local price
    if phase == "ready" and target.commodity then
        price = "about " .. Money(target.total) .. GREY .. ", exact price next|r"
    elseif phase == "confirm" then
        price = "exact price " .. Money(target.total)
    else
        price = Money(target.total)
    end
    if Expensive() then
        return name .. "\n" .. RED .. price:gsub("|r", "|r" .. RED) .. "|r" .. usual
            .. "\n" .. RED .. "Expensive: over 1.5x the usual price|r"
    end
    return name .. "\n" .. "|cffffd100" .. price .. "|r" .. usual
end

local function Label()
    if not ns.ahOpen then return GREY .. "Buy next (open the Auction House)|r", false end
    if ns.AuctionatorScanning() then return GREY .. "Buy next (paused while Auctionator scans)|r", false end
    if phase == "browsing" or phase == "searching" then return "Searching...", false end
    if phase == "quoting" then return "Getting the exact price...", false end
    if phase == "buying" then return "Buying...", false end
    if phase == "none" then return RED .. "Not on AH|r - skip", true end
    if phase == "ready" then
        local text = "Buy - " .. Money(target.total)
        return (Expensive() and RED .. text .. "|r" or text), true
    end
    if phase == "confirm" then
        local text = "Confirm - " .. Money(target.total)
        return (Expensive() and RED .. text .. "|r" or text), true
    end
    local name, quantity = NextLine()
    local note = message and (GREY .. " (" .. message .. ")|r") or ""
    if name then
        return ("Find: %s%s%s"):format(name, quantity > 1 and (" (" .. quantity .. ")") or "", note), true
    end
    local skippedCount = SkippedCount()
    if skippedCount > 0 then return ("Retry %d skipped"):format(skippedCount) .. note, true end
    return GREY .. "All bought|r", false
end

local function OnClick(_, mouseButton)
    if not ns.ahOpen or ns.AuctionatorScanning() then return end
    if mouseButton == "RightButton" then
        local name = target and target.name or NextLine()
        if name then skipped[name] = true end
        SetPhase("idle")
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

function ns.CreateBuyNextButton(parent, width)
    button = ns.CreateButton(parent, "Buy next", width, OnClick)
    button:SetHeight(22)
    button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    button:SetMotionScriptsWhileDisabled(true)
    local text = button:GetFontString()
    if text then
        text:SetWidth(width - 16)
        text:SetWordWrap(false)
    end
    ns.SetSimpleTooltip(button, "Buy next",
        "Click it over and over: it finds the next missing item, then buys the cheapest listing "
        .. "(stackable items ask for the exact price first, then you confirm). The button always says "
        .. "what the next click does; the box above it names the item and its price. Red means it "
        .. "costs more than 1.5x the usual price. Right-click skips an item.")

    info = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    info:SetPoint("BOTTOMLEFT", button, "TOPLEFT", 2, 4)
    info:SetWidth(width - 4)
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
    if info then info:SetText(InfoText()) end
end

-- Leaving the AH (or a scan starting) drops whatever was in progress.
function ns.ResetBuyNext()
    pendingSend = nil
    wipe(skipped)
    if phase ~= "idle" then SetPhase("idle") end
end
