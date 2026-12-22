-- AGGRESSION :: UI/Widgets.lua
-- Widgets built from the game's own templates and textures so AGGRESSION looks like part
-- of the classic interface: red panel buttons, standard check boxes and input boxes,
-- Who-list style column headers, quest-log highlights and classic scroll bars.
-- Nothing here is secure/protected, so it is safe to use in combat.
local _, ns = ...
local T = ns.Theme
local U = ns.U
local UI = {}
ns.UI = UI
UI.MEDIA = "Interface\\AddOns\\" .. ns.name .. "\\Media\\"

local function Create(ftype, name, parent, template, fallback)
    if template then
        local ok, f = pcall(CreateFrame, ftype, name, parent, template)
        if ok and f then return f end
        if fallback then
            ok, f = pcall(CreateFrame, ftype, name, parent, fallback)
            if ok and f then return f end
        end
    end
    return CreateFrame(ftype, name, parent)
end
UI.Create = Create

local function Backdrop(parent)
    return Create("Frame", nil, parent, "BackdropTemplate")
end

---------------------------------------------------------------------------
-- Text
---------------------------------------------------------------------------
-- font: normal (gold) | highlight (white) | small (gold small) | smallHighlight | disable | large | huge
function UI:Text(parent, text, font, color, justify)
    local fs = parent:CreateFontString(nil, "OVERLAY", T.fonts[font or "highlight"] or font or "GameFontHighlight")
    fs:SetJustifyH(justify or "LEFT")
    fs:SetWordWrap(false)
    if color then fs:SetTextColor(T:C(color)) end
    fs:SetText(text or "")
    return fs
end

function UI:Wrap(parent, text, font, color)
    local fs = self:Text(parent, text, font, color)
    fs:SetWordWrap(true)
    fs:SetJustifyV("TOP")
    return fs
end

function UI:Icon(parent, size, tex)
    local t = parent:CreateTexture(nil, "ARTWORK")
    t:SetSize(size, size)
    t:SetTexture(tex or 134400)
    return t
end

function UI:Inset(parent)
    local f = Backdrop(parent)
    T:ApplyInset(f)
    return f
end

function UI:Tooltip(frame, title, lines)
    frame:HookScript("OnEnter", function(self)
        local t, l = title, lines
        if type(title) == "function" then t, l = title(self) end
        if not t then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(t, 1, 0.82, 0)
        for _, line in ipairs(l or {}) do
            if type(line) == "table" then GameTooltip:AddDoubleLine(line[1], line[2], 1, 1, 1, 1, 1, 1)
            else GameTooltip:AddLine(line, 1, 1, 1, true) end
        end
        GameTooltip:Show()
    end)
    frame:HookScript("OnLeave", function() GameTooltip:Hide() end)
end

