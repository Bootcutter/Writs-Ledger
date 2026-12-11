local addonName, ns = ...
local L = ns.L -- the addon's own text in the player's language (Locales/)

-- The shopping list: the writs you ticked in the table, and what each one
-- needs (the writ itself and its requested items). At the Auction House it
-- sits beside the AH window: "Search all" sends one exact search for every
-- line still missing, and each line ticks itself off as you buy. Bought
-- items go to the mailbox on Forever, so a purchase counts at once (from the
-- server's "You won an auction" message, see Learn.lua) and stays counted
-- until it reaches your bags.

local WIDTH = 300
local LINE_HEIGHT = 16
local MAX_LINES = 24
local TOP = -66 -- below the title and the two summary rows (gold, reputation)
local BUY_NEXT_HEIGHT = 74 -- the price box (3 lines) and "Buy next" above the bottom buttons

local panel, lines, emptyText, moreText, searchButton, clearButton, exportButton, summary
local dismissed = false -- closed by hand: stays closed until opened again

-- Lines: { name, need, have, mail, entry, isWrit }, grouped per writ (the
-- writ, then its item). An item two writs ask for is one line.
function ns.ShoppingLines()
    local result, byName = {}, {}
    local function Add(name, need, entry, isWrit)
        local line = byName[name]
        if line then
            line.need = line.need + need
            return
        end
        line = { name = name, need = need, entry = entry, isWrit = isWrit }
        byName[name] = line
        result[#result + 1] = line
    end
    for _, entry in ipairs(ns.ListEntries()) do
        Add(ns.WritName(entry), 1, entry, true)
        Add(entry.item, ns.Count(entry) or 1, entry, false)
    end
    for _, line in ipairs(result) do
        line.mail = ns.OnWay(line.name)
        -- An accepted writ stays in the bags, so it already counts; noted in the tooltip.
        line.accepted = line.isWrit and ns.activeWrits[line.entry.item] == true
        -- Bags, mail and bank (as of your last bank visit) all count as had.
        line.bank = ns.BankCount(line.name)
        line.have = (ns.owned[line.name] or 0) + line.mail + line.bank
    end
    return result
end

local function Missing()
    local names = {}
    for _, line in ipairs(ns.ShoppingLines()) do
        if line.have < line.need then names[#names + 1] = line.name end
    end
    return names
end

-- Totals for the summary at the top:
--   left, total: cost of what is still missing / of the whole list (copper)
--   unpriced:    missing lines without an Auctionator price (not in `left`)
--   repReady, repTotal: reputation of the writs you have everything for /
--     of every writ on the list (base values, before the Diplomat perk)
--   ready, writs: the same in writs
local function Totals(all)
    local t = { left = 0, total = 0, unpriced = 0, repReady = 0, repTotal = 0, ready = 0, writs = 0 }
    local byName = {}
    for _, line in ipairs(all) do
        byName[line.name] = line
        local unit = ns.UnitPrice(line.name)
        local missing = math.max(0, line.need - line.have)
        if unit then
            t.total = t.total + unit * line.need
            t.left = t.left + unit * missing
        elseif missing > 0 then
            t.unpriced = t.unpriced + 1
        end
    end
    for _, entry in ipairs(ns.ListEntries()) do
        local rep = ns.TIER_REP[ns.Tier(entry) or ""] or 0
        local writ, item = byName[ns.WritName(entry)], byName[entry.item]
        local ready = writ and item and writ.have >= writ.need and item.have >= item.need
        t.writs, t.repTotal = t.writs + 1, t.repTotal + rep
        if ready then t.ready, t.repReady = t.ready + 1, t.repReady + rep end
    end
    return t
end

-- Every line, bought or not, with how many the writs need:
-- { { name, quantity }, ... }. For a reusable list in Auctionator.
local function AllCounts()
    local result = {}
    for _, line in ipairs(ns.ShoppingLines()) do
        result[#result + 1] = { name = line.name, quantity = line.need }
    end
    return result
end

-- Placement --------------------------------------------------------------------

local function AHWindow()
    local ah = _G.AuctionHouseFrame or _G.AuctionFrame
    if ah and ah:IsShown() then return ah end
end

local function Place()
    panel:ClearAllPoints()
    local ah = AHWindow()
    local main = _G.WritsLedgerFrame
    if ns.ahOpen and ah then
        panel:SetPoint("TOPLEFT", ah, "TOPRIGHT", 4, 0)
    elseif main and main:IsShown() then
        panel:SetPoint("TOPLEFT", main, "TOPRIGHT", 4, 0)
    else
        panel:SetPoint("RIGHT", UIParent, "RIGHT", -40, 0)
    end
end

-- Drawing ------------------------------------------------------------------------

local function LineTooltip(button)
    local line = button.line
    if not line then return end
    GameTooltip:SetOwner(button, "ANCHOR_RIGHT")
    GameTooltip:SetText(ns.LocalName(line.name), 1, 1, 1)
    GameTooltip:AddLine(L["Needed: %d. In your bags: %d."]:format(line.need, ns.owned[line.name] or 0), 0.8, 0.8, 0.8)
    if line.bank > 0 then
        GameTooltip:AddLine(L["In your bank: %d (as of your last visit)."]:format(line.bank), 0.4, 0.8, 1)
    end
    if line.accepted then
        GameTooltip:AddLine(L["Accepted: this writ is in your quest log."], 0.4, 1, 0.4)
    end
    if line.mail > 0 then
        GameTooltip:AddLine(L["Bought and on its way by mail: %d."]:format(line.mail), 0.4, 0.8, 1, true)
    end
    GameTooltip:AddLine(L["Click: search for it on the Auction House."], 0.6, 0.6, 0.6)
    GameTooltip:AddLine(L["Right-click: take this writ off the list."], 0.6, 0.6, 0.6)
    GameTooltip:Show()
end

local function CreateLine(index)
    local button = CreateFrame("Button", nil, panel)
    button:SetSize(WIDTH - 20, LINE_HEIGHT)
    button:SetPoint("TOPLEFT", panel, "TOPLEFT", 10, TOP - (index - 1) * LINE_HEIGHT)
    button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    local highlight = button:CreateTexture(nil, "HIGHLIGHT")
    highlight:SetAllPoints()
    highlight:SetColorTexture(1, 0.82, 0, 0.12)
    button.check = button:CreateTexture(nil, "ARTWORK")
    button.check:SetSize(14, 14)
    button.check:SetPoint("LEFT", 0, 0)
    button.check:SetTexture("Interface\\RaidFrame\\ReadyCheck-Ready")
    button.label = button:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    button.label:SetPoint("LEFT", 18, 0)
    button.label:SetWidth(WIDTH - 110)
    button.label:SetJustifyH("LEFT")
    button.label:SetWordWrap(false)
    button.count = button:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    button.count:SetPoint("RIGHT", -2, 0)
    button.count:SetJustifyH("RIGHT")
    button:SetScript("OnClick", function(self, mouseButton)
        local line = self.line
        if not line then return end
        if mouseButton == "RightButton" then
            ns.SetInList(line.entry.item, false)
        else
            ns.Buy({ line.name })
        end
    end)
    button:SetScript("OnEnter", LineTooltip)
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return button
end

local function Draw()
    local all = ns.ShoppingLines()
    local shown = math.min(#all, MAX_LINES)
    for index = 1, math.max(shown, #lines) do
        local button = lines[index]
        local line = all[index]
        if index <= shown then
            if not button then
                button = CreateLine(index)
                lines[index] = button
            end
            button.line = line
            local done = line.have >= line.need
            button.check:SetShown(done)
            if line.isWrit then
                local r, g, b = unpack(ns.TierColor(ns.Tier(line.entry)))
                local dim = done and 0.55 or 1
                button.label:SetText(ns.IconText(line.name, 12) .. ns.LocalName(line.entry.item) .. " |cff808080" .. L["(writ)"] .. "|r")
                button.label:SetTextColor(r * dim, g * dim, b * dim)
            else
                button.label:SetText("    " .. ns.IconText(line.name, 12) .. ns.LocalName(line.name))
                local grey = done and 0.55 or 1
                button.label:SetTextColor(grey, grey, grey)
            end
            local have = math.min(line.have, line.need)
            local mail = line.mail > 0 and (" |cff66ccff" .. L["(%d mail)"]:format(line.mail) .. "|r") or ""
            local bank = line.bank > 0 and (" |cff66ccff" .. L["(%d bank)"]:format(line.bank) .. "|r") or ""
            local colour = done and "|cff20ff20" or "|cffffffff"
            button.count:SetText(("%s%s %s%d/%d|r"):format(mail, bank, colour, have, line.need))
            button:Show()
        elseif button then
            button.line = nil
            button:Hide()
        end
    end

    -- Summary: cost left / total, reputation ready / total.
    if #all > 0 then
        local t = Totals(all)
        summary.totals = t
        -- Right-aligned values: left / total. A grey * when some missing
        -- lines have no price (the tooltip says how many).
        local left = (t.left == 0 and t.unpriced == 0) and ("|cff20ff20" .. L["done"] .. "|r") or ns.FormatMoney(t.left)
        summary.costValue:SetText(("%s |cff808080/|r %s"):format(left, ns.FormatMoney(t.total)))
        summary.costLabel:SetText(L["Left to buy"] .. (t.unpriced > 0 and "|cff808080*|r" or ""))
        summary.repValue:SetText(("%s%d|r|cff808080/|r%s"):format(
            t.ready == t.writs and "|cff20ff20" or "|cffffffff", t.repReady, L["%d rep"]:format(t.repTotal)))
        summary:Show()
    else
        summary:Hide()
    end
    emptyText:SetShown(#all == 0)
    moreText:SetShown(#all > MAX_LINES)
    if #all > MAX_LINES then moreText:SetText(L["+%d more"]:format(#all - MAX_LINES)) end

    local missing = #Missing()
    searchButton:SetText(missing > 0 and L["Search all (%d)"]:format(missing) or L["Search all"])
    searchButton:SetEnabled(ns.ahOpen and missing > 0 and not ns.AuctionatorScanning())
    clearButton:SetEnabled(#all > 0)
    -- At the AH, Auctionator searches a new list at once: not while it scans.
    exportButton:SetEnabled(#all > 0 and not (ns.ahOpen and ns.AuctionatorScanning()))
    ns.UpdateBuyNext()

    local rowsHeight = math.max(1, shown + (#all > MAX_LINES and 1 or 0)) * LINE_HEIGHT
    panel:SetHeight(-TOP + rowsHeight + 40 + BUY_NEXT_HEIGHT)
end

-- Construction -------------------------------------------------------------------

local function CreatePanel()
    panel = CreateFrame("Frame", "WritsLedgerShoppingFrame", UIParent, "BackdropTemplate")
    panel:SetBackdrop({
        bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = true, tileSize = 16, edgeSize = 16,
        insets = { left = 4, right = 4, top = 4, bottom = 4 },
    })
    panel:SetBackdropColor(0, 0, 0, 0.95)
    panel:SetWidth(WIDTH)
    panel:SetFrameStrata("HIGH")
    panel:SetClampedToScreen(true)
    panel:EnableMouse(true)
    panel:Hide()
    lines = {}

    local title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", 12, -10)
    title:SetText(L["Writs shopping list"])

    local close = CreateFrame("Button", nil, panel, "UIPanelCloseButton")
    close:SetSize(24, 24)
    close:SetPoint("TOPRIGHT", -2, -2)
    close:SetScript("OnClick", function()
        dismissed = true
        panel:Hide()
    end)

    -- Summary under the title, two rows: a short grey label on the left, the
    -- value right-aligned (in line with the counts below). Draw fills it in.
    summary = CreateFrame("Frame", nil, panel)
    summary:SetPoint("TOPLEFT", 12, -28)
    summary:SetSize(WIDTH - 24, 30)
    summary:EnableMouse(true)
    local function Row(label, y)
        local name = summary:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        name:SetPoint("LEFT", summary, "TOPLEFT", 0, y)
        name:SetText(label)
        local value = summary:CreateFontString(nil, "OVERLAY", "GameFontHighlight") -- a size up: the numbers matter
        value:SetPoint("RIGHT", summary, "TOPRIGHT", 0, y)
        value:SetJustifyH("RIGHT")
        value:SetWordWrap(false)
        return value, name
    end
    summary.costValue, summary.costLabel = Row(L["Left to buy"], -7) -- "*" added when some lines have no price
    summary.repValue = Row(L["Ready to turn in"], -24)
    summary:SetScript("OnEnter", function(self)
        local t = self.totals
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:SetText(L["Shopping list totals"])
        GameTooltip:AddLine(L["Gold: what the missing lines still cost at Auctionator's prices, then the whole list. What is in your bags, bank or the mail counts as had."], 1, 1, 1, true)
        if t and t.unpriced > 0 then
            GameTooltip:AddLine(t.unpriced == 1 and L["*: 1 missing line without a price, not counted."]
                or L["*: %d missing lines without a price, not counted."]:format(t.unpriced), 0.6, 0.6, 0.6, true)
        end
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(L["Reputation: the writs you have the writ and all items for, then every writ on the list. Base values, before the Diplomat perk."], 1, 1, 1, true)
        if t then
            GameTooltip:AddLine(L["%d of %d writs ready."]:format(t.ready, t.writs), 0.6, 0.6, 0.6, true)
        end
        GameTooltip:Show()
    end)
    summary:SetScript("OnLeave", function() GameTooltip:Hide() end)
    local divider = panel:CreateTexture(nil, "ARTWORK")
    divider:SetColorTexture(1, 0.82, 0, 0.3)
    divider:SetHeight(1)
    divider:SetPoint("TOPLEFT", 10, TOP + 4)
    divider:SetPoint("TOPRIGHT", -10, TOP + 4)

    emptyText = panel:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    emptyText:SetPoint("TOPLEFT", 12, TOP - 2)
    emptyText:SetWidth(WIDTH - 24)
    emptyText:SetJustifyH("LEFT")
    emptyText:SetText(L["Empty. Tick the box at the start of a row in the writ table to add a writ."])

    moreText = panel:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    moreText:SetPoint("TOPLEFT", 28, TOP - MAX_LINES * LINE_HEIGHT - 2)

    searchButton = ns.CreateButton(panel, L["Search all"], 110, function()
        local names = Missing()
        if #names > 0 then ns.Buy(names) end
    end)
    searchButton:SetPoint("BOTTOMLEFT", 10, 10)
    searchButton:SetMotionScriptsWhileDisabled(true)
    ns.SetSimpleTooltip(searchButton, L["Search all"],
        L["One exact search in Auctionator's Shopping tab for every line still missing. Click each listing there to buy it; the lines tick off as you buy."], "ANCHOR_BOTTOM")

    clearButton = ns.CreateButton(panel, L["Clear"], 60, function() ns.ClearList() end)
    clearButton:SetPoint("BOTTOMRIGHT", -10, 10)
    ns.SetSimpleTooltip(clearButton, L["Clear"], L["Empties the list."], "ANCHOR_BOTTOM")

    exportButton = ns.CreateButton(panel, L["To Auctionator"], 96, function()
        ns.ExportToAuctionator(AllCounts())
    end)
    exportButton:SetPoint("LEFT", searchButton, "RIGHT", 4, 0)
    exportButton:SetMotionScriptsWhileDisabled(true)
    ns.SetSimpleTooltip(exportButton, L["Save to Auctionator"],
        L["Saves every line (bought or not), with how many the writs need, as Auctionator's shopping list \"%s\" (replacing the last one). Use it from Auctionator's Shopping tab, on any character. At the Auction House, Auctionator searches it right away."]:format(ns.AUCTIONATOR_LIST), "ANCHOR_BOTTOM")

    -- Full width, above the other buttons: its label names the item and price.
    local buyNext = ns.CreateBuyNextButton(panel, WIDTH - 20)
    buyNext:SetPoint("BOTTOMLEFT", searchButton, "TOPLEFT", 0, 6)
end

-- Shows the panel when it has something to show: at the Auction House, or
-- beside the writ table. Hidden by hand, it waits for the button again.
local function Wanted()
    if dismissed then return false end
    if #ns.ListEntries() == 0 then return false end
    return ns.ahOpen or ns.WindowShown()
end

function ns.RefreshShoppingList()
    if not panel then
        if not Wanted() then return end
        CreatePanel()
    end
    if not (ns.ahOpen or ns.WindowShown()) then
        panel:Hide()
    elseif Wanted() then
        Place()
        Draw()
        panel:Show()
    elseif panel:IsShown() then
        Place()
        Draw() -- opened by hand with an empty list
    end
end

function ns.ToggleShoppingList()
    if not panel then CreatePanel() end
    if panel:IsShown() then
        dismissed = true
        panel:Hide()
    else
        dismissed = false
        Place()
        Draw()
        panel:Show()
    end
end

-- Called when a writ goes on or off the list.
function ns.ShoppingListChanged(added)
    if added then dismissed = false end
    ns.RefreshWindow()
end

-- Opening or closing the Auction House moves the panel there and back.
local events = CreateFrame("Frame")
for _, event in ipairs({ "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED" }) do
    pcall(events.RegisterEvent, events, event)
end
events:SetScript("OnEvent", function()
    -- Buy next starts over at every visit (drops a half-done step).
    ns.ResetBuyNext()
    -- A frame later: after Learn.lua has set ns.ahOpen and the AH window is laid out.
    C_Timer.After(0, function() ns.RefreshShoppingList() end)
end)
