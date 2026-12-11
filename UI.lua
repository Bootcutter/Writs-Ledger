local addonName, ns = ...
local L = ns.L -- the addon's own text in the player's language (Locales/)

-- The writ table window. One row per writ:
--   [list] Writ (tier colour) xN | Profession | Turn-in
--     | Have: Writ | Items | Done | Buy: Writ | Item | Writ + item
-- The three prices are buttons: at the Auction House a click searches
-- Auctionator's Shopping tab for that part. Prices come from Auctionator's
-- saved prices, so the window works anywhere; buying and Scan need the AH.

local ROW_HEIGHT = 20
local VISIBLE_ROWS = 20
local WIDTH = 1024     -- widest window (every column shown); Layout() sets the real width
local MIN_WIDTH = 800  -- narrowest: the filter rows above the table need this much
local HEADER_Y = -114  -- below the three filter rows

-- Columns, left to right: key, title, width, justify, sort key, header
-- tooltip. `show`: the setting that shows it (ns.ColumnSetting; none =
-- always shown). `group`: the separated area it belongs to ("have", "buy").
-- `grow`: share of the room left by hidden columns. Positions (x) are
-- computed by Layout().
local COLUMNS = {
    { key = "name",   title = "Writ (requested item)", width = 196, justify = "LEFT",  sort = "name", grow = 0.4 },
    { key = "done",   title = "Done",                   width = 30,  justify = "CENTER", sort = "done",
      tip = "A check: this character has turned in this writ, and the whole row is dimmed. Each writ can be turned in once per character." },
    { key = "prof",   title = "Profession",             width = 96,  justify = "LEFT",  sort = "profession", show = "profession" },
    { key = "turnIn", title = "Turn-in",                width = 214, justify = "LEFT",  sort = "turnIn", grow = 0.6 },
    -- The have area, right of a separator: what you already have.
    { key = "haveWrit", title = "Writ",                 width = 30,  justify = "CENTER", sort = "haveWrit", show = "have", group = "have",
      tip = "A check: the writ is in your bags. |cff66ccffB|r: it is in your bank." },
    { key = "have",   title = "Items",                  width = 34,  justify = "CENTER", sort = "have", show = "have", group = "have",
      tip = "Requested items in your bags and bank: |cffffffff2/5|r is 2 of the 5 the writ asks for, "
          .. "|cff20ff205/5|r is enough. |cff66ccffB|r: some are in your bank. Empty: none. The bank is read "
          .. "whenever you open it, so it shows what it held at your last visit." },
    -- The buy area, right of a separator: each price is a button.
    { key = "writ",   title = "Writ",                   width = 76,  justify = "CENTER", sort = "writ", price = true, show = "fullPrices", group = "buy",
      tip = "Cheapest writ on the AH. At the Auction House, click a price to search for it in Auctionator." },
    { key = "item",   title = "Item",                   width = 76,  justify = "CENTER", sort = "item", price = true, show = "fullPrices", group = "buy",
      tip = "The requested items, all of them (count x cheapest). Click to search for the item." },
    { key = "total",  title = "Writ + item",            width = 76,  justify = "CENTER", sort = "total", price = true, group = "buy",
      tip = "Writ and items together. Click to search for both at once.",
      -- With the full prices off it is the only price: "Price".
      shortTitle = "Price", shortTip = "The writ and its items together. At the Auction House, click to search for both at once." },
}
-- Separated areas: a line down the table, and a label right of it.
local GROUPS = { have = { label = "Have:", room = 40 }, buy = { label = "Buy:", room = 46 } }
local LEFT_X = 30          -- first column
local GROUP_GAP = 6        -- before an area's separator line
local RIGHT_ROOM = 28      -- right of the last column: the scroll bar
for _, column in ipairs(COLUMNS) do column.baseWidth = column.width end

local function ColumnShown(column)
    return not column.show or ns.ColumnSetting(column.show)
end

-- Places the shown columns left to right and sets the window width
-- (layoutWidth): as wide as the columns need, at least MIN_WIDTH. Sets
-- column.x / column.width / column.shown and each area's separator x
-- (GROUPS[g].x, nil when the area is hidden).
local layoutWidth = WIDTH
local function ComputeLayout()
    for _, group in pairs(GROUPS) do group.x = nil end
    local x, lastGroup = LEFT_X, nil
    for _, column in ipairs(COLUMNS) do
        column.shown = ColumnShown(column)
        column.width = column.baseWidth
        if column.shown then
            if column.group and column.group ~= lastGroup then
                x = x + GROUP_GAP
                GROUPS[column.group].x = x
                x = x + GROUPS[column.group].room
            end
            lastGroup = column.group or lastGroup
            x = x + column.width + (column.price and 8 or 4)
        end
    end
    -- The window fits the shown columns, but never below MIN_WIDTH; the
    -- room up to that goes to the columns that grow.
    local needed = x + RIGHT_ROOM
    layoutWidth = math.max(MIN_WIDTH, math.min(WIDTH, needed))
    local spare = math.max(0, layoutWidth - needed)
    -- Second pass: grow, then place.
    for _, column in ipairs(COLUMNS) do
        if column.grow then column.width = column.baseWidth + math.floor(spare * column.grow) end
    end
    for _, group in pairs(GROUPS) do group.x = nil end
    x, lastGroup = LEFT_X, nil
    for _, column in ipairs(COLUMNS) do
        if column.shown then
            if column.group and column.group ~= lastGroup then
                x = x + GROUP_GAP
                GROUPS[column.group].x = x
                x = x + GROUPS[column.group].room
            end
            lastGroup = column.group or lastGroup
            column.x = x
            x = x + column.width + (column.price and 8 or 4)
        end
    end
end
ComputeLayout() -- defaults until the saved settings are read (Layout() redoes it)
local CHECK_ICON = "|TInterface\\RaidFrame\\ReadyCheck-Ready:14:14|t"
local BANK_MARK = "|cff66ccffB|r" -- in the bank (at your last bank visit)
-- A small map (edges cropped), in front of each known turn-in.
local MAP_ICON = "|TInterface\\Icons\\INV_Misc_Map_01:14:14:0:0:64:64:5:59:5:59|t"

local state = {
    sort = "tier",
    ascending = true,
    tiers = { Apprentice = true, Journeyman = true, Expert = true, Artisan = true, Unknown = true },
    profession = nil, -- nil = all
    zones = nil,      -- nil = all; else set of zone names ("Unknown" = turn-in not learned yet)
    ownedOnly = false,
    hideDone = true,  -- hide writs this character has turned in (one turn-in each)
    bothOnAH = false, -- only writs whose writ and item were both on the AH in the last scan
    text = "",
    offset = 0,
}

local frame, rows, list, scrollBar, statusText, scanButton, lastScanText, professionButton, zoneButton, zonePopup, tierButtons
local listButton
local headerCheck
local headers          -- column key -> header button
local hideDoneCheck    -- "Hide completed"
local Layout, ToggleColumnMenu -- defined further down (columns menu and placement)
local ahButton

function ns.WindowShown()
    return frame ~= nil and frame:IsShown()
end

-- Data -------------------------------------------------------------------------

