-- AGGRESSION :: Core/Sync.lua
-- Replicated record stores shared between AGGRESSION users.
--
-- Every store is a table of records keyed by id. Each record carries:
--   id  unique id      rv  revision (server time, monotonic per record)
--   au  last author    ow  owner       del  tombstone flag
-- Conflicts resolve last-writer-wins on (rv, au). Every incoming change is validated
-- against the store's authority rule using the sender's guild rank, so members cannot
-- forge officer data. Officer-scoped stores travel on the OFFICER channel and are only
-- served to officers.
--
-- Scopes:  guild   -> GUILD channel, synced on login from the best online peer
--          officer -> OFFICER channel, officers only
--          group   -> RAID/PARTY channel, synced when joining a group
local _, ns = ...
local U = ns.U
local Sync = {}
ns.Sync = Sync

Sync.stores = {}
Sync.pending = {}
local TOMBSTONE_TTL = 14 * 86400
local SINCE_MARGIN = 900

---------------------------------------------------------------------------
-- Definitions & binding
---------------------------------------------------------------------------
-- def = { scope = "guild"|"officer"|"group", authority = fn(sender, new, old) -> bool,
--         maxAge = seconds (records older than this by rv are pruned),
--         expireField = "expires" (records pruned when that time passes),
--         alsoGroup = bool (guild store also broadcast to the current group) }
function Sync:DefineStore(name, def)
    def = def or {}
    def.name = name
    def.scope = def.scope or "guild"
    self.stores[name] = def
    return def
end

function Sync:GuildKey()
    if not IsInGuild() then return nil end
    local gname, _, _, realm = GetGuildInfo("player")
    gname = ns.Clean(gname)
    if not gname or gname == "" then return nil end
    realm = ns.Clean(realm) or ns.Realm() or ""
    return gname .. "@" .. realm
end

function Sync:Bucket(key)
    local guilds = ns.db.guilds
    guilds[key] = guilds[key] or { stores = {}, meta = {} }
    guilds[key].stores = guilds[key].stores or {}
    guilds[key].meta = guilds[key].meta or {}
    return guilds[key]
end

-- Called when guild information becomes available (or changes).
function Sync:BindGuild()
    local key = self:GuildKey()
    local soloKey = "_solo:" .. ns.Me()
    local newKey = key or soloKey
    if self.gkey == newKey then return end
    self.gkey = newKey
    self.inGuild = key ~= nil
    self.guildBucket = self:Bucket(newKey)
    self.groupBucket = self:Bucket("_group")
    local meta = self.guildBucket.meta
    meta.guildName = key and key:match("^(.-)@") or nil
    self:PruneAll()
    ns.Emit("SYNC_BOUND", self.gkey)
    ns.Emit("STORE_CHANGED", "*")
    if self.inGuild then
        ns.After(6, function() Sync:Hello(true) end)
    end
end

function Sync:Meta() return self.guildBucket and self.guildBucket.meta end

local function BucketFor(self, def)
    if def.scope == "group" then return self.groupBucket end
    return self.guildBucket
end

function Sync:Records(store)
    local def = self.stores[store]
    if not def then error("unknown store " .. tostring(store)) end
    local bucket = BucketFor(self, def)
    if not bucket then return {} end
    bucket.stores[store] = bucket.stores[store] or {}
    return bucket.stores[store]
end

---------------------------------------------------------------------------
-- Queries
---------------------------------------------------------------------------
function Sync:Get(store, id)
    local r = self:Records(store)[id]
    if r and not r.del then return r end
end

