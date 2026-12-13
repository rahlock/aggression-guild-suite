-- AGGRESSION :: UI/Dialogs.lua
-- Classic dialog boxes (dialog border + header art), simple forms, confirmations and
-- small tooltip-style notices.
local _, ns = ...
local T, U, UI = ns.Theme, ns.U, ns.UI

---------------------------------------------------------------------------
-- Dialog shell: dark dialog background, gold header plate, close button.
---------------------------------------------------------------------------
local function DialogFrame(parent, title, width, height, name)
    local f = UI.Create("Frame", name, parent or UIParent, "BackdropTemplate")
    T:ApplyDialog(f)
    f:SetSize(width, height)
    f:EnableMouse(true)
    f:SetMovable(true)
    f:SetClampedToScreen(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)

    local header = f:CreateTexture(nil, "ARTWORK")
    header:SetTexture("Interface\\DialogFrame\\UI-DialogBox-Header")
    header:SetSize(math.max(256, math.min(width * 0.7, 360)), 64)
    header:SetPoint("TOP", 0, 12)
    f.header = header
    f.titleText = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    f.titleText:SetPoint("TOP", header, "TOP", 0, -14)
    f.titleText:SetText(title or "")

    local close = UI.Create("Button", nil, f, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -4, -4)
    close:SetScript("OnClick", function() if f.Close then f:Close() else f:Hide() end end)
    f.closeButton = close
    return f
end
UI.DialogFrame = DialogFrame

