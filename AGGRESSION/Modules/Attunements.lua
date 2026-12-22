-- AGGRESSION :: Modules/Attunements.lua
-- Guild raid attunements and raid faction reputations.
--
-- Where the data comes from (nothing is ever guessed):
--   1. AGGRESSION users scan themselves (completed attunement quests, Drakefire Amulet,
--      reputation standings) and sync the result to the guild ("prog" store).
--   2. The Attune addon by Cixi Delmont, when installed. Attune keeps every guild member
--      it has surveyed in its SavedVariable Attune_DB.toons["First Last"] with
--        attuned[attuneID] = percent (0-100) and done["attuneID-stepID"] = 1.
--      AGGRESSION reads that table directly (read only) so members who use Attune but not
--      AGGRESSION still show their real progress. Attune IDs used: 30/40 Onyxia
--      (Horde/Alliance), 50 Blackwing Lair, 60 Naxxramas; its Molten Core chain (20) is
--      disabled in the WoW Forever build, so MC comes from AGGRESSION's own scan.
--      If Attune is installed locally, my own Attune percentages are also shared through
--      AGGRESSION so guildmates without Attune can see them.
--   3. Attune's own guild messages, read directly, so Attune users show up even when
--      the viewer does NOT have Attune installed and the member does NOT have AGGRESSION.
--      Attune talks on the addon prefix "Attune_Channel" (plain text, "|" separated):
--        "SILENTSURVEY"                       (GUILD)   asks every Attune user for data
--        "First Last|TOON|sex|class|race|level|officer|guild|ver|status|role"
--        "First Last|DONE|attuneID-stepID"    (WHISPER) one per completed step
--        "First Last|OVER"                    (WHISPER) end of a survey reply
--        "First Last|SILENTDONE|attuneID-stepID" (GUILD) pushed when a step completes
--      AGGRESSION sends the same silent survey Attune's own "guild survey" sends, keeps the
--      steps it needs, and stores them per guild. A full reply (ending in OVER) without a
--      raid's final step means "Not Attuned"; partial data never does.
-- A member with no data from any source is shown as "Unknown".
local _, ns = ...
local T, U, UI = ns.Theme, ns.U, ns.UI
local Sync, D, P = ns.Sync, ns.Data, ns.Player

local M = ns:NewModule("attunements", {
    title = "Attuned", icon = "Interface\\Icons\\INV_Misc_Key_14", order = 20, core = true,
})
ns.Attunements = M

local V = Sync.V
Sync:DefineStore("prog", { scope = "guild", idIsOwner = true,
    fields = {
        att = V.map(V.str(20), V.bool, 20), rep = V.map(V.key, V.list(V.num, 3), 20),
        ap = V.map(V.str(20), V.num, 20), class = V.str(20), level = V.num,
    },
    authority = function(sender, new) return new.id == sender end })

-- Raid columns. quests: completing any counts; items: owning any counts.
-- attune: Attune addon IDs (any complete counts); endStep: Attune "End" step keys.
M.RAIDS = {
    { key = "mc", name = "Molten Core", short = "MC", quests = { 7848 }, attune = {}, endStep = { "20-50" },
        guide = "Quest 'Attunement to the Core' from Lothos Riftwaker at the Molten Core portal in Blackrock Mountain: bring him a Core Fragment from Blackrock Depths." },
    { key = "ony", name = "Onyxia", short = "Ony", quests = { 6502, 6602 }, items = { 16309 }, attune = { "30", "40" }, endStep = { "30-270", "40-270" },
        guide = "Drakefire Amulet. Alliance: Marshal Windsor / Great Masquerade chain. Horde: Warlord Rexxar's 'Blood of the Black Dragon Champion' chain." },
    { key = "bwl", name = "Blackwing Lair", short = "BWL", quests = { 7761 }, attune = { "50" }, endStep = { "50-70" },
        guide = "Loot Blackhand's Command from the Scarshield Quartermaster outside UBRS, then touch the orb at the Blackwing Lair entrance." },
    { key = "naxx", name = "Naxxramas", short = "Naxx", quests = { 9121, 9122, 9123 }, attune = { "60" }, endStep = { "60-90" },
        guide = "Reach Honored or better with the Argent Dawn and complete 'The Dread Citadel - Naxxramas' at Light's Hope Chapel." },
}

