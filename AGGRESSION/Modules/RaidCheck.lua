-- AGGRESSION :: Modules/RaidCheck.lua
-- Raid Check: one window that shows, for everyone in the group, whether they are ready,
-- which raid buffs they have, whether they have a flask and food buff on, and (for members
-- with AGGRESSION) how many of their spec's consumables they carry and their durability.
--
-- Where the data comes from (nothing is ever guessed):
--   * Ready status: the game's ready check (READY_CHECK / READY_CHECK_CONFIRM).
--   * Buffs, flask, food, elixirs: buffs on each player, which the game shows for the whole
--     group. Raid buffs are matched by their English names; consumable buffs by the spell
--     each consumable item casts (from the Consumables lists), plus "Well Fed".
--   * Bags and durability: each AGGRESSION member publishes their own counts for the spec
--     they picked on the Consumables tab ("rcheck" store). WoW Forever blocks addon
--     messages inside instances, so these are sent outside and shown with their age.
-- Opens by itself when a ready check starts (Options can turn that off), or from the
-- Raid Check button on the Consumables tab.
local _, ns = ...
local T, U, UI = ns.Theme, ns.U, ns.UI
local Sync, D, P = ns.Sync, ns.Data, ns.Player

local M = ns:NewModule("raidcheck", { title = "Raid Check", order = 70, core = true })
ns.RaidCheck = M

-- My own numbers, one record per character: { id = me, spec = "CLASS:SPEC", have = {itemKey = n},
-- mand = n, mandT = n, dur = pct, durLow = pct, t = time }
Sync:DefineStore("rcheck", { scope = "guild", maxAge = 14 * 86400,
    authority = function(sender, new) return new.id == sender end })

---------------------------------------------------------------------------
-- Raid buffs. Shown only when someone in the group can cast them.
---------------------------------------------------------------------------
M.BUFFS = {
    { key = "fort", name = "Fortitude", class = "PRIEST", icon = "Spell_Holy_WordFortitude",
      names = { "Power Word: Fortitude", "Prayer of Fortitude" } },
    { key = "int", name = "Arcane Intellect", class = "MAGE", icon = "Spell_Holy_MagicalSentry",
      names = { "Arcane Intellect", "Arcane Brilliance" } },
    { key = "motw", name = "Mark of the Wild", class = "DRUID", icon = "Spell_Nature_Regeneration",
      names = { "Mark of the Wild", "Gift of the Wild" } },
    { key = "kings", name = "Blessing of Kings", class = "PALADIN", icon = "Spell_Magic_MageArmor",
      names = { "Blessing of Kings", "Greater Blessing of Kings" } },
    { key = "might", name = "Blessing of Might", class = "PALADIN", icon = "Spell_Holy_FistOfJustice", physical = true,
      names = { "Blessing of Might", "Greater Blessing of Might" } },
    { key = "wisdom", name = "Blessing of Wisdom", class = "PALADIN", icon = "Spell_Holy_SealOfWisdom", mana = true,
      names = { "Blessing of Wisdom", "Greater Blessing of Wisdom" } },
}
-- Who uses Might / Wisdom (by class).
local PHYSICAL = { WARRIOR = true, ROGUE = true, HUNTER = true, PALADIN = false, SHAMAN = false, DRUID = false }
local MANA = { PRIEST = true, MAGE = true, WARLOCK = true, PALADIN = true, SHAMAN = true, DRUID = true, HUNTER = true }

local READY_TEX = {
    ready = "Interface\\RaidFrame\\ReadyCheck-Ready",
    notready = "Interface\\RaidFrame\\ReadyCheck-NotReady",
    waiting = "Interface\\RaidFrame\\ReadyCheck-Waiting",
}
local function Tex(path, size) return "|T" .. path .. ":" .. (size or 14) .. ":" .. (size or 14) .. "|t" end
-- Icon tinted red-grey when missing.
local function BuffIcon(icon, has)
    local path = icon:find("\\") and icon or ("Interface\\Icons\\" .. icon)
    if has then return "|T" .. path .. ":15:15:0:0:64:64:5:59:5:59|t" end
    return "|T" .. path .. ":15:15:0:0:64:64:5:59:5:59:170:60:60|t"
end

