-- AGGRESSION :: Core/Guild.lua
-- Guild roster cache, group roster cache, activity sampling and the permission model.
local _, ns = ...
local U = ns.U
local Guild = {}
ns.Guild = Guild
local Perm = {}
ns.Perm = Perm

Guild.members = {}      -- fullName -> member
Guild.group = {}        -- fullName -> group member
Guild.groupPeers = {}   -- fullName -> true (AGGRESSION users in my group)
Guild.numOnline = 0
Guild.numTotal = 0

function Guild:Init()
    ns:RegisterEvent("GUILD_ROSTER_UPDATE", function() ns.Debounce("roster", 1, function() Guild:Scan() end) end)
    ns:RegisterEvent("PLAYER_GUILD_UPDATE", function() ns.Debounce("guildupd", 1, function() Guild:OnGuildChanged() end) end)
    ns:RegisterEvent("GUILD_MOTD", function(_, _, motd) Guild.motd = ns.Clean(motd) ns.Emit("MOTD_CHANGED") end)
    ns:RegisterEvent("GROUP_ROSTER_UPDATE", function() ns.Debounce("group", 0.5, function() Guild:ScanGroup() end) end)
    ns:RegisterEvent("PLAYER_ENTERING_WORLD", function() ns.Debounce("group", 1, function() Guild:ScanGroup() end) end)
    self:OnGuildChanged()
    self:Request()
    ns.Ticker(60, function() Guild:Request() end)
    ns.Ticker(900, function() Guild:SampleActivity() end)
    self:ScanGroup()
end

function Guild:Request()
    if not IsInGuild() then return end
    if C_GuildInfo and C_GuildInfo.GuildRoster then C_GuildInfo.GuildRoster()
    elseif GuildRoster then GuildRoster() end
end

function Guild:OnGuildChanged()
    if IsInGuild() and not GetGuildInfo("player") then
        -- Guild info not ready yet; try again shortly.
        ns.After(2, function() Guild:OnGuildChanged() end)
        return
    end
    ns.Sync:BindGuild()
    self:Scan()
end

function Guild:Scan()
    if not IsInGuild() then
        wipe(self.members)
        self.numOnline, self.numTotal = 0, 0
        ns.Emit("ROSTER_UPDATED")
        return
    end
    if not ns.Sync.gkey or not ns.Sync.inGuild then ns.Sync:BindGuild() end
    local meta = ns.Sync:Meta()
    meta.seen = meta.seen or {}
    local now = U.Now()
    local n = GetNumGuildMembers() or 0
    local online = 0
    local canOfficerNote = (C_GuildInfo and C_GuildInfo.CanViewOfficerNote and C_GuildInfo.CanViewOfficerNote())
        or (CanViewOfficerNote and CanViewOfficerNote())
    local fresh = {}
    for i = 1, n do
        local name, rankName, rankIndex, level, _, zone, note, officerNote, isOnline, status, class, _, _, isMobile = GetGuildRosterInfo(i)
        name = ns.FullName(ns.Clean(name))
        if name then
            local m = self.members[name] or {}
            m.name = name
            m.short = ns.Short(name)
            m.rank = ns.Clean(rankName, "")
            m.rankIndex = ns.Clean(rankIndex, 99)
            m.level = ns.Clean(level, 0)
            m.class = ns.Clean(class)
            m.zone = ns.Clean(zone, "")
            m.note = ns.Clean(note, "")
            m.officerNote = canOfficerNote and ns.Clean(officerNote, "") or nil
            m.online = ns.Clean(isOnline, false) and true or false
            m.status = ns.Clean(status, 0)
            m.mobile = ns.Clean(isMobile, false)
            m.index = i
            if m.online then
                online = online + 1
                meta.seen[name] = now
                m.lastOnline = now
            else
                local y, mo, d, h = GetGuildRosterLastOnline(i)
                y, mo, d, h = ns.Clean(y), ns.Clean(mo), ns.Clean(d), ns.Clean(h)
                if y == nil and mo == nil and d == nil and h == nil then
                    -- The client gave no last-online time: only use what we saw ourselves.
                    m.lastOnline = meta.seen[name]
                    m.recent = nil
                else
                    y, mo, d, h = y or 0, mo or 0, d or 0, h or 0
                    local ago = (((y * 365) + (mo * 30) + d) * 24 + h) * 3600
                    m.recent = ago == 0 -- logged off less than an hour ago
                    m.lastOnline = math.max(meta.seen[name] or 0, now - ago)
                end
            end
            fresh[name] = m
        end
    end
    self.members = fresh
    self.numOnline, self.numTotal = online, n
    local me = fresh[ns.Me()]
    self.myRankIndex = me and me.rankIndex
    local motd = GetGuildRosterMOTD and GetGuildRosterMOTD()
    self.motd = ns.Clean(motd, self.motd)
    ns.Emit("ROSTER_UPDATED")
