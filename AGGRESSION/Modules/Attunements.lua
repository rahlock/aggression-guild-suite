-- AGGRESSION :: Modules/Attunements.lua
-- Guild > Progression: who can raid what this week. Onyxia attunement and the weekly raid
-- lockouts of every member, plus the raid factions that matter (in the row tooltip).
--
-- Lockouts come from the game (GetSavedInstanceInfo) on each member's own client and are
-- shared in their "prog" record. They are read and sent outside instances only (WoW Forever
-- blocks addon messages inside). A member who hasn't reported any is Unknown, never Free.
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
    title = "Progression", icon = "Interface\\Icons\\INV_Misc_Key_14", order = 20, core = true,
})
ns.Attunements = M

local V = Sync.V
Sync:DefineStore("prog", { scope = "guild", idIsOwner = true,
    fields = {
        att = V.map(V.str(20), V.bool, 20), rep = V.map(V.key, V.list(V.num, 3), 20),
        ap = V.map(V.str(20), V.num, 20), class = V.str(20), level = V.num,
        -- Active lockouts: [instance map id] = { expiry (server time), bosses killed, bosses }, and
        -- when they were last read. Room for more values, so a later version can add some without
        -- this one refusing the whole record.
        raids = V.map(V.num, V.list(V.num, 8), 20), raidsAt = V.num,
    },
    authority = function(sender, new) return new.id == sender end })

-- Raid columns. quests: completing any counts; items: owning any counts.
-- attune: Attune addon IDs (any complete counts); endStep: Attune "End" step keys.
-- hidden: not released on WoW Forever yet. Not shown, but still scanned and shared, so older
-- versions keep working and the raid only needs this flag removed when it opens.
M.RAIDS = {
    { key = "mc", hidden = true, name = "Molten Core", short = "MC", quests = { 7848 }, attune = {}, endStep = { "20-50" },
        guide = "Quest 'Attunement to the Core' from Lothos Riftwaker at the Molten Core portal in Blackrock Mountain: bring him a Core Fragment from Blackrock Depths." },
    { key = "ony", name = "Onyxia", short = "Ony", quests = { 6502, 6602 }, items = { 16309 }, attune = { "30", "40" }, endStep = { "30-270", "40-270" },
        guide = "Drakefire Amulet. Alliance: Marshal Windsor / Great Masquerade chain. Horde: Warlord Rexxar's 'Blood of the Black Dragon Champion' chain." },
    { key = "bwl", hidden = true, name = "Blackwing Lair", short = "BWL", quests = { 7761 }, attune = { "50" }, endStep = { "50-70" },
        guide = "Loot Blackhand's Command from the Scarshield Quartermaster outside UBRS, then touch the orb at the Blackwing Lair entrance." },
    { key = "naxx", hidden = true, name = "Naxxramas", short = "Naxx", quests = { 9121, 9122, 9123 }, attune = { "60" }, endStep = { "60-90" },
        guide = "Reach Honored or better with the Argent Dawn and complete 'The Dread Citadel - Naxxramas' at Light's Hope Chapel." },
}

-- Raids with a weekly lockout. map: instance map id, the 14th value of GetSavedInstanceInfo
-- (249 seen in game; 2981 and 3052 come from other Forever addons, so the name counts too).
-- total: bosses, used when the game doesn't say.
M.LOCKS = {
    { key = "ony", map = 249, name = "Onyxia's Lair", short = "Onyxia", total = 1, attune = "ony" },
    { key = "hyjal", map = 2981, name = "Hyjal Summit", short = "Hyjal", total = 13 },
    { key = "barrow", map = 3052, name = "The Barrow Deeps", short = "Barrow Deeps", total = 8 },
}