---------------------------------------------------------------------------
-- Buttons, check boxes, inputs
---------------------------------------------------------------------------
function UI:Button(parent, text, width, height, onClick)
    local b = Create("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(width or 100, height or 22)
    b:SetText(text or "")
    if not width then
        local fs = b.GetFontString and b:GetFontString()
        local w = fs and fs:GetStringWidth()
        if w and w > 0 then b:SetWidth(math.max(80, w + 26)) end
    end
    b.onClick = onClick
    b:SetScript("OnClick", function(self, btn)
        if self.onClick then ns.Try("button", self.onClick, self, btn) end
    end)
    return b
end

-- Square button showing only an icon. Always give it a tooltip that says what it does.
function UI:IconButton(parent, size, texture, onClick)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(size, size)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetAllPoints()
    b.icon:SetTexture(texture)
    b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    b:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
    b.onClick = onClick
    b:SetScript("OnClick", function(self, btn)
        if self.onClick then ns.Try("button", self.onClick, self, btn) end
    end)
    return b
end

function UI:Check(parent, label, value, onChange)
    local c = Create("CheckButton", nil, parent, "UICheckButtonTemplate")
    c:SetSize(24, 24)
    c.label = self:Text(c, label, "smallHighlight")
    c.label:SetPoint("LEFT", c, "RIGHT", 1, 1)
    c:SetChecked(value and true or false)
    c.onChange = onChange
    c:SetScript("OnClick", function(self)
        if self.onChange then ns.Try("check", self.onChange, self, self:GetValue()) end
    end)
    function c:GetValue() return self:GetChecked() and true or false end
    function c:SetValue(v) self:SetChecked(v and true or false) end
    function c:SetLabel(t) self.label:SetText(t) end
    -- Width including the label, so toolbars can lay it out.
    c.layoutWidth = 26 + (c.label:GetStringWidth() or 60)
    return c
end

UI.focusedInput = nil
local function InsertLinkHook(link)
    local f = UI.focusedInput
    if f and f:IsVisible() and f:HasFocus() and link then f:Insert(link) end
end
if ChatEdit_InsertLink then hooksecurefunc("ChatEdit_InsertLink", InsertLinkHook) end
if ChatFrameUtil and ChatFrameUtil.InsertLink then hooksecurefunc(ChatFrameUtil, "InsertLink", InsertLinkHook) end

local function SetupEdit(e, placeholder, onChange, onEnter)
    e:SetAutoFocus(false)
    e.onChange, e.onEnter = onChange, onEnter
    if type(e.Instructions) ~= "table" then
        e.placeholder = e:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
        e.placeholder:SetPoint("LEFT", 2, 0)
        e.placeholder:SetText(placeholder or "")
    else
        e.Instructions:SetText(placeholder or "")
    end
    local function upd(self)
        if self.placeholder then self.placeholder:SetShown(self:GetText() == "" and not self:HasFocus()) end
    end
    e:HookScript("OnEditFocusGained", function(self) UI.focusedInput = self upd(self) end)
    e:HookScript("OnEditFocusLost", function(self) if UI.focusedInput == self then UI.focusedInput = nil end upd(self) end)
    e:HookScript("OnEscapePressed", function(self) self:ClearFocus() end)
    e:HookScript("OnEnterPressed", function(self)
        if self.onEnter then ns.Try("input-enter", self.onEnter, self, self:GetText()) end
        self:ClearFocus()
    end)
    e:HookScript("OnTextChanged", function(self, user)
        upd(self)
        if user and self.onChange then ns.Try("input-change", self.onChange, self, self:GetText()) end
    end)
    function e:GetValue() return U.Trim(self:GetText()) end
    function e:SetValue(v) self:SetText(v and tostring(v) or "") upd(self) end
    upd(e)
end

-- Classic input box. The template's border sits 5px left of the frame, so callers
-- should leave a little room on the left.
function UI:Input(parent, width, placeholder, onChange, onEnter)
    local e = Create("EditBox", nil, parent, "InputBoxTemplate")
    e:SetSize(width or 150, 20)
    e:SetMaxLetters(255)
    SetupEdit(e, placeholder, onChange, onEnter)
    return e
end

function UI:SearchBox(parent, width, onChange, placeholder)
    local e = Create("EditBox", nil, parent, "SearchBoxTemplate", "InputBoxTemplate")
    e:SetSize(width or 150, 20)
    SetupEdit(e, placeholder or SEARCH or "Search", onChange)
    return e
end

-- Multi-line text area inside a classic scroll frame.
function UI:MultiLine(parent, width, height)
    local box = self:Inset(parent)
    box:SetSize(width or 300, height or 80)
    local sf = Create("ScrollFrame", nil, box, "UIPanelScrollFrameTemplate")
    sf:SetPoint("TOPLEFT", 6, -6)
    sf:SetPoint("BOTTOMRIGHT", -26, 6)
    local e = CreateFrame("EditBox", nil, sf)
    e:SetMultiLine(true)
    e:SetAutoFocus(false)
    e:SetFontObject(ChatFontNormal or GameFontHighlightSmall)
    e:SetWidth((width or 300) - 34)
    e:SetMaxLetters(0)
    sf:SetScrollChild(e)
    box.edit = e
    box:EnableMouse(true)
    box:SetScript("OnMouseDown", function() e:SetFocus() end)
    e:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    e:SetScript("OnEditFocusGained", function(self) UI.focusedInput = self end)
    e:SetScript("OnEditFocusLost", function(self) if UI.focusedInput == self then UI.focusedInput = nil end end)
    function box:GetValue() return e:GetText() end
    function box:SetValue(v) e:SetText(v or "") end
    return box
end

-- Up / down arrow button, used by the scroll bar and by long menus.
local function ArrowButton(parent, dir)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(16, 16)
    local base = "Interface\\Buttons\\UI-ScrollBar-Scroll" .. dir .. "Button-"
    b:SetNormalTexture(base .. "Up")
    b:SetPushedTexture(base .. "Down")
    b:SetDisabledTexture(base .. "Disabled")
    b:SetHighlightTexture(base .. "Highlight", "ADD")
    return b
end

---------------------------------------------------------------------------
-- Popup menu (tooltip-styled; avoids the taint-prone Blizzard dropdown code)
-- items: { text, func, disabled, checked, isTitle, tooltip }
-- More than MENU_ROWS items scroll, with an arrow above and below the list.
---------------------------------------------------------------------------
local MENU_ROWS = 20
local menu, blocker
local function ScrollMenu(delta)
    menu.offset = U.Clamp((menu.offset or 0) + delta, 0, math.max(0, #menu.items - menu.visible))
    UI:LayoutMenu()
end
local function EnsureMenu()
    if menu then return end
    blocker = CreateFrame("Button", nil, UIParent)
    blocker:SetAllPoints(UIParent)
    blocker:SetFrameStrata("FULLSCREEN_DIALOG")
    blocker:RegisterForClicks("AnyUp")
    blocker:SetScript("OnClick", function() UI:CloseMenu() end)
    blocker:Hide()
    menu = Backdrop(UIParent)
    T:ApplyTooltip(menu)
    menu:SetFrameStrata("FULLSCREEN_DIALOG")
    menu:SetFrameLevel(blocker:GetFrameLevel() + 10)
    menu:SetClampedToScreen(true)
    menu.buttons = {}
    menu:EnableMouseWheel(true)
    menu:SetScript("OnMouseWheel", function(_, delta) ScrollMenu(-delta * 3) end)
    menu.up = ArrowButton(menu, "Up")
    menu.up:SetPoint("TOP", 0, -5)
    menu.up:SetScript("OnClick", function() ScrollMenu(-10) end)
    menu.down = ArrowButton(menu, "Down")
    menu.down:SetPoint("BOTTOM", 0, 5)
    menu.down:SetScript("OnClick", function() ScrollMenu(10) end)
    UI.popupMenu = menu
    menu:Hide()
end

function UI:CloseMenu() if menu then menu:Hide() blocker:Hide() end end

function UI:LayoutMenu()
    local items = menu.items
    local visible = math.min(#items, MENU_ROWS)
    menu.visible = visible
    local off = menu.offset or 0
    local scrolls = #items > visible
    local pad = scrolls and 22 or 8      -- room for the arrows
    menu.up:SetShown(scrolls)
    menu.down:SetShown(scrolls)
    menu.up:SetEnabled(off > 0)
    menu.down:SetEnabled(off < #items - visible)
    local maxW = 100
    for i = 1, visible do
        local b = menu.buttons[i]
        if not b then
            b = CreateFrame("Button", nil, menu)
            b:SetHeight(16)
            b:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
            b.check = b:CreateTexture(nil, "ARTWORK")
            b.check:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
            b.check:SetSize(14, 14)
            b.check:SetPoint("LEFT", 2, 0)
            b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            b.text:SetPoint("LEFT", 18, 0)
            b.text:SetJustifyH("LEFT")
            b:SetScript("OnClick", function(self)
                local it = self.item
                if it.isTitle or it.disabled then return end
                UI:CloseMenu()
                if it.func then ns.Try("menu", it.func, it) end
            end)
            b:SetScript("OnEnter", function(self)
                if self.item and self.item.tooltip then
                    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                    GameTooltip:SetText(self.item.tooltip, 1, 1, 1, 1, true)
                    GameTooltip:Show()
                end
            end)
            b:SetScript("OnLeave", function() GameTooltip:Hide() end)
            menu.buttons[i] = b
        end
        local it = items[i + off]
        b.item = it
        b.text:SetText(it.text or "")
        if it.isTitle then b.text:SetFontObject("GameFontNormalSmall") b:EnableMouse(false)
        elseif it.disabled then b.text:SetFontObject("GameFontDisableSmall") b:EnableMouse(true)
        else b.text:SetFontObject("GameFontHighlightSmall") b:EnableMouse(true) end
        b.check:SetShown(it.checked and true or false)
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", 6, -pad - (i - 1) * 16)
        b:SetPoint("TOPRIGHT", -6, -pad - (i - 1) * 16)
        b:Show()
        maxW = math.max(maxW, (b.text:GetStringWidth() or 80) + 34)
    end
    for i = visible + 1, #menu.buttons do menu.buttons[i]:Hide() end
    menu:SetSize(math.min(maxW, 340), visible * 16 + pad * 2)
end

function UI:Menu(anchor, items, point, relPoint)
    EnsureMenu()
    if not items or #items == 0 then return end
    menu.items, menu.offset = items, 0
    menu:ClearAllPoints()
    if anchor == "cursor" then
        local x, y = GetCursorPosition()
        local s = UIParent:GetEffectiveScale()
        menu:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x / s, y / s)
    else
        menu:SetPoint(point or "TOPLEFT", anchor, relPoint or "BOTTOMLEFT", 0, 0)
    end
    self:LayoutMenu()
    blocker:Show()
    menu:Show()
end

---------------------------------------------------------------------------
-- Dropdown with the classic dropdown artwork.
-- options: list of { value, text } or a function returning one.
---------------------------------------------------------------------------
local DD_TEX = "Interface\\Glues\\CharacterCreate\\CharacterCreate-LabelFrame"
function UI:Dropdown(parent, width, options, value, onChange)
    local d = CreateFrame("Frame", nil, parent)
    d:SetSize(width or 140, 24)
    local function piece(l, r, w)
        local t = d:CreateTexture(nil, "ARTWORK")
        t:SetTexture(DD_TEX)
        t:SetTexCoord(l, r, 0, 1)
        t:SetHeight(58)
        if w then t:SetWidth(w) end
        return t
    end
    local left = piece(0, 0.1953125, 22)
    left:SetPoint("LEFT", -16, -2)
    local right = piece(0.8046875, 1, 22)
    right:SetPoint("RIGHT", 16, -2)
    local mid = piece(0.1953125, 0.8046875)
    mid:SetPoint("LEFT", left, "RIGHT")
    mid:SetPoint("RIGHT", right, "LEFT")
    d.text = d:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    d.text:SetPoint("LEFT", 6, 0)
    d.text:SetPoint("RIGHT", -24, 0)
    d.text:SetJustifyH("LEFT")
    local btn = CreateFrame("Button", nil, d)
    btn:SetSize(22, 22)
    btn:SetPoint("RIGHT", 2, 0)
    btn:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIcon-ScrollDown-Up")
    btn:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIcon-ScrollDown-Down")
    btn:SetDisabledTexture("Interface\\ChatFrame\\UI-ChatIcon-ScrollDown-Disabled")
    btn:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
    d.button = btn
    d.options, d.value, d.onChange = options, value, onChange
    local function opts() return type(d.options) == "function" and d.options() or d.options or {} end
    function d:Update()
        local txt = self.placeholderText or ""
        for _, o in ipairs(opts()) do if o.value == self.value then txt = o.text break end end
        self.text:SetText(txt)
    end
    function d:GetValue() return self.value end
    function d:SetValue(v) self.value = v self:Update() end
    function d:SetOptions(o) self.options = o self:Update() end
    function d:SetEnabled(en) btn:SetEnabled(en) self.text:SetFontObject(en and "GameFontHighlightSmall" or "GameFontDisableSmall") end
    local function open()
        local items = {}
        for _, o in ipairs(opts()) do
            items[#items + 1] = { text = o.text, checked = (o.value == d.value), func = function()
                d.value = o.value
                d:Update()
                if d.onChange then ns.Try("dropdown", d.onChange, d, o.value) end
            end }
        end
        UI:Menu(d, items, "TOPLEFT", "BOTTOMLEFT")
    end
    btn:SetScript("OnClick", open)
    d:EnableMouse(true)
    d:SetScript("OnMouseDown", open)
    d:Update()
    return d
end

---------------------------------------------------------------------------
-- Classic scroll bar (knob + arrow buttons) driving an integer offset.
---------------------------------------------------------------------------
function UI:ScrollBar(parent, onChange)
    local holder = CreateFrame("Frame", nil, parent)
    holder:SetWidth(16)
    local up = ArrowButton(holder, "Up")
    up:SetPoint("TOP", 0, 0)
    local down = ArrowButton(holder, "Down")
    down:SetPoint("BOTTOM", 0, 0)
    local s = CreateFrame("Slider", nil, holder)
    s:SetPoint("TOP", up, "BOTTOM", 0, 0)
    s:SetPoint("BOTTOM", down, "TOP", 0, 0)
    s:SetWidth(16)
    s:SetOrientation("VERTICAL")
    s:SetMinMaxValues(0, 0)
    s:SetValueStep(1)
    if s.SetObeyStepOnDrag then s:SetObeyStepOnDrag(true) end
    local thumb = s:CreateTexture(nil, "OVERLAY")
    thumb:SetTexture("Interface\\Buttons\\UI-ScrollBar-Knob")
    thumb:SetSize(16, 24)
    thumb:SetTexCoord(0.2, 0.8, 0.125, 0.875)
    s:SetThumbTexture(thumb)
    s:SetScript("OnValueChanged", function(_, v) onChange(math.floor(v + 0.5)) end)
    up:SetScript("OnClick", function() s:SetValue(s:GetValue() - 3) end)
    down:SetScript("OnClick", function() s:SetValue(s:GetValue() + 3) end)
    holder.slider = s
    function holder:SetRange(max)
        s:SetMinMaxValues(0, max)
        self:SetShown(max > 0)
        up:SetEnabled(true)
        down:SetEnabled(true)
    end
    function holder:SetValue(v) s:SetValue(v) end
    function holder:GetValue() return s:GetValue() end
    return holder
end

---------------------------------------------------------------------------
-- Table: classic list with Who-frame column headers, sortable, filterable and
-- virtualised (only visible rows exist).
-- cols: { key, title, width | flex, align, render(row) -> text[, colorKey | {r,g,b}],
--         sort(row) -> value, actions(row) -> { {text, fn, enabled} } }
-- opts: { rowHeight, onClick(row, button), onDoubleClick(row), menu(row) -> items,
--         tooltip(row) -> title, lines, emptyText, defaultSort, defaultDesc, selectable }
---------------------------------------------------------------------------
local HEADER_TEX = "Interface\\FriendsFrame\\WhoFrame-ColumnTabs"

local function HeaderButton(parent)
    local b = CreateFrame("Button", nil, parent)
    b:SetHeight(24)
    local l = b:CreateTexture(nil, "BACKGROUND")
    l:SetTexture(HEADER_TEX)
    l:SetTexCoord(0, 0.078125, 0, 0.75)
    l:SetSize(5, 24)
    l:SetPoint("TOPLEFT")
    local r = b:CreateTexture(nil, "BACKGROUND")
    r:SetTexture(HEADER_TEX)
    r:SetTexCoord(0.90625, 0.96875, 0, 0.75)
    r:SetSize(4, 24)
    r:SetPoint("TOPRIGHT")
    local m = b:CreateTexture(nil, "BACKGROUND")
    m:SetTexture(HEADER_TEX)
    m:SetTexCoord(0.078125, 0.90625, 0, 0.75)
    m:SetPoint("LEFT", l, "RIGHT")
    m:SetPoint("RIGHT", r, "LEFT")
    m:SetHeight(24)
    b:SetHighlightTexture("Interface\\PaperDollInfoFrame\\UI-Character-Tab-Highlight", "ADD")
    b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b.text:SetPoint("LEFT", 8, 0)
    b.text:SetPoint("RIGHT", -6, 0)
    b.text:SetJustifyH("LEFT")
    -- Sort direction: the scroll bar's own arrows (textures already used on Forever).
    b.arrow = b:CreateTexture(nil, "OVERLAY")
    b.arrow:SetSize(10, 10)
    b.arrow:SetTexCoord(0.2, 0.8, 0.25, 0.75)
    b.arrow:Hide()
    return b
end

function UI:Table(parent, cols, opts)
    opts = opts or {}
    local t = CreateFrame("Frame", nil, parent)
    t.cols, t.opts = cols, opts
    t.rowH = opts.rowHeight or 18
    t.data, t.view, t.rows = {}, {}, {}
    t.offset = 0
    t.sortKey, t.sortDesc = opts.defaultSort, opts.defaultDesc

    t.header = CreateFrame("Frame", nil, t)
    t.header:SetPoint("TOPLEFT", 0, 0)
    t.header:SetPoint("TOPRIGHT", -18, 0)
    t.header:SetHeight(24)
    t.headerButtons = {}
    for i, c in ipairs(cols) do
        local hb = HeaderButton(t.header)
        hb.col = c
        hb:SetScript("OnClick", function()
            if c.sort == false or c.actions or c.check or t.opts.noSort then return end
            if t.sortKey == c.key then t.sortDesc = not t.sortDesc else t.sortKey, t.sortDesc = c.key, false end
            t:Refresh()
        end)
        t.headerButtons[i] = hb
    end

    t.box = self:Inset(t)
    t.box:SetPoint("TOPLEFT", 0, -24)
    t.box:SetPoint("BOTTOMRIGHT", -18, 0)
    t.body = CreateFrame("Frame", nil, t.box)
    t.body:SetPoint("TOPLEFT", 4, -4)
    t.body:SetPoint("BOTTOMRIGHT", -4, 4)
    t.body:EnableMouseWheel(true)
    t.body:SetScript("OnMouseWheel", function(_, delta) t:Scroll(-delta * 3) end)

    t.bar = self:ScrollBar(t, function(v) if v ~= t.offset then t.offset = v t:Render() end end)
    t.bar:SetPoint("TOPRIGHT", 0, -24)
    t.bar:SetPoint("BOTTOMRIGHT", 0, 0)

    t.empty = t.body:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    t.empty:SetPoint("TOP", 0, -24)
    t.empty:SetWordWrap(true)
    t.empty:SetText(opts.emptyText or "Nothing to show.")

    function t:ColumnWidths()
        local total = self.body:GetWidth()
        local fixed, flex = 0, 0
        for _, c in ipairs(self.cols) do if c.width then fixed = fixed + c.width else flex = flex + (c.flex or 1) end end
        local rest = math.max(40, total - fixed)
        local ws = {}
        for i, c in ipairs(self.cols) do ws[i] = c.width or (rest * (c.flex or 1) / math.max(1, flex)) end
        return ws
    end

    function t:UpdateHeaders()
        local ws = self:ColumnWidths()
        local x = 4
        for i, b in ipairs(self.headerButtons) do
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", x - (i == 1 and 4 or 0), 0)
            b:SetWidth(ws[i] + (i == 1 and 4 or 0))
            x = x + ws[i]
            local c = b.col
            b.text:SetText(c.title or "")
            b.text:SetJustifyH(c.align or "LEFT")
            local sorted = c.key ~= nil and self.sortKey == c.key
            b.text:SetTextColor(T:C(sorted and "gold" or "text"))
            -- The arrow follows the title; narrow columns give up some of their margin for it.
            local w, tw = b:GetWidth() or 0, b.text:GetStringWidth() or 0
            local left = (sorted and tw + 24 > w) and 3 or 8
            local right = sorted and 13 or 6
            b.text:ClearAllPoints()
            b.text:SetPoint("LEFT", left, 0)
            b.text:SetPoint("RIGHT", -right, 0)
            b.arrow:SetShown(sorted)
            if sorted then
                local room = math.max(0, w - left - right)
                tw = math.min(tw, room)
                b.arrow:SetTexture("Interface\\Buttons\\UI-ScrollBar-Scroll" .. (self.sortDesc and "Down" or "Up") .. "Button-Up")
                b.arrow:ClearAllPoints()
                b.arrow:SetPoint("LEFT", left + (c.align == "CENTER" and (room + tw) / 2 or tw) + 1, 0)
            end
        end
    end

    local function MakeRow()
        local r = CreateFrame("Button", nil, t.body)
        r:SetHeight(t.rowH)
        r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        r.stripe = r:CreateTexture(nil, "BACKGROUND")
        r.stripe:SetAllPoints()
        r.stripe:SetTexture(T.WHITE)
        r.sel = r:CreateTexture(nil, "BORDER")
        r.sel:SetAllPoints()
        r.sel:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
        r.sel:SetBlendMode("ADD")
        r.sel:SetVertexColor(1, 0.82, 0, 0.7)
        r.sel:Hide()
        -- opts.rowTint(row) -> { r, g, b }: a coloured wash plus a stripe on the left edge
        r.tint = r:CreateTexture(nil, "BACKGROUND", nil, 1)
        r.tint:SetAllPoints()
        r.tint:SetTexture(T.WHITE)
        r.tint:Hide()
        r.edge = r:CreateTexture(nil, "BORDER", nil, 1)
        r.edge:SetPoint("TOPLEFT")
        r.edge:SetPoint("BOTTOMLEFT")
        r.edge:SetWidth(3)
        r.edge:SetTexture(T.WHITE)
        r.edge:Hide()
        r:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
        r.cells, r.actions, r.checks = {}, {}, {}
        for i, c in ipairs(t.cols) do
            if c.actions then r.actions[i] = {}
            elseif c.check then
                local cb = Create("CheckButton", nil, r, "UICheckButtonTemplate")
                cb:SetSize(20, 20)
                cb:SetScript("OnClick", function(self)
                    if self.row and c.onCheck then ns.Try("table-check", c.onCheck, self.row, self:GetChecked() and true or false) end
                end)
                r.checks[i] = cb
            else
                local fs = r:CreateFontString(nil, "OVERLAY", c.font or "GameFontHighlightSmall")
                fs:SetJustifyH(c.align or "LEFT")
                fs:SetWordWrap(false)
                r.cells[i] = fs
                -- c.icon(row) -> texture, texcoords {l, r, t, b}, { desat =, color = {r, g, b, a} }
                -- draws a small icon in front of the cell text.
                if c.icon then
                    local tex = r:CreateTexture(nil, "ARTWORK")
                    local sz = c.iconSize or math.min(16, t.rowH - 2)
                    tex:SetSize(sz, sz)
                    tex:Hide()
                    r.icons = r.icons or {}
                    r.icons[i] = tex
                end
            end
        end
        r:SetScript("OnEnter", function(self)
            local itemID = t.opts.tooltipItem and self.data and t.opts.tooltipItem(self.data)
            if itemID and GameTooltip.SetItemByID then
                GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                GameTooltip:SetItemByID(itemID)
                GameTooltip:Show()
                return
            end
            if t.opts.tooltip and self.data then
                local title, lines = t.opts.tooltip(self.data)
                if title then
                    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                    GameTooltip:SetText(title, 1, 0.82, 0)
                    for _, l in ipairs(lines or {}) do
                        if type(l) == "table" then GameTooltip:AddDoubleLine(l[1], l[2], 1, 1, 1, 1, 1, 1)
                        else GameTooltip:AddLine(l, 1, 1, 1, true) end
                    end
                    GameTooltip:Show()
                end
            end
        end)
        r:SetScript("OnLeave", function() GameTooltip:Hide() end)
        r:SetScript("OnClick", function(self, btn)
            if not self.data or self.data.header then return end
            if t.opts.selectable then t.selected = self.data t:Render() end
            if btn == "RightButton" and t.opts.menu then
                local items = t.opts.menu(self.data)
                if items and #items > 0 then UI:Menu("cursor", items) end
                return
            end
            if t.opts.onClick then ns.Try("table-click", t.opts.onClick, self.data, btn) end
        end)
        r:SetScript("OnDoubleClick", function(self)
            if self.data and t.opts.onDoubleClick then ns.Try("table-dbl", t.opts.onDoubleClick, self.data) end
        end)
        return r
    end

    function t:Layout()
        local n = math.max(1, math.floor(self.body:GetHeight() / self.rowH))
        self.visible = n
        for i = 1, n do
            if not self.rows[i] then self.rows[i] = MakeRow() end
            local r = self.rows[i]
            r:ClearAllPoints()
            r:SetPoint("TOPLEFT", 0, -(i - 1) * self.rowH)
            r:SetPoint("TOPRIGHT", 0, -(i - 1) * self.rowH)
        end
        for i = n + 1, #self.rows do self.rows[i]:Hide() end
        self.empty:SetWidth(math.max(60, (self.body:GetWidth() or 0) - 40))
        self:UpdateHeaders()
        self:Render()
    end

    function t:SetData(rows) self.data = rows or {} self:Refresh() end
    function t:SetFilter(fn) self.filter = fn self.offset = 0 self:Refresh() end
    function t:SetEmptyText(text) self.empty:SetText(text or "") end

    function t:Refresh()
        local view = {}
        for _, row in ipairs(self.data) do
            if not self.filter or self.filter(row) then view[#view + 1] = row end
        end
        if self.sortKey then
            local col
            for _, c in ipairs(self.cols) do if c.key == self.sortKey then col = c end end
            if col then
                local get = col.sort or function(row) return row[col.key] end
                local desc = self.sortDesc
                table.sort(view, function(a, b)
                    local x, y = get(a), get(b)
                    if x == y then return tostring(a.id or a.name or "") < tostring(b.id or b.name or "") end
                    if x == nil then return false end
                    if y == nil then return true end
                    if type(x) ~= type(y) then x, y = tostring(x), tostring(y) end
                    if type(x) == "string" then x, y = x:lower(), y:lower() end
                    if desc then return x > y end
                    return x < y
                end)
            end
        end
        self.view = view
        -- Keep the selection if the selected record is still listed.
        if self.selected then
            local still
            for _, row in ipairs(view) do if row == self.selected or (row.id and row.id == self.selected.id) then still = row end end
            self.selected = still
        end
        self:UpdateHeaders()
        self:Render()
    end

    function t:Scroll(delta)
        local max = math.max(0, #self.view - (self.visible or 1))
        self.offset = U.Clamp(self.offset + delta, 0, max)
        self.bar:SetValue(self.offset)
        self:Render()
    end

    function t:Render()
        if not self.visible then self:Layout() return end
        local max = math.max(0, #self.view - self.visible)
        self.offset = U.Clamp(self.offset, 0, max)
        self.bar:SetRange(max)
        self.empty:SetShown(#self.view == 0)
        local ws = self:ColumnWidths()
        for i = 1, self.visible do
            local r = self.rows[i]
            local row = self.view[i + self.offset]
            r.data = row
            if row then
                local x = 0
                local firstText
                for ci, c in ipairs(self.cols) do
                    local w = ws[ci]
                    if c.check then
                        local cb = r.checks[ci]
                        local v
                        if not row.header then v = c.check(row) end
                        cb.row = row
                        cb:ClearAllPoints()
                        cb:SetPoint("CENTER", r, "LEFT", x + w / 2, 0)
                        if row.header or v == nil then cb:Hide()
                        else cb:SetChecked(v and true or false) cb:Show() end
                    elseif c.actions and row.header then
                        for _, btn in ipairs(r.actions[ci]) do btn:Hide() end
                    elseif c.actions then
                        local acts = c.actions(row) or {}
                        local pool = r.actions[ci]
                        local ax = x + w - 2
                        for ai = 1, math.max(#acts, #pool) do
                            local a, btn = acts[ai], pool[ai]
                            if a then
                                if not btn then
                                    btn = UI:Button(r, "", 60, self.rowH)
                                    pool[ai] = btn
                                end
                                btn:SetText(a[1])
                                local fs = btn.GetFontString and btn:GetFontString()
                                local tw = fs and fs:GetStringWidth() or 40
                                btn:SetWidth(math.max(56, (tw or 40) + 18))
                                btn:ClearAllPoints()
                                btn:SetPoint("RIGHT", r, "LEFT", ax, 0)
                                ax = ax - btn:GetWidth() - 2
                                local fn = a[2]
                                btn.onClick = function() fn(row) end
                                btn.actText, btn.rowData = a[1], row
                                btn:SetEnabled(a[3] ~= false)
                                btn:Show()
                            elseif btn then
                                btn:Hide()
                            end
                        end
                    else
                        local fs = r.cells[ci]
                        local text, color
                        if row.header then
                            text, color = (not firstText) and row.header or "", "gold"
                            firstText = true
                        elseif c.render then text, color = c.render(row) else text = row[c.key] end
                        local pad = 0
                        local tex = r.icons and r.icons[ci]
                        if tex then
                            local path, coords, look
                            if not row.header then
                                local ok, p1, p2, p3 = pcall(c.icon, row)
                                if ok then path, coords, look = p1, p2, p3 end
                            end
                            if path then
                                tex:SetTexture(path)
                                if coords then tex:SetTexCoord(coords[1], coords[2], coords[3], coords[4]) else tex:SetTexCoord(0, 1, 0, 1) end
                                tex:SetDesaturated(look and look.desat and true or false)
                                local col = look and look.color
                                if col then tex:SetVertexColor(col[1], col[2], col[3], col[4] or 1) else tex:SetVertexColor(1, 1, 1, 1) end
                                tex:ClearAllPoints()
                                tex:SetPoint("LEFT", r, "LEFT", x + 4, 0)
                                tex:Show()
                                pad = tex:GetWidth() + 4
                            else
                                tex:Hide()
                                -- keep the text in line with the rows that have an icon
                                if not row.header then pad = tex:GetWidth() + 4 end
                            end
                        end
                        fs:ClearAllPoints()
                        fs:SetPoint("LEFT", r, "LEFT", x + 4 + pad, 0)
                        fs:SetWidth(math.max(1, (row.header and 400 or w) - 8 - pad))
                        fs:SetText(text ~= nil and tostring(text) or "")
                        if type(color) == "table" then fs:SetTextColor(color[1], color[2], color[3])
                        else fs:SetTextColor(T:C(color or "text")) end
                    end
                    x = x + w
                end
                local even = (i + self.offset) % 2 == 0
                r.stripe:SetVertexColor(1, 1, 1, even and 0.04 or 0)
                r.sel:SetShown(self.opts.selectable and self.selected == row or false)
                if row.header then r.stripe:SetVertexColor(1, 0.82, 0, 0.08) end
                local tint = not row.header and self.opts.rowTint and self.opts.rowTint(row)
                if tint then
                    r.tint:SetVertexColor(tint[1], tint[2], tint[3], tint[4] or 0.18)
                    r.edge:SetVertexColor(tint[1], tint[2], tint[3], 1)
                end
                r.tint:SetShown(tint and true or false)
                r.edge:SetShown(tint and true or false)
                r:Show()
            else
                r:Hide()
            end
        end
    end

    t.body:SetScript("OnSizeChanged", function() t:Layout() end)
    t:SetScript("OnShow", function() t:Layout() end)
    return t
end

---------------------------------------------------------------------------
-- Toolbar: simple left/right flow layout.
---------------------------------------------------------------------------
function UI:Toolbar(parent, height)
    local bar = CreateFrame("Frame", nil, parent)
    bar:SetHeight(height or 26)
    bar.left, bar.right = {}, {}
    function bar:Add(w, gap)
        local prev = self.left[#self.left]
        w:ClearAllPoints()
        if prev then
            local pw = prev.layoutWidth and (prev.layoutWidth - prev:GetWidth()) or 0
            w:SetPoint("LEFT", prev, "RIGHT", (gap or 8) + pw, 0)
        else
            w:SetPoint("LEFT", self, "LEFT", 0, 0)
        end
        self.left[#self.left + 1] = w
        return w
    end
    function bar:AddRight(w, gap)
        local prev = self.right[#self.right]
        local own = w.layoutWidth and (w.layoutWidth - w:GetWidth()) or 0
        w:ClearAllPoints()
        if prev then w:SetPoint("RIGHT", prev, "LEFT", -((gap or 8) + own), 0)
        else w:SetPoint("RIGHT", self, "RIGHT", -own, 0) end
        self.right[#self.right + 1] = w
        return w
    end
    return bar
end

-- Label + widget pair for toolbars ("Profession: [dropdown]").
function UI:Label(parent, text)
    local fs = self:Text(parent, text, "small")
    return fs
end

-- Small group of push buttons acting as sub-tabs (selected one stays highlighted).
function UI:SubTabs(parent, tabs, onSelect)
    local f = CreateFrame("Frame", nil, parent)
    f:SetHeight(22)
    f.buttons = {}
    local prev
    local total = 0
    for _, tab in ipairs(tabs) do
        local w = tab.width or 110
        total = total + w + (prev and 2 or 0)
        local b = self:Button(f, tab.text, w, 22, function() f:Select(tab.key) end)
        if prev then b:SetPoint("LEFT", prev, "RIGHT", 2, 0) else b:SetPoint("LEFT", 0, 0) end
        b.key = tab.key
        f.buttons[#f.buttons + 1] = b
        prev = b
    end
    f:SetWidth(math.max(1, total))
    function f:Select(key)
        self.selected = key
        for _, b in ipairs(self.buttons) do
            if b.key == key then b:LockHighlight() else b:UnlockHighlight() end
            local fs = b.GetFontString and b:GetFontString()
            if fs then
                if b.key == key then fs:SetTextColor(1, 1, 1) else fs:SetTextColor(1, 0.82, 0) end
            end
        end
        if onSelect then ns.Try("subtabs", onSelect, key) end
    end
    return f
end

