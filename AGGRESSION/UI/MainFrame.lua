-- AGGRESSION :: UI/MainFrame.lua
-- The AGGRESSION window, laid out like the classic Guild/Social frames: dialog border,
-- gold title plate, close button in the corner and tabs along the bottom edge.
-- Four tabs (Guild, Crafting, Raid, Officer), each with its pages as a row of sub-tabs under
-- the guild name.
local _, ns = ...
local T, U, UI = ns.Theme, ns.U, ns.UI

-- A page key is the key of the module that builds it. officer = true hides a whole tab, or one
-- page of a tab, from everyone who isn't an officer.
UI.GROUPS = {
    { key = "guild", text = "Guild", pages = {
        { key = "members", text = "Members" },
        { key = "attunements", text = "Progression" },
    } },
    { key = "crafting", text = "Crafting", pages = {
        { key = "professions", text = "Crafters" },
        { key = "craft", text = "Requests" },
    } },
    { key = "raid", text = "Raid", pages = {
        { key = "raidcheck", text = "Ready Check" },
        { key = "consumes", text = "Prep" },
        { key = "summons", text = "Summons" },
    } },
    { key = "officer", text = "Officer", officer = true, pages = {
        { key = "teams", text = "Raid Teams" },
    } },
}

-- The tab and the page entry for a page key; nil for a key that isn't a page.
function UI:FindPage(key)
    for _, group in ipairs(self.GROUPS) do
        for _, info in ipairs(group.pages) do
            if info.key == key then return group, info end
        end
    end
end

local WIDTH, HEIGHT = 840, 540
-- Drag-resize limits. Below 800 wide the Ready Check grid and the Raid Teams groups no longer fit.
local MIN_W, MIN_H, MAX_W, MAX_H = 800, 440, 1400, 900
UI.MAIN_SIZE = { WIDTH, HEIGHT, MIN_W, MIN_H, MAX_W, MAX_H }
UI.SCALES = { 0.7, 0.8, 0.9, 1, 1.1, 1.2, 1.3 }     -- choices in Options
local FRAME_NAME = ns.G .. "MainFrame"

local function SavePosition(f)
    local p, _, rp, x, y = f:GetPoint()
    ns.db.global.settings.frame.point = { p, rp, x, y }
end

-- Saved size, checked and kept within the limits ({ w, h } in settings.frame.size).
local function SavedSize()
    local sz = ns.db.global.settings.frame.size
    local w, h = type(sz) == "table" and tonumber(sz[1]), type(sz) == "table" and tonumber(sz[2])
    if not w or not h or w ~= w or h ~= h then return WIDTH, HEIGHT end   -- w ~= w: NaN
    return U.Clamp(math.floor(w + 0.5), MIN_W, MAX_W), U.Clamp(math.floor(h + 0.5), MIN_H, MAX_H)
end

local function SaveSize(f)
    local w, h = f:GetWidth(), f:GetHeight()
    if not w or not h then return end
    w, h = U.Clamp(math.floor(w + 0.5), MIN_W, MAX_W), U.Clamp(math.floor(h + 0.5), MIN_H, MAX_H)
    f:SetSize(w, h)
    ns.db.global.settings.frame.size = (w == WIDTH and h == HEIGHT) and nil or { w, h }
end

-- Limits for this screen and scale: never taller or wider than the screen (so the grip stays
-- reachable), and never narrower than the row of tabs along the bottom.
local function Bounds(f)
    local sc = f:GetScale() or 1
    local sw, sh = UIParent:GetWidth(), UIParent:GetHeight()
    local maxW, maxH = MAX_W, MAX_H
    if type(sw) == "number" and sw > 0 and sc > 0 then maxW = math.min(maxW, math.floor(sw / sc)) end
    if type(sh) == "number" and sh > 0 and sc > 0 then maxH = math.min(maxH, math.floor(sh / sc)) end
    local minW = MIN_W
    if f.tabs then
        local total, n = 12, 0
        for _, tab in ipairs(f.tabs) do
            if tab:IsShown() then
                n = n + 1
                total = total + (tab:GetWidth() or 0) + ((n > 1) and ((tab.LeftActive or tab.fallback) and 3 or -16) or 0)
            end
        end
        minW = math.max(minW, math.ceil(total + 24))
    end
    minW = math.min(minW, MAX_W)
    return minW, MIN_H, math.max(minW, maxW), math.max(MIN_H, maxH)
end

