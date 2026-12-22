-- AGGRESSION :: Modules/RaidTeams.lua
-- 10-man raid teams and automatic team invitations.
--
-- Four teams, each with a name, two groups of five, a raid leader, optional assistants and
-- an invite toggle. When a guild member types a team's name in guild chat (e.g. "Team
-- Marco"), the team leader's AGGRESSION invites that one player. The requester needs no
-- addon; only the leader (or an assistant) does.
--
-- Who invites (never more than one client):
--   candidates = the team's leader, then its assistants, in that order, that are online
--   with AGGRESSION. The first candidate invites. The leader acts at once; assistants wait
--   a moment and stand down if anyone announced the invite first ("TEAMINV" on GUILD).
--   The announcement also tells a requester who has AGGRESSION what happened.
--
-- Settings live in the guild-synced "teams" store. Only the Guild Master and officers may
-- change them (checked against the sender's live guild rank on every client). A team has
-- empty groups until an officer drags players in.
local _, ns = ...
local T, U, UI = ns.Theme, ns.U, ns.UI
local Sync = ns.Sync

local M = ns:NewModule("teams", {
    title = "Raid Teams", icon = "Interface\\Icons\\INV_Banner_02", order = 55, core = true,
})
ns.RaidTeams = M

M.SIZE = 10            -- a team raid is full at 10
M.REPEAT = 30          -- the same player is not invited twice within this many seconds
M.ASSIST_WAIT = 3      -- assistants wait this long for the leader to act first

-- Teams start with empty groups: only officers fill them, by dragging players in. A player
-- stays in their slot until an officer swaps or removes them.
M.DEFAULTS = {
    { id = "t1", name = "Team Marco", leader = "Marco" },
    { id = "t2", name = "Team Rah", leader = "Rah" },
    { id = "t3", name = "Team Somburz", leader = "Somburz" },
    { id = "t4", name = "Team Exigaet", leader = "Exigaet" },
}

-- 2.5.0 pre-filled the groups from the guild's sheet. Those sheet names are dropped from
-- teams saved by 2.5.0; players an officer dragged in are kept.
local OLD_SHEET = {
    t1 = { g1 = { "Shifty", "Jaylen", "Marco", "Tiki", "Pez" }, g2 = { "Bigdam", "Wrast", "Howitzer", "Greboso", "BT" } },
    t2 = { g1 = { "Xenophon", "Sowhatup", "Hide Out", "Rah", "Cart Ridge" }, g2 = { "Patty", "Hulknasty", "Polan", "Bustin", "Holy Malice" } },
    t3 = { g1 = { "Somburz", "Phate", "Waka", "Shorty", "Boldie" }, g2 = { "Maexim", "Gaff", "B0xy", "Drdoom", "River G" } },
    t4 = { g1 = { "Entice", "Orachnid", "Vivian", "Faxe", "Auv" }, g2 = { "Thundr", "Krb", "Exigaet", "Hyjax", "Motley" } },
}

---------------------------------------------------------------------------
-- Names: a roster entry is a full name ("Hide Out") or a first name ("Marco").
---------------------------------------------------------------------------
local function Low(s) return U.Lower(U.Trim(tostring(s or ""))) end

function M.Matches(entry, name)
    entry, name = Low(entry), Low(ns.FullName(name) or "")
    if entry == "" or name == "" then return false end
    if entry == name then return true end
    if not entry:find(" ", 1, true) then return name:match("^(%S+)") == entry end
    return false
end

-- Guild members an entry refers to (exact full name first, else every first-name match).
local resolved, resolvedAt = {}, 0
ns.On(M, "ROSTER_UPDATED", function() resolved = {} end)

function M:Resolve(entry)
    local key = Low(entry)
    if key == "" then return {} end
    if GetTime() - resolvedAt > 2 then resolved, resolvedAt = {}, GetTime() end
    if not resolved[key] then resolved[key] = self:ResolveNow(entry) end
    return resolved[key]
end

function M:ResolveNow(entry)
    local out = {}
    for name, m in pairs(ns.Guild.members) do
        if Low(name) == Low(entry) then return { m } end
        if M.Matches(entry, name) then out[#out + 1] = m end
    end
    if #out == 0 and M.Matches(entry, ns.Me()) then
        out[1] = { name = ns.Me(), class = ns.Player.class, online = true }
    end
    table.sort(out, function(a, b) return a.name < b.name end)
    return out
end

local function SplitNames(text)
    local out = {}
    for part in (tostring(text or "") .. ","):gmatch("([^,]*),") do
        part = U.Trim(part)
        if part ~= "" then out[#out + 1] = part end
    end
    return out
end
M.SplitNames = SplitNames

---------------------------------------------------------------------------
-- Teams
---------------------------------------------------------------------------
local function Default(id)
    for _, d in ipairs(M.DEFAULTS) do if d.id == id then return d end end
end

-- Current team settings (synced record, or an empty team).
function M:Team(id)
    local d = Default(id) or {}
    local r = Sync.guildBucket and Sync:Get("teams", id)
    local t = { id = id }
    for _, k in ipairs({ "name", "leader" }) do t[k] = (r and r[k]) or d[k] or "" end
    -- Five fixed slots per group ("" = empty), like the raid window.
    local old = r and not r.v and OLD_SHEET[id]
    for _, g in ipairs({ "g1", "g2" }) do
        local src = (r and r[g]) or {}
        t[g] = {}
        for i = 1, 5 do
            local e = type(src[i]) == "string" and src[i] or ""
            if old and Low(e) == Low(old[g][i]) then e = "" end
            t[g][i] = e
        end
    end
    t.assists = U.Copy((r and r.assists) or {})
    t.on = (r and r.on) and true or false
    t.rosterOnly = (r and r.rosterOnly) and true or false
    -- Moving joiners into raid group 1 / 2 is off unless an officer turns it on.
    t.arrange = (r and r.arrange) and true or false
    return t
end

function M:Teams()
    local out = {}
    for _, d in ipairs(self.DEFAULTS) do out[#out + 1] = self:Team(d.id) end
    return out
end

function M:FindByName(text)
    local key = Low(text):gsub("%s+", " ")
    for _, t in ipairs(self:Teams()) do
        if Low(t.name):gsub("%s+", " ") == key then return t end
    end
end

function M:OnRoster(t, name)
    for _, list in ipairs({ t.g1, t.g2 }) do
        for _, e in ipairs(list) do if M.Matches(e, name) then return true end end
    end
    return false
end

function M:IsLeader(t, name) return M.Matches(t.leader, name) end

function M:IsAssist(t, name)
    for _, a in ipairs(t.assists or {}) do if M.Matches(a, name) then return true end end
    return false
end

-- Who may change a team (toggle, rosters, settings): guild officers only.
function M:CanManage(t, name)
    return ns.Perm:IsOfficer(name or ns.Me())
end

local V = Sync.V
Sync:DefineStore("teams", { scope = "guild", strictRelay = true,
    fields = {
        v = V.num, name = V.str(60), leader = V.str(64), assists = V.list(V.str(64), 40),
        g1 = V.list(V.str(64), 10), g2 = V.list(V.str(64), 10), on = V.bool, rosterOnly = V.bool, arrange = V.bool,
    },
    authority = function(sender, new, old)
    -- Checked against the sender's live guild rank on every client that receives it.
    return Default(new.id) ~= nil and M:CanManage(nil, sender)
end })

function M:Save(t)
    local rec = { id = t.id, v = 2, name = t.name, leader = t.leader, assists = t.assists, g1 = t.g1, g2 = t.g2,
        on = t.on and true or false, rosterOnly = t.rosterOnly and true or false,
        arrange = t.arrange and true or false }
    return Sync:Put("teams", rec)
end

function M:SetOn(id, on)
    local t = self:Team(id)
    t.on = on and true or false
    local ok, err = self:Save(t)
    if ok then ns.Print(t.name .. " invites are now " .. (t.on and "|cff20ff20ON|r" or "|cffff2020OFF|r") .. ".") end
    return ok, err
end

---------------------------------------------------------------------------
-- Who invites for a team
---------------------------------------------------------------------------
-- Leader then assistants, as guild members who are online with AGGRESSION.
function M:Candidates(t)
    local out, seen = {}, {}
    local entries = { t.leader }
    for _, a in ipairs(t.assists or {}) do entries[#entries + 1] = a end
    for _, e in ipairs(entries) do
        for _, m in ipairs(self:Resolve(e)) do
            local n = m.name
            if not seen[n] and (ns.IsMe(n) or (ns.Guild:IsOnline(n) and ns.Comm:HasAddon(n))) then
                seen[n] = true
                out[#out + 1] = n
            end
        end
    end
    return out
end

---------------------------------------------------------------------------
-- Requests from guild chat
---------------------------------------------------------------------------
M.recent = {}   -- requester -> time an answer was given (by me or another candidate)
M.log = {}      -- team id -> { text, t } last thing that happened, shown on the card

local function InMyGroup(name)
    if ns.Guild:InMyGroup(name) then return true end
    local units = {}
    if IsInRaid() then for i = 1, 40 do units[#units + 1] = "raid" .. i end
    else for i = 1, 4 do units[#units + 1] = "party" .. i end end
    for _, u in ipairs(units) do
        if UnitExists(u) and ns.UnitFullName(u) == ns.FullName(name) then return true end
    end
    return false
end

local function Note(t, text)
    M.log[t.id] = { text = text, t = U.Now() }
    ns.Print(text)
    M:Refresh()
    return text
end

-- Tells everyone (incl. a requester with AGGRESSION, and the other candidates) the outcome.
-- msg is for the requester, note for the team's other leaders.
local function Announce(t, who, res, msg, note)
    M.recent[who] = U.Now()
    ns.Comm:Send("TEAMINV", { id = t.id, who = who, res = res, msg = msg, note = note }, "GUILD")
end

-- Called on the client that is responsible for the team.
function M:Process(t, who)
    local short = ns.Short(who)
    local last = self.recent[who]
    if last and U.Now() - last < self.REPEAT then return "repeat" end
    if not t.on then
        Announce(t, who, "off", t.name .. " invites are turned off right now.", Note(t, short .. " asked for " .. t.name .. ", but its invites are OFF."))
        return "off"
    end
    if t.rosterOnly and not self:OnRoster(t, who) then
        Announce(t, who, "roster", "You're not on " .. t.name .. "'s roster, so no invite was sent.", Note(t, short .. " asked for " .. t.name .. " but is not on its roster. Not invited."))
        return "roster"
    end
    if InMyGroup(who) then
        Announce(t, who, "already", "You're already in " .. t.name .. "'s group.", Note(t, short .. " is already in your group."))
        return "already"
    end
    local n = IsInGroup() and (GetNumGroupMembers() or 0) or 0
    if n >= self.SIZE then
        Announce(t, who, "full", t.name .. "'s raid is full (" .. n .. "/" .. self.SIZE .. ").", Note(t, short .. " asked for " .. t.name .. ", but your raid is full (" .. n .. "/" .. self.SIZE .. ")."))
        return "full"
    end
    if IsInGroup() and not (ns.Clean(UnitIsGroupLeader("player"), false)
        or (IsInRaid() and ns.Clean(UnitIsGroupAssistant and UnitIsGroupAssistant("player"), false))) then
        Announce(t, who, "noperm", "Couldn't invite you: " .. ns.Short(ns.Me()) .. " can't invite to their current group.", Note(t, "Can't invite " .. short .. " for " .. t.name .. ": you're not the leader or an assistant of your group."))
        return "noperm"
    end
    -- A team needs a raid: turn a party into one before it fills up.
    if IsInGroup() and not IsInRaid() then
        local convert = (C_PartyInfo and C_PartyInfo.ConvertToRaid) or ConvertToRaid
        if convert then pcall(convert) end
    end
    ns.Invite(who)
    self.invited = { who = who, t = U.Now(), team = t }
    self.activeTeam = t.id
    Announce(t, who, "invited", ns.Short(ns.Me()) .. " sent you an invite for " .. t.name .. ".", Note(t, "Invited " .. short .. " to " .. t.name .. "."))
    return "invited"
end

-- Every AGGRESSION client sees the chat line; only the responsible one acts.
-- With both copies loaded, the live copy handles invites, raid conversion and raid moves,
-- so nobody is invited or moved twice.
function M:Deferred() return ns.DeferToLive("teams") end

function M:OnChat(text, sender)
    if type(text) ~= "string" or ns.IsSecret(text) or ns.IsSecret(sender) then return end
    if self:Deferred() then return end
    local t = self:FindByName(text:gsub("[%p%s]+$", ""))
    if not t then return end
    local who = ns.FullName(sender)
    if not who or ns.IsMe(who) then return end
    local me = ns.Me()
    local cands = self:Candidates(t)
    if #cands == 0 then
        -- Nobody can invite: one AGGRESSION client says so to a requester who has the addon.
        if ns.Comm:HasAddon(who) and ns.Comm:IAmResponder() then
            Announce(t, who, "nolead", "Nobody who can invite for " .. t.name .. " is online with AGGRESSION.")
        end
        return
    end
    if cands[1] == me then return self:Process(t, who) end
    -- An assistant further down the list steps in only if nobody before it answered.
    local mine = false
    for _, c in ipairs(cands) do if c == me then mine = true end end
    if not mine then return end
    local asked = U.Now()
    ns.After(self.ASSIST_WAIT, function()
        local last = M.recent[who]
        if last and last >= asked then return end
        M:Process(M:Team(t.id), who)
    end)
end

ns.Comm:RegisterHandler("TEAMINV", function(sender, d)
    if type(d) ~= "table" or type(d.who) ~= "string" then return end
    local who = ns.FullName(d.who)
    local t = d.id and Default(d.id) and M:Team(d.id)
    if not who or not t then return end
    -- Only the team's own leader/assistants speak for it (anyone may say nobody can invite).
    local fromLead = M:IsLeader(t, sender) or M:IsAssist(t, sender)
    if not fromLead and d.res ~= "nolead" then return end
    if fromLead then M.recent[who] = U.Now() end
    -- Text from another player: shown without chat escape codes.
    if ns.IsMe(who) and type(d.msg) == "string" then
        local msg = ns.SafeText(d.msg, 200)
        if msg ~= "" then ns.Print(msg) end
    end
    if fromLead and (M:IsLeader(t, ns.Me()) or M:IsAssist(t, ns.Me())) and d.res then
        M.log[t.id] = { text = ns.Short(sender) .. ": " .. ns.SafeText((type(d.note) == "string" and d.note) or (type(d.msg) == "string" and d.msg)
            or (type(d.res) == "string" and d.res) or "?", 200), t = U.Now() }
        M:Refresh()
    end
end)

---------------------------------------------------------------------------
-- Keep team members in their group: Group 1 players in raid group 1, Group 2 in group 2.
---------------------------------------------------------------------------
-- The team this raid is for: the one I last invited for, else the team I lead or assist
-- with the most roster members in the raid.
function M:RaidTeam()
    if self.activeTeam then return self:Team(self.activeTeam) end
    local best, bestN
    for _, t in ipairs(self:Teams()) do
        if self:IsLeader(t, ns.Me()) or self:IsAssist(t, ns.Me()) then
            local n = 0
            for i = 1, GetNumGroupMembers() or 0 do
                local name = ns.UnitFullName("raid" .. i)
                if name and self:SlotOf(t, name) then n = n + 1 end
            end
            if n > 0 and (not bestN or n > bestN) then best, bestN = t, n end
        end
    end
    return best
end

-- Makes one move (the raid roster changes after each). Returns true when it moved someone.
function M:ArrangeRaid()
    if not IsInRaid() or InCombatLockdown() or self:Deferred() then return false end
    -- Only a 10-man raid is a team raid: never shuffle a 20- or 40-man raid.
    if (GetNumGroupMembers() or 0) > M.SIZE then return false end
    -- Only officers / GM move people, and only when they can actually do it.
    if not self:CanManage(nil, ns.Me()) then return false end
    if not (ns.Clean(UnitIsGroupLeader("player"), false) or ns.Clean(UnitIsGroupAssistant and UnitIsGroupAssistant("player"), false)) then return false end
    local t = self:RaidTeam()
    if not t or not t.arrange then return false end
    local members, count = {}, {}
    for i = 1, GetNumGroupMembers() or 0 do
        local _, _, sub = GetRaidRosterInfo(i)
        sub = ns.Clean(sub, 1) or 1
        local name = ns.UnitFullName("raid" .. i)
        local want = name and self:SlotOf(t, name)
        members[#members + 1] = { i = i, name = name, sub = sub, want = want }
        count[sub] = (count[sub] or 0) + 1
    end
    for _, m in ipairs(members) do
        if m.want and m.sub ~= m.want then
            if (count[m.want] or 0) < 5 then
                local fn = SetRaidSubgroup
                if fn and pcall(fn, m.i, m.want) then return true end
            else
                -- Group is full: swap with someone there who doesn't belong to it.
                for _, o in ipairs(members) do
                    if o.sub == m.want and o.want ~= m.want then
                        local fn = SwapRaidSubgroup
                        if fn and pcall(fn, m.i, o.i) then return true end
                    end
                end
            end
        end
    end
    return false
end

function M:QueueArrange()
    ns.Debounce("teams-arrange", 1, function() ns.Try("teams-arrange", M.ArrangeRaid, M) end)
end

function M:OnEnable()
    self:RegisterEvent("GROUP_ROSTER_UPDATE", function()
        if not IsInGroup() then M.activeTeam = nil return end
        -- A team group becomes a raid as soon as the first player joins, so later
        -- invites never hit the 5-player party limit.
        if M.activeTeam and not IsInRaid() and not M:Deferred() and ns.Clean(UnitIsGroupLeader("player"), false) then
            local convert = (C_PartyInfo and C_PartyInfo.ConvertToRaid) or ConvertToRaid
            if convert then pcall(convert) end
        end
        M:QueueArrange()
    end)
    self:RegisterEvent("PLAYER_REGEN_ENABLED", function() M:QueueArrange() end)
    ns.On(self, "STORE_CHANGED", function(_, store) if store == "teams" then M:QueueArrange() end end)
    self:RegisterEvent("CHAT_MSG_GUILD", function(_, _, text, sender)
        ns.Try("team-chat", M.OnChat, M, text, sender)
    end)
    -- An invite that the game refused because the player is in another group.
    self:RegisterEvent("CHAT_MSG_SYSTEM", function(_, _, text)
        local inv = M.invited
        if not inv or U.Now() - inv.t > 5 or type(text) ~= "string" or ns.IsSecret(text) then return end
        local fmt = ERR_ALREADY_IN_GROUP_S or "%s is already in a group."
        local pat = "^" .. fmt:gsub("([%(%)%.%+%-%*%?%[%]%^%$])", "%%%1"):gsub("%%s", "(.+)") .. "$"
        local who = text:match(pat)
        if who and M.Matches(ns.FullName(who) or who, inv.who) then
            M.invited = nil
            Announce(inv.team, inv.who, "busy", "Leave your current group, then type " .. inv.team.name .. " again.", Note(inv.team, ns.Short(inv.who) .. " is already in another group, so the invite didn't go through."))
        end
    end)
    ns.On(self, "PEERS_CHANGED", function() M:Refresh() end)
    ns.On(self, "ROSTER_UPDATED", function() M:Refresh() end)
end

ns.On(M, "STORE_CHANGED", function(_, store) if store == "teams" or store == "*" then M:Refresh() end end)


---------------------------------------------------------------------------
-- Roster editing (used by drag and drop)
---------------------------------------------------------------------------
-- Where a player sits in a team: group, slot.
-- Whether a sheet entry is this player: the same text, or a name that can only mean them.
-- An entry that fits several members ("Rah" = Rah Lock and Rah Teacup) is nobody's yet.
function M:EntryIs(e, name)
    if Low(e) == Low(name) then return true end
    if not M.Matches(e, name) then return false end
    local r = self:Resolve(e)
    return #r == 1 and Low(r[1].name) == Low(ns.FullName(name) or name)
end

function M:SlotOf(t, name)
    for g, key in ipairs({ "g1", "g2" }) do
        for i = 1, 5 do
            local e = t[key][i]
            if e ~= "" and self:EntryIs(e, name) then return g, i end
        end
    end
end

-- Puts a player in group g, slot i. Moving within the team swaps with whoever was there.
function M:Place(id, name, g, i)
    local t = self:Team(id)
    local og, oi = self:SlotOf(t, name)
    -- Store the full character name when it is clear who is meant.
    local found = self:Resolve(name)
    name = (#found == 1 and found[1].name) or ns.FullName(name) or name
    local key = g == 2 and "g2" or "g1"
    if not og then og, oi = self:SlotOf(t, name) end
    local occupant = t[key][i]
    if og then t[og == 2 and "g2" or "g1"][oi] = occupant or "" end
    t[key][i] = name
    local ok, err = self:Save(t)
    if not ok then return ok, err end
    -- A player is on one team: moving them here takes them off any other team.
    for _, other in ipairs(self:Teams()) do
        if other.id ~= id and self:CanManage(other) then
            local changed = false
            for _, k in ipairs({ "g1", "g2" }) do
                for j = 1, 5 do
                    local e = other[k][j]
                    local r = e ~= "" and Low(e) ~= Low(name) and self:Resolve(e)
                    if e ~= "" and (Low(e) == Low(name) or (r and #r == 1 and r[1].name == name)) then
                        other[k][j] = ""
                        changed = true
                    end
                end
            end
            if changed then self:Save(other) end
        end
    end
    return ok
end

function M:Remove(id, g, i)
    local t = self:Team(id)
    t[g == 2 and "g2" or "g1"][i] = ""
    return self:Save(t)
end

function M:SetLeader(id, name)
    local t = self:Team(id)
    t.leader = ns.FullName(name) or name
    return self:Save(t)
end

-- Short names of the teams a member is on ("Marco").
function M:TeamsOf(name)
    local out = {}
    for _, t in ipairs(self:Teams()) do
        if self:SlotOf(t, name) then out[#out + 1] = (t.name:gsub("^[Tt]eam%s+", "")) end
    end
    return table.concat(out, ", ")
end

---------------------------------------------------------------------------
-- UI, laid out like the raid window: team tabs, Group 1 / Group 2 with five slots each,
-- and the guild list on the right to drag players from.
---------------------------------------------------------------------------
local SLOT_W, SLOT_H = 236, 26
local LIST_W = 268
local CROWN = "Interface\\GroupFrame\\UI-Group-LeaderIcon"

local function MemberInfo(entry)
    if entry == "" then return nil end
    local found = M:Resolve(entry)
    if #found == 1 then return found[1], 1 end
    return nil, #found
end

local function ClassName(class)
    local names = LOCALIZED_CLASS_NAMES_MALE
    return class and ((names and names[class]) or (class:sub(1, 1) .. class:sub(2):lower())) or ""
end

local function LeaderStatus(t)
    local found = M:Resolve(t.leader)
    if #found == 0 then return "|cffff8040not found in the guild|r" end
    for _, m in ipairs(found) do if ns.IsMe(m.name) then return "|cff20ff20you|r" end end
    for _, m in ipairs(found) do
        if m.online and ns.Comm:HasAddon(m.name) then return "|cff20ff20online with AGGRESSION|r" end
    end
    for _, m in ipairs(found) do if m.online then return "|cffffd100online, no AGGRESSION|r" end end
    return "|cff808080offline|r"
end

-- Drag ghost following the cursor.
local function Ghost()
    if M.ghost then return M.ghost end
    local g = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
    T:ApplyInset(g)
    g:SetSize(150, 22)
    g:SetFrameStrata("TOOLTIP")
    g.text = UI:Text(g, "", "smallHighlight")
    g.text:SetPoint("CENTER")
    g:SetScript("OnUpdate", function(self)
        local x, y = GetCursorPosition()
        local sc = UIParent:GetEffectiveScale()
        self:ClearAllPoints()
        self:SetPoint("CENTER", UIParent, "BOTTOMLEFT", x / sc + 70, y / sc - 4)
    end)
    g:Hide()
    M.ghost = g
    return g
end

function M:StartDrag(name, fromG, fromI)
    local page = self.page
    if not page or not self:CanManage(self:Team(page.team)) or not name or name == "" then return end
    self.drag = { name = name, g = fromG, i = fromI }
    local g = Ghost()
    local m = MemberInfo(name)
    g.text:SetText(m and ns.ColorName(m.name, m.class) or name)
    g:Show()
end

-- Drop: on a slot = place there; back on the list (from a slot) = remove from the team.
function M:EndDrag()
    local d = self.drag
    self.drag = nil
    if self.ghost then self.ghost:Hide() end
    local page = self.page
    if not d or not page then return end
    for _, slot in ipairs(page.slots) do
        if slot:IsMouseOver() then
            if not (slot.g == d.g and slot.i == d.i) then self:Place(page.team, d.name, slot.g, slot.i) end
            return self:RefreshPage(page)
        end
    end
    if d.g and page.list:IsMouseOver() then
        self:Remove(page.team, d.g, d.i)
        self:RefreshPage(page)
    end
end

local function SlotMenu(page, slot)
    local t = M:Team(page.team)
    local e = t[slot.g == 2 and "g2" or "g1"][slot.i]
    if e == "" then return end
    local m = MemberInfo(e)
    local items = { { text = m and ns.Short(m.name) or e, isTitle = true } }
    if M:CanManage(t) then
        if not M.Matches(t.leader, e) then
            items[#items + 1] = { text = "Make raid leader", func = function() M:SetLeader(page.team, m and m.name or e) M:RefreshPage(page) end }
        end
        items[#items + 1] = { text = "Remove from team", func = function() M:Remove(page.team, slot.g, slot.i) M:RefreshPage(page) end }
    end
    if m and m.online and not ns.IsMe(m.name) then
        items[#items + 1] = { text = "Invite to group", func = function() ns.Invite(m.name) end }
        items[#items + 1] = { text = "Whisper", func = function() ns.Whisper(m.name) end }
    end
    UI:Menu("cursor", items)
end

local function BuildSlot(page, box, g, i)
    local b = CreateFrame("Button", nil, box)
    b:SetSize(SLOT_W, SLOT_H)
    b:SetPoint("TOPLEFT", 6, -22 - (i - 1) * (SLOT_H + 2))
    b.g, b.i = g, i
    b.bg = b:CreateTexture(nil, "BACKGROUND")
    b.bg:SetAllPoints()
    b.bg:SetTexture(T.WHITE)
    b:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    b.crown = b:CreateTexture(nil, "OVERLAY")
    b.crown:SetTexture(CROWN)
    b.crown:SetSize(14, 14)
    b.crown:SetPoint("LEFT", 4, 0)
    b.name = UI:Text(b, "", "highlight")
    b.name:SetPoint("LEFT", 22, 0)
    b.name:SetWidth(130)
    b.info = UI:Text(b, "", "smallHighlight", nil, "RIGHT")
    b.info:SetPoint("RIGHT", -6, 0)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:RegisterForDrag("LeftButton")
    b:SetScript("OnDragStart", function(self) if self.entry ~= "" then M:StartDrag(self.entry, self.g, self.i) end end)
    b:SetScript("OnDragStop", function() M:EndDrag() end)
    b:SetScript("OnClick", function(self, btn)
        if btn == "RightButton" then return SlotMenu(page, self) end
        -- Click-to-place: pick a member in the list, then click a slot.
        local sel = page.list.selected
        if sel and M:CanManage(M:Team(page.team)) then
            M:Place(page.team, sel.name, self.g, self.i)
            page.list.selected = nil
            M:RefreshPage(page)
        end
    end)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if self.entry == "" then
            GameTooltip:SetText("Empty slot", 1, 0.82, 0)
            GameTooltip:AddLine("Drag a member here from the list on the right.", 1, 1, 1, true)
        else
            local m, n = MemberInfo(self.entry)
            GameTooltip:SetText(m and ns.Short(m.name) or self.entry, 1, 0.82, 0)
            if m then GameTooltip:AddLine((m.online or ns.IsMe(m.name)) and "Online" or "Offline", 1, 1, 1)
            elseif n and n > 1 then GameTooltip:AddLine(n .. " guild members are called " .. self.entry .. ". Drag the right one in from the list.", 1, 0.5, 0.25, true)
            else GameTooltip:AddLine("Not found in the guild.", 1, 0.5, 0.25, true) end
            GameTooltip:AddLine("Drag to move. Right-click for options.", 0.6, 0.6, 0.6, true)
        end
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return b
end

local function GroupBox(page, g, x)
    local box = UI:Inset(page)
    box:SetSize(SLOT_W + 12, 5 * (SLOT_H + 2) + 26)
    box:SetPoint("TOPLEFT", x, -66)
    local h = UI:Text(box, "Group " .. g, "normal")
    h:SetPoint("TOPLEFT", 8, -6)
    for i = 1, 5 do page.slots[#page.slots + 1] = BuildSlot(page, box, g, i) end
    return box
end

function M:BuildPage(page)
    -- The page is only ever built for officers (UI:TabAllowed), and checked again here.
    if not self:CanManage() then return end
    page.slots = {}
    page.team = page.team or "t1"
    local tabs = {}
    for _, d in ipairs(self.DEFAULTS) do tabs[#tabs + 1] = { key = d.id, text = d.name, width = 120 } end
    page.tabs = UI:SubTabs(page, tabs, function(key) page.team = key M:RefreshPage(page) end)
    page.tabs:SetPoint("TOPLEFT", 0, -2)

    page.leader = UI:Text(page, "", "smallHighlight")
    page.leader:SetPoint("TOPLEFT", 4, -40)
    page.leader:SetWidth(320)
    page.toggle = UI:Check(page, "Invites OFF", false, function(_, v)
        local ok, err = M:SetOn(page.team, v)
        if not ok then UI:Toast({ title = "Raid Teams", text = err or "Could not change this team.", color = "bad" }) end
        M:RefreshPage(page)
    end)
    page.toggle:SetPoint("TOPLEFT", 330, -34)
    UI:Tooltip(page.toggle, "Auto-invite", { "When ON, a guild member who types this team's name in guild chat gets a raid invite from the team leader.",
        "The team leader, its assistants, officers and raid leads can change this." })

    GroupBox(page, 1, 0)
    GroupBox(page, 2, SLOT_W + 20)

    page.last = UI:Text(page, "", "disable")
    page.last:SetPoint("TOPLEFT", 4, -66 - 5 * (SLOT_H + 2) - 36)
    page.last:SetWidth(2 * SLOT_W + 20)
    page.help = UI:Wrap(page, "", "smallHighlight")
    page.help:SetPoint("TOPLEFT", page.last, "BOTTOMLEFT", 0, -8)
    page.help:SetWidth(2 * SLOT_W + 20)
    page.settings = UI:Button(page, "Team Settings", 120, 22, function() M:EditDialog(page.team) end)
    page.settings:SetPoint("BOTTOMLEFT", 0, 2)

    -- Guild list
    page.search = UI:SearchBox(page, LIST_W - 96, function() M:RefreshPage(page) end, "Search")
    page.search:SetPoint("TOPRIGHT", -88, -2)
    page.online = UI:Check(page, "Online", true, function() M:RefreshPage(page) end)
    page.online:SetPoint("TOPRIGHT", -54, 0)
    page.list = UI:Table(page, {
        { key = "name", title = "Name", flex = 1, render = function(r)
            return r.online and ns.ColorName(r.name, r.class) or ("|cff808080" .. ns.Short(r.name) .. "|r")
        end },
        { key = "level", title = "Lvl", width = 30, align = "CENTER", render = function(r) return r.level and r.level > 0 and r.level or "", "muted" end },
        { key = "team", title = "Team", width = 70, render = function(r) return r.team, "gold" end },
    }, { defaultSort = "name", selectable = true, rowHeight = 18,
        emptyText = "Nobody matches.",
        tooltip = function(r) return ns.Short(r.name), { r.team ~= "" and ("On team: " .. r.team) or "Not on a team yet.",
            "|cff808080Drag into a group, or click then click a slot.|r" } end })
    page.list:SetPoint("TOPRIGHT", 0, -30)
    page.list:SetPoint("BOTTOMRIGHT", 0, 0)
    page.list:SetWidth(LIST_W)
    -- A narrower window (drag-resize) takes the room from the guild list, not the groups.
    local function fit()
        local w = page:GetWidth() or 0
        if w <= 0 then return end
        local lw = math.max(180, math.min(LIST_W, w - (2 * SLOT_W + 32) - 8))
        page.list:SetWidth(lw)
        if page.search then page.search:SetWidth(lw - 96) end
    end
    fit()
    page:HookScript("OnSizeChanged", fit)
    -- Rows can be dragged into the groups.
    local layout = page.list.Layout
    function page.list:Layout()
        layout(self)
        for _, r in ipairs(self.rows) do
            if not r.dragReady then
                r.dragReady = true
                r:RegisterForDrag("LeftButton")
                r:SetScript("OnDragStart", function(row) if row.data then M:StartDrag(row.data.name) end end)
                r:SetScript("OnDragStop", function() M:EndDrag() end)
            end
        end
    end
    page.tabs:Select(page.team)
end

function M:ListRows(page)
    local rows, q, onlineOnly = {}, U.Lower(page.search:GetValue()), page.online:GetValue()
    for name, m in pairs(ns.Guild.members) do
        local online = m.online or ns.IsMe(name)
        if (not onlineOnly or online) and (q == "" or U.Lower(name):find(q, 1, true)) then
            rows[#rows + 1] = { id = name, name = name, class = m.class, level = m.level, online = online, team = self:TeamsOf(name) }
        end
    end
    return rows
end

function M:RefreshPage(page)
    if not page then return end
    -- Lost officer rank while the page was open: show nothing.
    if not self:CanManage() then page:Hide() return end
    -- Promoted after the page was first opened as a non-officer: build it now.
    if not page.slots then self:BuildPage(page) end
    if not page.slots then return end
    local t = self:Team(page.team)
    local can = self:CanManage(t)
    for _, b in ipairs(page.tabs.buttons) do
        local tt = self:Team(b.key)
        b:SetText(tt.name .. (tt.on and " |cff20ff20ON|r" or ""))
    end
    page.toggle:SetValue(t.on)
    page.toggle:SetLabel(t.on and "|cff20ff20Invites ON|r" or "|cffff2020Invites OFF|r")
    page.toggle:SetEnabled(can)
    page.settings:SetShown(can)
    local lead = "Leader: " .. (t.leader ~= "" and ns.Short(t.leader) or "none") .. "  (" .. LeaderStatus(t) .. ")"
    if #t.assists > 0 then lead = lead .. "   Assist: " .. table.concat(t.assists, ", ") end
    page.leader:SetText(lead)
    for _, b in ipairs(page.slots) do
        local e = t[b.g == 2 and "g2" or "g1"][b.i]
        b.entry = e
        local m, n = MemberInfo(e)
        b.crown:SetShown(e ~= "" and M.Matches(t.leader, (m and m.name) or e))
        if e == "" then
            b.name:SetText("|cff505050Empty|r")
            b.info:SetText("")
            b.bg:SetVertexColor(0, 0, 0, 0.35)
        elseif m then
            local online = m.online or ns.IsMe(m.name)
            local r, g, bl = ns.ClassRGB(m.class)
            b.name:SetText(online and ns.Short(m.name) or ("|cff808080" .. ns.Short(m.name) .. "|r"))
            b.name:SetTextColor(r or 1, g or 1, bl or 1)
            b.info:SetText((online and "" or "|cff808080") .. ((m.level and m.level > 0) and (m.level .. " ") or "") .. ClassName(m.class))
            b.bg:SetVertexColor(r or 0.3, g or 0.3, bl or 0.3, online and 0.22 or 0.08)
        else
            b.name:SetText("|cffff8040" .. e .. "|r")
            b.info:SetText(n and n > 1 and ("|cff808080" .. n .. " matches|r") or "|cff808080not in guild|r")
            b.bg:SetVertexColor(0.3, 0.2, 0.1, 0.3)
        end
    end
    local l = self.log[t.id]
    page.last:SetText(l and ("Last: " .. l.text .. "  " .. U.FormatAgo(l.t)) or "")
    page.help:SetText("Players type |cffffd100" .. t.name .. "|r in guild chat. If invites are ON, the leader's AGGRESSION invites them; "
        .. "they don't need the addon. "
        .. (t.arrange and "When they join they're moved into raid group 1 or 2 to match this sheet. " or "Moving players into their raid group is off (Team Settings). ") .. (can and "Drag members from the list into a group; drag a player back to the list to remove them. Right-click a player to make them leader." or ""))
    page.list:SetData(self:ListRows(page))
end

function M:Refresh()
    if self.page and self.page:IsShown() then ns.Debounce("teams-refresh", 0.2, function() M:RefreshPage(M.page) end) end
end

function M:EditDialog(id)
    local t = self:Team(id)
    if not self:CanManage(t) then UI:Toast({ title = "Raid Teams", text = "Only officers can change raid teams.", color = "bad" }) return end
    return UI:Form({
        title = t.name .. " Settings", width = 400, submit = SAVE or "Save",
        fields = {
            { key = "name", label = "Team name (what players type in guild chat)", required = true },
            { key = "leader", label = "Raid leader (sends the invites)", required = true },
            { key = "assists", label = "Assistants who may also invite (comma separated)" },
            { key = "rosterOnly", label = "Only invite players on this roster", type = "check" },
            { key = "arrange", label = "Move players into raid group 1 / 2 to match the sheet (10-man raids only)", type = "check" },
        },
        values = { name = t.name, leader = t.leader, assists = table.concat(t.assists, ", "), rosterOnly = t.rosterOnly, arrange = t.arrange },
        onSubmit = function(v)
            local name = U.Trim(v.name or "")
            if #name < 3 or name == "123" then return "Pick a longer team name (players type it in guild chat)." end
            for _, other in ipairs(M:Teams()) do
                if other.id ~= id and Low(other.name) == Low(name) then return "Another team already uses that name." end
            end
            t.name, t.leader, t.assists, t.rosterOnly = name, U.Trim(v.leader or ""), SplitNames(v.assists), v.rosterOnly
            t.arrange = v.arrange and true or false
            local ok, err = M:Save(t)
            if not ok then return err or "Could not save." end
            M:Refresh()
            return true
        end,
    })
end
