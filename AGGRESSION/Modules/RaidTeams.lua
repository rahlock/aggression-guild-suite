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
-- Settings live in the guild-synced "teams" store. Officers, raid-lead ranks and each
-- team's own leader/assistants may change them. Until somebody edits a team, the roster
-- from the guild's 10-man sheet below is used.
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

M.DEFAULTS = {
    { id = "t1", name = "Team Marco", leader = "Marco",
        g1 = { "Shifty", "Jaylen", "Marco", "Tiki", "Pez" }, g2 = { "Bigdam", "Wrast", "Howitzer", "Greboso", "BT" } },
    { id = "t2", name = "Team Rah", leader = "Rah",
        g1 = { "Xenophon", "Sowhatup", "Hide Out", "Rah", "Cart Ridge" }, g2 = { "Patty", "Hulknasty", "Polan", "Bustin", "Holy Malice" } },
    { id = "t3", name = "Team Somburz", leader = "Somburz",
        g1 = { "Somburz", "Phate", "Waka", "Shorty", "Boldie" }, g2 = { "Maexim", "Gaff", "B0xy", "Drdoom", "River G" } },
    { id = "t4", name = "Team Exigaet", leader = "Exigaet",
        g1 = { "Entice", "Orachnid", "Vivian", "Faxe", "Auv" }, g2 = { "Thundr", "Krb", "Exigaet", "Hyjax", "Motley" } },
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
function M:Resolve(entry)
    local out = {}
    if Low(entry) == "" then return out end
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

-- Current team settings (synced record, or the built-in roster).
function M:Team(id)
    local d = Default(id) or {}
    local r = Sync.guildBucket and Sync:Get("teams", id)
    local t = { id = id }
    for _, k in ipairs({ "name", "leader" }) do t[k] = (r and r[k]) or d[k] or "" end
    t.g1 = U.Copy((r and r.g1) or d.g1 or {})
    t.g2 = U.Copy((r and r.g2) or d.g2 or {})
    t.assists = U.Copy((r and r.assists) or {})
    t.on = (r and r.on) and true or false
    t.rosterOnly = (r and r.rosterOnly) and true or false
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

-- Who may change a team: officers, raid-lead ranks, and the team's leader/assistants.
function M:CanManage(t, name)
    name = name or ns.Me()
    if ns.Perm:IsOfficer(name) then return true end
    local r = ns.Guild:RankIndex(name)
    if r and r <= (ns.Perm:Config().raidLeadRank or 2) then return true end
    return t and (self:IsLeader(t, name) or self:IsAssist(t, name)) or false
end

Sync:DefineStore("teams", { scope = "guild", authority = function(sender, new, old)
    local t = M:Team(new.id)
    if old then
        t.leader, t.assists = old.leader or t.leader, old.assists or t.assists
    end
    return Default(new.id) ~= nil and M:CanManage(t, sender)
end })

function M:Save(t)
    local rec = { id = t.id, name = t.name, leader = t.leader, assists = t.assists, g1 = t.g1, g2 = t.g2,
        on = t.on and true or false, rosterOnly = t.rosterOnly and true or false }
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

function M:Processor(t) return self:Candidates(t)[1] end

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
    Announce(t, who, "invited", ns.Short(ns.Me()) .. " sent you an invite for " .. t.name .. ".", Note(t, "Invited " .. short .. " to " .. t.name .. "."))
    return "invited"
end

-- Every AGGRESSION client sees the chat line; only the responsible one acts.
-- With both copies loaded, the live copy handles invites so nobody is invited twice.
function M:Deferred()
    local live = ns.TEST and _G.AGGRESSION_API
    return live and live.RaidTeams and live.RaidTeams.enabled and true or false
end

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
    if ns.IsMe(who) and type(d.msg) == "string" then
        ns.Print(d.msg)
    end
    if fromLead and (M:IsLeader(t, ns.Me()) or M:IsAssist(t, ns.Me())) and d.res then
        M.log[t.id] = { text = ns.Short(sender) .. ": " .. tostring(d.note or d.msg or d.res), t = U.Now() }
        M:Refresh()
    end
end)

function M:OnEnable()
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
-- UI: four cards with the rosters and an invite toggle each
---------------------------------------------------------------------------
local CARD_W, CARD_H, ROW = 392, 200, 16

local function NameText(entry)
    local found = M:Resolve(entry)
    if #found == 1 then
        local m = found[1]
        local s = ns.ColorName(m.name, m.class)
        if not m.online and not ns.IsMe(m.name) then s = "|cff808080" .. ns.Short(m.name) .. "|r" end
        return s, m.online
    elseif #found > 1 then
        return entry .. " |cff808080(" .. #found .. " matches)|r"
    end
    return "|cff808080" .. entry .. "|r"
end

local function LeaderStatus(t)
    local found = M:Resolve(t.leader)
    if #found == 0 then return "|cffff8040not found in the guild|r" end
    for _, m in ipairs(found) do
        if ns.IsMe(m.name) then return "|cff20ff20you|r" end
    end
    for _, m in ipairs(found) do
        if m.online and ns.Comm:HasAddon(m.name) then return "|cff20ff20online with AGGRESSION|r" end
    end
    for _, m in ipairs(found) do
        if m.online then return "|cffffd100online, no AGGRESSION|r" end
    end
    return "|cff808080offline|r"
end