-- Keeps the window inside the limits (after a scale or screen change, or the tab row grew).
function UI:FitMainSize()
    local f = self.main
    if not f then return end
    local minW, minH, maxW, maxH = Bounds(f)
    if f.SetResizeBounds then f:SetResizeBounds(minW, minH, maxW, maxH) end
    local w, h = f:GetWidth() or WIDTH, f:GetHeight() or HEIGHT
    local nw, nh = U.Clamp(w, minW, maxW), U.Clamp(h, minH, maxH)
    if nw ~= w or nh ~= h then f:SetSize(nw, nh) end
end

-- Size grip in the bottom-right corner (SetResizable / SetResizeBounds / StartSizing: VERIFIED).
local function AddSizeGrip(f)
    if not (f.SetResizable and f.StartSizing) then return end
    f:SetResizable(true)
    if f.SetResizeBounds then f:SetResizeBounds(MIN_W, MIN_H, MAX_W, MAX_H) end
    local grip = CreateFrame("Button", nil, f)
    grip:SetSize(14, 14)
    grip:SetPoint("BOTTOMRIGHT", -4, 4)
    grip:SetFrameLevel(f:GetFrameLevel() + 20)
    grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
    grip:SetScript("OnMouseDown", function(_, btn)
        if btn ~= "LeftButton" then return end
        UI:FitMainSize()
        f.sizing = true
        f:StartSizing("BOTTOMRIGHT")
    end)
    local function stop()
        if not f.sizing then return end
        f.sizing = nil
        f:StopMovingOrSizing()
        SaveSize(f)
        SavePosition(f)
    end
    grip:SetScript("OnMouseUp", stop)
    f:HookScript("OnHide", stop)
    UI:Tooltip(grip, "Resize", { "Drag to make the window bigger or smaller.", "Options > Reset position puts it back to the normal size." })
    f.sizeGrip = grip
end

local function MakeTab(f, i, info)
    local name = FRAME_NAME .. "Tab" .. i
    local ok, tab = pcall(CreateFrame, "Button", name, f, "PanelTabButtonTemplate")
    if not ok or not tab then
        ok, tab = pcall(CreateFrame, "Button", name, f, "CharacterFrameTabButtonTemplate")
    end
    if not ok or not tab then
        tab = UI:Button(f, info.text, 120, 24)
        tab.fallback = true
    end
    tab:SetID(i)
    tab:SetText(info.text)
    tab.key = info.key
    if PanelTemplates_TabResize and not tab.fallback then pcall(PanelTemplates_TabResize, tab, 0) end
    tab:SetScript("OnClick", function(self)
        PlaySound(SOUNDKIT and SOUNDKIT.IG_CHARACTER_INFO_TAB or 841)
        UI:ShowGroup(self.key)
    end)
    return tab
end