-- Raid-relevant faction reputations.
M.REPS = {
    { id = 529, name = "Argent Dawn", short = "Argent Dawn", why = "Naxxramas attunement",
        attune = { { "60-30", 8 }, { "60-20", 7 }, { "60-10", 6 } } },
    { id = 749, name = "Hydraxian Waterlords", short = "Hydraxian", why = "Aqual Quintessence (Molten Core)",
        attune = { { "80-80", 6 } } },
    { id = 270, name = "Zandalar Tribe", short = "Zandalar", why = "Zul'Gurub" },
    { id = 609, name = "Cenarion Circle", short = "Cenarion", why = "Ruins of Ahn'Qiraj / Silithus" },
    { id = 910, name = "Brood of Nozdormu", short = "Nozdormu", why = "Temple of Ahn'Qiraj" },
}
local STANDING = D.STANDINGS -- 1 = Hated ... 8 = Exalted
local STANDING_COLOR = {
    { 0.8, 0.13, 0.13 }, { 1, 0, 0 }, { 0.93, 0.4, 0.13 }, { 1, 1, 0 },
    { 0, 0.8, 0 }, { 0, 0.8, 0.4 }, { 0, 0.8, 0.8 }, { 0.4, 0.6, 1 },
}

---------------------------------------------------------------------------
-- Attune addon integration
---------------------------------------------------------------------------
function M:AttuneLoaded()
    return type(_G.Attune_DB) == "table" and type(_G.Attune_DB.toons) == "table"
end

-- Attune's record from the locally installed Attune addon, only when it holds real data.
function M:LocalAttuneToon(name)
    if not self:AttuneLoaded() then return nil end
    local t = _G.Attune_DB.toons[ns.FullName(name) or ""]
    if type(t) ~= "table" then return nil end
    local hasDone = type(t.done) == "table" and next(t.done) ~= nil
    local surveyed = (tonumber(t.survey) or 0) > 0 or t.version ~= nil
    if not hasDone and not surveyed and not ns.IsMe(name) then return nil end
    return t
end

-- Attune data heard directly from a member's Attune addon (no Attune needed here).
-- Shared with the guild's other AGGRESSION users through the "attheard" store, so one
-- survey is enough for everyone and members stay known after they log off.
-- record: { id = name, done = { [step] = 1 }, complete = true after a full survey reply,
--           t = when last heard, class, level }
-- Attunement steps only ever get completed, so records are merged (never shrink).
Sync:DefineStore("attheard", { scope = "guild", maxAge = 90 * 86400, idIsOwner = true,
    fields = { done = V.map(V.key, V.scalar, 400), complete = V.bool, t = V.num, class = V.str(20), level = V.num },
    authority = function(sender, new) return type(new.done) == "table" and new.id ~= sender end })

function M:HeardToon(name)
    name = ns.FullName(name) or ""
    local r = Sync.guildBucket and Sync:Get("attheard", name)
    if r then return r end
    -- Data heard by 2.5.0 test builds before it was shared.
    local meta = Sync:Meta()
    return meta and meta.attune and meta.attune[name]
end

-- Adds what was just heard about a member; shares it only when something is new.
function M:AddHeard(name, fields, done)
    if not Sync.guildBucket then return false end
    local cur = self:HeardToon(name)
    local rec = { id = name, done = {}, complete = cur and cur.complete or nil, t = cur and cur.t,
        class = cur and cur.class, level = cur and cur.level }
    for k, v in pairs(cur and cur.done or {}) do rec.done[k] = v end
    local changed = not cur
    for k in pairs(done or {}) do
        if not rec.done[k] then rec.done[k] = 1 changed = true end
    end
    for k, v in pairs(fields or {}) do
        if v ~= nil and rec[k] ~= v then
            -- The time alone doesn't make a record worth re-sending.
            if k ~= "t" then changed = true end
            rec[k] = v
        end
    end
    if not changed then return false end
    rec.t = U.Now()
    return Sync:Put("attheard", rec) and true or false
end

