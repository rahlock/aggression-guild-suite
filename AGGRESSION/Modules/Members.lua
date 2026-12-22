-- AGGRESSION :: Modules/Members.lua
-- Guild member directory in the style of the classic Guild window, with a simple member
-- profile. Uses the guild roster plus data AGGRESSION already has (professions,
-- attunements). The only new synced data is the main/alt link ("alts" store).
local _, ns = ...
local T, U, UI = ns.Theme, ns.U, ns.UI
local Sync, D = ns.Sync, ns.Data

local M = ns:NewModule("members", {
    title = "Members", icon = "Interface\\Icons\\INV_Misc_GroupNeedMore", order = 50, core = true,
})
ns.Members = M

-- One record per alt character: { id = alt name, main = main character name }.
-- A character can set its own main; officers can set it for anyone.
Sync:DefineStore("alts", { scope = "guild", idIsOwner = true, fields = { main = Sync.V.name },
    authority = function(sender, new, old)
    if ns.Perm:IsOfficer(sender) then return true end
    return new.id == sender
end })

M.CLASSES = { "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "SHAMAN", "MAGE", "WARLOCK", "DRUID" }

function M.ClassName(class)
    if not class then return "Unknown" end
    local loc = LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[class]
    if loc then return loc end
    return class:sub(1, 1) .. class:sub(2):lower()
end

-- Class icons from the character-creation sheet. Blizzard's CLASS_ICON_TCOORDS is used when the
-- client has it (VERIFIED on Forever for the texture and the table); the copy below is the
-- same Classic layout, for a client without the global.
M.CLASS_ICONS = "Interface\\Glues\\CharacterCreate\\UI-CharacterCreate-Classes"
local CLASS_COORDS = {
    WARRIOR = { 0, 0.25, 0, 0.25 }, MAGE = { 0.25, 0.49609375, 0, 0.25 }, ROGUE = { 0.49609375, 0.7421875, 0, 0.25 },
    DRUID = { 0.7421875, 0.98828125, 0, 0.25 }, HUNTER = { 0, 0.25, 0.25, 0.5 }, SHAMAN = { 0.25, 0.49609375, 0.25, 0.5 },
    PRIEST = { 0.49609375, 0.7421875, 0.25, 0.5 }, WARLOCK = { 0.7421875, 0.98828125, 0.25, 0.5 }, PALADIN = { 0, 0.25, 0.5, 0.75 },
}
function M.ClassIcon(class)
    if type(class) ~= "string" then return nil end
    local c = type(CLASS_ICON_TCOORDS) == "table" and CLASS_ICON_TCOORDS[class]
    if type(c) ~= "table" or #c < 4 then c = CLASS_COORDS[class] end
    if not c then return nil end
    return M.CLASS_ICONS, c
end

-- Online dot: the friends-list "online" icon (VERIFIED on Forever). Away and busy tint it
-- yellow or red, offline greys it out, so only the one tested texture is needed.
M.STATUS_ICON = "Interface\\FriendsFrame\\StatusIcon-Online"
local DOT_AWAY, DOT_BUSY, DOT_OFF = { 1, 0.82, 0, 1 }, { 1, 0.3, 0.3, 1 }, { 0.6, 0.6, 0.6, 0.6 }
function M.StatusDot(r)
    if not r.online then return M.STATUS_ICON, nil, { desat = true, color = DOT_OFF } end
    if r.status == 1 then return M.STATUS_ICON, nil, { desat = true, color = DOT_AWAY } end
    if r.status == 2 then return M.STATUS_ICON, nil, { desat = true, color = DOT_BUSY } end
    return M.STATUS_ICON
end

---------------------------------------------------------------------------
-- Main / alt links
---------------------------------------------------------------------------
function M:MainOf(name)
    local r = Sync:Get("alts", ns.FullName(name) or "")
    return r and r.main or nil
end

function M:AltsOf(main)
    main = ns.FullName(main)
    local out = {}
    for _, r in ipairs(Sync:All("alts", function(r) return r.main == main end)) do out[#out + 1] = r.id end
    table.sort(out)
    return out
end

function M:CanEdit(name) return ns.IsMe(name) or ns.Perm:IsOfficer() end

function M:SetMain(alt, main)
    alt = ns.FullName(alt)
    main = main and ns.FullName(main) or nil
    if not alt then return nil, "No character." end
    if main == alt then return nil, "A character cannot be its own alt." end
    if main and self:MainOf(main) then return nil, ns.Short(main) .. " is itself an alt. Pick their main instead." end
    if not main then return Sync:Delete("alts", alt) end
    return Sync:Put("alts", { id = alt, main = main })
end

ns.On(M, "STORE_CHANGED", function(_, store) if store == "alts" or store == "*" then M:Refresh() end end)

---------------------------------------------------------------------------
-- Roster rows
---------------------------------------------------------------------------
function M:Rows()
    local rows = {}
    for name, m in pairs(ns.Guild.members) do
        rows[#rows + 1] = {
            id = name, name = name, class = m.class, level = m.level or 0, rank = m.rank or "", rankIndex = m.rankIndex or 99,
            online = m.online, status = m.status, lastOnline = m.lastOnline, recent = m.recent, zone = m.zone, note = m.note, main = self:MainOf(name),
        }
    end
    return rows
end

local LEVELS = {
    { value = "", text = "All levels" }, { value = "60", text = "Level 60" }, { value = "50", text = "50 - 59" },
    { value = "40", text = "40 - 49" }, { value = "30", text = "30 - 39" }, { value = "1", text = "1 - 29" },
}
local function LevelOK(level, f)
    if f == "" then return true end
    if f == "60" then return level >= 60 end
    if f == "1" then return level < 30 end
    local lo = tonumber(f)
    return level >= lo and level < lo + 10
end

---------------------------------------------------------------------------
-- Profile
---------------------------------------------------------------------------
local function Section(f, y, title)
    local h = UI:Text(f, title, "normal")
    h:SetPoint("TOPLEFT", 26, y)
    local line = f:CreateTexture(nil, "ARTWORK")
    line:SetTexture(T.WHITE)
    line:SetVertexColor(1, 0.82, 0, 0.25)
    line:SetHeight(1)
    line:SetPoint("TOPLEFT", 26, y - 16)
    line:SetPoint("TOPRIGHT", -26, y - 16)
    return y - 22
end

local function Line(f, y, label, value)
    local l = UI:Text(f, label, "smallHighlight")
    l:SetTextColor(0.75, 0.75, 0.75)
    l:SetPoint("TOPLEFT", 30, y)
    local v = UI:Text(f, value or "", "smallHighlight")
    v:SetPoint("TOPLEFT", 140, y)
    v:SetPoint("RIGHT", -26, 0)
    return y - 15, v
end

function M:ProfessionLines(name)
    local out = {}
    local recs = Sync:All("prof", function(r) return r.ow == name end)
    table.sort(recs, function(a, b)
        local sa, sb = D.PROF_BY_KEY[a.prof] and D.PROF_BY_KEY[a.prof].secondary, D.PROF_BY_KEY[b.prof] and D.PROF_BY_KEY[b.prof].secondary
        if sa ~= sb then return not sa end
        return (a.skill or 0) > (b.skill or 0)
    end)
    for _, p in ipairs(recs) do
        local def = D.PROF_BY_KEY[p.prof]
        out[#out + 1] = { def and def.name or p.prof, (p.skill or "?") .. (p.max and (" / " .. p.max) or "") .. (#(p.recipes or {}) > 0 and ("   |cff808080" .. #p.recipes .. " recipes|r") or "") }
    end
    return out
end

function M:ProfileDialog(name)
    name = ns.FullName(name)
    if self.profile and self.profile:IsShown() then self.profile:Close() end
    local m = ns.Guild:Get(name) or {}
    local f = UI.Modal(ns.Short(name), 440, 470)
    self.profile = f
    f.member = name

    local title = UI:Text(f, ns.ColorName(name, m.class), "large")
    title:SetPoint("TOPLEFT", 26, -34)
    local sub = UI:Text(f, string.format("Level %s %s", m.level or "?", M.ClassName(m.class)), "smallHighlight")
    sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -4)

    local y = -78
    y = Section(f, y, "Guild")
    y = Line(f, y, "Rank", m.rank or "Unknown")
    local status = m.online and ("|cff20ff20Online|r" .. ((m.zone and m.zone ~= "") and (" - " .. m.zone) or ""))
        or ("|cff808080Offline|r" .. (m.lastOnline and m.lastOnline > 0 and ("  (last seen " .. U.FormatAgo(m.lastOnline) .. ")") or ""))
    y = Line(f, y, "Status", status)
    if m.note and m.note ~= "" then y = Line(f, y, "Note", m.note) end

    y = y - 8
    y = Section(f, y, "Main & Alts")
    local main = self:MainOf(name)
    local alts = self:AltsOf(main or name)
    if main then
        y = Line(f, y, "Main", ns.ColorName(main, ns.Guild:ClassOf(main)))
        local others = {}
        for _, a in ipairs(alts) do if a ~= name then others[#others + 1] = ns.ColorName(a, ns.Guild:ClassOf(a)) end end
        if #others > 0 then y = Line(f, y, "Other alts", table.concat(others, ", ")) end
    else
        local list = {}
        for _, a in ipairs(alts) do list[#list + 1] = ns.ColorName(a, ns.Guild:ClassOf(a)) end
        y = Line(f, y, "Alts", #list > 0 and table.concat(list, ", ") or "|cff808080None linked|r")
    end
    if self:CanEdit(name) then
        local set = UI:Button(f, main and "Change Main" or "This is an Alt of...", 150, 20, function() M:MainDialog(name) end)
        set:SetPoint("TOPLEFT", 28, y - 2)
        f.setMain = set
        if main then
            local clear = UI:Button(f, "Not an Alt", 100, 20, function()
                M:SetMain(name, nil)
                M:ProfileDialog(name)
            end)
            clear:SetPoint("LEFT", set, "RIGHT", 4, 0)
            f.clearMain = clear
        end
        y = y - 26
    end

    y = y - 8
    y = Section(f, y, "Professions")
    local profs = self:ProfessionLines(name)
    if #profs == 0 then y = Line(f, y, "|cff808080Unknown|r", "") end
    for _, p in ipairs(profs) do y = Line(f, y, p[1], p[2]) end

    y = y - 8
    y = Section(f, y, "Attunements")
    local A = ns.Attunements
    if A then
        local prog, toon = Sync:Get("prog", name), A:AttuneToon(name)
        for _, raid in ipairs(A.RAIDS) do
            if not raid.hidden then
                local s = A:RaidState(prog, toon, raid)
                local text
                if s.state == "done" then text = "|cff20ff20Attuned|r"
                elseif s.state == "unknown" then text = "|cff808080Unknown|r"
                elseif s.pct and s.pct > 0 then text = "|cffff8040Not Attuned (" .. s.pct .. "%)|r"
                else text = "|cffff2020Not Attuned|r" end
                y = Line(f, y, raid.name, text)
            end
        end
    end

    local close = UI:Button(f, CLOSE or "Close", 100, 22, function() f:Close() end)
    close:SetPoint("BOTTOMRIGHT", -24, 18)
    if not ns.IsMe(name) and m.online then
        local w = UI:Button(f, WHISPER or "Whisper", 90, 22, function() ns.Whisper(name) end)
        w:SetPoint("BOTTOMLEFT", 24, 18)
        local inv = UI:Button(f, "Invite", 80, 22, function() ns.Invite(name) end)
        inv:SetPoint("LEFT", w, "RIGHT", 4, 0)
    end
    -- Grow the dialog to fit.
    f:SetHeight(math.max(260, -y + 60))
    return f
end

-- Pick a main character from the guild (members who are not alts themselves).
function M:MainDialog(alt)
    if self.mainPicker and self.mainPicker:IsShown() then self.mainPicker:Close() end
    local f = UI.Modal("Set Main Character", 380, 420)
    self.mainPicker = f
    local ask = UI:Text(f, "Who is the main character of " .. ns.ColorName(alt) .. "?", "smallHighlight")
    ask:SetPoint("TOPLEFT", 26, -36)
    ask:SetPoint("TOPRIGHT", -26, -36)
    local err = UI:Text(f, "", "smallHighlight")
    err:SetTextColor(T:C("bad"))
    err:SetPoint("BOTTOMLEFT", 24, 44)
    err:SetPoint("BOTTOMRIGHT", -24, 44)
    local set
    local function pick(r)
        if not r then return end
        local ok, e = M:SetMain(alt, r.name)
        if not ok then err:SetText(e or "Could not save.") return end
        f:Close()
        M:ProfileDialog(alt)
    end
    local list = UI:Table(f, {
        { key = "name", title = "Member", flex = 1, icon = M.StatusDot, render = function(r) return ns.ColorName(r.name, r.class) end },
        { key = "level", title = "Level", width = 50, align = "CENTER" },
    }, {
        selectable = true, defaultSort = "name", emptyText = "No guild member matches this name.",
        onClick = function() err:SetText("") set:SetEnabled(true) end,
        onDoubleClick = pick,
    })
    list:SetPoint("TOPLEFT", 18, -84)
    list:SetPoint("BOTTOMRIGHT", -18, 62)
    local rows = {}
    for _, r in ipairs(self:Rows()) do if r.name ~= alt and not r.main then rows[#rows + 1] = r end end
    local search
    local function update()
        local q = search:GetValue()
        list:SetFilter(function(r) return q == "" or U.Match(r.name, q) end)
        set:SetEnabled(list.selected ~= nil)
    end
    search = UI:SearchBox(f, 220, update, "Search name")
    search:SetPoint("TOPLEFT", 30, -56)
    set = UI:Button(f, "Set Main", 110, 22, function() pick(list.selected) end)
    set:SetPoint("BOTTOMRIGHT", f, "BOTTOM", -4, 18)
    local cancel = UI:Button(f, CANCEL or "Cancel", 110, 22, function() f:Close() end)
    cancel:SetPoint("BOTTOMLEFT", f, "BOTTOM", 4, 18)
    f.list, f.search, f.set, f.err = list, search, set, err
    list:SetData(rows)
    update()
    search:SetFocus()
    return f
end

---------------------------------------------------------------------------
-- Page
---------------------------------------------------------------------------
function M:BuildPage(page)
    local bar = UI:Toolbar(page, 26)
    bar:SetPoint("TOPLEFT", 6, 0)
    bar:SetPoint("TOPRIGHT", 0, 0)
    page.search = bar:Add(UI:SearchBox(bar, 170, function() M:RefreshPage(page) end, "Search name"))
    local classes = { { value = "", text = "All classes" } }
    for _, c in ipairs(M.CLASSES) do classes[#classes + 1] = { value = c, text = M.ClassName(c) } end
    page.class = bar:Add(UI:Dropdown(bar, 110, classes, "", function() M:RefreshPage(page) end), 30)
    page.level = bar:Add(UI:Dropdown(bar, 100, LEVELS, "", function() M:RefreshPage(page) end), 40)
    page.status = bar:Add(UI:Dropdown(bar, 90, {
        { value = "", text = "Everyone" }, { value = "on", text = "Online" }, { value = "off", text = "Offline" },
    }, "", function() M:RefreshPage(page) end), 40)
    page.count = bar:AddRight(UI:Text(bar, "", "smallHighlight", nil, "RIGHT"))

    page.list = UI:Table(page, {
        { key = "name", title = "Member", flex = 1.4, render = function(r)
            return ns.ColorName(r.name, r.class) .. (r.main and " |cff808080(alt)|r" or "")
        end },
        { key = "class", title = "Class", width = 116, icon = function(r) return M.ClassIcon(r.class) end, render = function(r) return M.ClassName(r.class), r.class and ns.ClassRGB and { ns.ClassRGB(r.class) } or "text" end,
            sort = function(r) return M.ClassName(r.class) end },
        { key = "level", title = "Level", width = 50, align = "CENTER" },
        { key = "rank", title = "Rank", flex = 1, sort = function(r) return r.rankIndex end },
        { key = "online", title = "Status", width = 156, icon = M.StatusDot, render = function(r)
            if r.online then return (r.zone and r.zone ~= "" and r.zone or "Online"), "good" end
            if r.recent then return "Offline < 1 hour", "faint" end
            return r.lastOnline and r.lastOnline > 0 and ("Offline " .. U.FormatAgo(r.lastOnline)) or "Offline", "faint"
        end, sort = function(r) return r.online and 1e12 or (r.lastOnline or 0) end },
    }, {
        selectable = true, defaultSort = "online", defaultDesc = true,
        emptyText = "No guild members match these filters.",
        onDoubleClick = function(r) M:ProfileDialog(r.name) end,
        menu = function(r)
            local items = { { text = ns.Short(r.name), isTitle = true }, { text = "View profile", func = function() M:ProfileDialog(r.name) end } }
            if not ns.IsMe(r.name) and r.online then
                items[#items + 1] = { text = "Whisper", func = function() ns.Whisper(r.name) end }
                items[#items + 1] = { text = "Invite to group", func = function() ns.Invite(r.name) end }
            end
            if M:CanEdit(r.name) then items[#items + 1] = { text = "Set main character", func = function() M:MainDialog(r.name) end } end
            return items
        end,
    })
    page.list:SetPoint("TOPLEFT", 0, -32)
    page.list:SetPoint("BOTTOMRIGHT", 0, 22)
    page.hint = UI:Text(page, "Double-click a member to open their profile. Right-click for more options.", "disable")
    page.hint:SetPoint("BOTTOMLEFT", 2, 4)
end

function M:RefreshPage(page)
    local q, cls, lvl, st = page.search:GetValue(), page.class:GetValue(), page.level:GetValue(), page.status:GetValue()
    local rows = {}
    for _, r in ipairs(self:Rows()) do
        if (q == "" or U.Match(r.name, q)) and (cls == "" or r.class == cls) and LevelOK(r.level, lvl)
            and (st == "" or (st == "on") == (r.online and true or false)) then
            rows[#rows + 1] = r
        end
    end
    page.list:SetData(rows)
    local online = 0
    for _, r in ipairs(rows) do if r.online then online = online + 1 end end
    page.count:SetText(string.format("%d members, %d online", #rows, online))
end