-- One row of sub-tabs per tab, in the header where the page title used to be.
local function MakePageTabs(f, group)
    local tabs = {}
    for _, info in ipairs(group.pages) do tabs[#tabs + 1] = { key = info.key, text = info.text, width = 110 } end
    local row = UI:SubTabs(f, tabs, function(key)
        if key == UI.current then return end     -- ShowPage marking the open page
        PlaySound(SOUNDKIT and SOUNDKIT.IG_CHARACTER_INFO_TAB or 841)
        UI:ShowPage(key)
    end)
    row:SetPoint("TOPLEFT", 74, -44)
    row:Hide()
    return row
end

function UI:CreateMainFrame()
    if self.main then return self.main end
    local s = ns.db.global.settings
    local f = UI.DialogFrame(UIParent, ns.TEST and "AGGRESSION |cffff5050TEST|r" or "AGGRESSION", WIDTH, HEIGHT, FRAME_NAME)
    f:SetFrameStrata("HIGH")
    f:SetToplevel(true)
    f:SetScale(U.Clamp(s.scale or 1, UI.SCALES[1], UI.SCALES[#UI.SCALES]))
    f:SetSize(SavedSize())
    f:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() SavePosition(self) end)
    if s.frame.point then
        local p = s.frame.point
        f:SetPoint(p[1], UIParent, p[2], p[3], p[4])
    else
        f:SetPoint("CENTER", 0, 40)
    end
    f:Hide()
    UI:EscapeCloses(FRAME_NAME)
    self.main = f

    -- Guild name and online count, top-left; network status top-right.
    -- Guild logo in a round portrait at the top-left corner, like the classic panels.
    f.portrait = f:CreateTexture(nil, "OVERLAY")
    f.portrait:SetTexture(UI.MEDIA .. "Portrait")
    f.portrait:SetSize(76, 76)
    f.portrait:SetPoint("TOPLEFT", -10, 12)

    f.guildText = UI:Text(f, "", "normal")
    f.guildText:SetPoint("TOPLEFT", 74, -24)
    f.statusText = UI:Text(f, "", "smallHighlight", nil, "RIGHT")
    f.statusText:SetPoint("TOPRIGHT", -40, -26)
    local hit = CreateFrame("Frame", nil, f)
    hit:SetPoint("TOPLEFT", f.statusText, "TOPLEFT", -4, 4)
    hit:SetPoint("BOTTOMRIGHT", f.statusText, "BOTTOMRIGHT", 4, -4)
    hit:EnableMouse(true)
    UI:Tooltip(hit, function()
        local peers = ns.Comm:OnlinePeers()
        local lines = {}
        for i = 1, math.min(#peers, 25) do
            local p = ns.Comm.peers[peers[i]]
            lines[#lines + 1] = { ns.ColorName(peers[i]), p and p.ver or "?" }
        end
        if #peers == 0 then lines[1] = "No other guild members with AGGRESSION are online right now. Data from others syncs when they log in." end
        if ns.Comm.lockdown then lines[#lines + 1] = "|cffffd100Messaging paused during the encounter.|r" end
        return "Guild members using AGGRESSION", lines
    end)

    local options = UI:IconButton(f, 20, UI.MEDIA .. "Gear", function() UI:OptionsDialog() end)
    options.icon:SetTexCoord(0, 1, 0, 1)     -- our own picture has no border to cut off
    options:SetPoint("TOPRIGHT", -20, -44)
    UI:Tooltip(options, "Options", { "Notices, sounds, window size, minimap button and Sync now." })
    f.optionsButton = options

    f.content = CreateFrame("Frame", nil, f)
    f.content:SetPoint("TOPLEFT", 20, -70)
    f.content:SetPoint("BOTTOMRIGHT", -20, 18)

    f.tabs, f.pageTabs = {}, {}
    for i, group in ipairs(self.GROUPS) do
        f.tabs[i] = MakeTab(f, i, group)
        f.pageTabs[group.key] = MakePageTabs(f, group)
    end
    self:UpdateTabCounts()
    self:LayoutTabs()
    f.numTabs = #f.tabs
    if PanelTemplates_SetNumTabs then pcall(PanelTemplates_SetNumTabs, f, #f.tabs) end

    f:SetScript("OnShow", function()
        UI.SyncEscape()
        PlaySound(SOUNDKIT and SOUNDKIT.IG_CHARACTER_INFO_OPEN or 839)
        UI:FitMainSize()
        UI:UpdateHeader()
        UI:UpdateTabCounts()
        UI:ShowPage(UI.current or ns.char.lastTab or "members")
    end)
    f:SetScript("OnHide", function()
        PlaySound(SOUNDKIT and SOUNDKIT.IG_CHARACTER_INFO_CLOSE or 840)
        UI:CloseMenu()
    end)
    AddSizeGrip(f)   -- after OnHide is set: it hooks OnHide
    ns.On(ns, "ROSTER_UPDATED", function()
        UI:LayoutTabs()
        if f:IsShown() then UI:UpdateHeader() end
    end)
    ns.On(ns, "PEERS_CHANGED", function() if f:IsShown() then UI:UpdateHeader() end end)
    return f
end

function UI:UpdateHeader()
    local f = self.main
    if not f then return end
    local g = ns.Guild
    if IsInGuild() then
        f.guildText:SetText(string.format("%s  |cffffffff%d / %d online|r", g:Name(), g.numOnline or 0, g.numTotal or 0))
    else
        f.guildText:SetText("Not in a guild")
    end
    local peers = #ns.Comm:OnlinePeers()
    f.statusText:SetText(string.format("%d online with %s%s", peers, ns.TEST and "the test version" or "the AGGRESSION addon", ns.Comm.lockdown and " |cffffd100(paused)|r" or ""))
end

-- Whether a page may be used: officer-only pages (Raid Teams) are hidden from everyone else.
function UI:TabAllowed(key)
    local group, info = self:FindPage(key)
    if not group then return false end
    if group.officer or info.officer then return ns.Perm:IsOfficer() end
    return true
end

-- The page a tab opens: the one used last on that tab, else the first one allowed. nil when the
-- whole tab is off limits.
function UI:GroupPage(group)
    local last = ns.char.lastPages and ns.char.lastPages[group.key]
    if last and self:FindPage(last) == group and self:TabAllowed(last) then return last end
    for _, info in ipairs(group.pages) do
        if self:TabAllowed(info.key) then return info.key end
    end
end

-- Labels with live counts, e.g. "Requests (2)", and their sum on the tab: "Crafting (2)".
-- A module says how many things are waiting with M:TabCount().
function UI:UpdateTabCounts()
    local f = self.main
    if not f then return end
    local function label(text, n) return n > 0 and (text .. " (" .. n .. ")") or text end
    for i, tab in ipairs(f.tabs) do
        local group = self.GROUPS[i]
        local sum = 0
        for j, info in ipairs(group.pages) do
            local m = ns.modules[info.key]
            local n = 0
            if m and m.TabCount and self:TabAllowed(info.key) then
                local ok, count = ns.Try("tabcount:" .. info.key, m.TabCount, m)
                n = ok and count or 0
            end
            sum = sum + n
            f.pageTabs[group.key].buttons[j]:SetText(label(info.text, n))
        end
        local text = label(group.text, sum)
        if tab:GetText() ~= text then
            tab:SetText(text)
            if PanelTemplates_TabResize and not tab.fallback then pcall(PanelTemplates_TabResize, tab, 0) end
        end
    end
    self:FitMainSize()
end

-- Places the visible tabs side by side (hidden ones leave no gap).
function UI:LayoutTabs()
    local f = self.main
    if not f then return end
    local prev
    for i, tab in ipairs(f.tabs) do
        local show = self:GroupPage(self.GROUPS[i]) ~= nil
        tab:SetShown(show)
        if show then
            tab:ClearAllPoints()
            if not prev then tab:SetPoint("TOPLEFT", f, "BOTTOMLEFT", 12, 8)
            else
                -- Newer tab art has no transparent padding; the classic art overlaps.
                local gap = (prev.LeftActive or prev.fallback) and 3 or -16
                tab:SetPoint("LEFT", prev, "RIGHT", gap, 0)
            end
            prev = tab
        end
    end
    self:FitMainSize()
    -- Rank changed while an officer-only page was open: go back to Members.
    if f:IsShown() and self.current and not self:TabAllowed(self.current) then self:ShowPage("members") end
end

-- Marks a page's tab and sub-tab as the open ones.
function UI:SelectTab(key)
    local f = self.main
    local group = self:FindPage(key)
    for i, tab in ipairs(f.tabs) do
        local open = self.GROUPS[i] == group
        if open then
            f.selectedTab = i
            if PanelTemplates_SetTab and not tab.fallback then pcall(PanelTemplates_SetTab, f, i)
            elseif tab.fallback then tab:LockHighlight() end
        elseif tab.fallback then tab:UnlockHighlight() end
        local row = f.pageTabs[tab.key]
        row:SetShown(open)
        if open then row:Select(key) end
    end
end

-- Opens a tab on the page used last there.
function UI:ShowGroup(key)
    for _, group in ipairs(self.GROUPS) do
        if group.key == key then return self:ShowPage(self:GroupPage(group)) end
    end
end

function UI:ShowPage(key)
    local f = self:CreateMainFrame()
    local m = ns.modules[key]
    if not m or not m.BuildPage or not self:TabAllowed(key) then
        key = "members"      -- a stand-in, not the player's choice: don't remember it
        m = ns.modules.members
    else
        ns.char.lastTab = key
        ns.char.lastPages = ns.char.lastPages or {}
        ns.char.lastPages[self:FindPage(key).key] = key
    end
    self.current = key
    if not f:IsShown() then f:Show() return end
    UI:CloseMenu()
    for _, mod in ipairs(ns.moduleList) do
        if mod.page and mod.key ~= key then mod.page:Hide() end
    end
    if not m.page then
        local page = CreateFrame("Frame", nil, f.content)
        page:SetAllPoints()
        m.page = page
        local ok = ns.Try("build:" .. key, m.BuildPage, m, page)
        if not ok then
            local err = UI:Wrap(page, "This page could not be built. Type /reload and try again; if it keeps happening, turn on debug messages in Options.", "highlight")
            err:SetTextColor(T:C("bad"))
            err:SetPoint("TOPLEFT", 0, -10)
            err:SetWidth(600)
        end
    end
    m.page:Show()
    self:SelectTab(key)
    if m.RefreshPage then ns.Try("refresh:" .. key, m.RefreshPage, m, m.page) end
end

function UI:Toggle(key)
    local f = self:CreateMainFrame()
    if f:IsShown() and (not key or key == self.current) then f:Hide() return end
    if key then self.current = key end
    if f:IsShown() then self:ShowPage(key) else f:Show() end
end

function UI:Open(key)
    local f = self:CreateMainFrame()
    if key then self.current = key end
    if f:IsShown() then self:ShowPage(self.current) else f:Show() end
end

-- Re-render the visible page (called after store changes).
function UI:RefreshCurrent()
    if not self.main or not self.main:IsShown() then return end
    self:UpdateTabCounts()       -- also drops requests that have expired since
    local m = ns.modules[self.current]
    if m and m.page and m.page:IsShown() and m.RefreshPage then ns.Try("refresh:" .. m.key, m.RefreshPage, m, m.page) end
end
ns.On(ns, "STORE_CHANGED", function(_, store)
    if store == "config" or store == "*" then UI:LayoutTabs() end
    ns.Debounce("ui-refresh", 0.3, function() UI:RefreshCurrent() end)
end)
ns.On(ns, "ROSTER_UPDATED", function() ns.Debounce("ui-refresh", 0.3, function() UI:RefreshCurrent() end) end)

---------------------------------------------------------------------------
-- Options (small dialog instead of a whole settings page)
---------------------------------------------------------------------------
function UI:OptionsDialog()
    local shown = self.optionsDialog
    if shown and shown:IsShown() then shown:Raise() return shown end
    local s = ns.db.global.settings
    local f = UI.Modal(ns.title .. " Options", 400, 424)
    local y = -34
    local function check(label, value, fn)
        local c = UI:Check(f, label, value, fn)
        c:SetPoint("TOPLEFT", 22, y)
        y = y - 26
        return c
    end
    check("Show minimap button", not s.minimap.hide, function(_, v) UI:SetMinimapShown(v) end)
    check("Show pop-up notices", s.notifyToasts ~= false, function(_, v) s.notifyToasts = v end)
    check("Play notification sounds", s.notifySounds ~= false, function(_, v) s.notifySounds = v end)
    check("Pop up the Ready Check window in dungeons and raids", s.raidCheckAuto ~= false, function(_, v) s.raidCheckAuto = v end)
    check("Show the AGGRESSION logo on countdowns", s.countdownLogo ~= false, function(_, v) s.countdownLogo = v end)
    check("Show \"Crafted by\" on item tooltips", s.itemTooltip ~= false, function(_, v) s.itemTooltip = v end)
    check("Share my raid lockouts with the guild", not ns.Attunements or ns.Attunements:SharesLocks(), function(_, v)
        if ns.Attunements then ns.Attunements:SetShareLocks(v) end
    end)
    check("Show login message", s.welcome ~= false, function(_, v) s.welcome = v end)
    check("Debug messages in chat", s.debug, function(_, v) s.debug = v end)
    y = y - 6
    local lbl = UI:Text(f, "Window scale", "small")
    lbl:SetPoint("TOPLEFT", 26, y - 4)
    local scales = {}
    for _, v in ipairs(UI.SCALES) do scales[#scales + 1] = { value = v, text = math.floor(v * 100 + 0.5) .. "%" } end
    local dd = UI:Dropdown(f, 90, scales, s.scale or 1, function(_, v)
        s.scale = v
        if UI.main then UI.main:SetScale(v) UI:FitMainSize() end
    end)
    dd:SetPoint("LEFT", lbl, "RIGHT", 24, 0)
    y = y - 40
    local sync = UI:Button(f, "Sync now", 120, 22, function()
        ns.Sync:Hello(true)
        if ns.Attunements then ns.Attunements:AttuneSurvey(true) end
        ns.Print("Asked online guild members for the latest data. A short report follows in 15 seconds.")
        ns.After(15, function() ns.Try("sync-report", ns.Sync.Report, ns.Sync) end)
    end)
    sync:SetPoint("TOPLEFT", 24, y)
    UI:Tooltip(sync, "Sync now", { "Requests summons, professions, raid teams and attunements from guild members who are online with AGGRESSION, and asks guild members who use the Attune addon for their attunements." })
    local reset = UI:Button(f, "Reset position", 120, 22, function()
        s.frame.point, s.frame.size = nil, nil
        if UI.main then UI.main:ClearAllPoints() UI.main:SetSize(WIDTH, HEIGHT) UI.main:SetPoint("CENTER", 0, 40) end
    end)
    reset:SetPoint("LEFT", sync, "RIGHT", 8, 0)
    y = y - 40
    local close = UI:Button(f, CLOSE or "Close", 110, 22, function() f:Close() end)
    close:SetPoint("BOTTOM", 0, 18)
    local logo = f:CreateTexture(nil, "ARTWORK")
    logo:SetTexture(UI.MEDIA .. "Logo")
    logo:SetSize(56, 56)
    logo:SetPoint("TOPRIGHT", -26, -40)
    local ver = UI:Text(f, "Version " .. ns.version, "disable")
    ver:SetPoint("BOTTOMLEFT", 24, 22)
    UI.optionsDialog = f
    return f
end
