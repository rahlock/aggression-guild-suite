-- AGGRESSION :: UI/Theme.lua
-- Classic Blizzard look: dialog-box borders, dark backgrounds, gold headings and the
-- standard game fonts (GameFontNormal = gold, GameFontHighlight = white).
local _, ns = ...
local T = {}
ns.Theme = T

T.WHITE = "Interface\\Buttons\\WHITE8x8"

-- Classic UI colours (same values the default interface uses).
T.colors = {
    gold = { 1, 0.82, 0 },          -- NORMAL_FONT_COLOR
    text = { 1, 1, 1 },             -- HIGHLIGHT_FONT_COLOR
    muted = { 0.75, 0.75, 0.75 },
    faint = { 0.5, 0.5, 0.5 },      -- GRAY_FONT_COLOR
    good = { 0.1, 1, 0.1 },         -- GREEN_FONT_COLOR
    bad = { 1, 0.13, 0.13 },        -- RED_FONT_COLOR
    warn = { 1, 0.82, 0 },
    orange = { 1, 0.5, 0.25 },
    info = { 0.4, 0.78, 1 },
    bronze = { 0.8, 0.6, 0.35 },
}

function T:C(key)
    local c = self.colors[key] or self.colors.text
    return c[1], c[2], c[3], 1
end

function T:Hex(key)
    local r, g, b = self:C(key)
    return string.format("ff%02x%02x%02x", r * 255, g * 255, b * 255)
end

function T:Wrap(key, text) return "|c" .. self:Hex(key) .. tostring(text) .. "|r" end

-- Standard game font objects.
T.fonts = {
    normal = "GameFontNormal",               -- gold
    highlight = "GameFontHighlight",         -- white
    small = "GameFontNormalSmall",           -- gold small
    smallHighlight = "GameFontHighlightSmall",
    disable = "GameFontDisableSmall",
    large = "GameFontNormalLarge",
    huge = "GameFontNormalHuge",
}

-- Backdrops -----------------------------------------------------------------
T.DIALOG = {
    -- Solid fill (the Blizzard "Dark" dialog texture is see-through).
    bgFile = "Interface\\ChatFrame\\ChatFrameBackground",
    edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
    tile = true, tileSize = 32, edgeSize = 32,
    insets = { left = 11, right = 12, top = 12, bottom = 11 },
}
-- Inner list areas (like the guild roster box).
T.INSET = {
    bgFile = "Interface\\ChatFrame\\ChatFrameBackground",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = true, tileSize = 16, edgeSize = 14,
    insets = { left = 3, right = 3, top = 3, bottom = 3 },
}
-- Popups and toasts (tooltip style).
T.TOOLTIP = {
    bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = true, tileSize = 16, edgeSize = 16,
    insets = { left = 4, right = 4, top = 4, bottom = 4 },
}

-- "Forged Iron" background: warm dark brown, with darker brown list areas.
function T:ApplyDialog(f)
    f:SetBackdrop(self.DIALOG)
    f:SetBackdropColor(0.173, 0.141, 0.118, 1)
end

function T:ApplyInset(f, alpha)
    f:SetBackdrop(self.INSET)
    f:SetBackdropColor(0.086, 0.071, 0.059, 1)
    f:SetBackdropBorderColor(0.6, 0.6, 0.6, 1)
end

function T:ApplyTooltip(f)
    f:SetBackdrop(self.TOOLTIP)
    f:SetBackdropColor(0.133, 0.11, 0.09, 1)
    f:SetBackdropBorderColor(0.8, 0.8, 0.8, 1)
end

T.STATUS = { ok = "good", good = "good", warn = "warn", bad = "bad", off = "faint", info = "info" }