---------------------------------------------------------------------------
-- Consumable buff names: the spell each consumable item casts.
---------------------------------------------------------------------------
local consumeNames   -- { flask = {name=true}, elixir = {...}, food = {...} }
local pendingItems = 0
function M:ConsumeBuffNames()
    if consumeNames and pendingItems == 0 then return consumeNames end
    consumeNames = { flask = {}, elixir = {}, food = { ["Well Fed"] = true } }
    pendingItems = 0
    local seen = {}
    for _, list in pairs(ns.ConsumesDefaults or {}) do
        for _, it in ipairs(list) do
            local set = consumeNames[it.c]
            if set and it.i and not seen[it.i] then
                seen[it.i] = true
                local name = GetItemSpell and GetItemSpell(it.i)
                if type(name) == "string" and not ns.IsSecret(name) then
                    set[name] = true
                else
                    pendingItems = pendingItems + 1
                    if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, it.i) end
                end
            end
        end
    end
    -- Flasks not on any spec list (Flask of the Titans 13510, Chromatic Resistance 13513).
    for _, id in ipairs({ 13510, 13511, 13512, 13513 }) do
        local name = GetItemSpell and GetItemSpell(id)
        if type(name) == "string" and not ns.IsSecret(name) then consumeNames.flask[name] = true
        elseif not seen[id] then
            pendingItems = pendingItems + 1
            if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
        end
    end
    for _, id in ipairs(D.FOOD_BUFF_SPELLS or {}) do
        local n = P.SpellName(id)
        if n then consumeNames.food[n] = true end
    end
    return consumeNames
end

---------------------------------------------------------------------------
-- Ready check state
---------------------------------------------------------------------------
M.ready = {}        -- name -> "ready" | "notready" | "waiting"
M.checkEnds = nil   -- time the current ready check ends
M.initiator = nil

function M:Settings()
    local s = ns.db.global.settings
    if s.raidCheckAuto == nil then s.raidCheckAuto = true end
    return s
end

---------------------------------------------------------------------------
-- My own record (bags + durability), published to the guild.
---------------------------------------------------------------------------
function M.Durability()
    local cur, max, low = 0, 0, nil
    for slot = 1, 18 do
        local c, m = GetInventoryItemDurability(slot)
        c, m = ns.Clean(c), ns.Clean(m)
        if c and m and m > 0 then
            cur, max = cur + c, max + m
            local pct = math.floor(c / m * 100 + 0.5)
            if not low or pct < low then low = pct end
        end
    end
    if max == 0 then return nil, nil end
    return math.floor(cur / max * 100 + 0.5), low
end

function M:MySpecKey()
    local sel = ns.char.consumeSel
    local class = ns.Player.class
    if sel and sel.class == class and sel.role then return ns.Consumes.ListKey(class, sel.role), true end
    local roles = ns.Consumes.ROLES[class]
    if roles and roles[1] then return ns.Consumes.ListKey(class, roles[1]), false end
end

function M:BuildMine()
    local C = ns.Consumes
    local key, picked = self:MySpecKey()
    local rec = { id = ns.Me(), spec = key, picked = picked or nil, have = {}, mand = 0, mandT = 0 }
    if key then
        for _, it in ipairs(C:List(key)) do
            local n = C.HaveTotal(it)
            local k = C.ItemKey(it)
            if n and n > 0 then rec.have[k] = n end
            if it.m then
                rec.mandT = rec.mandT + 1
                if n and n > 0 then rec.mand = rec.mand + 1 end
            end
        end
    end
    rec.dur, rec.durLow = M.Durability()
    return rec
end

local function SameRecord(a, b)
    if not a or not b then return false end
    if a.spec ~= b.spec or a.mand ~= b.mand or a.mandT ~= b.mandT then return false end
    -- durability in 5% steps so walking around doesn't resend
    if math.floor((a.dur or -5) / 5) ~= math.floor((b.dur or -5) / 5) then return false end
    for k, v in pairs(a.have or {}) do if (b.have or {})[k] ~= v then return false end end
    for k, v in pairs(b.have or {}) do if (a.have or {})[k] ~= v then return false end end
    return true
end

function M:Publish()
    if not ns.Me() or not ns.Consumes then return end
    local rec = self:BuildMine()
    local old = Sync:Get("rcheck", rec.id)
    if SameRecord(rec, old) then return end
    rec.t = U.Now()
    Sync:Put("rcheck", rec)
end

function M:RecordFor(name)
    local r = Sync:Get("rcheck", name)
    if r and not r.del then return r end
end