function Sync:All(store, filter)
    local out = {}
    for _, r in pairs(self:Records(store)) do
        if not r.del and (not filter or filter(r)) then out[#out + 1] = r end
    end
    return out
end

function Sync:Count(store, filter) return #self:All(store, filter) end

function Sync:NewID(seed)
    self.counter = (self.counter or 0) + 1
    if seed then return U.Base36(U.Hash(seed)) end
    return U.Base36(U.Hash(ns.Me())) .. U.Base36(U.Now()) .. U.Base36(self.counter)
end

---------------------------------------------------------------------------
-- Permissions
---------------------------------------------------------------------------
function Sync:CanWrite(store, new, old, sender)
    local def = self.stores[store]
    if not def then return false end
    sender = sender or ns.Me()
    if def.scope == "officer" and not ns.Perm:IsOfficer(sender) then return false end
    if def.authority then
        local ok, res = pcall(def.authority, sender, new, old)
        return ok and res and true or false
    end
    return true
end

-- Common authority helpers for module stores.
Sync.Auth = {}
function Sync.Auth.Owner(sender, new, old)
    local owner = (old and old.ow) or (new and new.ow)
    return owner == sender or ns.Perm:IsOfficer(sender)
end
function Sync.Auth.Officer(sender) return ns.Perm:IsOfficer(sender) end
function Sync.Auth.RaidLead(sender) return ns.Perm:IsRaidLead(sender) end
function Sync.Auth.Anyone() return true end
function Sync.Auth.OwnerOrRaidLead(sender, new, old)
    return Sync.Auth.Owner(sender, new, old) or ns.Perm:IsRaidLead(sender)
end

---------------------------------------------------------------------------
-- Local writes
---------------------------------------------------------------------------
local function Newer(a, b)
    if not b then return true end
    if (a.rv or 0) ~= (b.rv or 0) then return (a.rv or 0) > (b.rv or 0) end
    return tostring(a.au or "") > tostring(b.au or "")
end

-- Writes a full record (creating an id when missing). Returns the stored record or nil, reason.
function Sync:Put(store, rec, silent)
    local def = self.stores[store]
    local records = self:Records(store)
    rec.id = rec.id or self:NewID()
    local old = records[rec.id]
    rec.ow = rec.ow or (old and old.ow) or ns.Me()
    if not self:CanWrite(store, rec, old) then
        return nil, "You do not have permission to change this."
    end
    rec.rv = math.max(U.Now(), ((old and old.rv) or 0) + 1)
    rec.au = ns.Me()
    records[rec.id] = rec
    if not silent then self:Broadcast(def, rec) end
    ns.Emit("STORE_CHANGED", store, rec, old, nil)
    return rec
end

function Sync:Update(store, id, fields)
    local cur = self:Records(store)[id]
    if not cur or cur.del then return nil, "Record not found." end
    local rec = U.Copy(cur)
    for k, v in pairs(fields) do rec[k] = v end
    return self:Put(store, rec)
end

function Sync:Delete(store, id)
    local cur = self:Records(store)[id]
    if not cur then return nil end
    return self:Put(store, { id = id, ow = cur.ow, del = true })
end

function Sync:Broadcast(def, rec)
    local payload = { s = def.name, r = rec }
    if def.scope == "officer" then
        ns.Comm:Send("PUT", payload, "OFFICER", nil, def.bulk)
    elseif def.scope == "group" then
        ns.Comm:Send("PUT", payload, "GROUP", nil, def.bulk)
    else
        if self.inGuild then ns.Comm:Send("PUT", payload, "GUILD", nil, def.bulk) end
        if def.alsoGroup and IsInGroup() then ns.Comm:Send("PUT", payload, "GROUP", nil, def.bulk) end
    end
end

---------------------------------------------------------------------------
-- Remote writes
---------------------------------------------------------------------------
local function SenderKnown(def, sender)
    if def.scope == "group" then return true end
    return ns.Guild:RankIndex(sender) ~= nil
end

function Sync:Apply(store, rec, sender)
    local def = self.stores[store]
    if not def or type(rec) ~= "table" or type(rec.id) ~= "string" or type(rec.rv) ~= "number" then return false end
    if not self.guildBucket then return false end
    -- Officer data is never stored by non-officers, even if it somehow arrives.
    if def.scope == "officer" and not ns.Perm:IsOfficer(ns.Me()) then return false end
    if def.scope == "group" and not ns.Guild:InMyGroup(sender) and not ns.Guild:RankIndex(sender) then return false end
    if not SenderKnown(def, sender) then
        -- Roster not loaded yet (or sender just joined): retry once the roster refreshes.
        if #self.pending < 500 then
            self.pending[#self.pending + 1] = { store = store, rec = rec, sender = sender, t = U.Now() }
        end
        return false
    end
    -- Reject revisions from the far future (bad clocks), allowing 10 minutes of skew.
    if rec.rv > U.Now() + 600 then return false end
    local records = self:Records(store)
    local old = records[rec.id]
    if not Newer(rec, old) then return false end
    -- The author field must be the actual sender of a direct PUT. Relayed sync data
    -- (PUTS) keeps the original author but is still authority-checked against it.
    local author = rec.au or sender
    if not self:CanWrite(store, rec, old, author) then
        ns.Debug("rejected", store, rec.id, "from", sender, "author", author)
        self.rejected = (self.rejected or 0) + 1
        self.lastRejected = tostring(store) .. " from " .. tostring(sender) .. " (author " .. tostring(author) .. ", owner " .. tostring(rec.ow) .. ")"
        return false
    end
    records[rec.id] = rec
    ns.Emit("STORE_CHANGED", store, rec, old, sender)
    return true
end

function Sync:RetryPending()
    local list = self.pending
    self.pending = {}
    local now = U.Now()
    for _, p in ipairs(list) do
        if now - p.t < 180 then
            local def = self.stores[p.store]
            if def and SenderKnown(def, p.sender) then
                self:Apply(p.store, p.rec, p.sender)
            else
                self.pending[#self.pending + 1] = p
            end
        end
    end
end

---------------------------------------------------------------------------
-- Pruning
---------------------------------------------------------------------------
function Sync:Prune(store)
    local def = self.stores[store]
    local records = self:Records(store)
    local now = U.Now()
    for id, r in pairs(records) do
        local remove = false
        if r.del then
            remove = (now - (r.rv or 0)) > TOMBSTONE_TTL
        else
            if def.maxAge and (now - (r.rv or 0)) > def.maxAge then remove = true end
            if def.expireField and r[def.expireField] and now > r[def.expireField] then remove = true end
        end
        if remove then records[id] = nil end
    end
end

function Sync:PruneAll()
    for name in pairs(self.stores) do ns.Try("prune:" .. name, self.Prune, self, name) end
end

---------------------------------------------------------------------------
-- Digest / Hello / sync requests
---------------------------------------------------------------------------
function Sync:Digest(scopeFilter)
    local d = {}
    for name, def in pairs(self.stores) do
        if not scopeFilter or scopeFilter[def.scope] then
            local maxRv, n = 0, 0
            for _, r in pairs(self:Records(name)) do
                n = n + 1
                if (r.rv or 0) > maxRv then maxRv = r.rv end
            end
            d[name] = { maxRv, n }
        end
    end
    return d
end

local GUILD_SCOPES = { guild = true, officer = true }

function Sync:Hello(requestSync)
    if not self.inGuild then return end
    local _, class = UnitClass("player")
    ns.Comm:Send("HELLO", { v = ns.version, c = class, dg = self:Digest(GUILD_SCOPES), rq = requestSync }, "GUILD")
    if requestSync then
        self.collecting = { started = U.Now(), offers = {} }
        ns.After(5, function() Sync:ChooseSources() end)
    end
end

function Sync:ChooseSources()
    local c = self.collecting
    self.collecting = nil
    if not c then return end
    local meta = self:Meta()
    meta.lastSync = meta.lastSync or {}
    local mine = self:Digest(GUILD_SCOPES)
    local iAmOfficer = ns.Perm:IsOfficer(ns.Me())
    local perPeer = {}
    for name, def in pairs(self.stores) do
        if GUILD_SCOPES[def.scope] and (def.scope ~= "officer" or iAmOfficer) then
            local best, bestRv, bestN = nil, (mine[name] and mine[name][1]) or 0, (mine[name] and mine[name][2]) or 0
            local fullNeeded = (meta.lastSync[name] or 0) == 0
            for peer, dg in pairs(c.offers) do
                local o = dg[name]
                if o and (def.scope ~= "officer" or ns.Perm:IsOfficer(peer)) then
                    if o[1] > bestRv or (fullNeeded and o[2] > bestN) or (o[1] == bestRv and o[2] > bestN) then
                        best, bestRv, bestN = peer, o[1], o[2]
                    end
                end
            end
            if best then
                perPeer[best] = perPeer[best] or {}
                table.insert(perPeer[best], name)
            end
        end
    end
    local lastOnline = meta.lastOnline or 0
    for peer, stores in pairs(perPeer) do
        local since = {}
        for _, s in ipairs(stores) do
            local last = math.min(meta.lastSync[s] or 0, lastOnline > 0 and lastOnline or (meta.lastSync[s] or 0))
            since[s] = math.max(0, last - SINCE_MARGIN)
            if (meta.lastSync[s] or 0) == 0 then since[s] = 0 end
        end
        ns.Debug("sync request to", peer, table.concat(stores, ","))
        ns.Comm:Send("SREQ", { s = since }, "WHISPER", peer)
    end
    local now = U.Now()
    for name in pairs(self.stores) do meta.lastSync[name] = now end
    meta.lastOnline = now
    ns.Emit("SYNC_REQUESTED")
end

-- Full resync: ask every store from scratch.
function Sync:ForceResync()
    local meta = self:Meta()
    if meta then meta.lastSync = {} meta.lastOnline = 0 end
    self:Hello(true)
end

function Sync:ServeRequest(sender, since)
    local count = 0
    local senderOfficer = ns.Perm:IsOfficer(sender)
    if ns.Guild:RankIndex(sender) == nil then return end
    for store, ts in pairs(since or {}) do
        local def = self.stores[store]
        if def and GUILD_SCOPES[def.scope] and (def.scope ~= "officer" or senderOfficer) then
            local batch, size = {}, 0
            for _, r in pairs(self:Records(store)) do
                if (r.rv or 0) > (tonumber(ts) or 0) then
                    batch[#batch + 1] = r
                    size = size + 1
                    count = count + 1
                    if size >= 8 then
                        ns.Comm:Send("PUTS", { s = store, rs = batch }, "WHISPER", sender, true)
                        batch, size = {}, 0
                    end
                end
            end
            if size > 0 then ns.Comm:Send("PUTS", { s = store, rs = batch }, "WHISPER", sender, true) end
        end
    end
    ns.Debug("served", count, "records to", sender)
end

-- Group stores: when joining a group, ask group members for current group data.
function Sync:GroupHello()
    if not IsInGroup() then return end
    ns.Comm:Send("GHELLO", { v = ns.version }, "GROUP")
end

function Sync:ServeGroup(sender)
    local candidates = {}
    for _, n in ipairs(ns.Guild:GroupPeers()) do
        if n ~= sender then candidates[#candidates + 1] = n end
    end
    if not ns.Comm:IAmResponder(candidates) then return end
    for name, def in pairs(self.stores) do
        if def.scope == "group" then
            local batch = {}
            for _, r in pairs(self:Records(name)) do
                batch[#batch + 1] = r
                if #batch >= 8 then
                    ns.Comm:Send("PUTS", { s = name, rs = batch }, "WHISPER", sender, true)
                    batch = {}
                end
            end
            if #batch > 0 then ns.Comm:Send("PUTS", { s = name, rs = batch }, "WHISPER", sender, true) end
        end
    end
end

---------------------------------------------------------------------------
-- Message handlers
---------------------------------------------------------------------------
local function ValidDist(def, dist)
    if def.scope == "officer" then return dist == "OFFICER" or dist == "WHISPER" end
    if def.scope == "group" then return dist == "RAID" or dist == "PARTY" or dist == "INSTANCE_CHAT" or dist == "WHISPER" end
    return dist == "GUILD" or dist == "WHISPER" or (def.alsoGroup and (dist == "RAID" or dist == "PARTY" or dist == "INSTANCE_CHAT"))
end

ns.Comm:RegisterHandler("PUT", function(sender, d, dist)
    if type(d) ~= "table" or type(d.r) ~= "table" then return end
    local def = Sync.stores[d.s]
    if not def or not ValidDist(def, dist) then return end
    -- Direct writes must be authored by the sender.
    d.r.au = sender
    Sync:Apply(d.s, d.r, sender)
end)

ns.Comm:RegisterHandler("PUTS", function(sender, d, dist)
    if type(d) ~= "table" or type(d.rs) ~= "table" then return end
    local def = Sync.stores[d.s]
    if not def or not ValidDist(def, dist) then return end
    if def.scope == "officer" and not ns.Perm:IsOfficer(sender) then return end
    local applied = 0
    local strict = ns.db.global.settings.strictRelay
    for _, r in ipairs(d.rs) do
        if type(r) == "table" then
            -- Strict mode: officer-authored data may only be relayed by officers.
            local forged = strict and r.au and r.au ~= sender and ns.Perm:IsOfficer(r.au) and not ns.Perm:IsOfficer(sender)
            if not forged and Sync:Apply(d.s, r, sender) then applied = applied + 1 end
        end
    end
    if applied > 0 then ns.Debug("synced", applied, d.s, "from", sender) end
end)

ns.Comm:RegisterHandler("HELLO", function(sender, d, dist)
    if dist ~= "GUILD" or type(d) ~= "table" then return end
    ns.Comm:NotePeer(sender, d.v, nil, d.c)
    -- Reply with our own digest so the newcomer can pick the best sync source.
    if d.rq then
        local _, class = UnitClass("player")
        local delay = 0.5 + math.random() * 2
        ns.After(delay, function()
            ns.Comm:Send("HI", { v = ns.version, c = class, dg = Sync:Digest(GUILD_SCOPES) }, "WHISPER", sender)
        end)
    end
    ns.Emit("PEER_HELLO", sender)
end)

ns.Comm:RegisterHandler("HI", function(sender, d)
    if type(d) ~= "table" then return end
    ns.Comm:NotePeer(sender, d.v, nil, d.c)
    if Sync.collecting and type(d.dg) == "table" then Sync.collecting.offers[sender] = d.dg end
end)

ns.Comm:RegisterHandler("SREQ", function(sender, d)
    if type(d) ~= "table" then return end
    Sync:ServeRequest(sender, d.s)
end)

ns.Comm:RegisterHandler("GHELLO", function(sender, d)
    ns.Guild:NoteGroupPeer(sender)
    ns.After(0.5 + math.random(), function() Sync:ServeGroup(sender) end)
end)

ns.On(ns, "ROSTER_UPDATED", function() if #Sync.pending > 0 then Sync:RetryPending() end end)
ns.On(ns, "LOGIN", function()
    ns.Ticker(600, function() Sync:PruneAll() end)
    -- Keep lastOnline fresh so a crash still yields a sensible "since" next login.
    ns.Ticker(120, function() local m = Sync:Meta() if m then m.lastOnline = U.Now() end end)
end)

-- Plain report printed after "Sync now", to see whether data is reaching this client.
function Sync:Report()
    local peers = ns.Comm:OnlinePeers()
    local names = {}
    for _, n in ipairs(peers) do names[#names + 1] = ns.Short(n) end
    ns.Print("Online with the addon (not counting you): " .. (#names > 0 and table.concat(names, ", ") or "nobody"))
    local owners, seen = {}, {}
    for _, r in ipairs(self:All("prof")) do
        if r.ow and not seen[r.ow] then seen[r.ow] = true owners[#owners + 1] = ns.Short(r.ow) end
    end
    table.sort(owners)
    ns.Print("Professions known for: " .. (#owners > 0 and table.concat(owners, ", ") or "nobody"))
    local st = ns.Comm.stats
    ns.Print(string.format("Messages sent %d, received %d, dropped %d, refused %d, waiting %d.",
        st.sent or 0, st.recv or 0, st.dropped or 0, self.rejected or 0, #(self.pending or {})))
    if self.lastRejected then ns.Print("Last refused: " .. self.lastRejected) end
end
