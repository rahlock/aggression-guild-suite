-- AGGRESSION :: Modules/Summons.lua
-- Simple summon board: members ask for a summon, warlocks accept and complete it.
-- Requests sync to every guild member running AGGRESSION.
-- Anyone can also ask by typing "123" in guild chat, with or without AGGRESSION
-- (only guild chat: say, yell, party, raid and public channels are ignored): every AGGRESSION member who sees the message adds the request to
-- their own board (all with the same id, so it appears once).
local _, ns = ...
local T, U, UI = ns.Theme, ns.U, ns.UI
local Sync = ns.Sync

local M = ns:NewModule("summons", {
    title = "Summons", icon = "Interface\\Icons\\Spell_Shadow_Twilight", order = 10, core = true,
})

local EXPIRY = 45 * 60
local ACTIVE = { open = true, claimed = true, summoning = true, accepting = true }
local STATUS_TEXT = {
    open = "Waiting", claimed = "Taken", summoning = "Being summoned",
    accepting = "Accepting summon", done = "Summoned", cancelled = "Cancelled", expired = "Expired",
}
local STATUS_COLOR = {
    open = "gold", claimed = "info", summoning = "info", accepting = "good",
    done = "good", cancelled = "faint", expired = "faint",
}
M.STATUS_TEXT = STATUS_TEXT

-- Summon request pop-ups glow in warlock purple.
M.HIGHLIGHT = { 0.64, 0.42, 1.0 }

---------------------------------------------------------------------------
-- Highlighting the player who asked. When a summon request pops up, that player's row
-- on Raid > Summons and their raid / party frame light up in the same purple, until the
-- request is taken by another warlock, finished, cancelled or HIGHLIGHT_FOR runs out.
--
-- Raid frames are protected, so we never change them, never anchor to them and never
-- parent to them. Our glow is a plain mouse-transparent frame on UIParent, placed by
-- copying the raid frame's position (GetLeft/GetBottom/GetWidth/GetHeight, guarded
-- against secret values). Nothing of ours is ever tied to a protected frame, so moving,
-- showing or hiding the glow can't be blocked in combat. The frame is found by the unit
-- it shows (frame.unit or its "unit" attribute) compared with UnitIsUnit, never by its
-- name or position, and checked again every half second, so a recycled frame that now
-- shows someone else loses the highlight straight away.
--
-- Cost: the named frames below are looked up once into M.frameCache, and looked up
-- again only when the group changes, or (at most every RESCAN_EVERY seconds) when a lit
-- player has no visible frame in the cache. Each pattern stops at the first few missing
-- numbers, so a full scan is a few hundred lookups instead of thousands per tick.
---------------------------------------------------------------------------
M.HIGHLIGHT_FOR = 120
M.lit = {}          -- full name -> time the highlight ends

-- Frames to look through when LibGetFrame isn't loaded (it is with WeakAuras, and
-- knows most raid-frame addons). %d is filled in from 1 up.
M.FRAME_NAMES = {
    "CompactRaidFrame%d",                              -- Blizzard raid frames (one list)
    "CompactRaidGroup%dMember%d",                      -- Blizzard raid frames (by group)
    "CompactPartyFrameMember%d", "PartyMemberFrame%d", -- Blizzard party frames
    "ElvUF_Raid1Group%dUnitButton%d", "ElvUF_Raid2Group%dUnitButton%d", "ElvUF_Raid3Group%dUnitButton%d",
    "ElvUF_RaidGroup%dUnitButton%d", "ElvUF_PartyGroup1UnitButton%d",                  -- ElvUI
    "Grid2LayoutHeader%dUnitButton%d",                                                -- Grid2
    "CellRaidFrameHeader%dUnitButton%d", "CellPartyFrameHeaderUnitButton%d",          -- Cell
    "Vd%dH%d",                                                                        -- VuhDo
    "HealBot_Action_HealUnit%d",                                                      -- HealBot
    "pfRaid%d", "pfGroup%d",                                                          -- pfUI
}
M.RESCAN_EVERY = 0.5   -- seconds between rescans while a lit player has no frame
local MAX_INDEX = 80   -- highest number tried for one-number names
local MAX_PER_GROUP = 40
local GAP = 3          -- give up on a list after this many missing numbers in a row

function M:Highlight(name)
    name = ns.FullName(name)
    if not name or ns.IsMe(name) then return end
    self.lit[name] = GetTime() + self.HIGHLIGHT_FOR
    self:UpdateHighlights()
end

function M:Unhighlight(name)
    name = ns.FullName(name)
    if name and self.lit[name] then
        self.lit[name] = nil
        self:UpdateHighlights()
    end
end

-- Should this player be lit up right now?
function M:IsHighlighted(name)
    local untilT = name and self.lit[name]
    if not untilT then return false end
    if GetTime() > untilT then return false end
    local r = self:ActiveFor(name)
    if not r then return false end
    -- still waiting, or I'm the one summoning them
    return r.status == "open" or r.claimer == ns.Me()
end

local function UnitOfFrame(f)
    local u = f.unit or (f.GetAttribute and f:GetAttribute("unit"))
    if type(u) ~= "string" or ns.IsSecret(u) then return nil end
    return u
end

local function ShowsUnit(f, unit)
    if not f or not f.IsVisible or not f:IsVisible() then return false end
    local u = UnitOfFrame(f)
    if not u then return false end
    if u == unit then return true end
    local ok, same = pcall(UnitIsUnit, u, unit)
    return ok and ns.Clean(same, false) and true or false
