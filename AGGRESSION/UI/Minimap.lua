-- AGGRESSION :: UI/Minimap.lua
-- Minimap button (draggable around the minimap) and Addon Compartment integration.
local _, ns = ...
local T, UI = ns.Theme, ns.UI

local ICON = UI.MEDIA .. "Icon"

local function UpdatePosition(btn)
    local angle = math.rad(ns.db.global.settings.minimap.angle or 215)
    local r = (Minimap:GetWidth() / 2) + 6
    btn:ClearAllPoints()
    btn:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * r, math.sin(angle) * r)
end

local function TooltipLines()
    local lines = {}
    local summons = ns.modules.summons and ns.modules.summons:OpenCount() or 0
    local crafts = ns.modules.market and ns.modules.market:OpenCount() or 0
    lines[#lines + 1] = { "Guild members online", (ns.Guild.numOnline or 0) .. " / " .. (ns.Guild.numTotal or 0) }
    lines[#lines + 1] = { "Summons waiting", tostring(summons) }
    lines[#lines + 1] = { "Open craft requests", tostring(crafts) }
    lines[#lines + 1] = " "
    lines[#lines + 1] = "|cffffd100Left-click|r to open or close"
    lines[#lines + 1] = "|cffffd100Right-click|r for a menu"
    lines[#lines + 1] = "|cffffd100Drag|r to move this button"
    return lines
end

local function QuickMenu(anchor)
    local items = { { text = ns.title, isTitle = true } }
    for _, tab in ipairs(UI.TABS) do
        items[#items + 1] = { text = tab.text, func = function() UI:Open(tab.key) end }
    end
    items[#items + 1] = { text = "Options", func = function() UI:OptionsDialog() end }
    items[#items + 1] = { text = "Hide minimap button", func = function()
        UI:SetMinimapShown(false)
        ns.Print("Minimap button hidden. Type " .. (ns.TEST and "/aggr" or "/agg") .. " and use Options to show it again.")
    end }
    UI:Menu(anchor, items, "TOPRIGHT", "BOTTOMLEFT")
end

function UI:InitMinimap()
    if self.minimapButton then return end
    local mm = ns.db.global.settings.minimap
    if ns.TEST and not mm.testMoved then
        -- Keep the test button from sitting exactly on top of the live one.
        mm.angle = (mm.angle or 215) + 28
        mm.testMoved = true
    end
    local b = CreateFrame("Button", ns.G .. "MinimapButton", Minimap)
    b:SetSize(32, 32)
    b:SetFrameStrata("MEDIUM")
    b:SetFrameLevel(8)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:RegisterForDrag("LeftButton")
    local bg = b:CreateTexture(nil, "BACKGROUND")
    bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    bg:SetSize(24, 24)
    bg:SetPoint("CENTER")
    local icon = b:CreateTexture(nil, "ARTWORK")
    icon:SetTexture(ICON)
    icon:SetSize(20, 20)
    icon:SetPoint("CENTER", 0, 1)
    local ring = b:CreateTexture(nil, "OVERLAY")
    ring:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    ring:SetSize(54, 54)
    ring:SetPoint("TOPLEFT")
    b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
    b.alert = b:CreateTexture(nil, "OVERLAY")
    b.alert:SetTexture("Interface\\Minimap\\ObjectIcons")
    b.alert:SetTexCoord(0.125, 0.25, 0.125, 0.25)
    b.alert:SetSize(12, 12)
    b.alert:SetPoint("TOPRIGHT", -2, -2)
    b.alert:Hide()
    b:SetScript("OnClick", function(self, btn)
        if btn == "RightButton" then QuickMenu(self) else UI:Toggle() end
    end)
    b:SetScript("OnDragStart", function(self)
        self:SetScript("OnUpdate", function()
            local mx, my = Minimap:GetCenter()
            local cx, cy = GetCursorPosition()
            local s = Minimap:GetEffectiveScale()
            ns.db.global.settings.minimap.angle = math.deg(math.atan2(cy / s - my, cx / s - mx))
            UpdatePosition(self)
        end)
    end)
    b:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
    UI:Tooltip(b, function() return ns.title, TooltipLines() end)
    self.minimapButton = b
    UpdatePosition(b)
    b:SetShown(not ns.db.global.settings.minimap.hide)
    -- Alert pip when something needs attention (summons/crafts addressed to me).
    ns.On(ns, "STORE_CHANGED", function()
        ns.Debounce("minimap-alert", 1, function()
            local s = ns.modules.summons
            local attention = s and s.NeedsMyAttention and s:NeedsMyAttention()
            local m = ns.modules.market
            attention = attention or (m and m.NeedsMyAttention and m:NeedsMyAttention())
            b.alert:SetShown(attention and true or false)
        end)
    end)
end

function UI:SetMinimapShown(show)
    ns.db.global.settings.minimap.hide = not show
    if self.minimapButton then self.minimapButton:SetShown(show) end
end

-- Addon Compartment (declared in the TOC). Must be a global.
_G[ns.G .. "_OnCompartmentClick"] = function(_, info)
    local btn = info and info.buttonName
    if btn == "RightButton" then UI:OptionsDialog() else UI:Toggle() end
end

_G[ns.G .. "_OnCompartmentEnter"] = function(_, frame)
    GameTooltip:SetOwner(frame or UIParent, "ANCHOR_LEFT")
    GameTooltip:SetText(ns.title, 1, 1, 1)
    for _, l in ipairs(TooltipLines()) do
        if type(l) == "table" then GameTooltip:AddDoubleLine(l[1], l[2], 0.8, 0.8, 0.8, 1, 1, 1) else GameTooltip:AddLine(l) end
    end
    GameTooltip:Show()
end

_G[ns.G .. "_OnCompartmentLeave"] = function() GameTooltip:Hide() end