-- Everything known from Attune for a member: the local Attune addon's record merged with
-- what their Attune addon told us directly. Same shape as Attune_DB.toons[name].
function M:AttuneToon(name)
    local t, h = self:LocalAttuneToon(name), self:HeardToon(name)
    if not h then return t end
    local done = {}
    if t and type(t.done) == "table" then for k, v in pairs(t.done) do done[k] = v end end
    for k, v in pairs(h.done or {}) do done[k] = v end
    local attuned = {}
    if h.complete then
        -- A full reply: every tracked raid without its final step is not attuned (0%).
        for _, raid in ipairs(self.RAIDS) do for _, id in ipairs(raid.attune or {}) do attuned[id] = 0 end end
    end
    if t and type(t.attuned) == "table" then
        for k, v in pairs(t.attuned) do attuned[k] = math.max(tonumber(v) or 0, attuned[k] or 0) end
    end
    return {
        name = ns.FullName(name), done = done, attuned = attuned, heard = h,
        class = (t and t.class ~= "UNKNOWN" and t.class) or h.class, level = (t and tonumber(t.level)) or h.level,
    }
end

-- Attune steps AGGRESSION uses (raid final steps and reputation steps).
M.ATTUNE_KEYS = {}
for _, raid in ipairs(M.RAIDS) do for _, k in ipairs(raid.endStep or {}) do M.ATTUNE_KEYS[k] = true end end
for _, rep in ipairs(M.REPS) do for _, a in ipairs(rep.attune or {}) do M.ATTUNE_KEYS[a[1]] = true end end

local ATTUNE_PREFIX = "Attune_Channel"
M.ATTUNE_PREFIX = ATTUNE_PREFIX
-- Every survey makes each online Attune user whisper back all their completed steps, so
-- only one AGGRESSION user surveys on its own, every 30 minutes; the result is shared.
local SURVEY_EVERY = 1800
local replies = {}   -- sender -> { done = {}, t } while a survey reply is arriving