-- Raid-relevant faction reputations. show: listed in the row tooltip.
M.REPS = {
    { id = 2819, name = "The Watchers", short = "Watchers", why = "The Barrow Deeps", show = true },
    { id = 529, show = true, name = "Argent Dawn", short = "Argent Dawn", why = "Naxxramas attunement",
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

---------------------------------------------------------------------------
-- Raid lockouts
---------------------------------------------------------------------------
local LONGEST = 15 * 86400      -- no lockout ends later than this (a week, extended by another)
local SAME = 600                -- expiry times this close are the same lockout (the clock jitters)
local REFRESH = 4 * 3600        -- how often an unchanged reading is confirmed to the guild
local STALE = 6 * 3600          -- online this long after the last reading: it no longer counts
local AHEAD = 600               -- clocks may differ this much; a later time isn't believed

local function Num(v)
    v = ns.Clean(v)
    return type(v) == "number" and v or nil
end

function M:SharesLocks() return ns.db.global.settings.shareLocks ~= false end

-- Addon messages are blocked inside, so nothing that can wait is sent from there.
local function InInstance()
    if not IsInInstance then return false end
    local inside, kind = IsInInstance()
    inside, kind = ns.Clean(inside), ns.Clean(kind)
    return inside and (kind == "raid" or kind == "party") and true or false
end

-- My active lockouts as the game lists them now, and how many entries it lists. The game keeps
-- expired ones in the list (reset 0, not locked); they don't count.
function M:ReadLocks()
    if not GetNumSavedInstances or not GetSavedInstanceInfo then return nil end
    local ok, n = pcall(GetNumSavedInstances)
    n = ok and Num(n)
    if not n then return nil end
    local out, now = {}, U.Now()
    for i = 1, n do
        local r = { pcall(GetSavedInstanceInfo, i) }
        -- r[1] is pcall's result, so value k of the function is r[k + 1].
        if not r[1] then return nil end
        local name, map, reset = ns.Clean(r[2]), Num(r[15]), Num(r[4])
        local locked, extended = ns.Clean(r[6]), ns.Clean(r[7])
        -- Anything hidden (secret in combat) makes the whole reading useless, not "free".
        if name == nil or not reset or locked == nil or extended == nil then return nil end
        local active = (locked or extended) and reset > 0
        for _, lock in ipairs(self.LOCKS) do
            if active and (map == lock.map or name == lock.name) then
                local killed = Num(r[13]) or 0
                if not out[lock.map] or killed > out[lock.map][2] then
                    out[lock.map] = { now + math.floor(reset), killed, Num(r[12]) or lock.total }
                end
            end
        end
    end
    return out, n
end

-- The newest reading known for my character: this PC's own, or the one in my shared record
-- (raided on another PC, or an older AGGRESSION there rewrote the record without it).
function M:MyLocks(cur)
    if not self:SharesLocks() then return nil end
    local own = ns.char.raidLocks
    if type(own) ~= "table" or type(own.raids) ~= "table" or type(own.at) ~= "number"
        or own.at > U.Now() + AHEAD then own = nil end
    if cur and cur.raidsAt and cur.raidsAt <= U.Now() + AHEAD and type(cur.raids) == "table" and (not own or cur.raidsAt > own.at) then
        return cur.raids, cur.raidsAt
    end
    if own then return own.raids, own.at end
end

-- Takes a reading and shares it if something changed or the last one is getting old.
function M:TakeLocks()
    if not self:SharesLocks() or InInstance() then return end
    if not Sync.guildBucket then return end
    local read, n = self:ReadLocks()
    if not read then return end
    -- The list can still be empty right after login. Believe that only when asked twice.
    if n == 0 and not self.emptyLocks then
        self.emptyLocks = true
        ns.After(20, function() M:RequestLocks() end)
        return
    end
    self.emptyLocks = nil
    local now = U.Now()
    local cur = Sync:Get("prog", ns.Me())
    local old, at = self:MyLocks(cur)
    for map, o in pairs(old or {}) do
        local left = type(o) == "table" and tonumber(o[1]) or 0
        if left > now and left < now + LONGEST then
            local r = read[map]
            -- A lockout never ends early, so a missing one means an incomplete answer.
            if not r then
                if left > now + SAME then read[map] = U.Copy(o) end
            elseif math.abs(r[1] - left) < SAME then
                r[1], r[2] = left, math.max(r[2], tonumber(o[2]) or 0)
            end
        end
    end
    -- After a raid also when nothing changed: others don't count a reading from before it.
    local changed = not at or ns.char.wasInRaid or not U.Equal(read, old or {})
    ns.char.wasInRaid = nil
    if changed or now - at >= REFRESH then ns.char.raidLocks = { raids = read, at = now } end
    -- Also when only the shared record is behind this PC's reading.
    if changed or now - at >= REFRESH or not cur or cur.raidsAt ~= at then
        self:Scan()
        self:Refresh()
    end
end

-- Asks the server for my lockouts; the answer comes with UPDATE_INSTANCE_INFO. Other addons
-- ask too, so that event only counts while one of ours is open.
function M:RequestLocks()
    if not RequestRaidInfo or not self:SharesLocks() or InInstance() then return end
    self.locksAsked = true
    pcall(RequestRaidInfo)
end

function M:SetShareLocks(on)
    ns.db.global.settings.shareLocks = on and true or false
    if not on then ns.char.raidLocks = nil end
    self:Scan()
    self:RequestLocks()
    self:Refresh()
end

function M:Scan()
    local me = ns.Me()
    local cur = Sync:Get("prog", me)
    local rec = { id = me, att = {}, rep = {}, ap = nil }
    local raids, raidsAt = self:MyLocks(cur)
    if raids then rec.raids, rec.raidsAt = U.Copy(raids), raidsAt end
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
        or cur.raidsAt ~= rec.raidsAt or not U.Equal(cur.raids or {}, rec.raids or {})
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
    -- Raids and dungeons give reputation with every kill: share it once, after leaving.
    self:RegisterEvent("UPDATE_FACTION", function()
        if InInstance() then M.repWaiting = true else rescan() end
    end)
    -- Lockouts: after login, after leaving an instance, and now and then in between. Spread
    -- out, so a raid that leaves together doesn't send together.
    local function askSoon()
        ns.Debounce("locks-ask", 5 + math.random(0, 20), function() M:RequestLocks() end)
    end
    self:RegisterEvent("PLAYER_ENTERING_WORLD", function()
        if InInstance() then
            local _, kind = IsInInstance()
            if ns.Clean(kind) == "raid" then ns.char.wasInRaid = true end
            return
        end
        if M.repWaiting then M.repWaiting = nil rescan() end
        askSoon()
    end)
    self:RegisterEvent("UPDATE_INSTANCE_INFO", function()
        if not M.locksAsked then return end
        M.locksAsked = nil
        -- The list can fill in over a few events, so read it a little later.
        ns.Debounce("locks-read", 3, function() M:TakeLocks() end)
    end)
    ns.Ticker(1800, askSoon)
    ns.On(self, "SYNC_BOUND", askSoon)
    if ns.Sync.guildBucket then askSoon() end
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

-- A member's lockout for a raid. These values come from other players, so nothing is trusted:
-- { state = "locked", killed, total, expiry } | { state = "free" } | { state = "unknown" }
-- lastOnline: when the guild roster last saw them (nil when it doesn't say). Someone who was
-- online well after their last reading may have raided since, so an old "free" doesn't count.
-- inRaid: when the roster last showed them inside this raid. They can't report from in there,
-- and may log out in it.
function M:LockState(prog, lock, lastOnline, inRaid)
    local now = U.Now()
    local at = prog and tonumber(prog.raidsAt)
    if not at or at > now + AHEAD or type(prog.raids) ~= "table" then return { state = "unknown" } end
    local r = prog.raids[lock.map]
    local expiry = type(r) == "table" and tonumber(r[1])
    if expiry and expiry > now then
        if expiry > now + LONGEST then return { state = "unknown" } end
        local total = math.floor(tonumber(r[3]) or 0)
        if total < 1 or total > 40 then total = lock.total end
        return { state = "locked", expiry = expiry, total = total,
            killed = U.Clamp(math.floor(tonumber(r[2]) or 0), 0, total) }
    end
    -- 120 s: the roster can still show the raid just after they left and reported.
    if (lastOnline or now) > at + STALE or (inRaid and inRaid > at + 120) then return { state = "unknown" } end
    return { state = "free" }
end

-- Remembers when the guild roster showed members inside a raid. It keeps the last zone of
-- members who are offline, so this also catches someone who logged out in there.
local function NoThe(s) return (s:gsub("^The ", "")) end
function M:NoteRaiders()
    local meta = Sync:Meta()
    if not meta then return end
    meta.inRaid = meta.inRaid or {}
    local now = U.Now()
    for _, lock in ipairs(self.LOCKS) do
        local seen = meta.inRaid[lock.key] or {}
        meta.inRaid[lock.key] = seen
        for name, at in pairs(seen) do
            if now - at > LONGEST then seen[name] = nil end
        end
        for name, m in pairs(ns.Guild.members) do
            if m.zone and m.lastOnline and NoThe(m.zone) == NoThe(lock.name) and now - m.lastOnline < LONGEST then
                seen[name] = math.max(seen[name] or 0, m.lastOnline)
            end
        end
    end
end
ns.On(M, "ROSTER_UPDATED", function() M:NoteRaiders() end)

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
            online = ns.Guild:IsOnline(name), raids = {}, reps = {}, locks = {}, hasData = (prog ~= nil or toon ~= nil),
            sources = {},
        }
        if prog then row.sources[#row.sources + 1] = "AGGRESSION" end
        if toon then row.sources[#row.sources + 1] = "Attune" end
        for _, raid in ipairs(self.RAIDS) do row.raids[raid.key] = self:RaidState(prog, toon, raid) end
        for _, rep in ipairs(self.REPS) do row.reps[rep.id] = self:RepState(prog, toon, rep) end
        local inRaid = (Sync:Meta() or {}).inRaid or {}
        for _, lock in ipairs(self.LOCKS) do
            row.locks[lock.key] = self:LockState(prog, lock, m and m.lastOnline, (inRaid[lock.key] or {})[name])
        end
        local at = prog and tonumber(prog.raidsAt)
        row.checked = at and at <= U.Now() + AHEAD and at > 0 and at or nil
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

-- Free / 5/9 killed / Cleared / Unknown. Members below 60 can't enter these raids.
local function LockCell(r, lock)
    local s = r.locks[lock.key]
    if s.state == "locked" then
        if s.killed >= s.total then return "Cleared", "muted" end
        if s.killed == 0 then return "Locked", "orange" end
        return s.killed .. "/" .. s.total .. " killed", "orange"
    end
    if r.level > 0 and r.level < 60 then return "-", "faint" end
    if s.state == "free" and r.level >= 60 then return "Free", "good" end
    return "Unknown", "faint"
end

local function LockSort(r, lock)
    local s = r.locks[lock.key]
    if s.state == "locked" then return 100 + s.killed end
    if r.level < 60 or s.state ~= "free" then return -1 end
    return 1000
end

-- Can this member join the raid now? Only a clear yes counts.
local function IsFree(r, lock)
    return r.level >= 60 and r.locks[lock.key].state == "free"
        and (not lock.attune or r.raids[lock.attune].state == "done")
end
M.IsFree = IsFree

-- Onyxia: attunement first, then the lockout. A lockout proves the attunement.
local function AttunedCell(r, lock)
    local a, s = r.raids[lock.attune], r.locks[lock.key]
    if s.state == "locked" then return "Attuned, " .. (s.killed > 0 and "killed" or "locked"), "muted" end
    if a.state ~= "done" then return RaidCell(a) end
    if s.state == "free" and r.level >= 60 then return "Attuned, free", "good" end
    return "Attuned", "text"
end

local function AttunedSort(r, lock)
    local a, s = r.raids[lock.attune], r.locks[lock.key]
    if s.state == "locked" then return 300 end
    if a.state == "done" then return s.state == "free" and r.level >= 60 and 500 or 400 end
    if a.state == "unknown" then return -1 end
    return a.pct or 0
end

local function RepCell(s)
    if not s then return "Unknown", "faint" end
    local name = STANDING[s.standing] or "?"
    return name .. (s.min and s.standing < 8 and "+" or ""), STANDING_COLOR[s.standing] or "text"
end

M.FILTERS = { { value = "all", text = "Everyone" }, { value = "needony", text = "Needs Onyxia attunement" } }
for _, lock in ipairs(M.LOCKS) do
    M.FILTERS[#M.FILTERS + 1] = { value = lock.key, text = "Free for " .. lock.short, lock = lock }
end

local function PassesFilter(r, value)
    if value == "needony" then
        return r.raids.ony.state == "progress" and r.locks.ony.state ~= "locked"
    end
    for _, f in ipairs(M.FILTERS) do
        if f.value == value and f.lock then return IsFree(r, f.lock) end
    end
    return true
end

function M:BuildPage(page)
    local bar = UI:Toolbar(page, 26)
    bar:SetPoint("TOPLEFT", 0, 0)
    bar:SetPoint("TOPRIGHT", 0, 0)
    bar:Add(UI:Label(bar, "Show"))
    page.filter = bar:Add(UI:Dropdown(bar, 170, self.FILTERS, "all", function() M:RefreshPage(page) end), 10)
    page.search = bar:Add(UI:SearchBox(bar, 140, function() M:RefreshPage(page) end, "Search member"), 18)
    page.only60 = bar:Add(UI:Check(bar, "Level 60 only", true, function() M:RefreshPage(page) end), 10)
    page.onlineOnly = bar:Add(UI:Check(bar, "Online only", false, function() M:RefreshPage(page) end), 6)
    page.count = bar:AddRight(UI:Text(bar, "", "smallHighlight", nil, "RIGHT"))

    local function tooltip(r)
        local lines = {}
        local function add(name, text, color, note)
            lines[#lines + 1] = { name, T:Wrap(type(color) == "string" and color or "text", text) .. (note and ("  |cff808080" .. note .. "|r") or "") }
        end
        for _, raid in ipairs(M.RAIDS) do
            if not raid.hidden then
                local s = r.raids[raid.key]
                local text, color = RaidCell(s)
                add(raid.name .. " attunement", text, color, s.src)
            end
        end
        for _, lock in ipairs(M.LOCKS) do
            local s = r.locks[lock.key]
            local text, color = LockCell(r, lock)
            add(lock.name, text, color, s.expiry and ("resets in " .. M.TimeLeft(s.expiry)))
        end
        for _, rep in ipairs(M.REPS) do
            local s = rep.show and r.reps[rep.id]
            if s then
                local text = RepCell(s)
                if s.max and s.max > 0 then text = text .. string.format(" %d/%d", s.cur or 0, s.max) end
                lines[#lines + 1] = { rep.name, text }
            end
        end
        lines[#lines + 1] = " "
        if r.checked then
            lines[#lines + 1] = "|cff808080Lockouts checked " .. U.FormatAgo(r.checked) .. ".|r"
        elseif r.hasData then
            lines[#lines + 1] = "|cff808080Lockouts not shared: an older AGGRESSION, only Attune, or sharing is off.|r"
        else
            lines[#lines + 1] = "|cff808080No data yet: no reply from this member's AGGRESSION or Attune addon.|r"
        end
        return ns.Short(r.name), lines
    end
    local function menu(r)
        if ns.IsMe(r.name) or not r.online then return nil end
        return { { text = ns.Short(r.name), isTitle = true },
            { text = "Whisper", func = function() ns.Whisper(r.name) end },
            { text = "Invite to group", func = function() ns.Invite(r.name) end } }
    end

    local cols = {
        { key = "name", title = "Member", width = 140, render = function(r) return ns.ColorName(r.name, r.class) end },
        { key = "level", title = "Level", width = 46, align = "CENTER", render = function(r)
            return r.level > 0 and r.level or "?", r.level >= 60 and "text" or "muted"
        end },
    }
    for _, lock in ipairs(self.LOCKS) do
        local cell, sort = lock.attune and AttunedCell or LockCell, lock.attune and AttunedSort or LockSort
        cols[#cols + 1] = { key = lock.key, title = lock.name, flex = 1, align = "CENTER",
            render = function(r) return cell(r, lock) end, sort = function(r) return sort(r, lock) end }
    end
    cols[#cols + 1] = { key = "checked", title = "Checked", width = 80, align = "CENTER",
        render = function(r) return r.checked and U.FormatAgo(r.checked) or "-", "faint" end,
        sort = function(r) return r.checked or 0 end }
    page.raidTable = UI:Table(page, cols, { defaultSort = "name", tooltip = tooltip, menu = menu,
        emptyText = "No guild members match these filters." })
    page.raidTable:SetPoint("TOPLEFT", 0, -32)
    page.raidTable:SetPoint("BOTTOMRIGHT", 0, 30)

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
    local rescan = UI:Button(page, "Refresh", 96, 22, function()
        M:Scan() M:RequestLocks() M:AttuneSurvey(true) M:RefreshPage(page)
    end)
    rescan:SetPoint("BOTTOMRIGHT", 0, 2)
    UI:Tooltip(rescan, "Refresh", { "Checks your own Onyxia attunement and raid lockouts and shares them with the guild.",
        "Also asks guild members who use the Attune addon for their attunements (they see no message). Replies arrive over the next few seconds." })
end

-- "3d 4h", "5h" or "20m".
function M.TimeLeft(when)
    local left = math.max(0, when - U.Now())
    if left >= 86400 then return string.format("%dd %dh", math.floor(left / 86400), math.floor(left % 86400 / 3600)) end
    if left >= 3600 then return math.floor(left / 3600) .. "h" end
    return math.max(1, math.floor(left / 60)) .. "m"
end

function M:RefreshPage(page)
    local q, show = page.search:GetValue(), page.filter:GetValue()
    local only60, onlineOnly = page.only60:GetValue(), page.onlineOnly:GetValue()
    local rows = self:Rows()
    local filtered = {}
    -- The summary is about every level 60, whatever the filters show.
    local sixty, sharing, attuned, attuneUsers, locked = 0, 0, 0, 0, {}
    for _, r in ipairs(rows) do
        if (not only60 or r.level >= 60) and (not onlineOnly or r.online) and (q == "" or U.Match(r.name, q))
            and PassesFilter(r, show) then
            filtered[#filtered + 1] = r
        end
        if U.Contains(r.sources, "Attune") then attuneUsers = attuneUsers + 1 end
        if r.level >= 60 then
            sixty = sixty + 1
            if r.checked then sharing = sharing + 1 end
            if r.raids.ony.state == "done" or r.locks.ony.state == "locked" then attuned = attuned + 1 end
            for _, lock in ipairs(self.LOCKS) do
                if r.locks[lock.key].state == "locked" then locked[lock.key] = (locked[lock.key] or 0) + 1 end
            end
        end
    end
    page.raidTable:SetData(filtered)
    page.count:SetText(#filtered == 1 and "1 member" or #filtered .. " members")
    page.sourceLines = {
        "Lockouts: AGGRESSION users, from the game's own raid list. Free means free when last checked.",
        string.format("Onyxia attunement: AGGRESSION users, and %d guild member%s with the Attune addon%s.",
            attuneUsers, attuneUsers == 1 and "" or "s", self:AttuneLoaded() and " (incl. your Attune data)" or ""),
        "Unknown: not shared yet, or they were online well after the last check.",
        "You can stop sharing your lockouts in Options.",
    }
    local parts = {}
    for _, lock in ipairs(self.LOCKS) do parts[#parts + 1] = lock.short .. " " .. (locked[lock.key] or 0) end
    page.legend:SetText(T:Wrap("good", "Attuned to Onyxia:") .. " " .. attuned
        .. "     " .. T:Wrap("orange", "Locked:") .. " " .. table.concat(parts, "  ")
        .. "     " .. T:Wrap("faint", string.format("%d of %d level 60s share lockouts", sharing, sixty)))
    self:AttuneSurvey()
end