local function Professions()
    local seen, result = {}, {}
    for _, entry in ipairs(ns.writs) do
        for _, profession in ipairs(ns.Professions(entry)) do
            if not seen[profession] then
                seen[profession] = true
                result[#result + 1] = profession
            end
        end
    end
    table.sort(result)
    return result
end

-- Zone of a writ's turn-in, or "Unknown" when it is not learned yet.
local function ZoneKey(entry)
    local turnIn = ns.TurnIn(entry)
    return turnIn and ns.ZoneName(turnIn) or "Unknown"
end

-- Everything the search box looks in, lower case: the item, its professions,
-- tier, turn-in zone and NPC.
local function SearchText(entry)
    local parts = { entry.item, ns.LocalName(entry.item), ns.Profession(entry) or "", ns.ProfessionText(entry) or "",
        ns.Tier(entry) or "", L[ns.Tier(entry) or ""] }
    local turnIn = ns.TurnIn(entry)
    if turnIn then
        parts[#parts + 1] = ns.ZoneName(turnIn) or ""
        parts[#parts + 1] = turnIn.npc or ""
    end
    return ns.Lower(table.concat(parts, "\n"))
end

-- Turn-in zones grouped by continent, for the zone dropdown:
-- { { name = continent, zones = { { name = zone, count = writs }, ... } }, ... }
-- Kalimdor first, then Eastern Kingdoms, with a "Not learned yet" group
-- (zone "Unknown") last.
local function ZoneGroups()
    local groups, byName, counts = {}, {}, {}
    for _, entry in ipairs(ns.writs) do
        local zone = ZoneKey(entry)
        if not counts[zone] then
            counts[zone] = 0
            local continent = zone == "Unknown" and "~" or (ns.Continent(entry) or "Other")
            local group = byName[continent]
            if not group then
                group = { name = continent, zones = {} }
                byName[continent] = group
                groups[#groups + 1] = group
            end
            group.zones[#group.zones + 1] = { name = zone }
        end
        counts[zone] = counts[zone] + 1
    end
    -- Map order, west to east: Kalimdor, then Eastern Kingdoms, then any other
    -- continent by name, and "Not learned yet" ("~") last.
    local rank = {}
    for i, mapID in ipairs({ 1414, 1415 }) do -- Kalimdor, Eastern Kingdoms
        local info = C_Map.GetMapInfo(mapID)
        if info and info.name then rank[info.name] = i end
    end
    local function Rank(name) return name == "~" and 99 or rank[name] or 50 end
    table.sort(groups, function(a, b)
        local ra, rb = Rank(a.name), Rank(b.name)
        if ra ~= rb then return ra < rb end
        return a.name < b.name
    end)
    for _, group in ipairs(groups) do
        if group.name == "~" then group.name = L["Not learned yet"] end
        table.sort(group.zones, function(a, b) return a.name < b.name end)
        for _, zone in ipairs(group.zones) do zone.count = counts[zone.name] end
    end
    return groups
end

-- Writs and requested items you have, bags and bank together; then the
-- bank's share of each (saved at your last bank visit).
local function OwnedCounts(entry)
    local writName = ns.WritName(entry)
    local writBank, itemBank = ns.BankCount(writName), ns.BankCount(entry.item)
    return (ns.owned[writName] or 0) + writBank, (ns.owned[entry.item] or 0) + itemBank, writBank, itemBank
end

local function Matches(entry)
    local tier = ns.Tier(entry) or "Unknown"
    if not state.tiers[tier] then return false end
    if state.profession then
        local found = false
        for _, profession in ipairs(ns.Professions(entry)) do
            if profession == state.profession then found = true end
        end
        if not found then return false end
    end
    if state.zones and not state.zones[ZoneKey(entry)] then return false end
    if state.ownedOnly then
        local writs, items = OwnedCounts(entry)
        if writs == 0 and items == 0 then return false end
    end
    if state.hideDone and ns.Done(entry) then return false end
    if state.bothOnAH then
        local writOn, itemOn = ns.OnAHParts(entry)
        if not (writOn and itemOn) then return false end
    end
    if state.text ~= "" then
        -- Every word must match one of: item, profession, tier, turn-in zone
        -- or NPC ("tailoring tanaris" = Tailoring writs handed in in Tanaris).
        local haystack = SearchText(entry)
        for word in state.text:gmatch("%S+") do
            if not haystack:find(word, 1, true) then return false end
        end
    end
    return true
end

local function SortValue(entry, key)
    if key == "name" then return ns.Lower(ns.LocalName(entry.item)) end
    if key == "profession" then return ns.Lower(ns.ProfessionText(entry) or "~") end
    if key == "tier" then return ns.TIER_ORDER[ns.Tier(entry) or ""] or 99 end
    -- Have columns: most first (a plain click puts what you have on top).
    if key == "haveWrit" then
        local writs = OwnedCounts(entry)
        return -writs
    end
    if key == "have" then
        local _, items = OwnedCounts(entry)
        local count = ns.Count(entry) or 1
        return -math.min(1, items / count) -- share of what the writ needs
    end
    if key == "done" then return ns.Done(entry) and 0 or 1 end
    if key == "turnIn" then
        local turnIn = ns.TurnIn(entry)
        return turnIn and ns.Lower(ns.ZoneName(turnIn)) or "~"
    end
    local writPrice, itemPrice, total = ns.Prices(entry)
    if key == "writ" then return writPrice end
    if key == "item" then return itemPrice end
    if key == "total" then return total end
end

-- Filters and sort order between sessions (not the search text).
local FILTER_FLAGS = { "ownedOnly", "bothOnAH", "hideDone", "ascending" }

local function CopySet(set)
    if type(set) ~= "table" then return nil end
    local copy = {}
    for key, value in pairs(set) do copy[key] = value end
    return copy
end

local function LoadFilters()
    local saved = ns.SavedFilters()
    if not saved then return end
    for _, flag in ipairs(FILTER_FLAGS) do
        if type(saved[flag]) == "boolean" then state[flag] = saved[flag] end
    end
    if type(saved.tiers) == "table" then
        for tier, on in pairs(saved.tiers) do
            if state.tiers[tier] ~= nil then state.tiers[tier] = on == true end
        end
    end
    if type(saved.profession) == "string" then state.profession = saved.profession end
    state.zones = CopySet(saved.zones) -- nil = all zones
    if type(saved.sort) == "string" then state.sort = saved.sort end
end

local function SaveFilters()
    local saved = ns.SavedFilters()
    if not saved then return end
    for _, flag in ipairs(FILTER_FLAGS) do saved[flag] = state[flag] end
    saved.tiers = CopySet(state.tiers)
    saved.profession = state.profession
    saved.zones = CopySet(state.zones)
    saved.sort = state.sort
end

local function BuildList()
    -- Sorted by a column that is now hidden: back to tier order.
    for _, column in ipairs(COLUMNS) do
        if column.sort == state.sort and not ColumnShown(column) then
            state.sort, state.ascending = "tier", true
        end
    end
    SaveFilters() -- every rebuild follows a change (or a refresh): keep them current
    list = {}
    for _, entry in ipairs(ns.writs) do
        if Matches(entry) then list[#list + 1] = entry end
    end
    local key, ascending = state.sort, state.ascending
    local values = {}
    for _, entry in ipairs(list) do values[entry] = SortValue(entry, key) end
    table.sort(list, function(a, b)
        local va, vb = values[a], values[b]
        if va == vb then
            -- Ties: by tier, then name.
            local ta = ns.TIER_ORDER[ns.Tier(a) or ""] or 99
            local tb = ns.TIER_ORDER[ns.Tier(b) or ""] or 99
            if ta ~= tb then return ta < tb end
            return a.item < b.item
        end
        -- Unknown values (no price yet) always last.
        if va == nil then return false end
        if vb == nil then return true end
        if ascending then return va < vb end
        return va > vb
    end)
    local maxOffset = math.max(0, #list - VISIBLE_ROWS)
    state.offset = math.min(state.offset, maxOffset)
end

-- Drawing ----------------------------------------------------------------------

local function AgeText(age)
    if not age or age < 1 then return "" end
    return " |cff808080" .. L["%dd"]:format(age) .. "|r" -- days
end

local NOT_ON_AH = "|cffff5050"

local function PlainText(text)
    return (text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

local function PriceText(price, age, onAH)
    local text = ns.FormatMoney(price)
    if onAH == false then
        -- Not on the AH in the last scan: red (an old price, or "--").
        text = NOT_ON_AH .. PlainText(text) .. "|r"
    elseif price and age and age >= 1 then
        -- Prices not from today's scan are greyed out (writ prices swing daily).
        text = "|cff9a9a9a" .. text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") .. "|r"
    end
    return text
end

local function DrawRow(row, entry)
    row.entry = entry
    if not entry then
        row:Hide()
        return
    end
    local tier = ns.Tier(entry)
    local r, g, b = unpack(ns.TierColor(tier))
    local done = ns.Done(entry)
    -- Done: the whole row is dimmed (the Done check stays bright).
    for key, cell in pairs(row.cells) do
        -- Prices are dimmed with their button below, not twice.
        if key ~= "writ" and key ~= "item" and key ~= "total" then
            cell:SetAlpha((done and key ~= "done") and 0.45 or 1)
        end
    end
    for _, button in ipairs(row.buy) do button:SetAlpha(done and 0.45 or 1) end
    -- The tier as a coloured bar at the row's left edge (a setting).
    row.tierBar:SetShown(ns.ColumnSetting("tierBar"))
    row.tierBar:SetColorTexture(r, g, b, done and 0.35 or 0.9)
    -- How many the writ asks for goes with the item: "Mithril Bar x5".
    local count, known = ns.Count(entry)
    count = count or 1
    local need = ""
    if not known then need = " |cff808080x?|r"
    elseif count > 1 then need = " |cff9a9a9ax" .. count .. "|r" end
    row.cells.name:SetText(ns.IconText(entry.item) .. ns.LocalName(entry.item) .. need)
    row.cells.name:SetTextColor(r, g, b)
    row.cells.prof:SetText(ns.ProfessionText(entry) or "|cff808080?|r")

    -- Have: writ (check), items ("2/5", green when enough), done (check).
    -- Empty cells mean no.
    -- A blue B: (some of) it is in the bank, as of your last bank visit.
    local writs, items, writBank, itemBank = OwnedCounts(entry)
    if writs > writBank then
        row.cells.haveWrit:SetText(CHECK_ICON)
    else
        row.cells.haveWrit:SetText(writBank > 0 and BANK_MARK or "")
    end
    row.cells.have:SetText(items > 0
        and ((items >= count and "|cff20ff20" or "|cffffffff") .. items .. "/" .. count .. "|r"
            .. (itemBank > 0 and BANK_MARK or "")) or "")
    row.cells.done:SetText(done and CHECK_ICON or "")

    local turnIn, source = ns.TurnIn(entry)
    if turnIn then
        -- Confirmed in your own quest log: white; from the data only: pale.
        local colour = source == "confirmed" and "|cffffffff" or "|cffd8d0b0"
        -- The map icon shows the turn-in is a button (map + waypoint).
        row.cells.turnIn:SetText(("%s %s%s|r |cffb0b0b0%.0f, %.0f|r"):format(MAP_ICON, colour, ns.ZoneName(turnIn),
            turnIn.x * 100, turnIn.y * 100))
    else
        row.cells.turnIn:SetText("|cff808080accept once to learn|r")
    end

    local writPrice, itemPrice, total, writAge, itemAge = ns.Prices(entry)
    local writOn, itemOn = ns.OnAH(writPrice, writAge), ns.OnAH(itemPrice, itemAge)
    row.cells.writ:SetText(PriceText(writPrice, writAge, writOn) .. AgeText(writAge))
    row.cells.item:SetText(PriceText(itemPrice, itemAge, itemOn) .. AgeText(itemAge))
    -- The total is only as fresh as its older part.
    row.cells.total:SetText(PriceText(total, total and math.max(writAge or 0, itemAge or 0) or nil,
        writOn and itemOn))
    -- Writ or item missing from the AH in the last scan: the line is tinted red.
    row.notOnAH:SetShown(not (writOn and itemOn))

    -- The prices are buttons: a lighter box at the AH, a dim one elsewhere.
    local canBuy = ns.ahOpen and not ns.AuctionatorScanning()
    for _, button in ipairs(row.buy) do
        button:SetEnabled(canBuy)
        button.Paint()
    end
    row.listCheck:SetEnabled(not done) -- completed: can't go on the list
    row.listCheck:SetChecked(ns.InList(entry.item))
    row:Show()
end

-- Defined before DrawRows, which calls it (a local is only visible below it).
local function LastScanText()
    local progress = ns.ScanProgress()
    if progress then
        return "|cffffd100" .. L["Auctionator scanning... %d%%"]:format(math.floor(progress * 100 + 0.5)) .. "|r"
    end
    local text
    local last = ns.LastScan()
    if not last then
        text = L["Last scan: never"]
    else
        local seconds = math.max(0, time() - last)
        if seconds < 60 then text = L["Last scan: just now"]
        elseif seconds < 3600 then text = L["Last scan: %d min ago"]:format(seconds / 60)
        elseif seconds < 86400 then text = L["Last scan: %d h ago"]:format(seconds / 3600)
        else text = L["Last scan: %d days ago"]:format(seconds / 86400) end
    end
    -- Most prices older than today: say so (writ prices swing from day to day).
    local age = ns.TypicalPriceAge()
    if age and age >= 1 then
        local old = age == 1 and L["Prices 1 day old."] or L["Prices %d days old."]:format(age)
        text = ("|cffffd100%s|r  %s"):format(old, text)
    end
    return text
end

-- "  12 of 150 done." for this character.
local function DoneText()
    local done, total = ns.DoneCount()
    return "  " .. L["%d of %d done."]:format(done, total)
end

-- The sorted column: its header in white on a gold band with an arrow
-- (up = ascending), and a faint band down the table. Sorted by tier (no
-- column), nothing is marked.
local sortBand
local function RefreshSortHeaders()
    if not headers then return end
    local sortedColumn
    for _, column in ipairs(COLUMNS) do
        local header = headers[column.key]
        local sorted = column.shown and column.sort == state.sort
        header.sortBg:SetShown(sorted)
        header.arrow:SetShown(sorted)
        header.text:ClearAllPoints()
        if sorted then
            sortedColumn = column
            header.text:SetTextColor(1, 1, 1)
            -- Centred titles move left a little to make room for the arrow.
            local room = column.justify == "LEFT" and 0 or 10
            header.text:SetPoint("TOPLEFT")
            header.text:SetPoint("BOTTOMRIGHT", -room, 0)
            local textWidth = math.min(header.text:GetStringWidth() or 0, column.width - room)
            local x = column.justify == "LEFT" and (textWidth + 3) or ((column.width - room + textWidth) / 2 + 2)
            header.arrow:ClearAllPoints()
            header.arrow:SetPoint("LEFT", header, "LEFT", x, 0)
            if state.ascending then
                header.arrow:SetTexCoord(0, 0.5625, 1, 0)
            else
                header.arrow:SetTexCoord(0, 0.5625, 0, 1)
            end
        else
            header.text:SetAllPoints()
            header.text:SetTextColor(1, 0.82, 0)
        end
    end
    if not sortBand then
        sortBand = frame:CreateTexture(nil, "BACKGROUND", nil, 2)
        sortBand:SetColorTexture(1, 0.82, 0, 0.05)
    end
    sortBand:SetShown(sortedColumn ~= nil)
    if sortedColumn then
        sortBand:ClearAllPoints()
        sortBand:SetPoint("TOPLEFT", frame, "TOPLEFT", sortedColumn.x - 2, HEADER_Y - 18)
        sortBand:SetSize(sortedColumn.width + 4, VISIBLE_ROWS * ROW_HEIGHT)
    end
end

local function DrawRows()
    if not frame then return end
    RefreshSortHeaders()
    for index, row in ipairs(rows) do
        DrawRow(row, list[state.offset + index])
    end
    local maxOffset = math.max(0, #list - VISIBLE_ROWS)
    scrollBar:SetMinMaxValues(0, maxOffset)
    scrollBar:SetValue(state.offset)
    scrollBar:SetShown(maxOffset > 0)

    local onAH = 0
    for _, entry in ipairs(list) do
        local writOn, itemOn = ns.OnAHParts(entry)
        if writOn and itemOn then onAH = onAH + 1 end
    end
    local where = ""
    if not ns.ahOpen then
        where = "  |cffff8080" .. L["Open the Auction House to buy or scan."] .. "|r"
    elseif ns.AuctionatorScanning() then
        where = "  |cffffd100" .. L["Buy is paused until Auctionator's scan finishes."] .. "|r"
    end
    statusText:SetText(L["%d writs shown, %d with writ and item both on the AH."]:format(#list, onAH) .. DoneText() .. where)
    scanButton:SetEnabled(ns.ahOpen and not ns.AuctionatorScanning())
    lastScanText:SetText(LastScanText())
    listButton:SetText(L["Shopping list (%d)"]:format(#ns.ListEntries()))
    -- Header box: ticked when every writ shown that isn't completed is on the list.
    if headerCheck then
        local eligible, allIn = 0, true
        for _, entry in ipairs(list) do
            if not ns.Done(entry) then
                eligible = eligible + 1
                if not ns.InList(entry.item) then allIn = false end
            end
        end
        headerCheck:SetChecked(eligible > 0 and allIn)
        headerCheck:SetEnabled(eligible > 0)
    end
end

local function RefreshTierButtons()
    for tier, button in pairs(tierButtons) do
        local r, g, b = unpack(ns.TierColor(tier ~= "Unknown" and tier or nil))
        local on = state.tiers[tier]
        button.label:SetTextColor(on and r or r * 0.35, on and g or g * 0.35, on and b or b * 0.35)
        button.check:SetShown(on)
    end
    professionButton:SetText(L["Profession: %s"]:format(state.profession and L[state.profession] or L["All"]))
    local label = L["All"]
    if state.zones then
        local picked, count = nil, 0
        for zone in pairs(state.zones) do picked, count = zone, count + 1 end
        label = count == 0 and L["None"] or count == 1 and L[picked] or L["%d selected"]:format(count)
    end
    zoneButton:SetText(L["Zones: %s"]:format(label))
end

-- Only the scan text at the top (cheap; called on every scan progress step).
function ns.RefreshScanStatus()
    if ns.WindowShown() and lastScanText then lastScanText:SetText(LastScanText()) end
end

function ns.RefreshWindow()
    if ns.RefreshShoppingList then ns.RefreshShoppingList() end
    if not ns.WindowShown() then return end
    BuildList()
    DrawRows()
end

-- Row tooltip ----------------------------------------------------------------------

-- `click`: on a price button, what a click there searches for.
local function ShowRowTooltip(row, click)
    local entry = row.entry
    if not entry or not GameTooltip then return end
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    local tier = ns.Tier(entry)
    local r, g, b = unpack(ns.TierColor(tier))
    GameTooltip:SetText(ns.LocalName(ns.WritName(entry)), r, g, b)
    local rep = ns.TIER_REP[tier or ""]
    GameTooltip:AddLine((tier and L["%s writ"]:format(L[tier]) or L["Unknown tier"]) .. " - "
        .. (ns.ProfessionText(entry) or L["unknown profession"]), 1, 1, 1)
    if rep then GameTooltip:AddLine(L["%d reputation per turn-in"]:format(rep), r, g, b) end
    local count, known = ns.Count(entry)
    GameTooltip:AddLine(known and L["Requests %d %s"]:format(count, ns.LocalName(entry.item))
        or L["Requests %s (count not seen yet; right-click the writ to learn it)"]:format(ns.LocalName(entry.item)), 1, 1, 1, true)
    -- Where what you have is: bags, and the bank as of your last visit.
    local writs, items, writBank, itemBank = OwnedCounts(entry)
    local function Where(total, bank)
        if total == 0 then return L["none"] end
        if bank == 0 then return L["%d in bags"]:format(total) end
        if bank == total then return L["%d in bank"]:format(total) end
        return L["%d in bags, %d in bank"]:format(total - bank, bank)
    end
    if writs > 0 or items > 0 then
        GameTooltip:AddLine(L["You have: writ %s; items %s."]:format(Where(writs, writBank), Where(items, itemBank)),
            0.4, 0.8, 1, true)
    end
    if writBank > 0 or itemBank > 0 then
        GameTooltip:AddLine(L["Bank as of your last visit."], 0.6, 0.6, 0.6)
    end
    if ns.Done(entry) then
        GameTooltip:AddLine(L["Already done on this character."], 0.6, 0.6, 0.6)
    end
    if ns.InList(entry.item) then
        GameTooltip:AddLine(L["On your shopping list."], 0.4, 0.8, 1)
    end
    local turnIn, source = ns.TurnIn(entry)
    if turnIn then
        local continent = ns.Continent(entry)
        -- A confirmed point has no NPC name; the data's name still applies.
        local npc = turnIn.npc or (entry.turnIn and entry.turnIn.npc) or L["the map marker"]
        GameTooltip:AddLine(L["Turn-in: %s, %s %.1f, %.1f"]:format(npc, ns.ZoneName(turnIn),
            turnIn.x * 100, turnIn.y * 100), 0.8, 0.8, 0.8, true)
        GameTooltip:AddLine((continent and (continent .. ". ") or "") .. L["Click the row to pin it on the map."],
            0.6, 0.6, 0.6, true)
        -- Only worth a line when it needs attention.
        if source == "differs" then
            GameTooltip:AddLine(L["Your quest log showed another point: /wledger report"], 1, 0.82, 0, true)
        end
    else
        GameTooltip:AddLine(L["Turn-in: not known yet. Accept this writ once and it is learned."], 0.6, 0.6, 0.6, true)
    end
    local writPrice, itemPrice, _, writAge, itemAge = ns.Prices(entry)
    local function AgeLine(age)
        if not age then return "" end
        if age < 1 then return " " .. L["(today)"] end
        return " " .. (age == 1 and L["(1 day old)"] or L["(%d days old)"]:format(age))
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddDoubleLine(L["Writ"], ns.FormatMoney(writPrice) .. AgeLine(writAge), 1, 1, 1, 1, 1, 1)
    GameTooltip:AddDoubleLine(L["Item"] .. (known and count > 1 and (" x" .. count) or ""),
        ns.FormatMoney(itemPrice) .. AgeLine(itemAge), 1, 1, 1, 1, 1, 1)
    local writOn, itemOn = ns.OnAH(writPrice, writAge), ns.OnAH(itemPrice, itemAge)
    local itemID = ns.ItemID(entry.item)
    if itemID and ns.HasSuffixVersions(itemID) then
        GameTooltip:AddLine(L["Also sold as random-enchant versions (\"%s of ...\"). The item price and Buy next count only the plain %s."]:format(ns.LocalName(entry.item), ns.LocalName(entry.item)), 0.6, 0.6, 0.6, true)
    end
    if not (writOn and itemOn) then
        local missing = (not writOn and not itemOn) and L["Neither the writ nor the item was on the Auction House in the last scan."]
            or (not writOn and L["The writ was not on the Auction House in the last scan."]
                or L["The item was not on the Auction House in the last scan."])
        GameTooltip:AddLine(missing, 1, 0.31, 0.31, true)
    end
    if not ns.ItemID(ns.WritName(entry)) or not ns.ItemID(entry.item) then
        GameTooltip:AddLine(L["Missing prices fill in after the item has been seen once (Scan, or in your bags)."], 0.6, 0.6, 0.6, true)
    end
    if type(click) == "string" then
        GameTooltip:AddLine(" ")
        if not ns.ahOpen then
            GameTooltip:AddLine(L["Open the Auction House to buy."], 1, 0.5, 0.5, true)
        elseif ns.AuctionatorScanning() then
            GameTooltip:AddLine(L["Buying is paused until Auctionator's scan finishes."], 1, 0.82, 0, true)
        else
            GameTooltip:AddLine(L[click], 0.25, 1, 0.25, true)
        end
    end
    GameTooltip:Show()
end

-- Construction -----------------------------------------------------------------------

local function CreateButton(parent, text, width, onClick)
    local button = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    button:SetSize(width, 20)
    button:SetText(text)
    button:SetScript("OnClick", onClick)
    return button
end

-- `anchor`: where the tooltip goes (default above). The shopping list's
-- buttons use "ANCHOR_BOTTOM" so the tooltip does not cover the list.
local function SetSimpleTooltip(widget, title, text, anchor)
    widget:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, anchor or "ANCHOR_TOP")
        GameTooltip:SetText(title)
        if text then GameTooltip:AddLine(text, 1, 1, 1, true) end
        GameTooltip:Show()
    end)
    widget:SetScript("OnLeave", function() GameTooltip:Hide() end)
end
ns.CreateButton, ns.SetSimpleTooltip = CreateButton, SetSimpleTooltip

local function CreateRow(parent, index)
    local row = CreateFrame("Button", nil, parent)
    row:SetSize(WIDTH - 40, ROW_HEIGHT)
    row:SetPoint("TOPLEFT", parent, "TOPLEFT", 8, HEADER_Y - 18 - (index - 1) * ROW_HEIGHT)
    if index % 2 == 0 then
        local stripe = row:CreateTexture(nil, "BACKGROUND")
        stripe:SetAllPoints()
        stripe:SetColorTexture(0.8, 0.8, 0.85, 0.08) -- every other row: a faint grey band
    end
    local notOnAH = row:CreateTexture(nil, "BACKGROUND", nil, 1)
    notOnAH:SetAllPoints()
    notOnAH:SetColorTexture(1, 0, 0, 0.10)
    notOnAH:Hide()
    row.notOnAH = notOnAH
    local highlight = row:CreateTexture(nil, "HIGHLIGHT")
    highlight:SetAllPoints()
    highlight:SetColorTexture(1, 0.82, 0, 0.12)
    local tierBar = row:CreateTexture(nil, "ARTWORK")
    tierBar:SetPoint("TOPLEFT", 0, -1)
    tierBar:SetPoint("BOTTOMLEFT", 0, 1)
    tierBar:SetWidth(3)
    row.tierBar = tierBar

    row.cells = {}
    row.slots = {}
    row.buy = {}
    for _, column in ipairs(COLUMNS) do
        local owner = row
        if column.price then
            -- The price is the buy button: at the AH a click searches
            -- Auctionator for that part. A flat button, so the price keeps
            -- its colours (grey = old, red = not on the AH) when disabled.
            owner = CreateFrame("Button", nil, row)
            owner:SetSize(column.width, ROW_HEIGHT - 4)
            owner:SetPoint("LEFT", row, "LEFT", column.x - 8, 0)
            owner:SetMotionScriptsWhileDisabled(true)
            -- A flat box with 1 px rounded corners: the fill is two
            -- overlapping rectangles, each one pixel short at the corners.
            -- Opaque colours, so the overlap does not show. No border at
            -- rest; a gold one (also corner-cut) on hover.
            local function Rect(sub, left, top, right, bottom)
                local texture = owner:CreateTexture(nil, "BACKGROUND", nil, sub)
                texture:SetPoint("TOPLEFT", left, -top)
                texture:SetPoint("BOTTOMRIGHT", -right, bottom)
                return texture
            end
            local fill = { Rect(3, 0, 1, 0, 1), Rect(3, 1, 0, 1, 0) }
            local border = {
                Rect(4, 1, 0, 1, ROW_HEIGHT - 5), Rect(4, 1, ROW_HEIGHT - 5, 1, 0), -- top, bottom
                Rect(4, 0, 1, column.width - 1, 1), Rect(4, column.width - 1, 1, 0, 1), -- left, right
            }
            for _, line in ipairs(border) do line:SetColorTexture(1, 0.82, 0, 0.9) end
            local hovered, pressed = false, false
            -- rest: a shade lighter than the row; dimmer away from the AH.
            local function Paint()
                local enabled = owner:IsEnabled()
                local r, g, b = 0.11, 0.11, 0.12 -- disabled
                if enabled and pressed then r, g, b = 0.22, 0.17, 0.02
                elseif enabled and hovered then r, g, b = 0.32, 0.25, 0.04
                elseif enabled then r, g, b = 0.19, 0.19, 0.21 end
                for _, texture in ipairs(fill) do texture:SetColorTexture(r, g, b, 1) end
                for _, line in ipairs(border) do line:SetShown(enabled and hovered) end
            end
            owner.Paint = Paint
            local function Hover(on)
                hovered = on
                if not on then pressed = false end
                Paint()
            end
            owner:SetScript("OnMouseDown", function()
                pressed = true
                Paint()
            end)
            owner:SetScript("OnMouseUp", function()
                pressed = false
                Paint()
            end)
            local key = column.key
            local function Names(entry)
                if key == "writ" then return { ns.WritName(entry) } end
                if key == "item" then return { entry.item } end
                return { ns.WritName(entry), entry.item }
            end
            local what = key == "writ" and "Click: search Auctionator's Shopping tab for the writ."
                or key == "item" and "Click: search Auctionator's Shopping tab for the item."
                or "Click: search Auctionator's Shopping tab for the writ and the item."
            owner:SetScript("OnClick", function()
                if row.entry then ns.Buy(Names(row.entry)) end
            end)
            owner:SetScript("OnEnter", function()
                Hover(true)
                ShowRowTooltip(row, what)
            end)
            owner:SetScript("OnLeave", function()
                Hover(false)
                GameTooltip:Hide()
            end)
            row.buy[#row.buy + 1] = owner
        elseif column.key == "turnIn" then
            -- The turn-in is a link: click opens the map with a waypoint there.
            owner = CreateFrame("Button", nil, row)
            owner:SetSize(column.width, ROW_HEIGHT)
            owner:SetPoint("LEFT", row, "LEFT", column.x - 8, 0)
            local linkHighlight = owner:CreateTexture(nil, "HIGHLIGHT")
            linkHighlight:SetPoint("BOTTOMLEFT", 0, 2)
            linkHighlight:SetPoint("BOTTOMRIGHT", 0, 2)
            linkHighlight:SetHeight(1)
            linkHighlight:SetColorTexture(1, 0.82, 0, 0.8)
            owner:SetScript("OnClick", function()
                if row.entry then ns.ShowTurnInOnMap(row.entry) end
            end)
            owner:SetScript("OnEnter", function(self)
                local entry = row.entry
                GameTooltip:SetOwner(self, "ANCHOR_TOP")
                if entry and ns.TurnIn(entry) then
                    GameTooltip:SetText(L["Show on map"])
                    if not ns.OpenMapOnClick() then
                        GameTooltip:AddLine(L["Sets a waypoint on the turn-in (\"Open map on turn-in click\" is off)."], 1, 1, 1, true)
                    elseif ns.ahOpen then
                        GameTooltip:AddLine(L["Opens the world map with a waypoint on the turn-in. This closes the Auction House."], 1, 1, 1, true)
                    else
                        GameTooltip:AddLine(L["Opens the world map with a waypoint on the turn-in."], 1, 1, 1, true)
                    end
                else
                    GameTooltip:SetText(L["Turn-in not known yet"])
                    GameTooltip:AddLine(L["Accept this writ once and its turn-in is learned."], 1, 1, 1, true)
                end
                GameTooltip:Show()
            end)
            owner:SetScript("OnLeave", function() GameTooltip:Hide() end)
            row.turnInButton = owner
        end
        local text = owner:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        local width = column.width
        if owner == row then
            text:SetPoint("LEFT", row, "LEFT", column.x - 8, 0)
        elseif column.price then
            width = column.width - 6 -- inside the box
            text:SetPoint("CENTER", owner, "CENTER", 0, 0)
        else
            text:SetPoint("LEFT", owner, "LEFT", 0, 0)
        end
        text:SetWidth(width)
        text:SetJustifyH(column.justify)
        text:SetWordWrap(false)
        row.cells[column.key] = text
        -- What Layout() moves, resizes and hides for this column.
        row.slots[column.key] = (owner ~= row) and owner or text
    end

    -- Shopping list box, left of the name.
    local listCheck = CreateFrame("CheckButton", nil, row, "UICheckButtonTemplate")
    listCheck:SetSize(18, 18)
    listCheck:SetPoint("LEFT", row, "LEFT", 4, 0) -- right of the tier bar
    listCheck:SetScript("OnClick", function(self)
        if row.entry then ns.SetInList(row.entry.item, self:GetChecked()) end -- redraws
    end)
    listCheck:SetMotionScriptsWhileDisabled(true) -- the tooltip says why it is greyed
    SetSimpleTooltip(listCheck, L["Shopping list"],
        L["Adds this writ and its requested item to your shopping list. At the Auction House the list searches for everything at once and ticks items off as you buy them. Completed writs can't be added."])
    row.listCheck = listCheck

    row:RegisterForClicks("LeftButtonUp")
    row:SetScript("OnClick", function(self)
        local entry = self.entry
        if not entry then return end
        if IsModifiedClick and IsModifiedClick("CHATLINK") then
            local id = ns.ItemID(ns.WritName(entry))
            local getInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
            local link = id and getInfo and select(2, getInfo(id))
            if link and ChatEdit_InsertLink then ChatEdit_InsertLink(link) end
            return
        end
        ns.PinTurnIn(entry)
    end)
    row:SetScript("OnEnter", ShowRowTooltip)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return row
end

local function Scroll(delta)
    local maxOffset = math.max(0, #list - VISIBLE_ROWS)
    state.offset = math.max(0, math.min(maxOffset, state.offset - delta * 3))
    DrawRows()
end

-- Zone dropdown ------------------------------------------------------------------
-- A checkbox per turn-in zone, one column per continent (like the dungeon
-- finder's list). A continent's own checkbox toggles all its zones.

local ZONE_COLUMN_WIDTH, ZONE_ROW_HEIGHT = 190, 18

local function ZoneOn(zone)
    return not state.zones or state.zones[zone] == true
end

-- Sets zones on/off; collapses back to nil ("All") when everything is on.
local function SetZones(names, on)
    local groups = ZoneGroups()
    if not state.zones then
        state.zones = {}
        for _, group in ipairs(groups) do
            for _, zone in ipairs(group.zones) do state.zones[zone.name] = true end
        end
    end
    for _, name in ipairs(names) do state.zones[name] = on or nil end
    local all = true
    for _, group in ipairs(groups) do
        for _, zone in ipairs(group.zones) do
            if not state.zones[zone.name] then all = false end
        end
    end
    if all then state.zones = nil end
    state.offset = 0
    RefreshTierButtons()
    ns.RefreshWindow()
end

local function ZoneCheck(index)
    zonePopup.checks = zonePopup.checks or {}
    local check = zonePopup.checks[index]
    if not check then
        check = CreateFrame("CheckButton", nil, zonePopup, "UICheckButtonTemplate")
        check:SetSize(20, 20)
        check.label = check:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        check.label:SetPoint("LEFT", check, "RIGHT", 1, 0)
        check.label:SetJustifyH("LEFT")
        check:SetHitRectInsets(0, -(ZONE_COLUMN_WIDTH - 40), 0, 0) -- the label clicks too
        zonePopup.checks[index] = check
    end
    return check
end

local function DrawZonePopup()
    for _, check in ipairs(zonePopup.checks or {}) do check:Hide() end
    local index, maxRows = 0, 0
    for column, group in ipairs(ZoneGroups()) do
        local x = 12 + (column - 1) * ZONE_COLUMN_WIDTH
        local names, allOn = {}, true
        for _, zone in ipairs(group.zones) do
            names[#names + 1] = zone.name
            if not ZoneOn(zone.name) then allOn = false end
        end

        index = index + 1
        local header = ZoneCheck(index)
        header:ClearAllPoints()
        header:SetPoint("TOPLEFT", zonePopup, "TOPLEFT", x, -34)
        header.label:SetFontObject("GameFontNormal")
        header.label:SetText(group.name)
        header:SetChecked(allOn)
        header:SetScript("OnClick", function(self)
            SetZones(names, self:GetChecked())
            DrawZonePopup()
        end)
        header:Show()

        for row, zone in ipairs(group.zones) do
            index = index + 1
            local check = ZoneCheck(index)
            check:ClearAllPoints()
            check:SetPoint("TOPLEFT", zonePopup, "TOPLEFT", x + 14, -34 - row * ZONE_ROW_HEIGHT)
            check.label:SetFontObject("GameFontHighlightSmall")
            check.label:SetText(("%s |cff808080(%d)|r"):format(L[zone.name], zone.count))
            check:SetChecked(ZoneOn(zone.name))
            check:SetScript("OnClick", function(self)
                SetZones({ zone.name }, self:GetChecked())
                DrawZonePopup()
            end)
            check:Show()
        end
        maxRows = math.max(maxRows, #group.zones)
        zonePopup:SetWidth(math.max(260, 24 + column * ZONE_COLUMN_WIDTH))
    end
    zonePopup:SetHeight(48 + (maxRows + 1) * ZONE_ROW_HEIGHT)
end

local function CreateZonePopup()
    zonePopup = CreateFrame("Frame", nil, frame, "BackdropTemplate")
    zonePopup:SetBackdrop({
        bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = true, tileSize = 16, edgeSize = 16,
        insets = { left = 4, right = 4, top = 4, bottom = 4 },
    })
    zonePopup:SetBackdropColor(0, 0, 0, 0.95)
    zonePopup:SetPoint("TOPLEFT", zoneButton, "BOTTOMLEFT", 0, -2)
    zonePopup:SetFrameLevel(frame:GetFrameLevel() + 20)
    zonePopup:EnableMouse(true) -- clicks do not fall through to the rows
    zonePopup:Hide()

    local all = CreateButton(zonePopup, L["All"], 60, function()
        state.zones = nil
        SetZones({}, true)
        DrawZonePopup()
    end)
    all:SetPoint("TOPLEFT", 10, -8)
    local none = CreateButton(zonePopup, L["None"], 60, function()
        local names = {}
        for _, group in ipairs(ZoneGroups()) do
            for _, zone in ipairs(group.zones) do names[#names + 1] = zone.name end
        end
        SetZones(names, false)
        DrawZonePopup()
    end)
    none:SetPoint("LEFT", all, "RIGHT", 4, 0)
    local close = CreateButton(zonePopup, L["Close"], 60, function() zonePopup:Hide() end)
    close:SetPoint("TOPRIGHT", -10, -8)
end

local function ToggleZonePopup()
    if not zonePopup then CreateZonePopup() end
    if zonePopup:IsShown() then
        zonePopup:Hide()
    else
        DrawZonePopup()
        zonePopup:Show()
    end
end

-- Settings: which columns show, and Open map. One list, shown both in the
-- column menu (right-click a column header) and in Options > AddOns.

local SETTINGS = {
    { key = "profession", label = "Profession column" },
    { key = "have", label = "Have columns (writ, items)" },
    { key = "fullPrices", label = "Full prices: writ, item, writ + item",
      tip = "Off: one Price column with the writ and its items together; click it to search for both. "
          .. "For when you buy through the shopping list anyway." },
    { key = "tierBar", label = "Tier colour bar on each row",
      tip = "A thin bar in the tier's colour at the left edge of each row, besides the name's colour." },
    { key = "openMap", label = "Open map on turn-in click",
      tip = "On: clicking a turn-in opens the world map with a waypoint there (this closes the Auction House "
          .. "if it is open). Off: it only sets the waypoint." },
    { key = "tooltipWrits", option = true, label = "Writ tooltips",
      tip = "Extra lines on Craftsman's Writs: tier, rep, what it asks for, turn-in and prices." },
    { key = "tooltipItems", option = true, label = "Writ item note in tooltips",
      tip = "The green \"Writ item\" note on items a writ of yours asks for, so you don't sell them." },
    { key = "minimap", option = true, label = "Minimap button",
      tip = "Click opens the writ table, right-click these settings, drag moves it. Also /wledger minimap." },
}

local settingChecks = {} -- every settings checkbox (menu and Options), kept in sync

local OPTION_KEYS = {}
for _, setting in ipairs(SETTINGS) do
    if setting.option then OPTION_KEYS[setting.key] = true end
end

local function SettingValue(key)
    if key == "openMap" then return ns.OpenMapOnClick() end
    if OPTION_KEYS[key] then return ns.Option(key) end
    return ns.ColumnSetting(key)
end

local function RefreshSettingChecks()
    for _, check in ipairs(settingChecks) do check:SetChecked(SettingValue(check.settingKey)) end
end
ns.RefreshSettingChecks = RefreshSettingChecks

local function SetSetting(key, on)
    if key == "openMap" then
        ns.SetOpenMapOnClick(on)
    elseif OPTION_KEYS[key] then
        ns.SetOption(key, on)
        if key == "minimap" and ns.UpdateMinimapButton then ns.UpdateMinimapButton() end
    else
        ns.SetColumnSetting(key, on)
        if frame then
            Layout()
            ns.RefreshWindow()
        end
    end
    RefreshSettingChecks()
end

-- A checkbox per setting, stacked below `anchor` (offset x, y). Returns the last.
local function AddSettingChecks(parent, anchor, x, y, clickWidth)
    local previous
    for _, setting in ipairs(SETTINGS) do
        local check = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
        check:SetSize(22, 22)
        if previous then
            check:SetPoint("TOPLEFT", previous, "BOTTOMLEFT", 0, -2)
        else
            check:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", x, y)
        end
        local label = check:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        label:SetPoint("LEFT", check, "RIGHT", 2, 0)
        label:SetText(setting.label)
        check:SetHitRectInsets(0, -clickWidth, 0, 0) -- the label clicks too
        check.settingKey = setting.key
        check:SetScript("OnClick", function(self) SetSetting(setting.key, self:GetChecked()) end)
        if setting.tip then SetSimpleTooltip(check, setting.label, setting.tip) end
        check:SetChecked(SettingValue(setting.key))
        settingChecks[#settingChecks + 1] = check
        previous = check
    end
    return previous
end

-- The settings menu: opens under the right-clicked header, or under the cog
-- (rightAligned: its right edge under the cog, so it stays over the window).
local columnMenu
ToggleColumnMenu = function(anchor, rightAligned)
    if columnMenu and columnMenu:IsShown() then
        columnMenu:Hide()
        return
    end
    if not columnMenu then
        columnMenu = CreateFrame("Frame", nil, frame, "BackdropTemplate")
        columnMenu:SetBackdrop({
            bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            tile = true, tileSize = 16, edgeSize = 16,
            insets = { left = 4, right = 4, top = 4, bottom = 4 },
        })
        columnMenu:SetBackdropColor(0, 0, 0, 0.95)
        columnMenu:SetSize(270, 40 + #SETTINGS * 24)
        columnMenu:SetFrameLevel(frame:GetFrameLevel() + 20)
        columnMenu:SetClampedToScreen(true)
        columnMenu:EnableMouse(true) -- clicks do not fall through to the rows
        local title = columnMenu:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        title:SetPoint("TOPLEFT", 12, -10)
        title:SetText("Settings")
        local close = CreateFrame("Button", nil, columnMenu, "UIPanelCloseButton")
        close:SetSize(22, 22)
        close:SetPoint("TOPRIGHT", -3, -3)
        AddSettingChecks(columnMenu, title, -4, -6, 220)
    end
    RefreshSettingChecks()
    columnMenu:ClearAllPoints()
    if rightAligned then
        columnMenu:SetPoint("TOPRIGHT", anchor, "BOTTOMRIGHT", 0, -4)
    else
        columnMenu:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -4)
    end
    columnMenu:Show()
end

-- Places headers, cells and the area separators for the column settings.
Layout = function()
    if not frame then return end
    ComputeLayout()
    frame:SetWidth(layoutWidth)
    for _, row in ipairs(rows) do row:SetWidth(layoutWidth - 40) end
    -- No Profession column, no Profession button (and no hidden filter on it).
    local showProfession = ns.ColumnSetting("profession")
    professionButton:SetShown(showProfession)
    if not showProfession and state.profession then
        state.profession = nil
        state.offset = 0
        RefreshTierButtons()
    end
    zoneButton:ClearAllPoints()
    if showProfession then
        zoneButton:SetPoint("LEFT", professionButton, "RIGHT", 8, 0)
    else
        zoneButton:SetPoint("TOPLEFT", frame, "TOPLEFT", 14, -58)
    end
    local short = not ns.ColumnSetting("fullPrices")
    for _, column in ipairs(COLUMNS) do
        local header = headers[column.key]
        header:SetShown(column.shown)
        if column.shown then
            header:ClearAllPoints()
            header:SetPoint("TOPLEFT", frame, "TOPLEFT", column.x, HEADER_Y)
            header:SetWidth(column.width)
            header.text:SetText(L[short and column.shortTitle or column.title])
        end
        for _, row in ipairs(rows) do
            local slot, text = row.slots[column.key], row.cells[column.key]
            slot:SetShown(column.shown)
            if column.shown then
                slot:ClearAllPoints()
                slot:SetPoint("LEFT", row, "LEFT", column.x - 8, 0)
                if not column.price then -- price boxes keep their size
                    if slot ~= text then slot:SetWidth(column.width) end
                    text:SetWidth(column.width)
                end
            end
        end
    end
    for _, group in pairs(GROUPS) do
        local shown = group.x ~= nil
        group.separator:SetShown(shown)
        group.labelText:SetShown(shown)
        if shown then
            group.separator:ClearAllPoints()
            group.separator:SetPoint("TOPLEFT", frame, "TOPLEFT", group.x, HEADER_Y + 2)
            group.separator:SetPoint("BOTTOMLEFT", frame, "TOPLEFT", group.x, HEADER_Y - 18 - VISIBLE_ROWS * ROW_HEIGHT)
            group.labelText:ClearAllPoints()
            group.labelText:SetPoint("LEFT", frame, "TOPLEFT", group.x + 8, HEADER_Y - 8)
        end
    end
end

local function CreateWindow()
    LoadFilters() -- the filters and sort from last time (the checkboxes below follow state)
    local ok, created = pcall(CreateFrame, "Frame", "WritsLedgerFrame", UIParent, "BasicFrameTemplateWithInset")
    if ok and created then
        frame = created
    else
        frame = CreateFrame("Frame", "WritsLedgerFrame", UIParent, "BackdropTemplate")
        frame:SetBackdrop({
            bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
            edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
            tile = true, tileSize = 32, edgeSize = 32,
            insets = { left = 8, right = 8, top = 8, bottom = 8 },
        })
        local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
        close:SetPoint("TOPRIGHT", -4, -4)
    end
    -- One even, near-black background: the template's tiled grey background
    -- and its inner inset frame are replaced.
    if frame.Bg and frame.Bg.SetColorTexture then pcall(frame.Bg.SetColorTexture, frame.Bg, 0, 0, 0, 0.95) end
    if frame.Inset then pcall(frame.Inset.Hide, frame.Inset) end
    if frame.InsetBg then pcall(frame.InsetBg.Hide, frame.InsetBg) end
    local background = frame:CreateTexture(nil, "BACKGROUND", nil, -7)
    background:SetPoint("TOPLEFT", 2, -2)
    background:SetPoint("BOTTOMRIGHT", -2, 2)
    background:SetColorTexture(0, 0, 0, 0.95)
    frame:SetSize(WIDTH, -HEADER_Y + 18 + VISIBLE_ROWS * ROW_HEIGHT + 48) -- two lines at the bottom
    frame:SetScale(ns.WindowScale())
    ns.PlaceWindow()
    frame:SetFrameStrata("HIGH")
    frame:SetToplevel(true)
    frame:SetMovable(true)
    frame:SetClampedToScreen(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        -- Kept in our saved variables (not the client's layout cache, which
        -- would place the window before our settings are read).
        pcall(self.SetUserPlaced, self, false)
        local point, _, relativePoint, x, y = self:GetPoint(1)
        ns.SetWindowPosition(point, relativePoint, x, y)
    end)
    frame:Hide()
    tinsert(UISpecialFrames, "WritsLedgerFrame") -- Escape closes it

    local title = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    title:SetPoint("TOP", frame, "TOP", 0, -6)
    title:SetText("Writs Ledger")

    -- Filter bar ---------------------------------------------------------------
    local x = 14
    tierButtons = {}
    local lastTierButton -- the scan text stops at its right edge
    -- The tier boxes double as the colour legend: a writ's name colour is its
    -- tier, and the tier sets the reputation it gives.
    local tierLegend = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    tierLegend:SetPoint("TOPLEFT", frame, "TOPLEFT", x, -36)
    tierLegend:SetText(L["Tier (rep per turn-in):"])
    x = x + tierLegend:GetStringWidth() + 8
    -- No Apprentice or Unknown box: no writ has those tiers, so they filtered
    -- nothing. Such writs still show (state.tiers keeps them on).
    for _, tier in ipairs({ "Journeyman", "Expert", "Artisan" }) do
        local button = CreateFrame("Button", nil, frame)
        button:SetHeight(20)
        button.check = button:CreateTexture(nil, "ARTWORK")
        button.check:SetSize(14, 14)
        button.check:SetPoint("LEFT", 0, 0)
        button.check:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
        local box = button:CreateTexture(nil, "BACKGROUND")
        box:SetSize(14, 14)
        box:SetPoint("LEFT", 0, 0)
        box:SetColorTexture(0, 0, 0, 0.5)
        button.label = button:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        button.label:SetPoint("LEFT", 18, 0)
        button.label:SetText(("%s (%d)"):format(L[tier], ns.TIER_REP[tier]))
        button:SetWidth(button.label:GetStringWidth() + 26)
        SetSimpleTooltip(button, L["%s writs"]:format(L[tier]),
            L["Writs with names in this colour are %s writs. Each turn-in gives %d reputation (up to 10%% more with the Legacy perk Diplomat). Click to show or hide them."]
                :format(L[tier], ns.TIER_REP[tier]))
        button:SetPoint("TOPLEFT", frame, "TOPLEFT", x, -32)
        x = x + button:GetWidth() + 4
        button:SetScript("OnClick", function()
            state.tiers[tier] = not state.tiers[tier]
            state.offset = 0
            RefreshTierButtons()
            ns.RefreshWindow()
        end)
        tierButtons[tier] = button
        lastTierButton = button
    end

    -- Second filter row: cycle buttons. Left-click: next value; right-click:
    -- previous; the list wraps through "All".
    local function CycleButton(label, values, get, set)
        -- Its text ("Profession: All") is set by RefreshTierButtons, in the text language.
        local button = CreateButton(frame, label, 180, function(_, mouseButton)
            local options = values()
            local index = 0
            for i, value in ipairs(options) do
                if value == get() then index = i end
            end
            local step = mouseButton == "RightButton" and -1 or 1
            index = (index + step) % (#options + 1)
            set(options[index])
            state.offset = 0
            RefreshTierButtons()
            ns.RefreshWindow()
        end)
        button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        return button
    end

    professionButton = CycleButton("Profession", Professions,
        function() return state.profession end, function(value) state.profession = value end)
    professionButton:SetPoint("TOPLEFT", frame, "TOPLEFT", 14, -58) -- row 2: pickers (shown with its column)
    SetSimpleTooltip(professionButton, L["Profession"], L["Left-click: next profession. Right-click: previous."])

    zoneButton = CreateButton(frame, L["Zones: %s"]:format(L["All"]), 180, ToggleZonePopup)
    -- Placed by Layout(): right of Profession, or first when Profession is hidden.
    SetSimpleTooltip(zoneButton, L["Turn-in zones"],
        L["Pick the zones to show, grouped by continent; a continent's box ticks all its zones. Not learned yet: writs whose turn-in is unknown (accept that writ once)."])

    local owned = CreateFrame("CheckButton", nil, frame, "UICheckButtonTemplate")
    owned:SetSize(22, 22)
    owned:SetChecked(state.ownedOnly)
    owned:SetPoint("TOPLEFT", frame, "TOPLEFT", 12, -82) -- row 3: the filter checkboxes
    local ownedLabel = owned:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    ownedLabel:SetPoint("LEFT", owned, "RIGHT", 0, 0)
    ownedLabel:SetText(L["Only what I have"])
    owned:SetScript("OnClick", function(self)
        state.ownedOnly = self:GetChecked() and true or false
        state.offset = 0
        ns.RefreshWindow()
    end)

    local search = CreateFrame("EditBox", nil, frame, "InputBoxTemplate")
    search:SetSize(150, 20)
    search:SetAutoFocus(false)
    search:SetPoint("LEFT", zoneButton, "RIGHT", 14, 0)
    local searchHint = search:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    searchHint:SetPoint("LEFT", 2, 0)
    searchHint:SetText(L["Search"])
    -- Small x inside the box's right end, shown while there is text: clears it.
    search:SetTextInsets(0, 16, 0, 0)
    local clear = CreateFrame("Button", nil, search)
    clear:SetSize(14, 14)
    clear:SetPoint("RIGHT", -2, 0)
    clear:SetNormalTexture("Interface\\FriendsFrame\\ClearBroadcastIcon")
    clear:GetNormalTexture():SetAlpha(0.5)
    clear:SetScript("OnEnter", function(self) self:GetNormalTexture():SetAlpha(1) end)
    clear:SetScript("OnLeave", function(self) self:GetNormalTexture():SetAlpha(0.5) end)
    clear:SetScript("OnClick", function()
        search:SetText("")
        search:ClearFocus()
    end)
    clear:Hide()
    search:SetScript("OnTextChanged", function(self)
        local text = self:GetText() or ""
        -- Hint first, so it hides even if the redraw below fails.
        searchHint:SetShown(text == "")
        clear:SetShown(text ~= "")
        state.text = ns.Lower(strtrim(text))
        state.offset = 0
        ns.RefreshWindow()
    end)
    search:SetScript("OnEscapePressed", search.ClearFocus)
    search:SetScript("OnEnterPressed", search.ClearFocus)
    SetSimpleTooltip(search, L["Search"],
        L["Item, profession, tier, turn-in zone or NPC. Several words must all match: tailoring tanaris finds Tailoring writs handed in in Tanaris."], "ANCHOR_BOTTOM")

    local bothOnAH = CreateFrame("CheckButton", nil, frame, "UICheckButtonTemplate")
    bothOnAH:SetSize(22, 22)
    bothOnAH:SetChecked(state.bothOnAH)
    bothOnAH:SetPoint("LEFT", ownedLabel, "RIGHT", 18, 0)
    local bothOnAHLabel = bothOnAH:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    bothOnAHLabel:SetPoint("LEFT", bothOnAH, "RIGHT", 0, 0)
    bothOnAHLabel:SetText(L["Only both on AH"])
    bothOnAH:SetScript("OnClick", function(self)
        state.bothOnAH = self:GetChecked() and true or false
        state.offset = 0
        ns.RefreshWindow()
    end)
    SetSimpleTooltip(bothOnAH, L["Only both on the AH"],
        L["Shows only writs where both the writ and the item it asks for were on the Auction House in the last scan. Lines where one is missing are tinted red, and the missing price is red."])

    scanButton = CreateButton(frame, L["Full Scan"], 80, function()
        ns.Scan()
    end)
    scanButton:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -14, -32)
    -- As wide as its label needs (longer in some languages), at least 80.
    local scanLabel = scanButton:GetFontString()
    if scanLabel then scanButton:SetWidth(math.max(80, scanLabel:GetStringWidth() + 24)) end
    scanButton:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(L["Auctionator Full Scan"])
        GameTooltip:AddLine(L["Runs Auctionator's full scan: every auction in one request, done in seconds. The server allows one every 15 minutes; Auctionator says in chat when the next is possible. The table updates when the scan finishes."], 1, 1, 1, true)
        GameTooltip:Show()
    end)
    scanButton:SetScript("OnLeave", function() GameTooltip:Hide() end)
    scanButton:SetMotionScriptsWhileDisabled(true)

    -- Between the tier boxes and Full Scan, never over the boxes. Longer text
    -- (some languages) is cut off with "..."; hover shows all of it.
    lastScanText = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    lastScanText:SetPoint("RIGHT", scanButton, "LEFT", -8, 0)
    lastScanText:SetPoint("LEFT", lastTierButton, "RIGHT", 12, 0)
    lastScanText:SetJustifyH("RIGHT")
    lastScanText:SetWordWrap(false)
    local scanInfo = CreateFrame("Frame", nil, frame)
    scanInfo:SetAllPoints(lastScanText)
    scanInfo:SetScript("OnEnter", function(self)
        if lastScanText.IsTruncated and not lastScanText:IsTruncated() then return end
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:SetText(lastScanText:GetText() or "", 1, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    scanInfo:SetScript("OnLeave", function() GameTooltip:Hide() end)

    -- Column headers -------------------------------------------------------------
    -- Left-click sorts; right-click opens the column menu. Placed by Layout().
    headers = {}
    for _, column in ipairs(COLUMNS) do
        local header = CreateFrame("Button", nil, frame)
        header:SetSize(column.width, 16)
        header:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        local text = header:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        text:SetAllPoints()
        text:SetJustifyH(column.justify)
        header.text = text
        header:SetScript("OnClick", function(self, mouseButton)
            if mouseButton == "RightButton" then
                ToggleColumnMenu(self)
                return
            end
            if not column.sort then return end
            if state.sort == column.sort then
                state.ascending = not state.ascending
            else
                state.sort, state.ascending = column.sort, true
            end
            ns.RefreshWindow()
        end)
        local highlight = header:CreateTexture(nil, "HIGHLIGHT")
        highlight:SetAllPoints()
        highlight:SetColorTexture(1, 1, 1, 0.08)
        -- Sorted by this column: a gold band and an arrow (RefreshSortHeaders).
        header.sortBg = header:CreateTexture(nil, "BACKGROUND")
        header.sortBg:SetAllPoints()
        header.sortBg:SetColorTexture(1, 0.82, 0, 0.18)
        header.sortBg:Hide()
        header.arrow = header:CreateTexture(nil, "OVERLAY")
        header.arrow:SetSize(9, 8)
        header.arrow:SetTexture("Interface\\Buttons\\UI-SortArrow")
        header.arrow:Hide()
        header:SetScript("OnEnter", function(self)
            local short = column.shortTitle and not ns.ColumnSetting("fullPrices")
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText(L[short and column.shortTitle or column.title])
            local tip = short and column.shortTip or column.tip
            if tip then GameTooltip:AddLine(L[tip], 1, 1, 1, true) end
            GameTooltip:AddLine((column.sort and L["Click to sort. "] or "") .. L["Right-click: choose the columns."],
                0.6, 0.6, 0.6, true)
            GameTooltip:Show()
        end)
        header:SetScript("OnLeave", function() GameTooltip:Hide() end)
        headers[column.key] = header
    end
    -- Header box: puts every writ shown (after the filters) on the shopping list,
    -- or takes them all off when they are all on it already.
    headerCheck = CreateFrame("CheckButton", nil, frame, "UICheckButtonTemplate")
    headerCheck:SetSize(18, 18)
    headerCheck:SetPoint("LEFT", frame, "TOPLEFT", 10, HEADER_Y - 8)
    headerCheck:SetScript("OnClick", function()
        local items, allIn = {}, true
        for _, entry in ipairs(list) do
            if not ns.Done(entry) then -- completed writs are never added
                items[#items + 1] = entry.item
                if not ns.InList(entry.item) then allIn = false end
            end
        end
        ns.SetManyInList(items, not allIn) -- redraws and sets the box
    end)
    SetSimpleTooltip(headerCheck, "Shopping list: all shown",
        "Adds every writ shown (after your filters) that isn't completed to the shopping list. When they are all on it, "
        .. "takes them all off. Filter first to add only some, for example one tier or profession.")

    local line = frame:CreateTexture(nil, "ARTWORK")
    line:SetColorTexture(1, 0.82, 0, 0.35)
    line:SetHeight(1)
    line:SetPoint("TOPLEFT", frame, "TOPLEFT", 10, HEADER_Y - 16)
    line:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -24, HEADER_Y - 16)

    -- The have and buy areas: a separator line down the table, and the
    -- group's label ("Have:", "Buy:") in the header right of it.
    -- Placed (or hidden with their columns) by Layout().
    for _, group in pairs(GROUPS) do
        local separator = frame:CreateTexture(nil, "ARTWORK")
        separator:SetColorTexture(1, 0.82, 0, 0.35)
        separator:SetWidth(1)
        local label = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        label:SetText(L[group.label])
        group.separator, group.labelText = separator, label
    end

    -- Rows ------------------------------------------------------------------------
    rows = {}
    for index = 1, VISIBLE_ROWS do rows[index] = CreateRow(frame, index) end
    frame:EnableMouseWheel(true)
    frame:SetScript("OnMouseWheel", function(_, delta) Scroll(delta) end)

    scrollBar = CreateFrame("Slider", nil, frame)
    scrollBar:SetOrientation("VERTICAL")
    scrollBar:SetWidth(12)
    scrollBar:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -8, HEADER_Y - 18)
    scrollBar:SetPoint("BOTTOMRIGHT", frame, "TOPRIGHT", -8, HEADER_Y - 18 - VISIBLE_ROWS * ROW_HEIGHT)
    local track = scrollBar:CreateTexture(nil, "BACKGROUND")
    track:SetAllPoints()
    track:SetColorTexture(0, 0, 0, 0.4)
    scrollBar:SetThumbTexture("Interface\\Buttons\\UI-ScrollBar-Knob")
    scrollBar:SetValueStep(1)
    scrollBar:SetObeyStepOnDrag(true)
    scrollBar:SetScript("OnValueChanged", function(_, value)
        value = math.floor(value + 0.5)
        if value ~= state.offset then
            state.offset = value
            DrawRows()
        end
    end)

    -- "Open map on turn-in click" lives in the column menu and Options now.
    hideDoneCheck = CreateFrame("CheckButton", nil, frame, "UICheckButtonTemplate")
    hideDoneCheck:SetSize(22, 22)
    hideDoneCheck:SetChecked(state.hideDone)
    hideDoneCheck:SetPoint("LEFT", bothOnAHLabel, "RIGHT", 18, 0)
    local hideDoneLabel = hideDoneCheck:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    hideDoneLabel:SetPoint("LEFT", hideDoneCheck, "RIGHT", 0, 0)
    hideDoneLabel:SetText(L["Hide completed"])
    hideDoneCheck:SetScript("OnClick", function(self)
        state.hideDone = self:GetChecked() and true or false
        state.offset = 0
        ns.RefreshWindow()
    end)
    SetSimpleTooltip(hideDoneCheck, L["Hide completed"],
        L["Hides the writs this character has already turned in (a check in the Done column). Each writ can be turned in once per character."])

    listButton = CreateButton(frame, L["Shopping list (%d)"]:format(0), 130, function()
        if ns.ToggleShoppingList then ns.ToggleShoppingList() end
    end)
    listButton:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -14, -58)
    SetSimpleTooltip(listButton, L["Shopping list"],
        L["Shows or hides the shopping list. Tick the box at the start of a row to add a writ."])

    statusText = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    statusText:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 14, 26)
    statusText:SetJustifyH("LEFT")

    local hint = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    hint:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 14, 10) -- own line: fits a narrow window
    hint:SetText(L["Click a price to buy it (at the AH), a turn-in for the map, a row to pin it. Shift-click links the writ."])

    -- Prices change as Auctionator scans; refresh now and then while shown.
    local elapsedSinceRefresh = 0
    frame:SetScript("OnUpdate", function(_, elapsed)
        elapsedSinceRefresh = elapsedSinceRefresh + elapsed
        if elapsedSinceRefresh >= 2 then
            elapsedSinceRefresh = 0
            ns.RefreshWindow()
        end
    end)
    -- Size buttons, left of the close button: A- / A+.
    local function SizeButton(label, delta, anchorX, tooltip)
        local button = CreateFrame("Button", nil, frame)
        button:SetSize(24, 16)
        button:SetPoint("TOPRIGHT", frame, "TOPRIGHT", anchorX, -4)
        local text = button:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        text:SetAllPoints()
        text:SetText(label)
        button:SetScript("OnClick", function()
            ns.ApplyWindowScale(ns.WindowScale() + delta)
        end)
        button:SetScript("OnEnter", function(self)
            text:SetTextColor(1, 1, 1)
            GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
            GameTooltip:SetText(tooltip)
            GameTooltip:AddLine(("Now %d%%. Also in Options > AddOns > Writs Ledger, or /wledger size 120.")
                :format(ns.WindowScale() * 100 + 0.5), 1, 1, 1, true)
            GameTooltip:Show()
        end)
        button:SetScript("OnLeave", function()
            text:SetTextColor(1, 0.82, 0)
            GameTooltip:Hide()
        end)
    end
    SizeButton("A+", ns.SCALE_STEP, -30, "Bigger text")
    SizeButton("A-", -ns.SCALE_STEP, -56, "Smaller text")

    -- Cog, left of A- / A+: the settings menu (same as right-clicking a header).
    local cog = CreateFrame("Button", nil, frame)
    cog:SetSize(16, 16)
    cog:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -84, -4)
    cog:SetNormalTexture("Interface\\Buttons\\UI-OptionsButton")
    cog:SetHighlightTexture("Interface\\Buttons\\UI-OptionsButton", "ADD")
    cog:SetScript("OnClick", function(self) ToggleColumnMenu(self, true) end)
    SetSimpleTooltip(cog, "Settings",
        "Columns, tooltips, the minimap button and the map click. Also: right-click a column "
        .. "header, or Options > AddOns > Writs Ledger.", "ANCHOR_BOTTOM")
    frame.cog = cog

    frame:SetScript("OnShow", function()
        frame:SetScale(ns.WindowScale())
        Layout() -- the column settings may have changed (or were just loaded)
        RefreshTierButtons()
        ns.RefreshWindow()
    end)
    -- The shopping list beside the table goes with it (it stays at the AH).
    frame:SetScript("OnHide", function()
        if ns.RefreshShoppingList then ns.RefreshShoppingList() end
    end)
end

-- Puts the window where it was left (centred the first time, or after
-- /wledger resetpos).
function ns.PlaceWindow()
    if not frame then return end
    local position = ns.WindowPosition()
    frame:ClearAllPoints()
    if position then
        frame:SetPoint(position.point, UIParent, position.relativePoint, position.x, position.y)
    else
        frame:SetPoint("CENTER")
    end
end

function ns.ToggleWindow()
    if not frame then CreateWindow() end
    frame:SetShown(not frame:IsShown())
end

-- Opens the window with its settings menu (minimap button right-click).
function ns.OpenSettingsMenu()
    if not frame then CreateWindow() end
    if not frame:IsShown() then frame:Show() end
    ToggleColumnMenu(frame.cog, true)
end

-- Window size ---------------------------------------------------------------------

local settingsSlider -- the slider in Options > AddOns, if the panel was registered

-- Saves a new size and applies it to the open window and the options slider.
function ns.ApplyWindowScale(value)
    local scale = ns.SetWindowScale(value)
    if frame then frame:SetScale(scale) end
    if settingsSlider and math.abs(settingsSlider:GetValue() - scale * 100) > 0.5 then
        settingsSlider:SetValue(scale * 100)
    end
    return scale
end

-- Options > AddOns > Writs Ledger: a panel with the size slider.
local function CreateSettingsPanel()
    local panel = CreateFrame("Frame")
    panel.name = "Writs Ledger"

    local title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 16, -16)
    title:SetText("Writs Ledger")

    local label = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    label:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -20)

    local slider = CreateFrame("Slider", nil, panel)
    slider:SetOrientation("HORIZONTAL")
    slider:SetSize(240, 16)
    slider:SetPoint("TOPLEFT", label, "BOTTOMLEFT", 4, -12)
    slider:SetMinMaxValues(ns.SCALE_MIN * 100, ns.SCALE_MAX * 100)
    slider:SetValueStep(ns.SCALE_STEP * 100)
    slider:SetObeyStepOnDrag(true)
    local track = slider:CreateTexture(nil, "BACKGROUND")
    track:SetPoint("LEFT")
    track:SetPoint("RIGHT")
    track:SetHeight(6)
    track:SetColorTexture(0, 0, 0, 0.6)
    slider:SetThumbTexture("Interface\\Buttons\\UI-SliderBar-Button-Horizontal")
    local low = slider:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    low:SetPoint("TOPLEFT", slider, "BOTTOMLEFT", 0, -2)
    low:SetText(("%d%%"):format(ns.SCALE_MIN * 100))
    local high = slider:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    high:SetPoint("TOPRIGHT", slider, "BOTTOMRIGHT", 0, -2)
    high:SetText(("%d%%"):format(ns.SCALE_MAX * 100))

    local function ShowValue(percent)
        label:SetText(("Text and window size: %d%%"):format(percent + 0.5))
    end
    slider:SetScript("OnValueChanged", function(_, value)
        ShowValue(value)
        ns.ApplyWindowScale(value / 100)
    end)

    local note = panel:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    note:SetPoint("TOPLEFT", slider, "BOTTOMLEFT", -4, -24)
    note:SetWidth(420)
    note:SetJustifyH("LEFT")
    note:SetText("Scales the whole writ table, so bigger text still fits its columns. "
        .. "Also: the A- / A+ buttons in the window's title bar, or /wledger size 80-150.")

    -- The same settings as the column menu (right-click a column header).
    local columnsTitle = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    columnsTitle:SetPoint("TOPLEFT", note, "BOTTOMLEFT", 0, -24)
    columnsTitle:SetText("Settings")
    local last = AddSettingChecks(panel, columnsTitle, -4, -8, 260)
    local columnsNote = panel:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    columnsNote:SetPoint("TOPLEFT", last, "BOTTOMLEFT", 4, -8)
    columnsNote:SetWidth(420)
    columnsNote:SetJustifyH("LEFT")
    columnsNote:SetText("Also in the table: right-click any column header. With columns hidden the window "
        .. "narrows to fit (down to 800 px); without the Profession column, the Profession button goes too.")

    panel:SetScript("OnShow", function()
        local percent = ns.WindowScale() * 100
        ShowValue(percent)
        slider:SetValue(percent)
        RefreshSettingChecks()
    end)
    settingsSlider = slider

    if Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory then
        local category = Settings.RegisterCanvasLayoutCategory(panel, panel.name)
        Settings.RegisterAddOnCategory(category)
    elseif InterfaceOptions_AddCategory then
        InterfaceOptions_AddCategory(panel)
    end
end

local okPanel = pcall(CreateSettingsPanel)
if not okPanel then settingsSlider = nil end

-- Turn-in map pin ---------------------------------------------------------------

-- Sets the turn-in as your map waypoint. Returns the turn-in (nil if unknown)
-- and whether the waypoint was set.
function ns.PinTurnIn(entry, quiet)
    local turnIn = ns.TurnIn(entry)
    if not turnIn then
        ns.Report(("the turn-in for %s is not known yet; accept that writ once to learn it."):format(ns.LocalName(entry.item)))
        return nil, false
    end
    local pinned = false
    if C_Map and C_Map.SetUserWaypoint and UiMapPoint and UiMapPoint.CreateFromCoordinates then
        pinned = pcall(C_Map.SetUserWaypoint, UiMapPoint.CreateFromCoordinates(turnIn.mapID, turnIn.x, turnIn.y))
        if pinned and C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then
            pcall(C_SuperTrack.SetSuperTrackedUserWaypoint, true)
        end
    end
    -- A clickable map pin link in chat, where the client supports it.
    local link = ""
    if pinned and C_Map.GetUserWaypointHyperlink then
        local ok, value = pcall(C_Map.GetUserWaypointHyperlink)
        if ok and type(value) == "string" then link = " " .. value end
    end
    if not quiet or not pinned then
        ns.Report(("%s turn-in: %s%s %.1f, %.1f%s%s"):format(ns.LocalName(entry.item), turnIn.npc and (turnIn.npc .. ", ") or "",
            ns.ZoneName(turnIn), turnIn.x * 100, turnIn.y * 100,
            pinned and " (pinned on your map)" or "", link))
    end
    return turnIn, pinned
end

-- Sets the waypoint and opens the world map on the turn-in's zone.
function ns.ShowTurnInOnMap(entry)
    local turnIn, pinned = ns.PinTurnIn(entry)
    if not turnIn or not turnIn.mapID then return end
    if InCombatLockdown() then return end -- the map cannot always open in combat
    -- Setting off: waypoint only. (Opening the world map closes the Auction
    -- House if it is open; that is the player's choice via the checkbox.)
    if not ns.OpenMapOnClick() then
        if pinned then ns.Report("waypoint set; press M to see it.") end
        return
    end
    if OpenWorldMap then
        if pcall(OpenWorldMap, turnIn.mapID) then return end
    end
    local map = WorldMapFrame
    if not map then return end
    if not map:IsShown() then
        if ToggleWorldMap then pcall(ToggleWorldMap) elseif ShowUIPanel then pcall(ShowUIPanel, map) end
    end
    if map.SetMapID then pcall(map.SetMapID, map, turnIn.mapID) end
end

-- Auction House button ------------------------------------------------------------

-- Named so it does not shadow the global AuctionFrame (the legacy AH window):
-- inside "local function AuctionFrame", that name would be this function.
local function AHWindow()
    return _G.AuctionHouseFrame or _G.AuctionFrame
end

local WRIT_ICON_ITEM = 264019 -- any Craftsman's Writ: its scroll icon
local FALLBACK_ICON = "Interface\\Icons\\INV_Scroll_03"

local function WritIcon()
    local getIcon = (C_Item and C_Item.GetItemIconByID) or GetItemIcon
    if getIcon then
        local ok, icon = pcall(getIcon, WRIT_ICON_ITEM)
        if ok and icon then return icon end
    end
    return FALLBACK_ICON
end

local ICON_SIZE, ICON_GAP = 16, 4

-- A standard red button, same style and height as Auctionator's buttons.
-- (Not a tab: the Auction House tab templates add themselves to the
-- window's tab list, and Auctionator lines its tabs up after the last one.)
local function CreateAHButton()
    local ok, button = pcall(CreateFrame, "Button", nil, UIParent, "UIPanelDynamicResizeButtonTemplate")
    if not ok or not button then button = CreateFrame("Button", nil, UIParent, "UIPanelButtonTemplate") end
    button:SetHeight(22)
    button:SetText("Writs Ledger")
    button:SetScript("OnClick", function() ns.ToggleWindow() end)

    local label = button:GetFontString()
    local icon = button:CreateTexture(nil, "ARTWORK")
    icon:SetSize(ICON_SIZE, ICON_SIZE)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    if label then
        label:ClearAllPoints()
        label:SetPoint("CENTER", button, "CENTER", (ICON_SIZE + ICON_GAP) / 2, 0)
        icon:SetPoint("RIGHT", label, "LEFT", -ICON_GAP, 0)
        button:SetWidth(math.ceil(label:GetStringWidth()) + ICON_SIZE + ICON_GAP + 28)
    else
        icon:SetPoint("LEFT", 8, 0)
        button:SetWidth(120)
    end
    button.icon = icon
    SetSimpleTooltip(button, "Writs Ledger", "Open the Craftsman's Writs table (also /wledger).")
    return button
end

-- Other addons also put buttons on top of the Auction House window. Find the
-- ones sitting in that strip (children of the AH window or of UIParent) as
-- horizontal spans in screen units, so ours can queue up beside them.
local SLOT_START, SLOT_GAP = 6, 4

local function CollectStripSpans(ahFrame, ahScale, ahTop, height, spans, ...)
    for index = 1, select("#", ...) do
        local frame = select(index, ...)
        if frame ~= ahButton and frame ~= ahFrame then
            pcall(function()
                if not frame:IsVisible() then return end
                local left, right, bottom, top = frame:GetLeft(), frame:GetRight(), frame:GetBottom(), frame:GetTop()
                if not (left and right and bottom and top) then return end
                local scale = frame:GetEffectiveScale()
                left, right, bottom, top = left * scale, right * scale, bottom * scale, top * scale
                -- Sits on the AH top edge (not inside the window) and is button-sized.
                if bottom >= ahTop - 4 * ahScale and bottom < ahTop + height
                    and top - bottom < 60 * ahScale and right - left < 400 * ahScale then
                    spans[#spans + 1] = { left = left, right = right }
                end
            end)
        end
    end
end

-- Distance (in AH units) from the AH's right edge to the right edge of the
-- first free slot, walking leftwards, that is wide enough for our button.
local function FreeSlotOffset(ahFrame)
    local ahScale = ahFrame:GetEffectiveScale()
    local ahLeft, ahRight, ahTop = ahFrame:GetLeft(), ahFrame:GetRight(), ahFrame:GetTop()
    if not (ahLeft and ahRight and ahTop) then return SLOT_START end
    ahLeft, ahRight, ahTop = ahLeft * ahScale, ahRight * ahScale, ahTop * ahScale
    local width = ahButton:GetWidth() * ahScale
    local gap = SLOT_GAP * ahScale

    local spans = {}
    local height = ahButton:GetHeight() * ahScale
    CollectStripSpans(ahFrame, ahScale, ahTop, height, spans, ahFrame:GetChildren())
    CollectStripSpans(ahFrame, ahScale, ahTop, height, spans, UIParent:GetChildren())
    table.sort(spans, function(a, b) return a.right > b.right end)

    local x = ahRight - SLOT_START * ahScale -- our right edge
    for _, span in ipairs(spans) do
        if span.left - gap < x and span.right + gap > x - width then
            x = span.left - gap
        end
    end
    if x - width < ahLeft then return SLOT_START end -- no room: keep the default spot
    return (ahRight - x) / ahScale
end

local function PlaceOnAuctionHouse(ahFrame)
    if not (ahButton and ahButton:IsShown() and ahFrame:IsShown()) then return end
    if ahButton:GetParent() ~= ahFrame then return end
    local ok, offset = pcall(FreeSlotOffset, ahFrame)
    ahButton:ClearAllPoints()
    ahButton:SetPoint("BOTTOMRIGHT", ahFrame, "TOPRIGHT", -(ok and offset or SLOT_START), 0)
end

function ns.ShowAHButton()
    local ahFrame = AHWindow()
    if not ahButton then ahButton = CreateAHButton() end
    ahButton.icon:SetTexture(WritIcon()) -- the item icon may only load later
    ahButton:ClearAllPoints()
    if ahFrame and ahFrame:IsShown() then
        -- On top of the Auction House window at its right edge, queued to the
        -- left of any other addon's button already there; it moves, scales
        -- and hides with the window.
        ahButton:SetParent(ahFrame)
        ahButton:SetFrameStrata(ahFrame:GetFrameStrata())
        ahButton:SetFrameLevel(ahFrame:GetFrameLevel() + 10)
        ahButton:SetPoint("BOTTOMRIGHT", ahFrame, "TOPRIGHT", -SLOT_START, 0)
        -- Other addons may add their buttons in the same frame or a moment
        -- later, so look for free space after they have had their turn.
        C_Timer.After(0, function() PlaceOnAuctionHouse(ahFrame) end)
        C_Timer.After(0.5, function() PlaceOnAuctionHouse(ahFrame) end)
    else
        -- Unknown Auction House frame on this client: top centre of the screen.
        ahButton:SetParent(UIParent)
        ahButton:SetFrameStrata("HIGH")
        ahButton:SetPoint("TOP", UIParent, "TOP", 0, -8)
    end
    ahButton:Show()
    ns.RefreshWindow()
end

function ns.HideAHButton()
    if ahButton then ahButton:Hide() end
    ns.RefreshWindow()
end

-- /wledger report: where your game disagrees with the addon's data, and what
-- it showed for writs the data has nothing on. Meant to be sent to the author.
function ns.ReportDifferences()
    local lines, checked = ns.Differences()
    local differ, gaps = {}, {}
    for _, line in ipairs(lines) do
        if line.data then differ[#differ + 1] = line else gaps[#gaps + 1] = line end
    end
    if #lines == 0 then
        ns.Report(("no differences: the %d writs your game has shown agree with the addon's data."):format(checked))
        return
    end
    if #differ > 0 then
        ns.Report(("%d differences from the addon's data. The data is still used:"):format(#differ))
        for _, line in ipairs(differ) do
            print(("  %s %s: data %s, game %s"):format(line.item, line.what, line.data, line.seen))
        end
    end
    if #gaps > 0 then
        ns.Report(("%d things the addon's data does not have:"):format(#gaps))
        for _, line in ipairs(gaps) do
            print(("  %s %s: %s"):format(line.item, line.what, line.seen))
        end
    end
    ns.Report("please send these lines to the author on the addon's CurseForge or GitHub page.")
end

-- Slash command -------------------------------------------------------------------

SLASH_WRITSLEDGER1 = "/wledger"
SLASH_WRITSLEDGER2 = "/writsledger"
SLASH_WRITSLEDGER3 = "/awrits" -- name before 0.2.0
SlashCmdList.WRITSLEDGER = function(message)
    local command = strtrim(message or ""):lower()
    local size = command:match("^size%s*(%d+)")
    if command == "learn" then
        ns.LearnNow()
        ns.Report("re-read your bags and quest log.")
    elseif command == "report" then
        ns.ReportDifferences()
    elseif command == "lastbuy" then
        ns.ReportLastBuy()
    elseif command:match("^locale") then
        ns.LocaleCommand(strtrim(message):match("^%S+%s+(%S+)"))
    elseif command == "lang" or command == "lang test" then
        ns.LanguageCommand(command:match("^lang%s+(%a+)"))
    elseif command == "resetpos" then
        ns.SetWindowPosition(nil)
        ns.PlaceWindow()
        ns.Report("window moved back to the centre.")
    elseif size then
        local scale = ns.ApplyWindowScale(tonumber(size) / 100)
        ns.Report(("window size %d%%."):format(scale * 100 + 0.5))
    elseif command == "minimap" then
        local on = not ns.Option("minimap")
        ns.SetOption("minimap", on)
        if ns.UpdateMinimapButton then ns.UpdateMinimapButton() end
        if ns.RefreshSettingChecks then ns.RefreshSettingChecks() end
        ns.Report(on and "minimap button shown." or "minimap button hidden. /wledger minimap shows it again.")
    elseif command == "size" then
        ns.Report(("window size is %d%%. Change it with /wledger size 80-150."):format(ns.WindowScale() * 100 + 0.5))
    else
        ns.ToggleWindow()
    end
end