local function Split(text)
    local out = {}
    for part in (text .. "|"):gmatch("(.-)|") do out[#out + 1] = part end
    return out
end

-- Asks every online Attune user in the guild for their data, exactly like Attune's own
-- silent guild survey (they see no message). force = the Refresh button (once a minute).
function M:AttuneSurvey(force)
    if not IsInGuild() or ns.Comm:InLockdown() then return false end
    -- With both copies loaded, the live copy asks (replies reach both copies anyway).
    if ns.DeferToLive("attunements") then return false end
    if not force and not ns.Comm:IAmResponder() then return false end
    local now = U.Now()
    if self.lastSurvey and now - self.lastSurvey < (force and 60 or SURVEY_EVERY) then return false end
    self.lastSurvey = now
    local send = C_ChatInfo and C_ChatInfo.SendAddonMessage or SendAddonMessage
    if not send then return false end
    local ok = pcall(send, ATTUNE_PREFIX, "SILENTSURVEY", "GUILD")
    return ok
end

function M:OnAttuneMessage(text, dist, sender)
    if ns.IsSecret(text) or ns.IsSecret(sender) or type(text) ~= "string" then return end
    sender = ns.FullName(sender)
    if not sender or sender == ns.Me() then return end
    local d = Split(text)
    local name, tag = ns.FullName(d[1]), d[2]
    -- Only accept a player's data from that player (Attune puts the name in the message),
    -- and only from guild members.
    if not name or name ~= sender or not tag or not ns.Guild:Get(name) then return end
    local now = U.Now()
    -- Replies that never finished (player logged off mid-reply) are forgotten.
    for n, r in pairs(replies) do if now - r.t > 120 then replies[n] = nil end end
    local changed = false
    if tag == "TOON" then
        local fields = { class = d[4] ~= "" and d[4] or nil, level = tonumber(d[6]) }
        if dist == "WHISPER" then replies[name] = { done = {}, t = now, fields = fields }
        else changed = self:AddHeard(name, fields) end
    elseif tag == "DONE" and dist == "WHISPER" then
        local r = replies[name]
        if not r then r = { done = {}, t = now } replies[name] = r end
        if M.ATTUNE_KEYS[d[3] or ""] then r.done[d[3]] = 1 end
    elseif tag == "OVER" and dist == "WHISPER" then
        local r = replies[name]
        replies[name] = nil
        if not r then return end
        local fields = r.fields or {}
        fields.complete = true
        changed = self:AddHeard(name, fields, r.done)
    elseif tag == "SILENTDONE" and dist == "GUILD" then
        -- A step just completed: adds to what we know, never removes anything.
        if not M.ATTUNE_KEYS[d[3] or ""] then return end
        changed = self:AddHeard(name, nil, { [d[3]] = 1 })
    end
    if changed then ns.Debounce("attune-heard", 2, function() M:Refresh() end) end
end

local function AttuneRaid(t, raid)
    if not t then return nil end
    local done = type(t.done) == "table" and t.done or {}
    for _, step in ipairs(raid.endStep or {}) do
        if done[step] then return true, 100 end
    end
    if #(raid.attune or {}) == 0 then return nil end
    local best
    for _, id in ipairs(raid.attune) do
        local pct = type(t.attuned) == "table" and tonumber(t.attuned[id])
        if pct then best = math.max(best or 0, pct) end
    end
    if best == nil then return nil end
    return best >= 100, best
end

-- Minimum standing implied by Attune's completed reputation steps.
local function AttuneRep(t, rep)
    if not t or not rep.attune or type(t.done) ~= "table" then return nil end
    for _, a in ipairs(rep.attune) do
        if t.done[a[1]] then return a[2] end
    end
    return nil
end

---------------------------------------------------------------------------
-- Own scan
---------------------------------------------------------------------------
local function QuestDone(id)
    if C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted then
        local ok, done = pcall(C_QuestLog.IsQuestFlaggedCompleted, id)
        return ok and ns.Clean(done, false) and true or false
    elseif IsQuestFlaggedCompleted then
        return IsQuestFlaggedCompleted(id) and true or false
    end
    return false
end

function M:Detect(raid)
    for _, q in ipairs(raid.quests or {}) do if QuestDone(q) then return true end end
    for _, i in ipairs(raid.items or {}) do if P:ItemCount(i, true) > 0 then return true end end
    return false
end

-- Standing, progress within the standing and its size.
function M:ReadReputation(id)
    if C_Reputation and C_Reputation.GetFactionDataByID then
        local ok, data = pcall(C_Reputation.GetFactionDataByID, id)
        if ok and type(data) == "table" and ns.Clean(data.reaction) then
            local lo = ns.Clean(data.currentReactionThreshold, 0) or 0
            local hi = ns.Clean(data.nextReactionThreshold, lo) or lo
            local cur = ns.Clean(data.currentStanding, lo) or lo
            return { ns.Clean(data.reaction), math.max(0, cur - lo), math.max(0, hi - lo) }
        end
    end
    if GetFactionInfoByID then
        local ok, _, _, standing, barMin, barMax, barValue = pcall(GetFactionInfoByID, id)
        if ok and ns.Clean(standing) then
            barMin, barMax, barValue = ns.Clean(barMin, 0) or 0, ns.Clean(barMax, 0) or 0, ns.Clean(barValue, 0) or 0
            return { ns.Clean(standing), math.max(0, barValue - barMin), math.max(0, barMax - barMin) }
        end
    end
    return nil
end

function M:Scan()
    local me = ns.Me()
    local cur = Sync:Get("prog", me)
    local rec = { id = me, att = {}, rep = {}, ap = nil }
    for _, raid in ipairs(self.RAIDS) do rec.att[raid.key] = self:Detect(raid) end
    for _, r in ipairs(self.REPS) do
        local v = self:ReadReputation(r.id)
        if v then rec.rep[r.id] = v end
    end
    -- Share my own Attune percentages too.
    local t = self:AttuneToon(me)
    if t then
        rec.ap = {}
        for _, raid in ipairs(self.RAIDS) do
            local done, pct = AttuneRaid(t, raid)
            if pct then rec.ap[raid.key] = done and 100 or pct end
        end
    end
    rec.class, rec.level = P.class, UnitLevel("player")
    -- Compare contents (not serialized text: table order can differ for equal tables).
    local changed = not cur or not U.Equal(cur.att or {}, rec.att) or not U.Equal(cur.rep or {}, rec.rep)
        or not U.Equal(cur.ap or {}, rec.ap or {}) or cur.level ~= rec.level
    if changed then Sync:Put("prog", rec) end
    self.scanned = U.Now()
    return rec
end

function M:OnEnable()
    local reg = C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix or RegisterAddonMessagePrefix
    if reg then pcall(reg, ATTUNE_PREFIX) end
    self:RegisterEvent("CHAT_MSG_ADDON", function(_, _, prefix, text, dist, sender)
        if prefix == ATTUNE_PREFIX then ns.Try("attune-msg", M.OnAttuneMessage, M, text, dist, sender) end
    end)
    ns.On(self, "SYNC_BOUND", function() ns.After(40, function() M:AttuneSurvey() end) end)
    if ns.Sync.guildBucket then ns.After(40, function() M:AttuneSurvey() end) end
    ns.Ticker(300, function() M:AttuneSurvey() end)
    local function rescan() ns.Debounce("attscan", 5, function() M:Scan() M:Refresh() end) end
    self:RegisterEvent("QUEST_TURNED_IN", rescan)
    self:RegisterEvent("UPDATE_FACTION", rescan)
    self:RegisterEvent("PLAYER_LEVEL_UP", rescan)
    self:RegisterEvent("BANKFRAME_OPENED", rescan)
    ns.On(self, "SYNC_BOUND", function() ns.After(15, function() M:Scan() end) end)
    if ns.Sync.guildBucket then ns.After(15, function() M:Scan() end) end
end

ns.On(M, "STORE_CHANGED", function(_, store) if store == "prog" or store == "attheard" or store == "*" then M:Refresh() end end)

---------------------------------------------------------------------------
-- Combined view per member
-- raid state: { state = "done" | "progress" | "unknown", pct, src }
-- rep state:  { standing, cur, max, min = true when only a minimum is known, src }
---------------------------------------------------------------------------
function M:RaidState(prog, toon, raid)
    local srcs = {}
    local done, pct = false, nil
    if prog and prog.att and prog.att[raid.key] ~= nil then
        srcs[#srcs + 1] = "AGGRESSION"
        if prog.att[raid.key] then done = true end
    end
    if prog and prog.ap and prog.ap[raid.key] then
        pct = prog.ap[raid.key]
        if pct >= 100 then done = true end
        if not U.Contains(srcs, "Attune") then srcs[#srcs + 1] = "Attune" end
    end
    if toon then
        local d, p = AttuneRaid(toon, raid)
        if d ~= nil then
            if d then done = true end
            if p then pct = math.max(pct or 0, p) end
            if not U.Contains(srcs, "Attune") then srcs[#srcs + 1] = "Attune" end
        end
    end
    if #srcs == 0 then return { state = "unknown" } end
    if done then return { state = "done", pct = 100, src = table.concat(srcs, " + ") } end
    return { state = "progress", pct = pct, src = table.concat(srcs, " + ") }
end

function M:RepState(prog, toon, rep)
    local v = prog and prog.rep and prog.rep[rep.id]
    if type(v) == "number" then v = { v } end
    if type(v) == "table" and v[1] then
        return { standing = v[1], cur = v[2], max = v[3], src = "AGGRESSION" }
    end
    local min = AttuneRep(toon, rep)
    if min then return { standing = min, min = true, src = "Attune" } end
    return nil
end

function M:Rows()
    local rows = {}
    local seen = {}
    local function add(name, m)
        if seen[name] then return end
        seen[name] = true
        local prog = Sync:Get("prog", name)
        local toon = self:AttuneToon(name)
        local row = {
            id = name, name = name,
            class = (m and m.class) or (prog and prog.class) or (toon and toon.class ~= "UNKNOWN" and toon.class) or nil,
            level = (m and m.level and m.level > 0 and m.level) or (prog and prog.level) or (toon and tonumber(toon.level)) or 0,
            online = ns.Guild:IsOnline(name), raids = {}, reps = {}, hasData = (prog ~= nil or toon ~= nil),
            sources = {},
        }
        if prog then row.sources[#row.sources + 1] = "AGGRESSION" end
        if toon then row.sources[#row.sources + 1] = "Attune" end
        for _, raid in ipairs(self.RAIDS) do row.raids[raid.key] = self:RaidState(prog, toon, raid) end
        for _, rep in ipairs(self.REPS) do row.reps[rep.id] = self:RepState(prog, toon, rep) end
        rows[#rows + 1] = row
    end
    for name, m in pairs(ns.Guild.members) do add(name, m) end
    if not IsInGuild() then add(ns.Me(), nil) end
    return rows
end

function M:Has(name, raidKey)
    for _, raid in ipairs(self.RAIDS) do
        if raid.key == raidKey then
            local s = self:RaidState(Sync:Get("prog", ns.FullName(name) or ""), self:AttuneToon(name), raid)
            if s.state == "unknown" then return nil end
            return s.state == "done"
        end
    end
end

---------------------------------------------------------------------------
-- UI
---------------------------------------------------------------------------
-- Attuned / Not Attuned / Unknown. Unknown is never shown as Not Attuned.
local function RaidCell(s)
    if s.state == "done" then return "Attuned", "good" end
    if s.state == "unknown" then return "Unknown", "faint" end
    if s.pct and s.pct > 0 then return "Not Attuned (" .. s.pct .. "%)", "orange" end
    return "Not Attuned", "bad"
end

local function RaidSort(s)
    if s.state == "done" then return 200 end
    if s.state == "unknown" then return -1 end
    return s.pct or 0
end

local function RepCell(s)
    if not s then return "Unknown", "faint" end
    local name = STANDING[s.standing] or "?"
    return name .. (s.min and s.standing < 8 and "+" or ""), STANDING_COLOR[s.standing] or "text"
end

function M:BuildPage(page)
    local bar = UI:Toolbar(page, 26)
    bar:SetPoint("TOPLEFT", 0, 0)
    bar:SetPoint("TOPRIGHT", 0, 0)
    page.view = UI:SubTabs(bar, { { key = "raids", text = "Raids" }, { key = "reps", text = "Reputations" } }, function(key)
        page.mode = key
        if page.raidTable then
            page.raidTable:SetShown(key == "raids")
            page.repTable:SetShown(key == "reps")
            M:RefreshPage(page)
        end
    end)
    bar:Add(page.view)
    page.search = bar:Add(UI:SearchBox(bar, 160, function() M:RefreshPage(page) end, "Search member"), 18)
    page.only60 = bar:Add(UI:Check(bar, "Level 60 only", true, function() M:RefreshPage(page) end), 10)
    page.onlineOnly = bar:Add(UI:Check(bar, "Online only", false, function() M:RefreshPage(page) end), 6)
    page.count = bar:AddRight(UI:Text(bar, "", "smallHighlight", nil, "RIGHT"))

    local function nameCol()
        return { key = "name", title = "Member", width = 140, render = function(r) return ns.ColorName(r.name, r.class) end }
    end
    local function levelCol()
        return { key = "level", title = "Level", width = 46, align = "CENTER", render = function(r)
            return r.level > 0 and r.level or "?", r.level >= 60 and "text" or "muted"
        end }
    end
    local function tooltip(r)
        local lines = {}
        for _, raid in ipairs(M.RAIDS) do
            local s = r.raids[raid.key]
            local text, color = RaidCell(s)
            lines[#lines + 1] = { raid.name, T:Wrap(type(color) == "string" and color or "text", text) .. (s.src and ("  |cff808080" .. s.src .. "|r") or "") }
        end
        lines[#lines + 1] = " "
        for _, rep in ipairs(M.REPS) do
            local s = r.reps[rep.id]
            local text = RepCell(s)
            if s and s.max and s.max > 0 then text = text .. string.format(" %d/%d", s.cur or 0, s.max) end
            lines[#lines + 1] = { rep.name, text }
        end
        lines[#lines + 1] = " "
        lines[#lines + 1] = #r.sources > 0 and ("|cff808080Data from: " .. table.concat(r.sources, ", ") .. "|r")
            or "|cff808080No data yet: no reply from this member's AGGRESSION or Attune addon.|r"
        return ns.Short(r.name), lines
    end
    local function menu(r)
        if ns.IsMe(r.name) or not r.online then return nil end
        return { { text = ns.Short(r.name), isTitle = true },
            { text = "Whisper", func = function() ns.Whisper(r.name) end },
            { text = "Invite to group", func = function() ns.Invite(r.name) end } }
    end

    local raidCols = { nameCol(), levelCol() }
    for _, raid in ipairs(self.RAIDS) do
        raidCols[#raidCols + 1] = { key = raid.key, title = raid.name, flex = 1, align = "CENTER",
            render = function(r) return RaidCell(r.raids[raid.key]) end,
            sort = function(r) return RaidSort(r.raids[raid.key]) end }
    end
    page.raidTable = UI:Table(page, raidCols, { defaultSort = "name", tooltip = tooltip, menu = menu,
        emptyText = "No guild members match these filters." })

    local repCols = { nameCol(), levelCol() }
    for _, rep in ipairs(self.REPS) do
        repCols[#repCols + 1] = { key = "r" .. rep.id, title = rep.short, flex = 1, align = "CENTER",
            render = function(r) return RepCell(r.reps[rep.id]) end,
            sort = function(r) local s = r.reps[rep.id] return s and (s.standing * 100000 + (s.cur or 0)) or -1 end }
    end
    page.repTable = UI:Table(page, repCols, { defaultSort = "name", tooltip = tooltip, menu = menu,
        emptyText = "No guild members match these filters." })

    for _, t in ipairs({ page.raidTable, page.repTable }) do
        t:SetPoint("TOPLEFT", 0, -32)
        t:SetPoint("BOTTOMRIGHT", 0, 30)
    end
    page.repTable:Hide()

    page.legend = UI:Text(page, "", "smallHighlight")
    page.legend:SetPoint("BOTTOMLEFT", 2, 8)
    page.legend:SetPoint("BOTTOMRIGHT", -104, 8)
    -- Where the data comes from: on hover, so the footer stays one line.
    local hit = CreateFrame("Frame", nil, page)
    hit:SetPoint("BOTTOMLEFT", 0, 2)
    hit:SetPoint("BOTTOMRIGHT", -104, 2)
    hit:SetHeight(22)
    hit:EnableMouse(true)
    UI:Tooltip(hit, function() return "Where this comes from", page.sourceLines end)
    local rescan = UI:Button(page, "Refresh", 96, 22, function() M:Scan() M:AttuneSurvey(true) M:RefreshPage(page) end)
    rescan:SetPoint("BOTTOMRIGHT", 0, 2)
    UI:Tooltip(rescan, "Refresh", { "Checks your own attunement quests and reputations and shares them with the guild.",
        "Also asks guild members who use the Attune addon for their attunements (they see no message). Replies arrive over the next few seconds." })
    page.mode = "raids"
    page.view:Select("raids")
end

function M:RefreshPage(page)
    local q = page.search:GetValue()
    local only60, onlineOnly = page.only60:GetValue(), page.onlineOnly:GetValue()
    local rows = self:Rows()
    local filtered = {}
    local stats, known = {}, 0
    for _, r in ipairs(rows) do
        if (not only60 or r.level >= 60) and (not onlineOnly or r.online) and (q == "" or U.Match(r.name, q)) then
            filtered[#filtered + 1] = r
            if r.hasData then known = known + 1 end
            for _, raid in ipairs(self.RAIDS) do
                if r.raids[raid.key].state == "done" then stats[raid.key] = (stats[raid.key] or 0) + 1 end
            end
        end
    end
    page.raidTable:SetData(filtered)
    page.repTable:SetData(filtered)
    page.count:SetText(string.format("%d members, %d with data", #filtered, known))
    local n = 0
    for _, r in ipairs(rows) do if U.Contains(r.sources, "Attune") then n = n + 1 end end
    page.sourceLines = {
        string.format("AGGRESSION users, and %d guild member%s with the Attune addon%s.", n, n == 1 and "" or "s",
            self:AttuneLoaded() and " (incl. your Attune data)" or ""),
        "Unknown: no data from this member yet.",
        "Honored+ and the like: Attune only knows the minimum standing.",
    }
    local text
    if page.mode == "reps" then
        text = "Standing as reported by the member."
    else
        local parts = {}
        for _, raid in ipairs(self.RAIDS) do parts[#parts + 1] = raid.short .. " " .. (stats[raid.key] or 0) end
        text = T:Wrap("good", "Attuned:") .. " " .. table.concat(parts, "  ")
    end
    page.legend:SetText(text .. "     " .. T:Wrap("faint", "Hover for data sources."))
    self:AttuneSurvey()
end