local function BuildCard(page, i)
    local c = UI:Inset(page, 0.5)
    c:SetSize(CARD_W, CARD_H)
    local col, row = (i - 1) % 2, math.floor((i - 1) / 2)
    c:SetPoint("TOPLEFT", col * (CARD_W + 8), -row * (CARD_H + 8))
    c.title = UI:Text(c, "", "normal")
    c.title:SetPoint("TOPLEFT", 10, -10)
    c.toggle = UI:Check(c, "Invites OFF", false, function(_, v)
        local ok, err = M:SetOn(c.id, v)
        if not ok then ns.Print(err or "Could not change this team.") end
        M:RefreshPage(page)
    end)
    c.toggle:SetPoint("TOPRIGHT", -84, -5)
    UI:Tooltip(c.toggle, function()
        return "Auto-invite", { "When ON, a guild member who types the team name in guild chat gets a raid invite from the team leader.",
            "Only the team leader, its assistants, officers and raid leads can change this." }
    end)
    c.leader = UI:Text(c, "", "smallHighlight")
    c.leader:SetPoint("TOPLEFT", 10, -32)
    c.leader:SetPoint("RIGHT", -10, 0)
    c.heads, c.names = {}, {}
    for g = 1, 2 do
        local x = 12 + (g - 1) * 188
        local h = UI:Text(c, "Grp " .. g, "small")
        h:SetPoint("TOPLEFT", x, -54)
        c.heads[g] = h
        c.names[g] = {}
        for r = 1, 5 do
            local fs = UI:Text(c, "", "smallHighlight")
            fs:SetPoint("TOPLEFT", x + 4, -54 - r * ROW)
            fs:SetWidth(176)
            c.names[g][r] = fs
        end
    end
    c.last = UI:Text(c, "", "disable")
    c.last:SetPoint("BOTTOMLEFT", 10, 10)
    c.last:SetPoint("RIGHT", -80, 0)
    c.edit = UI:Button(c, "Edit", 64, 20, function() M:EditDialog(c.id) end)
    c.edit:SetPoint("BOTTOMRIGHT", -8, 6)
    return c
end

function M:BuildPage(page)
    page.cards = {}
    for i = 1, #self.DEFAULTS do page.cards[i] = BuildCard(page, i) end
    page.hint = UI:Wrap(page, "", "smallHighlight")
    page.hint:SetPoint("BOTTOMLEFT", 2, 4)
    page.hint:SetPoint("RIGHT", 0, 0)
end

function M:RefreshPage(page)
    if not page or not page.cards then return end
    for i, t in ipairs(self:Teams()) do
        local c = page.cards[i]
        c.id = t.id
        c.title:SetText(t.name)
        c.toggle:SetValue(t.on)
        c.toggle:SetLabel(t.on and "|cff20ff20Invites ON|r" or "|cffff2020Invites OFF|r")
        local can = self:CanManage(t)
        c.toggle:SetEnabled(can)
        c.edit:SetShown(can)
        local lead = "Leader: " .. (t.leader ~= "" and t.leader or "?") .. "  (" .. LeaderStatus(t) .. ")"
        if #t.assists > 0 then lead = lead .. "   Assist: " .. table.concat(t.assists, ", ") end
        c.leader:SetText(lead)
        for g, list in ipairs({ t.g1, t.g2 }) do
            for r = 1, 5 do
                local e = list[r]
                local s = e and NameText(e) or "|cff505050-|r"
                if e and M.Matches(t.leader, e) then s = s .. " |cffffd100*|r" end
                c.names[g][r]:SetText(s)
            end
        end
        local l = self.log[t.id]
        c.last:SetText(l and (l.text .. "  " .. U.FormatAgo(l.t)) or "")
    end
    page.hint:SetText("Players type a team name (e.g. |cffffd100Team Marco|r) in guild chat. If that team's invites are ON, "
        .. "its leader's AGGRESSION invites them - they don't need the addon. The leader (or an assistant) must be online with AGGRESSION.")
end

function M:Refresh()
    if self.page and self.page:IsShown() then ns.Debounce("teams-refresh", 0.2, function() M:RefreshPage(M.page) end) end
end

function M:EditDialog(id)
    local t = self:Team(id)
    if not self:CanManage(t) then ns.Print("Only officers, raid leads and the team's leader can edit this team.") return end
    return UI:Form({
        title = "Edit " .. t.name, width = 420, submit = SAVE or "Save",
        fields = {
            { key = "name", label = "Team name (what players type in guild chat)", required = true },
            { key = "leader", label = "Raid leader (sends the invites)", required = true },
            { key = "assists", label = "Assistants who may also invite (comma separated)" },
            { key = "g1", label = "Group 1 (up to 5 names, comma separated)" },
            { key = "g2", label = "Group 2 (up to 5 names, comma separated)" },
            { key = "rosterOnly", label = "Only invite players on this roster", type = "check" },
        },
        values = { name = t.name, leader = t.leader, assists = table.concat(t.assists, ", "),
            g1 = table.concat(t.g1, ", "), g2 = table.concat(t.g2, ", "), rosterOnly = t.rosterOnly },
        onSubmit = function(v)
            local name = U.Trim(v.name or "")
            for _, other in ipairs(M:Teams()) do
                if other.id ~= id and Low(other.name) == Low(name) then return "Another team already uses that name." end
            end
            local g1, g2 = SplitNames(v.g1), SplitNames(v.g2)
            if #g1 > 5 or #g2 > 5 then return "Each group holds at most 5 players." end
            t.name, t.leader, t.assists, t.g1, t.g2, t.rosterOnly = name, U.Trim(v.leader or ""), SplitNames(v.assists), g1, g2, v.rosterOnly
            local ok, err = M:Save(t)
            if not ok then return err or "Could not save." end
            M:Refresh()
            return true
        end,
    })
end
