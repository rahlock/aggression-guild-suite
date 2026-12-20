-- AGGRESSION :: Core/Guild.lua
-- Guild roster cache, group roster cache and the permission model.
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
    -- Rank permissions edited in guild control: re-read who counts as an officer.
    ns:RegisterEvent("GUILD_RANKS_UPDATE", function() Perm.officerRanks = nil Guild:Request() end)
    ns:RegisterEvent("GUILD_MOTD", function(_, _, motd) Guild.motd = ns.Clean(motd) ns.Emit("MOTD_CHANGED") end)
    ns:RegisterEvent("GROUP_ROSTER_UPDATE", function() ns.Debounce("group", 0.5, function() Guild:ScanGroup() end) end)
    ns:RegisterEvent("PLAYER_ENTERING_WORLD", function() ns.Debounce("group", 1, function() Guild:ScanGroup() end) end)
    self:OnGuildChanged()
    self:Request()
    ns.Ticker(60, function() Guild:Request() end)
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

function Guild:Name()
    local meta = ns.Sync:Meta()
    return (meta and meta.guildName) or (IsInGuild() and ns.Clean(GetGuildInfo("player"))) or "No Guild"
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

function Guild:IsGroupLeadOrAssist(name)
    local g = self.group[ns.FullName(name) or ""]
    return g and (g.leader or g.assist) or false
end

---------------------------------------------------------------------------
-- Permission model (always from the live guild roster, never from names or claims)
--   officer   : the Guild Master (rank 0) or a rank the guild has set up as an officer
--               rank (it can read officer chat). When the game doesn't tell us rank
--               permissions, ranks 0..officerRank count (default: the top two ranks).
--   raid lead : officer, or rank index <= raidLeadRank, or group leader/assistant
-- A player who is not in the guild roster is never an officer.
---------------------------------------------------------------------------
Perm.DEFAULTS = { officerRank = 1, raidLeadRank = 2 }

function Perm:Config()
    local rec = ns.Sync.guildBucket and ns.Sync:Get("config", "perm")
    return rec or Perm.DEFAULTS
end

-- Which rank indexes are officer ranks, read from the guild's own rank settings when the
-- client offers them. nil = not available (then the rank-number rule is used).
local OFFICER_CHAT_LISTEN = 3
function Perm:OfficerRanks()
    if self.officerRanks ~= nil then return self.officerRanks or nil end
    self.officerRanks = false
    local get = C_GuildInfo and C_GuildInfo.GuildControlGetRankFlags
    local n = GuildControlGetNumRanks and ns.Clean(GuildControlGetNumRanks()) or 0
    if not get or n == 0 then return nil end
    local ranks = {}
    for i = 1, n do
        local ok, flags = pcall(get, i)
        if not ok or type(flags) ~= "table" then return nil end
        ranks[i - 1] = ns.Clean(flags[OFFICER_CHAT_LISTEN], false) and true or false
    end
    -- Sanity check: the Guild Master can always read officer chat. If the client says
    -- otherwise it isn't telling us real permissions, so don't trust any of it.
    if not ranks[0] then return nil end
    self.officerRanks = ranks
    return ranks
end
ns.On(ns, "ROSTER_UPDATED", function() Perm.officerRanks = nil end)

-- While Sync checks whether a relayed record would also be allowed from a plain member,
-- Perm.demoted names that player: they count as neither officer nor raid lead.
function Perm:IsOfficer(name)
    name = name or ns.Me()
    if self.demoted and name == self.demoted then return false end
    local r = Guild:RankIndex(name)
    if r == nil then return false end
    if r == 0 then return true end
    local ranks = self:OfficerRanks()
    if ranks then return ranks[r] == true end
    return r <= (self:Config().officerRank or 1)
end

function Perm:IsRaidLead(name)
    name = name or ns.Me()
    if self.demoted and name == self.demoted then return false end
    if self:IsOfficer(name) then return true end
    local r = Guild:RankIndex(name)
    if r and r <= (self:Config().raidLeadRank or 2) then return true end
    return Guild:IsGroupLeadOrAssist(name)
end

-- Guild-wide configuration (permissions, quartermasters, etc). Officer-only writes.
local V = ns.Sync.V
ns.Sync:DefineStore("config", { scope = "guild", strictRelay = true,
    fields = { officerRank = V.int(0, 20), raidLeadRank = V.int(0, 20) },
    authority = function(sender) return Perm:IsOfficer(sender) end })

---------------------------------------------------------------------------
-- Presence: small per-player status record (availability flags, zone, class info).
-- id = player full name. Refreshed every 20 minutes while online; expires after 1 hour.
---------------------------------------------------------------------------
local Presence = {}
ns.Presence = Presence
ns.Sync:DefineStore("presence", { scope = "guild", maxAge = 3600, alsoGroup = true, idIsOwner = true,
    fields = { avail = V.map(V.str(40), V.scalar, 40), class = V.str(20), level = V.num, zone = V.str(100), ver = V.str(40) },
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