end

-- Collects every named raid / party frame that exists right now into M.frameCache.
-- Frames that don't exist are skipped; each list stops after GAP missing numbers.
function M:ScanFrames()
    local out, seen = {}, {}
    local function add(f)
        if type(f) == "table" and not seen[f] and f.IsVisible then seen[f] = true out[#out + 1] = f end
    end
    local function list(fmt, g, max)
        local miss = 0
        for i = 1, max do
            local f = g and _G[fmt:format(g, i)] or (not g and _G[fmt:format(i)])
            if f then miss = 0 add(f) else
                miss = miss + 1
                if miss >= GAP then break end
            end
        end
    end
    for _, pat in ipairs(self.FRAME_NAMES) do
        local _, n = pat:gsub("%%d", "")
        if n == 1 then
            list(pat, nil, MAX_INDEX)
        else
            -- some addons put the whole raid under one header, so up to 40 per header
            for g = 1, 8 do list(pat, g, MAX_PER_GROUP) end
        end
    end
    self.frameCache = out
    self.scannedAt = GetTime()
    return out
end

-- Forget the cached frames (the group changed, so frames may have been made or reused).
function M:ForgetFrames()
    self.frameCache = nil
end

-- The visible frames showing this unit (usually one; two if two raid-frame addons are on).
function M:FramesFor(unit)
    local out, seen = {}, {}
    local function add(f) if f and not seen[f] and ShowsUnit(f, unit) then seen[f] = true out[#out + 1] = f end end
    -- Blizzard's own party frames have no global name on Forever: PartyFrame keeps them
    -- in a pool and sets PartyFrame.MemberFrame1..4 (Blizzard_UnitFrame/Shared/PartyFrame.lua).
    local pf = _G.PartyFrame
    if type(pf) == "table" then
        for i = 1, 4 do add(pf["MemberFrame" .. i]) end
    end
    local LGF = LibStub and LibStub("LibGetFrame-1.0", true)
    if LGF and LGF.GetUnitFrame then
        local ok, f = pcall(LGF.GetUnitFrame, unit, { ignorePlayerFrame = true, ignoreTargetFrame = true,
            ignoreTargettargetFrame = true, ignorePartyTargetFrame = true, ignoreFocusFrame = true, returnAll = false })
        if ok then add(f) end
    end
    for _, f in ipairs(self.frameCache or self:ScanFrames()) do add(f) end
    return out
end

-- A plain number from a frame's geometry, or nil when it is missing or secret.
local function Num(f, method)
    local fn = f[method]
    if not fn then return nil end
    local ok, v = pcall(fn, f)
    v = ok and ns.Clean(v) or nil
    return type(v) == "number" and v or nil
end

-- Puts the glow where its target frame is, in UIParent's coordinates. Returns false
-- when the target's position can't be read (missing or secret), so the caller hides it.
local function Place(g)
    local f = g.target
    local l, b = Num(f, "GetLeft"), Num(f, "GetBottom")
    local w, h = Num(f, "GetWidth"), Num(f, "GetHeight")
    local fs, us = Num(f, "GetEffectiveScale"), Num(UIParent, "GetEffectiveScale")
    if not (l and b and w and h and fs and us) or us == 0 then return false end
    local k = fs / us
    l, b, w, h = l * k, b * k, w * k, h * k
    if l ~= g.pl or b ~= g.pb or w ~= g.pw or h ~= g.ph then
        g.pl, g.pb, g.pw, g.ph = l, b, w, h
        g:ClearAllPoints()
        g:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", l, b)
        g:SetSize(w, h)
    end
    return true
end

-- Draw order: above the raid frame it covers. Read once per target, secret-guarded.
local STRATA = { BACKGROUND = true, LOW = true, MEDIUM = true, HIGH = true, DIALOG = true }
local function Layer(g)
    local f = g.target
    local ok, s = pcall(f.GetFrameStrata, f)
    s = ok and ns.Clean(s) or nil
    g:SetFrameStrata(STRATA[s] and s or "MEDIUM")
    local lvl = Num(f, "GetFrameLevel") or 1
    g:SetFrameLevel(math.max(1, math.min(10000, math.floor(lvl) + 20)))
end

M.glows = {}
local function Glow(i)
    local g = M.glows[i]
    if g then return g end
    g = CreateFrame("Frame", nil, UIParent)
    g:EnableMouse(false)
    local c = M.HIGHLIGHT
    g.fill = g:CreateTexture(nil, "OVERLAY")
    g.fill:SetAllPoints()
    g.fill:SetColorTexture(c[1], c[2], c[3], 1)
    g.fill:SetBlendMode("ADD")
    g.edges = {}
    for _, e in ipairs({ { "TOPLEFT", "TOPRIGHT", nil, 2 }, { "BOTTOMLEFT", "BOTTOMRIGHT", nil, 2 },
                         { "TOPLEFT", "BOTTOMLEFT", 2, nil }, { "TOPRIGHT", "BOTTOMRIGHT", 2, nil } }) do
        local t = g:CreateTexture(nil, "OVERLAY", nil, 1)
        t:SetColorTexture(c[1], c[2], c[3], 1)
        t:SetPoint(e[1])
        t:SetPoint(e[2])
        if e[3] then t:SetWidth(e[3]) else t:SetHeight(e[4]) end
        g.edges[#g.edges + 1] = t
    end
    g.since = 0
    g:SetScript("OnUpdate", function(self, elapsed)
        self.fill:SetAlpha(0.10 + 0.12 * (0.5 + 0.5 * math.sin(GetTime() * 5)))
        -- follow the raid frame if it moves between checks (a few reads, 10 times a second)
        self.since = self.since + (elapsed or 0)
        if self.since < 0.1 then return end
        self.since = 0
        if not self.target or not self.target:IsVisible() or not Place(self) then self:Hide() end
    end)
    g:Hide()
    M.glows[i] = g
    return g
end

-- With the live AGGRESSION loaded next to the test copy, the live copy draws the glow
-- for anyone it already lights up, so the two don't stack on the same frame.
local function LiveLights(name)
    if not ns.TEST then return false end
    local live = AGGRESSION_API and AGGRESSION_API.modules and AGGRESSION_API.modules.summons
    if type(live) ~= "table" or live == M or type(live.IsHighlighted) ~= "function" then return false end
    local ok, on = pcall(live.IsHighlighted, live, name)
    return ok and on == true
end

-- Puts a glow over the raid frame of every lit-up player, and takes away the rest.
function M:UpdateHighlights()
    local now = GetTime()
    local want = {}     -- { name, unit } of players that should get a frame glow
    local any = false
    for name, untilT in pairs(self.lit) do
        if now > untilT or not self:ActiveFor(name) then
            self.lit[name] = nil
        elseif self:IsHighlighted(name) then
            any = true
            local g = ns.Guild.group and ns.Guild.group[name]
            if g and type(g.unit) == "string" and not LiveLights(name) then want[#want + 1] = { name, g.unit } end
        end
    end
    -- A lit player with no visible frame in the cache: frames may have been made since
    -- the last scan. Rescan, but not more often than RESCAN_EVERY.
    local found = {}
    local missing = false
    for i, w in ipairs(want) do
        found[i] = self:FramesFor(w[2])
        if #found[i] == 0 then missing = true end
    end
    if missing and (not self.scannedAt or now - self.scannedAt >= self.RESCAN_EVERY - 0.001) then
        self:ScanFrames()
        for i, w in ipairs(want) do
            if #found[i] == 0 then found[i] = self:FramesFor(w[2]) end
        end
    end
    local n = 0
    for i, w in ipairs(want) do
        for _, f in ipairs(found[i]) do
            local glow = Glow(n + 1)
            local moved = glow.target ~= f
            glow.target, glow.who = f, w[1]
            if moved then glow.pl = nil Layer(glow) end
            if Place(glow) then
                n = n + 1
                glow:Show()
            else
                glow:Hide()
                glow.target, glow.who = nil, nil
            end
        end
    end
    for i = n + 1, #self.glows do
        local glow = self.glows[i]
        glow:Hide()
        glow.target, glow.who = nil, nil
    end
    -- keep checking while anything is lit (frames get reused and players move around)
    if any and not self.hlTicker then
        self.hlTicker = ns.Ticker(0.5, function() M:UpdateHighlights() end)
    elseif not any and self.hlTicker then
        self.hlTicker:Cancel()
        self.hlTicker = nil
    end
    if self.page and self.page:IsVisible() and self.page.list then
        local was = self.litShown or ""
        local cur = {}
        for name in pairs(self.lit) do if self:IsHighlighted(name) then cur[#cur + 1] = name end end
        table.sort(cur)
        cur = table.concat(cur, ",")
        if cur ~= was then self.litShown = cur self.page.list:Render() end
    end
end

local V = Sync.V
Sync:DefineStore("summon", {
    scope = "guild", alsoGroup = true, maxAge = 7 * 86400,
    fields = {
        ow = V.name, class = V.str(20), dest = V.str(120), loc = V.str(120), zone = V.str(120),
        t = V.num, expires = V.num, status = V.oneOf(STATUS_TEXT), chat = V.bool,
        claimer = V.nameOrFalse, claimedAt = V.num, closed = V.num, summonedAt = V.num,
    },
    check = function(r) return r.ow ~= nil and r.status ~= nil end,
    authority = function(sender, new, old)
        -- A "123" request is only for a guild member or someone in my group.
        if new.chat and not new.del and not (ns.Guild:Get(new.ow) or ns.Guild:InMyGroup(new.ow)) then return false end
        if ns.Perm:IsRaidLead(sender) then return true end
        -- Requests made in guild chat ("123") belong to nobody with the addon, so any
        -- guild member may add or update them (keeping the player it was made for), and a
        -- new one may replace a finished one.
        if old and old.chat then return new.ow == old.ow end
        if new.chat and (not old or not ACTIVE[old.status]) then return true end
        local owner = (old and old.ow) or new.ow
        if owner == sender then return true end
        -- A warlock may accept an open request, or update one they accepted.
        if old and (old.claimer == sender or (not old.claimer and new.claimer == sender)) then return true end
        return false
    end,
})

function M:Status(r)
    if ACTIVE[r.status] and r.expires and U.Now() > r.expires then return "expired" end
    return r.status
end

function M:Active()
    return Sync:All("summon", function(r) return ACTIVE[M:Status(r)] end)
end

function M:OpenCount() return #self:Active() end

function M:MyRequest()
    local me = ns.Me()
    for _, r in ipairs(self:Active()) do if r.ow == me then return r end end
end

function M:IsWarlock() return ns.Player.class == "WARLOCK" end

function M:NeedsMyAttention()
    if not self:IsWarlock() then return false end
    for _, r in ipairs(self:Active()) do
        if r.status == "open" or r.claimer == ns.Me() then return true end
    end
    return false
end

-- Count shown on the tab. Warlocks: requests they can still take or have taken. Others: only
-- their own request, because they can't help with the rest.
function M:TabCount()
    if not self:IsWarlock() then return self:MyRequest() and 1 or 0 end
    local n, me = 0, ns.Me()
    for _, r in ipairs(self:Active()) do
        if r.status == "open" or r.claimer == me or r.ow == me then n = n + 1 end
    end
    return n
end

function M:GroupLeaderZone()
    for _, g in pairs(ns.Guild.group or {}) do
        if g.leader then
            local m = ns.Guild:Get(g.name)
            if m and m.zone and m.zone ~= "" then return m.zone end
        end
    end
end

local function MyLocation()
    local pos = ns.Player:Position() or {}
    return ns.Player.FormatPos(pos), pos.zone
end

---------------------------------------------------------------------------
-- Actions
---------------------------------------------------------------------------
-- Creates (or updates) my summon request.
function M:Request(dest)
    dest = U.Trim(dest or "")
    if dest == "" then dest = self:GroupLeaderZone() or "" end
    if dest == "" then return nil, "Type where you want to be summoned to." end
    local me = ns.Me()
    local loc, zone = MyLocation()
    local mine = self:MyRequest()
    if mine then
        return Sync:Update("summon", mine.id, { dest = dest, loc = loc, zone = zone, expires = U.Now() + EXPIRY })
    end
    local rec = {
        id = Sync:NewID(me .. dest .. math.floor(U.Now() / 60)),
        ow = me, class = ns.Player.class, dest = dest, loc = loc, zone = zone,
        t = U.Now(), expires = U.Now() + EXPIRY, status = "open",
    }
    local ok, err = Sync:Put("summon", rec)
    return ok, err
end

function M:Cancel(id) return Sync:Update("summon", id, { status = "cancelled", closed = U.Now() }) end

function M:Accept(id)
    local r = Sync:Get("summon", id)
    if not r or r.claimer then return nil, "Someone already accepted this request." end
    local rec = Sync:Update("summon", id, { status = "claimed", claimer = ns.Me(), claimedAt = U.Now() })
    -- Ritual of Summoning only works on someone in your group: invite them if they aren't.
    if rec and not ns.Guild:InMyGroup(r.ow) and not ns.IsMe(r.ow) then ns.Invite(r.ow) end
    return rec
end

function M:Complete(id)
    local rec = Sync:Update("summon", id, { status = "done", closed = U.Now() })
    return rec
end

---------------------------------------------------------------------------
-- "Summon" in the list targets the player, like clicking them on your raid frames, so you
-- can cast Ritual of Summoning yourself. Targeting needs a protected button, which WoW only
-- lets addons show, hide or move out of combat. So a see-through protected button is laid
-- over each visible "Summon" button in the list, and they are all taken away when combat
-- starts (the list itself stays a normal frame, free to open and close in combat).
---------------------------------------------------------------------------
M.overlays = {}
local function Overlay(i)
    local o = M.overlays[i]
    if o then return o end
    o = CreateFrame("Button", nil, UIParent, "SecureActionButtonTemplate")
    o:RegisterForClicks("AnyUp", "AnyDown")
    o:SetAttribute("type", "macro")
    o:SetFrameStrata("DIALOG")
    o:SetScript("PreClick", function(self) if self.onPre then ns.Try("summon-click", self.onPre) end end)
    o:HookScript("OnEnter", function(self)
        if self.under and self.under.LockHighlight then self.under:LockHighlight() end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Summon " .. (self.who or ""))
        GameTooltip:AddLine("Targets them (and invites them if they aren't in your group).", 1, 1, 1, true)
        GameTooltip:AddLine("Then cast Ritual of Summoning, and click Done when they arrive.", 0.75, 0.75, 0.75, true)
        GameTooltip:Show()
    end)
    o:HookScript("OnLeave", function(self)
        if self.under and self.under.UnlockHighlight then self.under:UnlockHighlight() end
        GameTooltip:Hide()
    end)
    o:Hide()
    M.overlays[i] = o
    return o
end

function M:HideOverlays()
    if InCombatLockdown() then return end
    for _, o in ipairs(self.overlays) do
        o:Hide()
        o:ClearAllPoints()
        o.under, o.onPre = nil, nil
    end
end

-- The macro behind "Summon". Requests come from other players, so the macro is built only
-- from a group unit token ("raid3", "party2") or, for someone not in the group yet, from a
-- name that is nothing but letters. Anything else gets no macro (the click still accepts the
-- request and invites them).
local UNIT_TOKEN = { "^raid%d+$", "^party%d+$", "^player$" }
function M.TargetMacro(name)
    local g = type(name) == "string" and ns.Guild.group[name]
    local unit = g and g.unit
    if type(unit) == "string" then
        for _, pat in ipairs(UNIT_TOKEN) do
            if unit:find(pat) then return "/target " .. unit end
        end
    end
    if ns.ValidName(name) then return "/target " .. name end
    return nil
end

function M:PlaceOverlays()
    if InCombatLockdown() then return end
    self:HideOverlays()
    local page = self.page
    if not page or not page:IsVisible() or not page.list then return end
    local n = 0
    for _, rowFrame in ipairs(page.list.rows or {}) do
        if rowFrame:IsShown() then
            for _, pool in pairs(rowFrame.actions or {}) do
                for _, btn in ipairs(pool) do
                    local r = btn.rowData
                    if btn:IsShown() and btn.actText == M.ACT.summon and r then
                        n = n + 1
                        local o = Overlay(n)
                        o:SetAttribute("macrotext", M.TargetMacro(r.ow))
                        o.who, o.under = ns.Short(r.ow), btn
                        o.onPre = function() M:SummonClick(r.id) end
                        o:SetAllPoints(btn)
                        o:Show()
                    end
                end
            end
        end
    end
end

-- What "Summon" does besides targeting: take the request and invite them if needed.
function M:SummonClick(id)
    local r = Sync:Get("summon", id)
    if not r then return end
    if not r.claimer then
        self:Accept(id)
    elseif not ns.Guild:InMyGroup(r.ow) and not ns.IsMe(r.ow) then
        ns.Invite(r.ow)
    end
end

---------------------------------------------------------------------------
-- Chat: "123" on its own in guild chat asks for a summon.
---------------------------------------------------------------------------
function M.IsChatRequest(text)
    if type(text) ~= "string" or ns.IsSecret(text) then return false end
    local t = text:lower():gsub("^%s+", ""):gsub("[%s%p]+$", "")
    return t == "123"
end

function M:ActiveFor(name)
    for _, r in ipairs(self:Active()) do if r.ow == name then return r end end
end

-- Warlocks get one pop-up per player at a time. A player who types 123 again while still
-- waiting reminds them, but no more than once every REPEAT_GAP seconds.
M.REPEAT_GAP = 60
M.alerted = {}      -- full name -> GetTime() of their last pop-up

-- With the test copy loaded next to AGGRESSION, only AGGRESSION shows the pop-up, so it
-- doesn't appear twice. The test copy still lights up the row on its own Summons page; the
-- frame glow is left to AGGRESSION (see LiveLights).
function M.Shadowed() return ns.DeferToLive("summons") end

function M:Alert(name, text, force)
    name = type(name) == "string" and ns.FullName(name)
    if not name or not self:IsWarlock() or ns.IsMe(name) then return end
    if self.Shadowed() then
        if ns.Clean(UnitLevel("player"), 0) >= 20 then self:Highlight(name) end
        return
    end
    if ns.Clean(UnitLevel("player"), 0) < 20 then return end
    local now, last = GetTime(), self.alerted[name]
    if not force and last and now - last < self.REPEAT_GAP then return end
    self.alerted[name] = now
    ns.Notify("summon", "Summon request", text,
        { icon = "Interface\\Icons\\Spell_Shadow_Twilight", highlight = M.HIGHLIGHT, onClick = function() UI:Open("summons") end })
    self:Highlight(name)
end

function M:FromChat(sender)
    local name = ns.FullName(sender)
    if not name or name == "" then return end
    local cur = self:ActiveFor(name)
    if cur then
        -- Already waiting: remind the warlocks, unless one of them has taken it.
        if cur.status == "open" and not cur.claimer then
            self:Alert(name, ns.Short(name) .. " typed 123 for a summon")
        end
        return
    end
    -- guild members, or anyone in my party / raid
    local m = ns.Guild:Get(name) or (ns.Guild.group and ns.Guild.group[name])
    if not m then return end
    local now = U.Now()
    local rec = {
        id = "chat" .. U.Base36(U.Hash(name)), chat = true,
        ow = name, class = m.class, t = now, expires = now + EXPIRY, status = "open",
    }
    -- Every AGGRESSION member online sees the same message and writes the same record,
    -- so it is stored without broadcasting it.
    if not Sync:Put("summon", rec, true) then return end
    self:Alert(name, ns.Short(name) .. " typed 123 for a summon", true)
end

-- Where the player is: their own update, else the guild roster zone.
function M:LocationOf(r)
    if r.loc and r.loc ~= "" then return r.loc end
    local m = ns.Guild:Get(r.ow)
    if m and m.online and m.zone and m.zone ~= "" then return m.zone end
    if m and not m.online then return "Offline" end
    return nil
end

-- Whether the player has left the game. The guild roster can be a minute old, so someone in my
-- group who is online, or whose request changed in the last two minutes, isn't called offline.
local ROSTER_LAG = 120
function M:IsOffline(r)
    local m = ns.Guild:Get(r.ow)
    if not m or m.online then return false end
    local g = ns.Guild.group and ns.Guild.group[r.ow]
    if g and g.online then return false end
    return U.Now() - (tonumber(r.rv) or 0) > ROSTER_LAG
end

-- The location, short enough for the list: only the zone.
function M:ZoneOf(r)
    if self:IsOffline(r) then return "Offline" end
    if r.zone and r.zone ~= "" then return r.zone end
    return self:LocationOf(r)
end

---------------------------------------------------------------------------
-- Events: casting Ritual of Summoning marks my accepted request as "Summoning";
-- accepting a summon and arriving completes my own request automatically.
---------------------------------------------------------------------------
function M:OnEnable()
    self:RegisterEvent("PLAYER_REGEN_DISABLED", function() M:HideOverlays() end)
    self:RegisterEvent("PLAYER_REGEN_ENABLED", function() M:PlaceOverlays() end)
    ns.On(self, "GROUP_UPDATED", function()
        M:ForgetFrames()
        M:Refresh()
        if next(M.lit) then M:UpdateHighlights() end
    end)
    -- "123" in guild chat only, so a 123 in say, yell, party, raid or a public channel
    -- doesn't pop up for anyone.
    self:RegisterEvent("CHAT_MSG_GUILD", function(_, _, text, sender)
        if M.IsChatRequest(text) then ns.Try("summon-chat", M.FromChat, M, sender) end
    end)
    self:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED", function(_, _, unit, _, spellID)
        if unit ~= "player" or ns.IsSecret(spellID) then return end
        if spellID == ns.Data.SPELL_RITUAL_OF_SUMMONING then
            for _, r in ipairs(M:Active()) do
                if r.claimer == ns.Me() and r.status == "claimed" then
                    Sync:Update("summon", r.id, { status = "summoning", summonedAt = U.Now() })
                    break
                end
            end
        end
    end)
    self:RegisterEvent("CONFIRM_SUMMON", function()
        local mine = M:MyRequest()
        if mine then
            Sync:Update("summon", mine.id, { status = "accepting" })
            M.acceptingAt = U.Now()
        end
    end)
    local function moved()
        local mine = M:MyRequest()
        if not mine then return end
        if mine.status == "accepting" and M.acceptingAt and U.Now() - M.acceptingAt < 180 then
            M:Complete(mine.id)
            return
        end
        -- Keep my location current so warlocks know where I am.
        local loc, zone = MyLocation()
        if loc ~= mine.loc then Sync:Update("summon", mine.id, { loc = loc, zone = zone }) end
    end
    self:RegisterEvent("ZONE_CHANGED_NEW_AREA", function() ns.Debounce("summon-moved", 2, moved) end)
    self:RegisterEvent("PLAYER_ENTERING_WORLD", function() ns.After(3, moved) end)
end

ns.On(M, "STORE_CHANGED", function(_, store, rec, old, sender)
    if store ~= "summon" and store ~= "*" then return end
    M:Refresh()
    if next(M.lit) then M:UpdateHighlights() end
    if store ~= "summon" or not sender or not rec or rec.del then return end
    if not old and rec.status == "open" then
        -- Requests made by typing 123 in chat have no destination.
        local text = (rec.dest and rec.dest ~= "") and (ns.Short(rec.ow) .. " wants a summon to " .. rec.dest)
            or rec.chat and (ns.Short(rec.ow) .. " typed 123 for a summon")
            or (ns.Short(rec.ow) .. " wants a summon")
        M:Alert(rec.ow, text, true)
    end
    if rec.ow == ns.Me() and old and old.status ~= rec.status then
        if rec.status == "claimed" then
            ns.Notify("summon", "Summon accepted", ns.Short(rec.claimer) .. " will summon you" .. ((rec.dest and rec.dest ~= "") and (" to " .. rec.dest) or ""))
        elseif rec.status == "summoning" then
            ns.Notify("summon", "Summoning now", "Accept the summon from " .. ns.Short(rec.claimer))
        end
    end
end)

---------------------------------------------------------------------------
-- UI
---------------------------------------------------------------------------
-- Button labels in the list (kept as plain words so new players know what each does).
M.ACT = { summon = "Summon", done = "Done", cancel = "Cancel" }

function M:RowActions(r)
    local acts = {}
    local me = ns.Me()
    local st = self:Status(r)
    if not ACTIVE[st] then return acts end
    -- "Summon" targets them (see PlaceOverlays); if the target button can't be placed
    -- (in combat), clicking still takes the request and invites them.
    if r.claimer == me then
        if r.ow ~= me then acts[#acts + 1] = { M.ACT.summon, function() M:SummonClick(r.id) end } end
        acts[#acts + 1] = { M.ACT.done, function() M:Complete(r.id) end }
    elseif self:IsWarlock() and st == "open" and r.ow ~= me then
        acts[#acts + 1] = { M.ACT.summon, function() M:SummonClick(r.id) end }
    end
    -- Chat requests have no owner with the addon: warlocks and raid leads can clear them.
    local canClear = r.ow == me or (ns.Perm:IsRaidLead() and r.claimer ~= me)
        or (r.chat and self:IsWarlock() and r.claimer ~= me)
    if canClear then acts[#acts + 1] = { M.ACT.cancel, function() M:Cancel(r.id) end } end
    return acts
end

function M:StatusText(r)
    local st = self:Status(r)
    if r.claimer and (st == "claimed" or st == "summoning") then
        local who = ns.Short(r.claimer)
        return (st == "claimed" and "Taken by " or "Summoning by ") .. who, STATUS_COLOR[st]
    end
    return STATUS_TEXT[st] or st, STATUS_COLOR[st]
end

-- Places for the quick-pick list: my group leader's zone, then the raids.
function M:Places()
    local list = {}
    local z = self:GroupLeaderZone()
    if z then list[#list + 1] = { value = z, text = "Group leader: " .. z } end
    for _, inst in ipairs(ns.Data.INSTANCES or {}) do
        if inst.type == "raid" then list[#list + 1] = { value = inst.name, text = inst.name } end
    end
    return list
end

-- "12m", "2h": how long someone has been waiting.
function M.WaitText(t)
    local d = math.max(0, U.Now() - (tonumber(t) or U.Now()))
    if d < 60 then return "< 1m" end
    if d < 3600 then return math.floor(d / 60) .. "m" end
    return math.floor(d / 3600) .. "h"
end

---------------------------------------------------------------------------
-- Warlocks: one button in the footer. Its text says how many can summon, its tooltip lists
-- who is online, and its menu lists everyone (click someone online to whisper them).
---------------------------------------------------------------------------
local LOCKS_TIP_MAX = 15

-- Warlocks sorted by name: ready to summon, online but not marked ready, offline.
function M:WarlockGroups()
    local ready, online, offline = {}, {}, {}
    for _, w in ipairs(self:Warlocks()) do
        local g = (w.avail and ready) or (w.online and online) or offline
        g[#g + 1] = w
    end
    for _, g in ipairs({ ready, online, offline }) do table.sort(g, function(x, y) return x.name < y.name end) end
    return ready, online, offline
end

function M:WarlocksText()
    local ready, online = self:WarlockGroups()
    local n = #ready + #online
    if n == 0 then return "Warlocks: none online" end
    return "Warlocks: " .. (#ready > 0 and (#ready .. " ready, ") or "") .. n .. " online"
end

function M:WarlocksTip()
    local ready, online = self:WarlockGroups()
    local lines, n = {}, #ready + #online
    for _, w in ipairs(ready) do
        if #lines < LOCKS_TIP_MAX then lines[#lines + 1] = { ns.ColorName(w.name, "WARLOCK"), T:Wrap("good", "Ready") .. (w.zone and (", " .. w.zone) or "") } end
    end
    for _, w in ipairs(online) do
        if #lines < LOCKS_TIP_MAX then lines[#lines + 1] = { ns.ColorName(w.name, "WARLOCK"), "Online" .. (w.zone and (", " .. w.zone) or "") } end
    end
    if n > LOCKS_TIP_MAX then lines[#lines + 1] = "+" .. (n - LOCKS_TIP_MAX) .. " more" end
    lines[#lines + 1] = n > 0 and "Click to see all warlocks or whisper one." or "Click to see the guild's warlocks."
    return "Warlocks", lines
end

function M:WarlocksMenu()
    local ready, online, offline = self:WarlockGroups()
    local items = {}
    local function add(title, list)
        if #list == 0 then return end
        items[#items + 1] = { text = title, isTitle = true }
        for _, w in ipairs(list) do
            local me = ns.IsMe(w.name)
            items[#items + 1] = {
                text = ns.Short(w.name) .. (me and " (you)" or ""),
                disabled = me or not w.online,
                tooltip = "Level " .. tostring(w.level or "?") .. ", " .. (w.online and (w.zone or "zone unknown") or "offline") .. ". "
                    .. (w.addon and "Uses AGGRESSION." or "Does not use AGGRESSION yet."),
                func = function() ns.Whisper(w.name) end,
            }
        end
    end
    add("Ready to summon", ready)
    add("Online", online)
    add("Offline", offline)
    if #items == 0 then items[1] = { text = "No warlocks in the guild.", disabled = true } end
    return items
end

function M:BuildPage(page)
    -- Request bar ---------------------------------------------------------------
    local bar = UI:Toolbar(page, 26)
    bar:SetPoint("TOPLEFT", 4, 0)
    bar:SetPoint("TOPRIGHT", 0, 0)
    bar:Add(UI:Label(bar, "Going to"))
    page.dest = bar:Add(UI:Input(bar, 160, "Type a place", nil, function() M:DoRequest(page) end), 12)
    page.pick = bar:Add(UI:Dropdown(bar, 110, function() return M:Places() end, nil, function(_, v)
        page.dest:SetValue(v)
        page.pick:SetValue(nil)
    end), 20)
    page.pick.placeholderText = "or pick one"
    page.pick:Update()
    UI:Tooltip(page.pick, "Pick a place", { "Fills in the box with a raid, or with where your group leader is." })
    page.requestBtn = bar:Add(UI:Button(bar, "Request Summon", 124, 22, function() M:DoRequest(page) end), 20)
    UI:Tooltip(page.requestBtn, "Request Summon", { "Asks the guild's warlocks for a summon. Typing 123 in guild chat works too." })
    page.cancelBtn = bar:Add(UI:Button(bar, "Cancel", 70, 22, function()
        local mine = M:MyRequest()
        if mine then M:Cancel(mine.id) end
    end), 4)
    UI:Tooltip(page.cancelBtn, "Cancel", { "Takes back your summon request." })
    page.avail = UI:Check(bar, "I can summon", false, function(_, v) ns.Presence:SetAvailable("summon", v) M:Refresh() end)
    bar:AddRight(page.avail)
    UI:Tooltip(page.avail, "I can summon", { "Shows the guild that you're ready to summon people." })

    -- Request list ----------------------------------------------------------------
    page.list = UI:Table(page, {
        { key = "ow", title = "Player", flex = 1.1, render = function(r)
            return ns.ColorName(r.ow, r.class)
        end, sort = function(r) return r.ow end },
        { key = "status", title = "Status", flex = 1.25, render = function(r) return M:StatusText(r) end,
            sort = function(r) return M:Status(r) end },
        -- Oldest first, so nobody is forgotten. Finished requests aren't waiting any more.
        { key = "t", title = "Wait", width = 50, render = function(r)
            return ACTIVE[M:Status(r)] and M.WaitText(r.t) or "", "muted"
        end, sort = function(r)
            local t = tonumber(r.t) or 0
            return ACTIVE[M:Status(r)] and t or t + 1e10     -- finished ones go below everyone still waiting
        end },
        { key = "dest", title = "Going to", flex = 0.95, render = function(r)
            if r.dest and r.dest ~= "" then return r.dest end
            return r.chat and "Asked in chat" or "Not said", "faint"
        end, sort = function(r) return r.dest or "" end },
        { key = "loc", title = "Location", flex = 0.95, render = function(r)
            local l = M:ZoneOf(r)
            return l or "Unknown", (l and l ~= "Offline") and "text" or "faint"
        end, sort = function(r) return M:ZoneOf(r) or "" end },
        { key = "act", title = "", width = 130, actions = function(r) return M:RowActions(r) end },
    }, {
        defaultSort = "t", emptyText = "Nobody needs a summon right now.",
        rowTint = function(r) if M:IsHighlighted(r.ow) then return M.HIGHLIGHT end end,
        tooltip = function(r)
            local place = M:LocationOf(r) or "Unknown"
            if M:IsOffline(r) then place = "Offline" .. ((r.loc and r.loc ~= "") and (", last seen in " .. r.loc) or "") end
            local lines = { { "Location", place },
                { "Going to", (r.dest and r.dest ~= "") and r.dest or "Not said" }, { "Asked", U.FormatAgo(r.t) } }
            if r.claimer then lines[#lines + 1] = { "Warlock", ns.Short(r.claimer) } end
            if r.chat then lines[#lines + 1] = "Asked by typing 123 in chat." end
            lines[#lines + 1] = "Right-click to whisper or invite."
            return ns.Short(r.ow), lines
        end,
        menu = function(r)
            local items = { { text = ns.Short(r.ow), isTitle = true } }
            if not ns.IsMe(r.ow) then
                items[#items + 1] = { text = "Whisper", func = function() ns.Whisper(r.ow) end }
                items[#items + 1] = { text = "Invite to group", func = function() ns.Invite(r.ow) end }
            end
            for _, a in ipairs(M:RowActions(r)) do items[#items + 1] = { text = a[1], func = function() a[2](r) end } end
            if M:IsHighlighted(r.ow) then
                items[#items + 1] = { text = "Stop highlighting", func = function() M:Unhighlight(r.ow) end }
            end
            return items
        end,
    })
    -- keep the see-through Summon buttons on the right rows when the list redraws or hides
    hooksecurefunc(page.list, "Render", function() M:PlaceOverlays() end)
    page:HookScript("OnHide", function() M:HideOverlays() end)
    page.list:SetPoint("TOPLEFT", 0, -32)
    page.list:SetPoint("BOTTOMRIGHT", 0, 30)

    -- Footer: finished requests, my own request, warlocks ---------------------------
    page.showDone = UI:Check(page, "Show finished", false, function() M:RefreshPage(page) end)
    page.showDone:SetPoint("BOTTOMLEFT", 0, 2)
    page.locksBtn = UI:Button(page, "", 180, 22, function(self)
        UI:Menu(self, M:WarlocksMenu(), "BOTTOMRIGHT", "TOPRIGHT")
    end)
    page.locksBtn:SetPoint("BOTTOMRIGHT", 0, 4)
    UI:Tooltip(page.locksBtn, function() return M:WarlocksTip() end)
    page.mine = UI:Text(page, "", "smallHighlight")
    page.mine:SetPoint("BOTTOMLEFT", 130, 9)
    page.mine:SetPoint("BOTTOMRIGHT", -188, 9)
end

function M:DoRequest(page)
    local ok, err = M:Request(page.dest:GetValue())
    if not ok then UI:Toast({ title = "Summons", text = err or "Could not send the request.", color = "bad" })
    else page.dest:ClearFocus() end
    M:RefreshPage(page)
end

function M:Warlocks()
    local rows = {}
    for name, m in pairs(ns.Guild.members) do
        if m.class == "WARLOCK" and (m.level or 0) >= 20 then
            local pr = ns.Presence:Get(name)
            rows[#rows + 1] = { id = name, name = name, level = m.level, online = m.online, zone = m.zone ~= "" and m.zone or nil,
                addon = ns.Comm:HasAddon(name) or ns.IsMe(name),
                avail = (m.online and pr and pr.avail and pr.avail.summon) and true or false }
        end
    end
    return rows
end

function M:RefreshPage(page)
    local rows = page.showDone:GetValue() and Sync:All("summon") or self:Active()
    page.list:SetData(rows)
    self:PlaceOverlays()
    page.locksBtn:SetText(self:WarlocksText())
    local isLock = self:IsWarlock()
    page.avail:SetShown(isLock)
    if isLock then
        local p = ns.Presence:Mine()
        page.avail:SetValue(p and p.avail and p.avail.summon)
    end
    local mine = self:MyRequest()
    page.cancelBtn:SetShown(mine ~= nil)
    page.requestBtn:SetText(mine and "Update Request" or "Request Summon")
    page.list:SetEmptyText("Nobody needs a summon right now."
        .. (isLock and "" or " Need one? Fill in where you're going and click Request Summon, or type 123 in guild chat."))
    local typing = page.dest:HasFocus() or page.dest:GetValue() ~= ""
    if mine then
        local txt, color = self:StatusText(mine)
        local where = (mine.dest and mine.dest ~= "") and (" (to " .. mine.dest .. ")") or ""
        page.mine:SetText("Your summon: " .. T:Wrap(color, txt) .. where)
        if not typing and mine.dest then page.dest:SetValue(mine.dest) end
    else
        page.mine:SetText("")
        local z = not typing and self:GroupLeaderZone()
        if z then page.dest:SetValue(z) end
    end
end