end

function Guild:Get(name) return self.members[ns.FullName(name) or ""] end
function Guild:RankIndex(name)
    local m = self:Get(name)
    return m and m.rankIndex
end
function Guild:ClassOf(name)
    local full = ns.FullName(name)
    local m = full and self.members[full]
    if m and m.class then return m.class end
    local g = full and self.group[full]
    if g and g.class then return g.class end
    local p = full and ns.Comm and ns.Comm.peers[full]
    if p and p.class then return p.class end
    if full == ns.Me() then return select(2, UnitClass("player")) end
    return nil
end
-- Returns true/false when known, nil when the player is not in the guild roster.
function Guild:IsOnline(name)
    if ns.IsMe(name) then return true end
    local m = self:Get(name)
    if m then return m.online end
    if self.group[ns.FullName(name) or ""] then return true end
    return nil
end

function Guild:OnlineMembers()
    local out = {}
    for _, m in pairs(self.members) do if m.online then out[#out + 1] = m end end
    table.sort(out, function(a, b) return a.name < b.name end)
    return out
end

function Guild:Name()
    local meta = ns.Sync:Meta()
    return (meta and meta.guildName) or (IsInGuild() and ns.Clean(GetGuildInfo("player"))) or "No Guild"
end

function Guild:RankNames()
    local out = {}
    local n = GuildControlGetNumRanks and GuildControlGetNumRanks() or 0
    for i = 1, n do out[i - 1] = ns.Clean(GuildControlGetRankName(i), "Rank " .. (i - 1)) end
    if n == 0 then for i = 0, 9 do out[i] = "Rank " .. i end end
    return out, n
end

---------------------------------------------------------------------------
-- Activity sampling (guild activity reports for officers)
---------------------------------------------------------------------------
function Guild:SampleActivity()
    if not IsInGuild() or not ns.Sync:Meta() then return end
    local meta = ns.Sync:Meta()
    meta.activity = meta.activity or {}
    local t = date("*t")
    local slot = ((t.wday - 1) * 24) + t.hour
    local a = meta.activity[slot] or { 0, 0 }
    a[1] = a[1] + self.numOnline
    a[2] = a[2] + 1
    meta.activity[slot] = a
    meta.daily = meta.daily or {}
    local day = date("%Y-%m-%d")
    local dd = meta.daily[day] or { peak = 0, sum = 0, n = 0 }
    dd.peak = math.max(dd.peak, self.numOnline)
    dd.sum, dd.n = dd.sum + self.numOnline, dd.n + 1
    meta.daily[day] = dd
end

---------------------------------------------------------------------------
-- Group roster
---------------------------------------------------------------------------
function Guild:ScanGroup()
    local fresh = {}
    local wasInGroup = self.inGroup
    self.inGroup = IsInGroup()
    local n = GetNumGroupMembers() or 0
    local raid = IsInRaid()
    local function add(unit, subgroup)
        local name = ns.UnitFullName(unit)
        if not name then return end
        local _, class = UnitClass(unit)
        local role = UnitGroupRolesAssigned and UnitGroupRolesAssigned(unit)
        fresh[name] = {
            name = name, unit = unit, class = ns.Clean(class), subgroup = subgroup or 1,
            role = ns.Clean(role, "NONE"),
            leader = ns.Clean(UnitIsGroupLeader(unit), false),
            assist = ns.Clean(UnitIsGroupAssistant and UnitIsGroupAssistant(unit), false),
            online = ns.Clean(UnitIsConnected(unit), true),
            level = ns.Clean(UnitLevel(unit), 0),
        }
    end
    if raid then
        for i = 1, n do
            local _, _, subgroup = GetRaidRosterInfo(i)
            add("raid" .. i, ns.Clean(subgroup, 1))
        end
    elseif n > 0 then
        add("player", 1)
        for i = 1, n - 1 do add("party" .. i, 1) end
    end
    self.group = fresh
    for name in pairs(self.groupPeers) do if not fresh[name] then self.groupPeers[name] = nil end end
    if self.inGroup and not wasInGroup then
        ns.After(2, function() ns.Sync:GroupHello() end)
    end
    if not self.inGroup and wasInGroup then ns.Emit("GROUP_LEFT") end
    ns.Emit("GROUP_UPDATED")
end

function Guild:InMyGroup(name)
    local full = ns.FullName(name)
    return full and self.group[full] ~= nil
end

function Guild:NoteGroupPeer(name) self.groupPeers[ns.FullName(name)] = true end

function Guild:GroupPeers()
    local out = {}
    for name in pairs(self.group) do
        if (self.groupPeers[name] or ns.Comm.peers[name]) and not ns.IsMe(name) then out[#out + 1] = name end
    end
    table.sort(out)
    return out
end

function Guild:GroupMembers()
    local out = {}
    for _, g in pairs(self.group) do out[#out + 1] = g end
    table.sort(out, function(a, b)
        if a.subgroup ~= b.subgroup then return a.subgroup < b.subgroup end
        return a.name < b.name
    end)
    return out
end

function Guild:IsGroupLeadOrAssist(name)
    local g = self.group[ns.FullName(name) or ""]
    return g and (g.leader or g.assist) or false
end

---------------------------------------------------------------------------
-- Permission model
--   officer   : guild rank index <= officerRank (rank 0 is always officer)
--   raid lead : officer, or rank index <= raidLeadRank, or group leader/assistant
--   quartermaster : officer or listed in the quartermaster config
-- Settings live in the officer-editable "config" store so every client agrees.
---------------------------------------------------------------------------
Perm.DEFAULTS = { officerRank = 1, raidLeadRank = 2 }

function Perm:Config()
    local rec = ns.Sync.guildBucket and ns.Sync:Get("config", "perm")
    return rec or Perm.DEFAULTS
end

function Perm:IsOfficer(name)
    name = name or ns.Me()
    local r = Guild:RankIndex(name)
    if r == nil then return false end
    return r == 0 or r <= (self:Config().officerRank or 1)
end

function Perm:IsRaidLead(name)
    name = name or ns.Me()
    if self:IsOfficer(name) then return true end
    local r = Guild:RankIndex(name)
    if r and r <= (self:Config().raidLeadRank or 2) then return true end
    return Guild:IsGroupLeadOrAssist(name)
end

function Perm:IsQuartermaster(name)
    name = ns.FullName(name or ns.Me())
    if self:IsOfficer(name) then return true end
    local qms = self:Config().quartermasters or {}
    for _, q in ipairs(qms) do if ns.FullName(q) == name then return true end end
    return false
end

function Perm:IsGM(name)
    return Guild:RankIndex(name or ns.Me()) == 0
end

-- Guild-wide configuration (permissions, quartermasters, etc). Officer-only writes.
ns.Sync:DefineStore("config", { scope = "guild", authority = function(sender) return Perm:IsOfficer(sender) end })

---------------------------------------------------------------------------
-- Presence: small per-player status record (availability flags, zone, class info).
-- id = player full name. Refreshed every 20 minutes while online; expires after 1 hour.
---------------------------------------------------------------------------
local Presence = {}
ns.Presence = Presence
ns.Sync:DefineStore("presence", { scope = "guild", maxAge = 3600, alsoGroup = true,
    authority = function(sender, new) return new.id == sender end })

function Presence:Mine()
    return ns.Sync:Get("presence", ns.Me())
end

function Presence:Publish(fields)
    if not ns.Sync.guildBucket then return end
    local cur = ns.Sync:Records("presence")[ns.Me()]
    local rec = cur and not cur.del and U.Copy(cur) or { id = ns.Me(), avail = {} }
    rec.avail = rec.avail or {}
    for k, v in pairs(fields or {}) do
        if k == "avail" then for ak, av in pairs(v) do rec.avail[ak] = av end else rec[k] = v end
    end
    local _, class = UnitClass("player")
    rec.class, rec.level = class, UnitLevel("player")
    local pos = ns.Player:Position()
    rec.zone = pos.zone
    rec.ver = ns.version
    ns.Sync:Put("presence", rec)
end

function Presence:Get(name) return ns.Sync:Get("presence", ns.FullName(name) or "") end

function Presence:IsAvailable(name, key)
    local p = self:Get(name)
    return p and p.avail and p.avail[key] and ns.Guild:IsOnline(name) ~= false
end

-- Names of online players with an availability flag set.
function Presence:Who(key)
    local out = {}
    for _, p in ipairs(ns.Sync:All("presence")) do
        if p.avail and p.avail[key] and ns.Guild:IsOnline(p.id) ~= false then out[#out + 1] = p.id end
    end
    table.sort(out)
    return out
end

function Presence:SetAvailable(key, value)
    local mine = self:Mine()
    local flags = {}
    flags[key] = value and true or false
    self:Publish({ avail = flags })
    ns.Emit("PRESENCE_CHANGED")
end

ns.On(ns, "SYNC_BOUND", function()
    ns.After(8, function() Presence:Publish() end)
end)
ns.On(ns, "LOGIN", function()
    ns.Ticker(1200, function() Presence:Publish() end)
end)