---------------------------------------------------------------------------
-- Rows
---------------------------------------------------------------------------
function M:Members()
    local list = {}
    local group = ns.Guild.group or {}
    if next(group) then
        for name, g in pairs(group) do list[#list + 1] = { name = name, unit = g.unit, class = g.class, subgroup = g.subgroup or 1 } end
    else
        list[1] = { name = ns.Me(), unit = "player", class = ns.Player.class, subgroup = 1 }
    end
    table.sort(list, function(a, b)
        if a.subgroup ~= b.subgroup then return a.subgroup < b.subgroup end
        return a.name < b.name
    end)
    return list
end

function M:Composition(members)
    local n = {}
    for _, m in ipairs(members) do if m.class then n[m.class] = (n[m.class] or 0) + 1 end end
    return n
end

-- Which buffs apply to this player given the group's classes.
function M:BuffsFor(class, comp)
    local out = {}
    for _, b in ipairs(self.BUFFS) do
        if (comp[b.class] or 0) > 0 then
            local applies = true
            if b.physical then applies = PHYSICAL[class] == true end
            if b.mana then applies = MANA[class] == true end
            if applies then out[#out + 1] = b end
        end
    end
    return out
end

function M:RowFor(m, comp)
    local ids, names, readable = P:Auras(m.unit)
    local row = { id = m.name, name = m.name, class = m.class, unit = m.unit, readable = readable }
    row.online = m.unit == "player" or ns.Clean(UnitIsConnected(m.unit), true)
    row.ready = self.ready[m.name]
    -- raid buffs
    row.buffs, row.missing = {}, {}
    for _, b in ipairs(self:BuffsFor(m.class, comp)) do
        local has = false
        for _, n in ipairs(b.names) do if names[n] then has = true break end end
        row.buffs[#row.buffs + 1] = { def = b, has = has }
        if not has then row.missing[#row.missing + 1] = b end
    end
    -- consumable buffs
    local cn = self:ConsumeBuffNames()
    row.flask, row.food, row.elixirs = false, false, 0
    for n in pairs(names) do
        if cn.flask[n] then row.flask = true end
        if cn.food[n] then row.food = true end
        if cn.elixir[n] then row.elixirs = row.elixirs + 1 end
    end
    for id in pairs(ids) do
        if U.Contains(D.FOOD_BUFF_SPELLS or {}, id) then row.food = true end
    end
    -- bags / durability from their AGGRESSION
    local rec = self:RecordFor(m.name)
    if ns.IsMe(m.name) then rec = self:BuildMine() rec.t = U.Now() end
    row.rec = rec
    return row
end

function M:Rows()
    local members = self:Members()
    local comp = self:Composition(members)
    local rows = {}
    for _, m in ipairs(members) do rows[#rows + 1] = self:RowFor(m, comp) end
    return rows, comp
end

function M:Summary(rows)
    local s = { n = #rows, ready = 0, buffs = 0, flask = 0, food = 0, cons = 0, consN = 0 }
    for _, r in ipairs(rows) do
        if r.ready == "ready" then s.ready = s.ready + 1 end
        if #r.missing == 0 then s.buffs = s.buffs + 1 end
        if r.flask then s.flask = s.flask + 1 end
        if r.food then s.food = s.food + 1 end
        if r.rec and (r.rec.mandT or 0) > 0 then
            s.consN = s.consN + 1
            if r.rec.mand >= r.rec.mandT then s.cons = s.cons + 1 end
        end
    end
    return s
end

---------------------------------------------------------------------------
-- "Report missing": a short summary put in the chat box for the raid leader to send.
---------------------------------------------------------------------------
function M:MissingText(rows)
    local groups = {}
    local order = {}
    local function add(label, name)
        if not groups[label] then groups[label] = {} order[#order + 1] = label end
        table.insert(groups[label], ns.Short(name))
    end
    for _, r in ipairs(rows) do
        if r.online and r.readable then
            if r.ready == "notready" then add("Not ready", r.name) end
            for _, b in ipairs(r.missing) do add(b.name, r.name) end
            if not r.flask then add("Flask", r.name) end
            if not r.food then add("Food", r.name) end
        end
    end
    if #order == 0 then return nil end
    local parts = {}
    for _, label in ipairs(order) do parts[#parts + 1] = label .. ": " .. table.concat(groups[label], ", ") end
    local text = "Missing - " .. table.concat(parts, " | ")
    if #text > 240 then text = text:sub(1, 236) .. "..." end
    return text
end

function M:ReportMissing()
    local rows = self:Rows()
    local text = self:MissingText(rows)
    if not text then ns.Print("Nobody is missing anything.") return end
    local prefix = IsInRaid() and "/ra " or (IsInGroup() and "/p " or "/s ")
    if type(_G.ChatFrame_OpenChat) == "function" then
        _G.ChatFrame_OpenChat(prefix .. text)
    else
        ns.Print(text)
    end
end

---------------------------------------------------------------------------
-- Window
---------------------------------------------------------------------------
local WIDTH, HEIGHT = 660, 420

local function DurText(rec)
    if not rec or not rec.dur then return "-", "faint" end
    local c = rec.dur >= 50 and "good" or (rec.dur >= 25 and "warn" or "bad")
    return rec.dur .. "%", c
end

local function ConsText(rec)
    if not rec or not rec.mandT or rec.mandT == 0 then return "-", "faint" end
    return rec.mand .. "/" .. rec.mandT, rec.mand >= rec.mandT and "good" or (rec.mand > 0 and "warn" or "bad")
end

function M:Window()
    if self.win then return self.win end
    local name = ns.G .. "RaidCheck"
    local f = UI.DialogFrame(UIParent, (ns.TEST and "Raid Check |cffff5050TEST|r" or "Raid Check"), WIDTH, HEIGHT, name)
    f:SetFrameStrata("HIGH")
    f:SetToplevel(true)
    f:SetPoint("CENTER", 0, 80)
    tinsert(UISpecialFrames, name)
    f:Hide()

    f.status = UI:Text(f, "", "normal")
    f.status:SetPoint("TOPLEFT", 22, -34)
    f.summary = UI:Text(f, "", "smallHighlight", nil, "RIGHT")
    f.summary:SetPoint("TOPRIGHT", -40, -36)
    f.comp = UI:Text(f, "", "disable")
    f.comp:SetPoint("TOPLEFT", 22, -54)
    f.comp:SetPoint("RIGHT", -22, 0)

    f.readyBtn = UI:Button(f, "Ready", 90, 22, function() M:Answer(true) end)
    f.readyBtn:SetPoint("TOPLEFT", 20, -72)
    f.notReadyBtn = UI:Button(f, "Not Ready", 90, 22, function() M:Answer(false) end)
    f.notReadyBtn:SetPoint("LEFT", f.readyBtn, "RIGHT", 6, 0)

    f.list = UI:Table(f, {
        { key = "name", title = "Player", flex = 1, render = function(r)
            if not r.online then return ns.Short(r.name) .. " |cff808080(offline)|r", "faint" end
            return ns.ColorName(r.name, r.class)
        end, sort = function(r) return r.name end },
        { key = "ready", title = "Ready", width = 46, align = "CENTER", render = function(r)
            if not r.ready then return "", "faint" end
            return Tex(READY_TEX[r.ready] or READY_TEX.waiting, 15)
        end, sort = function(r) return r.ready == "ready" and 2 or (r.ready == "waiting" and 1 or 0) end },
        { key = "buffs", title = "Raid buffs", width = 120, render = function(r)
            if not r.readable then return "?", "faint" end
            local t = {}
            for _, b in ipairs(r.buffs) do t[#t + 1] = BuffIcon(b.def.icon, b.has) end
            return #t > 0 and table.concat(t, " ") or "-", #t > 0 and "text" or "faint"
        end, sort = function(r) return -#r.missing end },
        { key = "flask", title = "Flask", width = 44, align = "CENTER", render = function(r)
            if not r.readable then return "?", "faint" end
            return Tex(r.flask and READY_TEX.ready or READY_TEX.notready)
        end, sort = function(r) return r.flask and 1 or 0 end },
        { key = "food", title = "Food", width = 44, align = "CENTER", render = function(r)
            if not r.readable then return "?", "faint" end
            return Tex(r.food and READY_TEX.ready or READY_TEX.notready)
        end, sort = function(r) return r.food and 1 or 0 end },
        { key = "elixirs", title = "Elixirs", width = 50, align = "CENTER", render = function(r)
            if not r.readable then return "?", "faint" end
            return tostring(r.elixirs), r.elixirs > 0 and "good" or "faint"
        end, sort = function(r) return r.elixirs end },
        { key = "cons", title = "In bags", width = 56, align = "CENTER", render = function(r) return ConsText(r.rec) end,
            sort = function(r) return r.rec and r.rec.mandT and r.rec.mandT > 0 and r.rec.mand / r.rec.mandT or -1 end },
        { key = "dur", title = "Durability", width = 70, align = "CENTER", render = function(r) return DurText(r.rec) end,
            sort = function(r) return r.rec and r.rec.dur or -1 end },
    }, {
        defaultSort = "name", emptyText = "Nobody in your group.",
        tooltip = function(r) return M:RowTooltip(r) end,
        menu = function(r)
            if ns.IsMe(r.name) then return nil end
            return { { text = ns.Short(r.name), isTitle = true },
                { text = "Whisper", func = function() ns.Whisper(r.name) end } }
        end,
    })
    f.list:SetPoint("TOPLEFT", 20, -100)
    f.list:SetPoint("BOTTOMRIGHT", -20, 52)

    f.report = UI:Button(f, "Report Missing", 120, 22, function() M:ReportMissing() end)
    f.report:SetPoint("BOTTOMLEFT", 20, 18)
    UI:Tooltip(f.report, "Report Missing", { "Puts a short list of who is missing what in your chat box (raid or party). Press Enter to send it." })
    f.refresh = UI:Button(f, "Refresh", 80, 22, function() M:Publish() M:Refresh() end)
    f.refresh:SetPoint("LEFT", f.report, "RIGHT", 6, 0)
    f.note = UI:Wrap(f, "", "disable")
    f.note:SetPoint("LEFT", f.refresh, "RIGHT", 10, 0)
    f.note:SetPoint("RIGHT", -20, 0)

    f:SetScript("OnShow", function() M:Refresh() end)
    self.win = f
    return f
end

function M:RowTooltip(r)
    local lines = {}
    if not r.readable then lines[#lines + 1] = "Buffs can't be read right now (out of range or in combat)." end
    for _, b in ipairs(r.buffs or {}) do
        lines[#lines + 1] = { b.def.name, b.has and "|cff40ff40yes|r" or "|cffff5050missing|r" }
    end
    lines[#lines + 1] = { "Flask", r.flask and "|cff40ff40yes|r" or "|cffff5050no|r" }
    lines[#lines + 1] = { "Food buff", r.food and "|cff40ff40yes|r" or "|cffff5050no|r" }
    lines[#lines + 1] = { "Elixirs", tostring(r.elixirs or 0) }
    local rec = r.rec
    if rec and rec.spec then
        local C = ns.Consumes
        lines[#lines + 1] = " "
        lines[#lines + 1] = "|cffffd100In bags (" .. (C.ListTitle and C.ListTitle(rec.spec) or rec.spec) .. ")|r"
        local shown = 0
        for _, it in ipairs(C:List(rec.spec)) do
            if it.m and shown < 14 then
                local n = (rec.have or {})[C.ItemKey(it)] or 0
                lines[#lines + 1] = { it.n, n > 0 and ("|cff40ff40" .. n .. "|r") or "|cffff50500|r" }
                shown = shown + 1
            end
        end
        if rec.durLow then lines[#lines + 1] = { "Lowest item durability", rec.durLow .. "%" } end
        if not ns.IsMe(r.name) and rec.t then lines[#lines + 1] = "|cff808080Updated " .. U.FormatAgo(rec.t) .. "|r" end
    elseif not ns.IsMe(r.name) then
        lines[#lines + 1] = " "
        lines[#lines + 1] = "|cff808080Bags and durability show for members with AGGRESSION.|r"
    end
    return ns.Short(r.name), lines
end

local CLASS_WORD = { WARRIOR = "warrior", HUNTER = "hunter", SHAMAN = "shaman", PALADIN = "paladin" }
function M:CompositionText(comp)
    local parts = {}
    local function add(label, class)
        local n = comp[class] or 0
        if n > 0 then parts[#parts + 1] = label .. ": " .. n .. " " .. CLASS_WORD[class] .. (n == 1 and "" or "s") end
    end
    add("Battle Shout", "WARRIOR")
    add("Trueshot Aura", "HUNTER")
    add("Totems", "SHAMAN")
    add("Blessings", "PALADIN")
    return table.concat(parts, "   ")
end

function M:Refresh()
    local f = self.win
    if not f or not f:IsShown() then return end
    local rows, comp = self:Rows()
    local s = self:Summary(rows)
    f.list:SetData(rows)
    local left = self.checkEnds and (self.checkEnds - GetTime()) or nil
    if left and left > 0 then
        f.status:SetText(T:Wrap("gold", "Ready check") .. "  " .. math.ceil(left) .. "s" ..
            (self.initiator and ("  |cffbfbfbf(" .. ns.Short(self.initiator) .. ")|r") or ""))
    else
        f.status:SetText(T:Wrap("gold", "Raid Check"))
    end
    local parts = {}
    if next(self.ready) then parts[#parts + 1] = s.ready .. "/" .. s.n .. " ready" end
    parts[#parts + 1] = "Buffs " .. s.buffs .. "/" .. s.n
    parts[#parts + 1] = "Flasks " .. s.flask .. "/" .. s.n
    parts[#parts + 1] = "Food " .. s.food .. "/" .. s.n
    if s.consN > 0 then parts[#parts + 1] = "Consumes " .. s.cons .. "/" .. s.consN end
    f.summary:SetText(table.concat(parts, "    "))
    f.comp:SetText(self:CompositionText(comp))
    local waiting = left and left > 0 and self.ready[ns.Me()] == "waiting"
    f.readyBtn:SetShown(waiting and true or false)
    f.notReadyBtn:SetShown(waiting and true or false)
    local with = s.consN
    f.note:SetText(with > 0 and ("Bags and durability: " .. with .. " member" .. (with == 1 and "" or "s") .. " with AGGRESSION.")
        or "Bags and durability show for members with AGGRESSION.")
end

function M:Open()
    local f = self:Window()
    f:Show()
    self:Refresh()
end

function M:Toggle()
    local f = self:Window()
    if f:IsShown() then f:Hide() else self:Open() end
end

-- My answer to the ready check.
function M:Answer(ready)
    if type(ConfirmReadyCheck) == "function" then pcall(ConfirmReadyCheck, ready and 1 or nil) end
    if ReadyCheckFrame and ReadyCheckFrame.Hide then pcall(ReadyCheckFrame.Hide, ReadyCheckFrame) end
    self.ready[ns.Me()] = ready and "ready" or "notready"
    self:Refresh()
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
local function NameOf(unit)
    return ns.UnitFullName and ns.UnitFullName(unit)
end

function M:OnReadyCheck(initiator, timeLeft)
    for k in pairs(self.ready) do self.ready[k] = nil end
    for _, m in ipairs(self:Members()) do
        local st = GetReadyCheckStatus and ns.Clean(GetReadyCheckStatus(m.unit))
        self.ready[m.name] = st or "waiting"
    end
    local who = initiator and ns.FullName(ns.Clean(initiator))
    self.initiator = who
    if who then self.ready[who] = "ready" end
    self.checkEnds = GetTime() + (ns.Clean(timeLeft) or 35)
    if self.ticker then self.ticker:Cancel() end
    self.ticker = C_Timer.NewTicker(1, function()
        M:Refresh()
        if not M.checkEnds or GetTime() > M.checkEnds then
            if M.ticker then M.ticker:Cancel() M.ticker = nil end
        end
    end)
    self:Publish()
    if self:Settings().raidCheckAuto then self:Open() else self:Refresh() end
end

function M:OnEnable()
    self:RegisterEvent("READY_CHECK", function(_, _, initiator, timeLeft)
        ns.Try("rc-start", M.OnReadyCheck, M, initiator, timeLeft)
    end)
    self:RegisterEvent("READY_CHECK_CONFIRM", function(_, _, unit, isReady)
        local name = NameOf(unit)
        if name then
            M.ready[name] = ns.Clean(isReady) and "ready" or "notready"
            M:Refresh()
        end
    end)
    self:RegisterEvent("READY_CHECK_FINISHED", function()
        for name, st in pairs(M.ready) do if st == "waiting" then M.ready[name] = "notready" end end
        M.checkEnds = nil
        M:Refresh()
    end)
    self:RegisterEvent("UNIT_AURA", function() ns.Debounce("rc-aura", 0.5, function() M:Refresh() end) end)
    self:RegisterEvent("UPDATE_INVENTORY_DURABILITY", function() ns.Debounce("rc-publish", 20, function() M:Publish() end) end)
    self:RegisterEvent("BAG_UPDATE_DELAYED", function() ns.Debounce("rc-publish", 20, function() M:Publish() end) end)
    self:RegisterEvent("GET_ITEM_INFO_RECEIVED", function()
        if pendingItems > 0 then ns.Debounce("rc-items", 1, function() consumeNames = nil M:Refresh() end) end
    end)
    ns.On(self, "GROUP_UPDATED", function() M:Refresh() end)
    ns.On(self, "STORE_CHANGED", function(_, store) if store == "rcheck" or store == "*" then M:Refresh() end end)
    ns.After(15, function() M:Publish() end)
end
