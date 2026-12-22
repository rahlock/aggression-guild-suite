-- AGGRESSION :: Modules/Attunements.lua
-- Guild > Progression: who can raid what this week. Onyxia attunement and the weekly raid
-- lockouts of every member, plus the raid factions that matter (in the row tooltip).
--
-- Lockouts come from the game (GetSavedInstanceInfo) on each member's own client and are
-- shared in their "prog" record. They are read and sent outside instances only (WoW Forever
-- blocks addon messages inside). A member who hasn't reported any is Unknown, never Free.
-- The game only tells an addon about its own player, so for members without AGGRESSION the
-- raiders who have it note which guild members were there when a boss died ("raidseen").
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
        -- true: switched off in Options. Others then don't show lockouts they saw either.
        noLocks = V.bool,
    },
    authority = function(sender, new) return new.id == sender end })

-- What I saw in raids: id = me; raids: [instance map id] = { expiry of the lockout, bosses, time
-- of the last kill }; seen: [guild member] = { [map id] = bosses killed while they were there }.
-- One raider's record is enough, so it is only sent when it adds something (PublishSeen).
Sync:DefineStore("raidseen", { scope = "guild", maxAge = 15 * 86400, idIsOwner = true,
    fields = { raids = V.map(V.num, V.list(V.num, 8), 20), seen = V.map(V.name, V.map(V.num, V.num, 20), 120) },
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

-- The switch in Options. On a new PC the choice made elsewhere is still in my shared record.
function M:SharesLocks()
    local settings = ns.db.global.settings
    if settings.shareLocks == nil and Sync.guildBucket then
        local cur = Sync:Get("prog", ns.Me())
        if cur and cur.noLocks then settings.shareLocks = false end
    end
    return settings.shareLocks ~= false
end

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
    -- Kills noted before my last lockout ended belong to that one, not to the new one.
    local ends = ns.char.raidEnds or {}
    ns.char.raidEnds = ends
    for map, r in pairs(read) do
        if ends[map] and ends[map] <= now then
            for _, kills in pairs(ns.char.raidKills and ns.char.raidKills[map] or {}) do
                for encounter, at in pairs(kills) do if at <= ends[map] then kills[encounter] = nil end end
            end
        end
        ends[map] = r[1]
    end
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
    -- Well spread out: the first raider's record usually makes the others' unnecessary.
    if next(ns.char.raidKills or {}) then
        ns.Debounce("raid-seen", 10 + math.random(0, 110), function() M:PublishSeen() end)
    end
end

-- Asks the server for my lockouts; the answer comes with UPDATE_INSTANCE_INFO. Other addons
-- ask too, so that event only counts while one of ours is open.
function M:RequestLocks()
    if not RequestRaidInfo or not self:SharesLocks() or InInstance() then return end
    self.locksAsked = true
    pcall(RequestRaidInfo)
end

-- A boss total from another client: ours unless it says there are more.
local function Bosses(total, lock)
    total = math.floor(tonumber(total) or 0)
    return total > lock.total and total <= 40 and total or lock.total
end

-- A boss died: note which guild members were in the raid with me. Kept on this PC until I am
-- outside and know when the lockout ends. ns.char.raidKills[map][name][encounter] = time.
function M:NoteKill(encounter)
    encounter = Num(encounter)
    if not encounter or not self:SharesLocks() or not IsInRaid() or not InInstance() or not GetInstanceInfo then return end
    local info = { pcall(GetInstanceInfo) }
    if not info[1] then return end
    local name, map = ns.Clean(info[2]), Num(info[9])
    local lock
    for _, l in ipairs(self.LOCKS) do if map == l.map or name == l.name then lock = l end end
    if not lock then return end
    -- Someone can be in the raid group but not in the raid: compare the zone with mine.
    local here, zones = nil, {}
    for i = 1, GetNumGroupMembers() or 0 do
        local _, _, _, _, _, _, zone, online = GetRaidRosterInfo(i)
        zone = ns.Clean(zone)
        local who = ns.UnitFullName("raid" .. i)
        if who and zone and zone ~= "" and ns.Clean(online) then
            zones[who] = zone
            if ns.IsMe(who) then here = zone end
        end
    end
    if not here then return end
    local kills = ns.char.raidKills or {}
    ns.char.raidKills = kills
    kills[lock.map] = kills[lock.map] or {}
    for who, zone in pairs(zones) do
        if zone == here and not ns.IsMe(who) and ns.Guild.members[who] then
            local k = kills[lock.map][who] or {}
            kills[lock.map][who] = k
            k[encounter] = k[encounter] or U.Now()
        end
    end
end

-- Shares who I saw, once my own lockout says when it ends. Only when someone in it isn't known
-- to be locked yet, or with fewer kills.
function M:PublishSeen()
    if not self:SharesLocks() or InInstance() or not Sync.guildBucket then return end
    local now, me = U.Now(), ns.Me()
    local mine = self:MyLocks(Sync:Get("prog", me)) or {}
    local cur = Sync:Get("raidseen", me)
    local rec, news = { id = me, raids = {}, seen = {} }, false
    local function hidden(who)
        local prog = Sync:Get("prog", who)
        return not ns.Guild.members[who] or (prog and prog.noLocks)
    end
    -- What I shared before and is still running (this PC may not have all of it).
    for map, r in pairs(cur and cur.raids or {}) do
        if (tonumber(r[1]) or 0) > now then
            rec.raids[map] = U.Copy(r)
            for who, maps in pairs(cur.seen or {}) do
                if maps[map] and hidden(who) then
                    news = true     -- send it again without them
                elseif maps[map] then
                    rec.seen[who] = rec.seen[who] or {}
                    rec.seen[who][map] = maps[map]
                end
            end
        end
    end
    local index = self:SeenIndex()
    for _, l in ipairs(self.LOCKS) do
        local lock, map = mine[l.map], l.map
        local names = ns.char.raidKills and ns.char.raidKills[map] or {}
        local ends = type(lock) == "table" and tonumber(lock[1]) or 0
        local total = Bosses(lock and lock[3], l)
        for who, kills in pairs(names) do
            local n, last = 0, 0
            for encounter, at in pairs(kills) do
                if now - at > 7 * 86400 then kills[encounter] = nil
                elseif ends > now and at > ends - 7 * 86400 then n, last = n + 1, math.max(last, at) end
            end
            if not next(kills) then names[who] = nil end
            n = math.min(n, total)
            if n > 0 and not hidden(who) then
                -- Members who report themselves don't need this; the first note about others does.
                local known = (index[who] or {})[map]
                if self:OwnLockState(Sync:Get("prog", who), l).state == "unknown" and (not known or known.killed < n) then news = true end
                local old = rec.raids[map]
                rec.raids[map] = { ends, total, math.max(last, old and tonumber(old[3]) or 0) }
                rec.seen[who] = rec.seen[who] or {}
                rec.seen[who][map] = math.max(n, rec.seen[who][map] or 0)
            end
        end
        if ns.char.raidKills and not next(names) then ns.char.raidKills[map] = nil end
    end
    if news and not (cur and U.Equal(cur.raids, rec.raids) and U.Equal(cur.seen, rec.seen)) then
        Sync:Put("raidseen", rec)
    end
end

-- Sharing is switched off: forget what this character noted and take back what it shared.
function M:ForgetLocks()
    ns.char.raidLocks, ns.char.raidKills, ns.char.raidEnds = nil, nil, nil
    if Sync.guildBucket and Sync:Get("raidseen", ns.Me()) then Sync:Delete("raidseen", ns.Me()) end
end

function M:SetShareLocks(on)
    ns.db.global.settings.shareLocks = on and true or false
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
    if not self:SharesLocks() then
        rec.noLocks = true
        self:ForgetLocks()
    end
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
        or cur.noLocks ~= rec.noLocks or cur.raidsAt ~= rec.raidsAt or not U.Equal(cur.raids or {}, rec.raids or {})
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
    -- Both events, as either may be missing; a boss is only counted once. A moment later, so
    -- the fight's restrictions are over.
    self:RegisterEvent("ENCOUNTER_END", function(_, _, encounter, _, _, _, success)
        if ns.Clean(success) == 1 then ns.After(1, function() M:NoteKill(encounter) end) end
    end)
    self:RegisterEvent("BOSS_KILL", function(_, _, encounter) ns.After(1, function() M:NoteKill(encounter) end) end)
    ns.Ticker(1800, askSoon)
    ns.On(self, "SYNC_BOUND", askSoon)
    if ns.Sync.guildBucket then askSoon() end
    self:RegisterEvent("PLAYER_LEVEL_UP", rescan)
    self:RegisterEvent("BANKFRAME_OPENED", rescan)
    ns.On(self, "SYNC_BOUND", function() ns.After(15, function() M:Scan() end) end)
    if ns.Sync.guildBucket then ns.After(15, function() M:Scan() end) end
end

ns.On(M, "STORE_CHANGED", function(_, store) if store == "prog" or store == "attheard" or store == "raidseen" or store == "*" then M:Refresh() end end)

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
-- seen: what a raider saw (SeenIndex). Only used when the member's own reading doesn't say; its
-- state has seen = the raider's name and may be missing kills.
function M:LockState(prog, lock, lastOnline, inRaid, seen)
    if prog and prog.noLocks then return { state = "unknown" } end
    local own = self:OwnLockState(prog, lock, lastOnline, inRaid)
    -- What they or their own client say wins. Nobody else can change what I see about myself.
    if own.state ~= "unknown" or not seen or (prog and prog.id == ns.Me()) then return own end
    return seen
end

-- [member][map id] = the lockout raiders saw them get, with the most kills. From other players,
-- so checked like LockState's values.
function M:SeenIndex()
    local out, now = {}, U.Now()
    if not Sync.guildBucket then return out end
    for _, r in ipairs(Sync:All("raidseen")) do
        for _, lock in ipairs(self.LOCKS) do
            local raid = type(r.raids) == "table" and r.raids[lock.map]
            local ends, at = raid and tonumber(raid[1]) or 0, raid and tonumber(raid[3]) or 0
            if ends > now and ends < now + 8 * 86400 and at <= now + AHEAD then
                local total = Bosses(raid[2], lock)
                for who, maps in pairs(type(r.seen) == "table" and r.seen or {}) do
                    local n = type(maps) == "table" and math.floor(tonumber(maps[lock.map]) or 0) or 0
                    if n > 0 then
                        n = math.min(n, total)
                        out[who] = out[who] or {}
                        local best = out[who][lock.map]
                        if not best or n > best.killed then
                            out[who][lock.map] = { state = "locked", expiry = ends, total = total, killed = n, at = at, seen = r.id }
                        end
                    end
                end
            end
        end
    end
    return out
end

function M:OwnLockState(prog, lock, lastOnline, inRaid)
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
    local raidSeen = self:SeenIndex()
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
            row.locks[lock.key] = self:LockState(prog, lock, m and m.lastOnline, (inRaid[lock.key] or {})[name],
                not ns.IsMe(name) and (raidSeen[name] or {})[lock.map] or nil)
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
    if s.pct and s.pct > 0 then return "Not Attuned " .. s.pct .. "%", "orange" end
    return "Not Attuned", "bad"
end

-- Free / 5 of 13 / Cleared / Unknown. "3+ of 8": a raider saw it and may have missed some.
-- "-": can't go (below 60, or not attuned; the Attunement column says so).
local function LockCell(r, lock)
    local s = r.locks[lock.key]
    if s.state == "locked" then
        if s.killed >= s.total then return "Cleared", "muted" end
        if s.killed == 0 then return "Locked", "orange" end
        return s.killed .. (s.seen and "+ of " or " of ") .. s.total, "orange"
    end
    local a = lock.attune and r.raids[lock.attune].state
    if (r.level > 0 and r.level < 60) or a == "progress" then return "-", "faint" end
    if M.IsFree(r, lock) then return "Free", "good" end
    return "Unknown", "faint"
end

local function LockSort(r, lock)
    local s = r.locks[lock.key]
    if s.state == "locked" then return 100 + s.killed end
    return M.IsFree(r, lock) and 1000 or -1
end

-- Can this member join the raid now? Only a clear yes counts.
local function IsFree(r, lock)
    return r.level >= 60 and r.locks[lock.key].state == "free"
        and (not lock.attune or r.raids[lock.attune].state == "done")
end
M.IsFree = IsFree

-- Onyxia attunement. A lockout proves it.
local function AttuneState(r)
    if r.locks.ony.state == "locked" then return { state = "done", src = r.raids.ony.src } end
    return r.raids.ony
end

local function AttuneSort(r)
    local a = AttuneState(r)
    return a.state == "done" and 1000 or a.state == "unknown" and -1 or a.pct or 0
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
        local function add(name, text, color) lines[#lines + 1] = { name, T:Wrap(color or "text", text) } end
        local function heading(text)
            if #lines > 0 then lines[#lines + 1] = " " end
            lines[#lines + 1] = T:Wrap("gold", text)
        end
        heading("Onyxia attunement")
        local a = AttuneState(r)
        add("Status", RaidCell(a))
        if a.src then add("Source", a.src, "faint") end
        heading("Raids this lockout")
        for _, lock in ipairs(M.LOCKS) do
            local s = r.locks[lock.key]
            add(lock.name, LockCell(r, lock))
            if s.expiry then add("   Resets in", M.TimeLeft(s.expiry), "faint") end
            if s.seen then add("   Seen in the raid by", ns.Short(s.seen), "faint") end
        end
        add("Last checked", r.checked and U.FormatAgo(r.checked) or "Never", "faint")
        local titled
        for _, rep in ipairs(M.REPS) do
            local s = rep.show and r.reps[rep.id]
            if s then
                if not titled then heading("Reputation") titled = true end
                local text, color = RepCell(s)
                if s.max and s.max > 0 then text = text .. string.format("  %d / %d", s.cur or 0, s.max) end
                add(rep.name, text, color)
            end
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
        { key = "level", title = "Level", width = 50, align = "CENTER", render = function(r)
            return r.level > 0 and r.level or "?", r.level >= 60 and "text" or "muted"
        end },
    }
    cols[#cols + 1] = { key = "attuned", title = "Attunement", flex = 1, align = "CENTER",
        render = function(r) return RaidCell(AttuneState(r)) end, sort = AttuneSort }
    for _, lock in ipairs(self.LOCKS) do
        cols[#cols + 1] = { key = lock.key, title = lock.short, flex = 1, align = "CENTER",
            render = function(r) return LockCell(r, lock) end, sort = function(r) return LockSort(r, lock) end }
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
    UI:Tooltip(hit, function() return "What the list shows", page.sourceLines end)
    local rescan = UI:Button(page, "Refresh", 96, 22, function()
        M:Scan() M:RequestLocks() M:AttuneSurvey(true) M:RefreshPage(page)
    end)
    rescan:SetPoint("BOTTOMRIGHT", 0, 2)
    UI:Tooltip(rescan, "Refresh", { "Checks your attunement and raid lockouts and shares them with the guild.",
        "Asks members with the Attune addon for their attunements. They see no message and replies take a few seconds." })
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
        T:Wrap("gold", "Free"), "Not locked when their own AGGRESSION last checked.", " ",
        T:Wrap("gold", "5 of 13"), "Bosses killed this lockout.", " ",
        T:Wrap("gold", "3+ of 8"), "No check from this member. A raider with AGGRESSION saw them at 3 boss kills or more.", " ",
        T:Wrap("gold", "Unknown"), "Nothing shared or seen yet. Also shown when a check is too old to trust.", " ",
        T:Wrap("gold", "Attunement"), string.format("From AGGRESSION users and %d guild member%s with the Attune addon.",
            attuneUsers, attuneUsers == 1 and "" or "s"),
    }
    local parts = { T:Wrap("good", "Attuned") .. "  " .. attuned }
    for _, lock in ipairs(self.LOCKS) do
        parts[#parts + 1] = T:Wrap("orange", lock.short .. " locked") .. "  " .. (locked[lock.key] or 0)
    end
    parts[#parts + 1] = T:Wrap("faint", "Sharing  " .. sharing .. " of " .. sixty)
    page.legend:SetText(table.concat(parts, "       "))
    self:AttuneSurvey()
end
