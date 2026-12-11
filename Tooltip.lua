local _, ns = ...

-- Writs Ledger lines on every Craftsman's Writ tooltip (bags, Auction House,
-- chat links, mail): tier and reputation, the requested item and how many
-- you have, the turn-in, the item's cost and whether it is done.

local IsSecret = ns.IsSecret

-- The writ entry for an item ID and whether the item is the writ itself
-- (true) or the item a writ requests (false). nil when it is neither.
local function EntryForItemID(itemID)
    if type(itemID) ~= "number" or IsSecret(itemID) then return nil end
    ns.NoteID(itemID) -- non-English client: the game's name maps to ours
    -- By ID first (any game language): writs have no suffix versions, so the
    -- ID alone says which writ this is.
    local key = ns.KeyForID(itemID)
    if key and key:sub(1, #ns.WRIT_PREFIX) == ns.WRIT_PREFIX then
        local entry = ns.writsByItem[key:sub(#ns.WRIT_PREFIX + 1)]
        if entry then return entry, true end
    end
    local name
    if C_Item and C_Item.GetItemNameByID then
        local ok, value = pcall(C_Item.GetItemNameByID, itemID)
        if ok and not IsSecret(value) then name = value end
    end
    if type(name) == "string" then
        name = ns.CanonicalName(name) -- the game's capitals may differ from ours
        if name:sub(1, #ns.WRIT_PREFIX) ~= ns.WRIT_PREFIX then
            local entry = ns.writsByItem[name]
            if entry then return entry, false end
            return nil
        end
        local entry = ns.writsByItem[name:sub(#ns.WRIT_PREFIX + 1)]
        if entry then return entry, true end
        return nil
    end
    -- Name not loaded yet: writ items are numbered 264000-264999; find it among
    -- the IDs learned or in the data.
    if itemID < 264000 or itemID > 264999 then return nil end
    for _, entry in ipairs(ns.writs) do
        if ns.ItemID(ns.WritName(entry)) == itemID then return entry, true end
    end
end

-- "you have 3", "you have 3 (1 in bank), 2 in the mail": bags and bank (as of
-- your last bank visit) count, as in the table and the shopping list.
local function HaveText(name)
    local bags, bank, mail = ns.owned[name] or 0, ns.BankCount(name), ns.OnWay(name)
    return ("you have %d%s%s"):format(bags + bank, bank > 0 and (" (%d in bank)"):format(bank) or "",
        mail > 0 and (", %d in the mail"):format(mail) or "")
end

-- The item's full name as the tooltip shows it ("Wild Leather Helmet of
-- Agility"), our spelling; nil when it cannot be read.
local function TooltipItemName(tooltip)
    if not tooltip.GetItem then return nil end
    local ok, name, link = pcall(tooltip.GetItem, tooltip)
    if not ok then return nil end
    link = not IsSecret(link) and type(link) == "string" and link:match("|h%[(.-)%]|h") or nil
    name = link or (not IsSecret(name) and type(name) == "string" and name ~= "" and name) or nil
    return name and ns.CanonicalName(name)
end

-- Is this writ yours to fill: in your bags, accepted, or on your shopping list?
local function WritInPlay(entry)
    return (ns.owned[ns.WritName(entry)] or 0) > 0 or ns.activeWrits[entry.item] == true or ns.InList(entry.item)
end

-- On the item a writ asks for, while that writ is in play: so it is not sold
-- or used up by accident.
local function AddItemLines(tooltip, entry)
    local tier = ns.Tier(entry)
    local r, g, b = unpack(ns.TierColor(tier))
    tooltip:AddLine(" ")
    tooltip:AddLine("Writ item (Writs Ledger)", 0.2, 1, 0.6)
    tooltip:AddLine(("Requested by %s%s"):format(ns.LocalName(ns.WritName(entry)), tier and (" (" .. tier .. ")") or ""), r, g, b, true)
    local count, known = ns.Count(entry)
    local haveText = HaveText(entry.item)
    tooltip:AddLine(known and ("Needs %d, %s."):format(count, haveText) or (haveText:gsub("^y", "Y") .. "."), 1, 1, 1, true)
    local where = {}
    if (ns.owned[ns.WritName(entry)] or 0) > 0 then where[#where + 1] = "writ in your bags" end
    if ns.activeWrits[entry.item] then where[#where + 1] = "accepted" end
    if ns.InList(entry.item) then where[#where + 1] = "on your shopping list" end
    if #where > 0 then
        tooltip:AddLine(table.concat(where, ", "):gsub("^%l", string.upper) .. ".", 0.6, 0.6, 0.6, true)
    end
end

local function AddWritLines(tooltip, entry)
    local tier = ns.Tier(entry)
    local r, g, b = unpack(ns.TierColor(tier))
    tooltip:AddLine(" ")
    tooltip:AddLine("Writs Ledger", 0.2, 1, 0.6)
    local rep = ns.TIER_REP[tier or ""]
    tooltip:AddLine(("%s%s%s"):format(tier and (tier .. " writ") or "Writ",
        ns.Profession(entry) and (", " .. ns.Profession(entry)) or "",
        rep and (": %d reputation"):format(rep) or ""), r, g, b)

    local count, known = ns.Count(entry)
    local haveText = HaveText(entry.item)
    if known then
        tooltip:AddLine(("Requests %d %s (%s)"):format(count, ns.LocalName(entry.item), haveText), 1, 1, 1, true)
    else
        tooltip:AddLine(("Requests %s (%s)"):format(ns.LocalName(entry.item), haveText), 1, 1, 1, true)
    end

    local turnIn = ns.TurnIn(entry)
    if turnIn then
        local npc = turnIn.npc or (entry.turnIn and entry.turnIn.npc)
        tooltip:AddLine(("Turn-in: %s%s %.0f, %.0f"):format(npc and (npc .. ", ") or "", ns.ZoneName(turnIn),
            turnIn.x * 100, turnIn.y * 100), 0.8, 0.8, 0.8, true)
    else
        tooltip:AddLine("Turn-in: not known yet (accept the writ once to learn it).", 0.6, 0.6, 0.6, true)
    end

    local _, itemPrice, total = ns.Prices(entry)
    if itemPrice then
        tooltip:AddDoubleLine(known and count > 1 and ("Item x%d"):format(count) or "Item", ns.FormatMoney(itemPrice),
            0.8, 0.8, 0.8, 1, 1, 1)
    end
    if total then
        tooltip:AddDoubleLine("Writ + item", ns.FormatMoney(total), 0.8, 0.8, 0.8, 1, 1, 1)
    end

    if ns.Done(entry) then
        tooltip:AddLine("Done on this character.", 0.6, 0.6, 0.6, true)
    end
    if ns.InList(entry.item) then
        tooltip:AddLine("On your shopping list.", 0.4, 0.8, 1)
    end
end

local function Clear(tooltip) tooltip.writsLedgerShown = nil end

local function OnItemTooltip(tooltip, itemID)
    if not tooltip or tooltip.writsLedgerShown == itemID then return end
    local entry, isWrit = EntryForItemID(itemID)
    if not entry then return end
    if not isWrit and not WritInPlay(entry) then return end
    if not ns.Option(isWrit and "tooltipWrits" or "tooltipItems") then return end
    -- "Wild Leather Helmet of Agility" has the plain helmet's item ID, but no
    -- writ asks for it: only the exact item gets the note.
    if not isWrit then
        local shown = TooltipItemName(tooltip)
        if shown and shown ~= entry.item then return end
    end
    -- Once per tooltip, even if the hook fires twice; cleared with the tooltip.
    if not tooltip.writsLedgerHooked and tooltip.HookScript then
        tooltip.writsLedgerHooked = pcall(tooltip.HookScript, tooltip, "OnTooltipCleared", Clear)
    end
    if tooltip.writsLedgerHooked then tooltip.writsLedgerShown = itemID end
    local ok = pcall(isWrit and AddWritLines or AddItemLines, tooltip, entry)
    if ok and tooltip:IsShown() then tooltip:Show() end -- resize to the new lines
end

if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip, data)
        if type(data) ~= "table" then return end
        OnItemTooltip(tooltip, data.id)
    end)
else
    -- Older tooltip API.
    local function Hook(tooltip)
        if not tooltip or not tooltip.HookScript then return end
        pcall(tooltip.HookScript, tooltip, "OnTooltipSetItem", function(self)
            local _, link = self:GetItem()
            if type(link) == "string" and not IsSecret(link) then
                OnItemTooltip(self, tonumber(link:match("item:(%d+)")))
            end
        end)
    end
    Hook(GameTooltip)
    Hook(ItemRefTooltip)
end