local open = {}
local counter = 0
local function Modal(title, width, height)
    counter = counter + 1
    local name = ns.G .. "Dialog" .. counter
    local f = DialogFrame(UIParent, title, width, height, name)
    f:SetFrameStrata("DIALOG")
    f:SetToplevel(true)
    f:SetPoint("CENTER", 0, 60)
    -- Escape closes dialogs the same way it closes Blizzard windows.
    tinsert(UISpecialFrames, name)
    f:SetScript("OnHide", function(self)
        if self.closed then return end
        self.closed = true
        U.Remove(open, self)
        U.Remove(UISpecialFrames, name)
        if self.onClose then ns.Try("modal-close", self.onClose) end
    end)
    function f:Close() self:Hide() end
    open[#open + 1] = f
    f:Show()
    return f
end
UI.Modal = Modal

---------------------------------------------------------------------------
-- Forms
-- UI:Form{ title, width, fields = { {key, label, type, options, default, placeholder, height} },
--          values = {...}, submit = "Save", onSubmit = function(values, form) return true | "error" end }
-- types: text, number, multiline, dropdown, check, label
---------------------------------------------------------------------------
function UI:Form(spec)
    local width = spec.width or 380
    local fields = spec.fields or {}
    local values = spec.values or {}
    local h = 70
    for _, fd in ipairs(fields) do
        if fd.type == "multiline" then h = h + (fd.height or 70) + 22
        elseif fd.type == "check" then h = h + 26
        elseif fd.type == "label" then h = h + (fd.height or 30)
        else h = h + 44 end
    end
    h = h + 50
    local f = Modal(spec.title, width, h)
    f.widgets = {}
    local y = -34
    local innerW = width - 50
    for _, fd in ipairs(fields) do
        local v = values[fd.key]
        if v == nil then v = fd.default end
        if fd.type == "check" then
            local c = UI:Check(f, fd.label, v)
            c:SetPoint("TOPLEFT", 22, y)
            f.widgets[fd.key] = c
            y = y - 26
        elseif fd.type == "label" then
            local l = UI:Wrap(f, fd.label, "smallHighlight")
            l:SetPoint("TOPLEFT", 25, y)
            l:SetWidth(innerW)
            y = y - (fd.height or 30)
        else
            local lbl = UI:Text(f, fd.label or fd.key, "small")
            lbl:SetPoint("TOPLEFT", 25, y)
            y = y - 16
            local w
            if fd.type == "multiline" then
                w = UI:MultiLine(f, innerW, fd.height or 70)
                w:SetValue(v or "")
                w:SetPoint("TOPLEFT", 22, y)
                y = y - (fd.height or 70) - 6
            elseif fd.type == "dropdown" then
                w = UI:Dropdown(f, innerW - 30, fd.options, v)
                w:SetPoint("TOPLEFT", 40, y)
                y = y - 28
            else
                w = UI:Input(f, innerW - 6, fd.placeholder or "")
                w:SetValue(v)
                w:SetPoint("TOPLEFT", 30, y)
                y = y - 28
            end
            f.widgets[fd.key] = w
        end
    end
    f.error = UI:Text(f, "", "smallHighlight")
    f.error:SetTextColor(T:C("bad"))
    f.error:SetPoint("BOTTOMLEFT", 24, 44)
    f.error:SetWidth(width - 48)
    local submit = UI:Button(f, spec.submit or OKAY or "Okay", 110, 22, function()
        local out = {}
        for _, fd in ipairs(fields) do
            local w = f.widgets[fd.key]
            if w then
                local val = w:GetValue()
                if fd.type == "number" then val = tonumber(val) end
                if fd.required and (val == nil or val == "") then
                    f.error:SetText((fd.label or fd.key) .. " is required.")
                    return
                end
                out[fd.key] = val
            end
        end
        local res = spec.onSubmit and spec.onSubmit(out, f)
        if res == true or res == nil then f:Close()
        else f.error:SetText(type(res) == "string" and res or "Could not save.") end
    end)
    submit:SetPoint("BOTTOMRIGHT", f, "BOTTOM", -4, 18)
    f.submit = submit
    local cancel = UI:Button(f, CANCEL or "Cancel", 110, 22, function() f:Close() end)
    cancel:SetPoint("BOTTOMLEFT", f, "BOTTOM", 4, 18)
    UI.lastForm = f
    return f
end

function UI:Confirm(text, onYes, yesText)
    local f = Modal(ns.title, 340, 130)
    local l = UI:Wrap(f, text, "highlight")
    l:SetJustifyH("CENTER")
    l:SetPoint("TOP", 0, -34)
    l:SetWidth(290)
    local yes = UI:Button(f, yesText or YES or "Yes", 110, 22, function() f:Close() if onYes then onYes() end end)
    yes:SetPoint("BOTTOMRIGHT", f, "BOTTOM", -4, 18)
    local no = UI:Button(f, NO or "No", 110, 22, function() f:Close() end)
    no:SetPoint("BOTTOMLEFT", f, "BOTTOM", 4, 18)
    UI.lastConfirm = f
    return f
end

---------------------------------------------------------------------------
-- Notices: small tooltip-style boxes near the top of the screen. No fading or
-- animation - they simply disappear after a few seconds or when clicked.
---------------------------------------------------------------------------
local toasts = {}
local anchor
local function LayoutToasts()
    for i, t in ipairs(toasts) do
        t:ClearAllPoints()
        t:SetPoint("TOP", anchor, "TOP", 0, -(i - 1) * 50)
    end
end

function UI:Toast(spec)
    if not anchor then
        anchor = CreateFrame("Frame", nil, UIParent)
        anchor:SetSize(300, 10)
        anchor:SetPoint("TOP", UIParent, "TOP", 0, -140)
    end
    local f = UI.Create("Button", nil, UIParent, "BackdropTemplate")
    T:ApplyTooltip(f)
    f:SetFrameStrata("HIGH")
    f:SetSize(300, 46)
    local x = 10
    if true then
        local ic = UI:Icon(f, 28, spec.icon or (UI.MEDIA .. "Icon"))
        ic:SetPoint("LEFT", 9, 0)
        x = 44
    end
    local title = UI:Text(f, spec.title or "", "normal")
    title:SetPoint("TOPLEFT", x, -8)
    title:SetPoint("RIGHT", -10, 0)
    local text = UI:Text(f, spec.text or "", "smallHighlight")
    text:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -3)
    text:SetPoint("RIGHT", -10, 0)
    -- spec.highlight = { r, g, b }: a coloured border, a stripe on the left and a soft
    -- pulsing glow, so important notices (summon requests) stand out.
    local hl = spec.highlight
    if hl then
        f:SetBackdropBorderColor(hl[1], hl[2], hl[3], 1)
        f.glow = f:CreateTexture(nil, "BORDER")
        f.glow:SetPoint("TOPLEFT", 3, -3)
        f.glow:SetPoint("BOTTOMRIGHT", -3, 3)
        f.glow:SetColorTexture(hl[1], hl[2], hl[3], 1)
        f.glow:SetAlpha(0.25)
        f.stripe = f:CreateTexture(nil, "ARTWORK")
        f.stripe:SetPoint("TOPLEFT", 3, -3)
        f.stripe:SetPoint("BOTTOMLEFT", 3, 3)
        f.stripe:SetWidth(3)
        f.stripe:SetColorTexture(hl[1], hl[2], hl[3], 1)
    end
    f:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    local function remove()
        f:Hide()
        U.Remove(toasts, f)
        LayoutToasts()
    end
    f:SetScript("OnClick", function(_, btn)
        remove()
        if btn == "LeftButton" and spec.onClick then ns.Try("toast", spec.onClick) end
    end)
    f.born = GetTime()
    f.shown = f.born
    f:SetScript("OnUpdate", function(self)
        if self.glow then
            -- gentle pulse while it's on screen
            self.glow:SetAlpha(0.12 + 0.13 * (0.5 + 0.5 * math.sin((GetTime() - self.shown) * 4)))
        end
        if self:IsMouseOver() then self.born = GetTime() return end
        if GetTime() - self.born > (spec.duration or 8) then remove() end
    end)
    table.insert(toasts, 1, f)
    while #toasts > 3 do table.remove(toasts):Hide() end
    LayoutToasts()
    f:Show()
    return f
end
