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

---------------------------------------------------------------------------
-- Escape closes one thing at a time. The game hides every frame named in UISpecialFrames
-- on one press, so only the newest open dialog is listed there; the windows registered with
-- UI:EscapeCloses (main window, Ready Check pop-up) are listed while no dialog is open.
---------------------------------------------------------------------------
local open = {}          -- open dialogs, newest last
local windows = {}       -- frame names
local function ListForEscape(name, on)
    local listed = U.Contains(UISpecialFrames, name)
    if on and not listed then tinsert(UISpecialFrames, name)
    elseif listed and not on then U.Remove(UISpecialFrames, name) end
end
local function SyncEscape()
    -- A dialog closed while the whole interface was hidden gets no OnHide: drop it here.
    for i = #open, 1, -1 do
        if not open[i]:IsShown() then
            U.Remove(UISpecialFrames, open[i].escapeName)
            table.remove(open, i)
        end
    end
    local top = open[#open]
    for _, name in ipairs(windows) do ListForEscape(name, not top) end
    for _, d in ipairs(open) do ListForEscape(d.escapeName, d == top) end
end
UI.SyncEscape = SyncEscape
function UI:EscapeCloses(name)
    windows[#windows + 1] = name
    SyncEscape()
end

local counter = 0
local function Modal(title, width, height)
    counter = counter + 1
    local name = ns.G .. "Dialog" .. counter
    local f = DialogFrame(UIParent, title, width, height, name)
    -- Above the secure Summon / Ready Check buttons, which sit on DIALOG over the window.
    f:SetFrameStrata("FULLSCREEN")
    f:SetToplevel(true)
    f:SetPoint("CENTER", 0, 60)
    f.escapeName = name
    f:SetScript("OnHide", function(self)
        -- Still "shown" means only the whole interface was hidden (Alt-Z, a cinematic).
        if self.closed or self:IsShown() then return end
        self.closed = true
        U.Remove(open, self)
        -- One frame later: the game may be walking UISpecialFrames for this very key press,
        -- and a window listed again now would be closed by it too.
        ns.After(0, function()
            U.Remove(UISpecialFrames, name)
            SyncEscape()
        end)
        if self.onClose then ns.Try("modal-close", self.onClose) end
    end)
    function f:Close() self:Hide() end
    open[#open + 1] = f
    SyncEscape()
    f:Show()
    f:Raise()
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
    local submitForm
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
                w = UI:Input(f, innerW - 6, fd.placeholder or "", nil, function() submitForm() end)   -- Enter submits
                if fd.type == "number" then w:SetNumeric(true) end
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
    function submitForm()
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
    end
    local submit = UI:Button(f, spec.submit or OKAY or "Okay", 110, 22, submitForm)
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
-- spec: { title, text, icon, onClick, duration, color = theme key or { r, g, b } (stripe),
--         highlight = { r, g, b } (border, stripe and pulsing glow) }
---------------------------------------------------------------------------
local TOAST_W, TOAST_H, TOAST_GAP, TOAST_TOP = 300, 46, 4, 140
local MAX_TOASTS, TOAST_LINES = 3, 3
local toasts, spare = {}, {}      -- on screen (newest first), and closed ones to use again
UI.toasts = toasts
local anchor

-- Where the notices go: top centre, or beside (else below) the Ready Check pop-up when that
-- is in the way. Offsets of the anchor's TOP from the top centre of the screen.
local function ToastPlace()
    local w = UI.toastAvoid
    if not (w and w:IsVisible()) then return 0, -TOAST_TOP end
    local sw, sh = UIParent:GetWidth(), UIParent:GetHeight()
    local l, b, fw, fh = w:GetLeft(), w:GetBottom(), w:GetWidth(), w:GetHeight()
    if not (sw and sh and l and b and fw and fh) then return 0, -TOAST_TOP end
    local k = (w:GetEffectiveScale() or 1) / (UIParent:GetEffectiveScale() or 1)
    local left, right, bottom, top = l * k, (l + fw) * k, b * k, (b + fh) * k
    local mid, half, tall = sw / 2, TOAST_W / 2, MAX_TOASTS * (TOAST_H + 24)
    if left >= mid + half or right <= mid - half or bottom >= sh - TOAST_TOP or top <= sh - TOAST_TOP - tall then
        return 0, -TOAST_TOP
    end
    if sw - right >= TOAST_W + 8 then return right + 4 + half - mid, -TOAST_TOP end
    if left >= TOAST_W + 8 then return left - 4 - half - mid, -TOAST_TOP end
    if bottom >= tall then return 0, bottom - 6 - sh end
    return 0, -TOAST_TOP
end

function UI:LayoutToasts()
    if not anchor then return end
    local x, y = ToastPlace()
    anchor:ClearAllPoints()
    anchor:SetPoint("TOP", UIParent, "TOP", x, y)
    local down = 0
    for _, t in ipairs(toasts) do
        t:ClearAllPoints()
        t:SetPoint("TOP", anchor, "TOP", 0, -down)
        down = down + (t:GetHeight() or TOAST_H) + TOAST_GAP
    end
end

local function CloseToast(f)
    if not U.Contains(toasts, f) then return end
    U.Remove(toasts, f)
    f.spec = nil
    f:Hide()
    spare[#spare + 1] = f
end

local function MakeToast()
    local f = UI.Create("Button", nil, UIParent, "BackdropTemplate")
    f:SetFrameStrata("HIGH")
    f.icon = UI:Icon(f, 28)
    f.icon:SetPoint("LEFT", 9, 0)
    f.title = UI:Text(f, "", "normal")
    f.title:SetPoint("TOPLEFT", 44, -8)
    f.title:SetWidth(TOAST_W - 54)
    f.text = UI:Wrap(f, "", "smallHighlight")
    f.text:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -3)
    f.text:SetWidth(TOAST_W - 54)
    if f.text.SetMaxLines then f.text:SetMaxLines(TOAST_LINES) end
    f.glowTex = f:CreateTexture(nil, "BORDER")
    f.glowTex:SetPoint("TOPLEFT", 3, -3)
    f.glowTex:SetPoint("BOTTOMRIGHT", -3, 3)
    f.stripeTex = f:CreateTexture(nil, "ARTWORK")
    f.stripeTex:SetPoint("TOPLEFT", 3, -3)
    f.stripeTex:SetPoint("BOTTOMLEFT", 3, 3)
    f.stripeTex:SetWidth(3)
    f:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    f:SetScript("OnClick", function(self, btn)
        local onClick = self.spec and self.spec.onClick
        CloseToast(self)
        UI:LayoutToasts()
        if btn == "LeftButton" and onClick then ns.Try("toast", onClick) end
    end)
    f:SetScript("OnUpdate", function(self)
        if not self.spec then return end
        if self.glow then
            -- gentle pulse while it's on screen
            self.glow:SetAlpha(0.12 + 0.13 * (0.5 + 0.5 * math.sin((GetTime() - self.shown) * 4)))
        end
        if self:IsMouseOver() then self.born = GetTime() return end
        if GetTime() - self.born > (self.spec.duration or 8) then
            CloseToast(self)
            UI:LayoutToasts()
        end
    end)
    return f
end

function UI:Toast(spec)
    if not anchor then
        anchor = CreateFrame("Frame", nil, UIParent)
        anchor:SetSize(TOAST_W, 10)
    end
    local f = table.remove(spare) or MakeToast()
    f.spec = spec
    T:ApplyTooltip(f)                    -- also resets the border colour of a used one
    f.icon:SetTexture(spec.icon or (UI.MEDIA .. "Icon"))
    f.title:SetText(spec.title or "")
    f.text:SetText(spec.text or "")
    local textH = math.min(f.text:GetStringHeight() or 0, TOAST_LINES * 13)
    f:SetSize(TOAST_W, math.max(TOAST_H, math.ceil(textH) + 33))
    -- spec.highlight: a coloured border, a stripe on the left and a soft pulsing glow, so
    -- important notices (summon requests) stand out. spec.color: only the stripe.
    local hl = spec.highlight
    local c = hl or spec.color
    if type(c) == "string" then c = { T:C(c) } end
    f.glow = hl and f.glowTex or nil
    f.stripe = c and f.stripeTex or nil
    f.glowTex:SetShown(hl and true or false)
    f.stripeTex:SetShown(c and true or false)
    if c then f.stripeTex:SetColorTexture(c[1], c[2], c[3], 1) end
    if hl then
        f:SetBackdropBorderColor(hl[1], hl[2], hl[3], 1)
        f.glowTex:SetColorTexture(hl[1], hl[2], hl[3], 1)
        f.glowTex:SetAlpha(0.25)
    end
    f.born = GetTime()
    f.shown = f.born
    table.insert(toasts, 1, f)
    while #toasts > MAX_TOASTS do CloseToast(toasts[#toasts]) end
    self:LayoutToasts()
    f:Show()
    return f
end
