local addonName, ns = ...

-- Minimap button: click opens the writ table, right-click its settings,
-- drag moves it around the minimap's edge. Hidden with the "Minimap button"
-- setting or /wledger minimap. No library needed.

local FALLBACK_ICON = "Interface\\Icons\\INV_Scroll_03"
local button

-- The Craftsman's Writ item icon, when the client knows it.
local function Icon()
    local first = ns.SeedWrits and ns.SeedWrits[1]
    local id = first and first.writID
    local getIcon = C_Item and C_Item.GetItemIconByID or GetItemIcon
    if id and getIcon then
        local ok, icon = pcall(getIcon, id)
        if ok and icon and not ns.IsSecret(icon) then return icon end
    end
    return FALLBACK_ICON
end

local function Place()
    local angle = math.rad(ns.MinimapAngle())
    local radius = (Minimap:GetWidth() / 2) + 5
    button:ClearAllPoints()
    button:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * radius, math.sin(angle) * radius)
end

local function OnDragUpdate()
    local mx, my = Minimap:GetCenter()
    local scale = Minimap:GetEffectiveScale()
    local cx, cy = GetCursorPosition()
    cx, cy = cx / scale, cy / scale
    ns.SetMinimapAngle(math.deg(math.atan2(cy - my, cx - mx)) % 360)
    Place()
end

local function Create()
    button = CreateFrame("Button", "WritsLedgerMinimapButton", Minimap)
    button:SetSize(31, 31)
    button:SetFrameStrata("MEDIUM")
    button:SetFrameLevel(Minimap:GetFrameLevel() + 8)
    button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    button:RegisterForDrag("LeftButton")
    button:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

    local background = button:CreateTexture(nil, "BACKGROUND")
    background:SetSize(20, 20)
    background:SetPoint("TOPLEFT", 7, -5)
    background:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    local icon = button:CreateTexture(nil, "ARTWORK")
    icon:SetSize(18, 18)
    icon:SetPoint("TOPLEFT", 7, -6)
    icon:SetTexture(Icon())
    icon:SetTexCoord(0.06, 0.94, 0.06, 0.94)
    button.icon = icon
    local border = button:CreateTexture(nil, "OVERLAY")
    border:SetSize(53, 53)
    border:SetPoint("TOPLEFT")
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")

    button:SetScript("OnClick", function(_, mouse)
        if mouse == "RightButton" then ns.OpenSettingsMenu() else ns.ToggleWindow() end
    end)
    button:SetScript("OnDragStart", function(self)
        self:SetScript("OnUpdate", OnDragUpdate)
        GameTooltip:Hide()
    end)
    button:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
    button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText("Writs Ledger")
        GameTooltip:AddDoubleLine("Click", "Writ table", 0.8, 0.8, 0.8, 1, 1, 1)
        GameTooltip:AddDoubleLine("Right-click", "Settings", 0.8, 0.8, 0.8, 1, 1, 1)
        GameTooltip:AddDoubleLine("Drag", "Move", 0.8, 0.8, 0.8, 1, 1, 1)
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)
    Place()
end

function ns.UpdateMinimapButton()
    if not Minimap then return end
    if ns.Option("minimap") then
        if not button then Create() end
        button.icon:SetTexture(Icon()) -- the item icon may only be known a moment after login
        button:Show()
    elseif button then
        button:Hide()
    end
end

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")
events:SetScript("OnEvent", function()
    pcall(ns.UpdateMinimapButton)
end)

-- Key Bindings > AddOns > Writs Ledger (Bindings.xml).
BINDING_HEADER_WRITSLEDGER = "Writs Ledger"
BINDING_NAME_WRITSLEDGER_TOGGLE = "Open or close the writ table"
function WritsLedger_ToggleWindow()
    ns.ToggleWindow()
end
