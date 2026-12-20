-- AGGRESSION :: Core/Sync.lua
-- Replicated record stores shared between AGGRESSION users.
--
-- Every store is a table of records keyed by id. Each record carries:
--   id  unique id      rv  revision (server time, monotonic per record)
--   au  last author    ow  owner       del  tombstone flag
-- Conflicts resolve last-writer-wins on (rv, au). Every incoming record is checked
-- against the store's field list (Sync.V) and size limit, then against the store's
-- authority rule using the sender's guild rank. Relayed sync data (PUTS) is only taken
-- from a peer we asked, and rights that come from rank must be held by the player passing
-- the record on, so members cannot forge officer data. Officer-scoped stores travel on
-- the OFFICER channel and are only served to officers.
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
Sync.asked = {}          -- player -> when we last asked them for sync data (or got some)
local TOMBSTONE_TTL = 14 * 86400
local SINCE_MARGIN = 900
-- Relayed sync data (PUTS) is only taken from a player we asked (SREQ) for it, while their
-- answer keeps coming: this many seconds after the request or their last batch.
local ASKED_WINDOW = 120
-- Largest record accepted from another player (serialized bytes).
local MAX_RECORD = 16 * 1024
-- Sync completion. A store only counts as synced once the peer has said how many records
-- it sent (SDONE) and all of them have arrived. A transfer that goes quiet for STALL seconds
-- before that is given up, and the whole sync is asked for again (at most MAX_RETRIES times,
-- RETRY_DELAY seconds apart, longer each time). Stores still missing records keep their old
-- lastSync, so the next request asks for everything since then again.
local STALL, MAX_RETRIES, RETRY_DELAY = 100, 2, 30
-- Serving sync data: messages wait in a per-requester list and only go to the send queue
-- while the bulk queues hold fewer than SERVE_BACKLOG parts, so a big sync can't overflow
-- them. A batch holds at most 8 records and about BATCH_BYTES serialized bytes.
local SERVE_BACKLOG, SERVE_MAX_JOBS, BATCH_BYTES, SERVE_STEP = 48, 20, 1800, 0.5
-- A repeat request from the same player within this many seconds is ignored while the
-- answer to the first is still going out.
local SERVE_REPEAT = 10
-- The most records an SDONE may say were sent for one store.
local MAX_SENT = 100000

---------------------------------------------------------------------------
-- Field checks. Every record from another player is checked against its store's field
-- list before it is stored, so a record of the wrong shape can't break a tab, a tooltip
-- or anyone else's client after it is passed on. Fields not in the list are kept as they
-- are (newer versions may add some) but count towards the size limit.
---------------------------------------------------------------------------
local V = {}
Sync.V = V
local function Finite(v) return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge end
function V.num(v) return Finite(v) end
function V.int(lo, hi) return function(v) return Finite(v) and v == math.floor(v) and v >= lo and v <= hi end end
function V.bool(v) return type(v) == "boolean" end
-- Free text another player wrote. A field checked with V.str is also cleaned (ns.SafeText:
-- no chat escape codes or control characters) when a record is stored, so it is safe to show.
-- Inside lists and maps it is only checked: some lists hold "|"-separated encodings.
local TEXT = setmetatable({}, { __mode = "k" })
function V.str(max)
    local f = function(v) return type(v) == "string" and #v <= max end
    TEXT[f] = max
    return f
end
function V.name(v) return ns.ValidName(v) end
function V.nameOrFalse(v) return v == false or ns.ValidName(v) end
function V.oneOf(set) return function(v) return type(v) == "string" and set[v] ~= nil end end
-- A short string, a number or a boolean.
function V.scalar(v)
    local t = type(v)
    return (t == "string" and #v <= 200) or Finite(v) or t == "boolean"
end
function V.either(a, b) return function(v) return a(v) or b(v) end end
-- A list (numeric keys only) of at most max values that each pass check.
function V.list(check, max)
    return function(v)
        if type(v) ~= "table" then return false end
        local n = 0
        for k, x in pairs(v) do
            n = n + 1
            if n > max or not Finite(k) or not check(x) then return false end
        end
        return true
    end
end
-- A table of at most max entries whose keys and values pass the two checks.
function V.map(key, val, max)
    return function(v)
        if type(v) ~= "table" then return false end
        local n = 0
        for k, x in pairs(v) do
            n = n + 1
            if n > max or not key(k) or not val(x) then return false end
        end
        return true
    end
end
-- A table whose listed fields pass their checks (other keys must be short scalars).
function V.shape(fields)
    return function(v)
        if type(v) ~= "table" then return false end
        for k, x in pairs(v) do
            local check = fields[k]
            if check then
                if not check(x) then return false end
            elseif not (type(k) == "string" and V.scalar(x)) then
                return false
            end
        end
        return true
    end
end
V.key = V.either(V.str(64), V.num)

-- Whether a record has the shape its store expects.
function Sync:Valid(store, rec)
    local def = self.stores[store]
    if not def or type(rec) ~= "table" then return false end
    if type(rec.id) ~= "string" or rec.id == "" or #rec.id > 128 then return false end
    if rec.rv ~= nil and not Finite(rec.rv) then return false end
    if rec.au ~= nil and not ns.ValidName(rec.au) then return false end
    if rec.ow ~= nil and not ns.ValidName(rec.ow) then return false end
    if rec.del ~= nil and type(rec.del) ~= "boolean" then return false end
    if def.idIsOwner and not ns.ValidName(rec.id) then return false end
    if rec.del then return true end
    for k, check in pairs(def.fields or {}) do
        local v = rec[k]
        if v ~= nil and not check(v) then return false end
    end
    if def.check and not def.check(rec) then return false end
    return true
end

-- Cleans the record's free-text fields in place (see V.str).
function Sync:CleanText(store, rec)
    local def = self.stores[store]
    if not def or not def.textFields or rec.del then return end
    for k, max in pairs(def.textFields) do
        if type(rec[k]) == "string" then rec[k] = ns.SafeText(rec[k], max) end
    end
end

local function Size(rec)
    local ok, text = pcall(ns.Serializer.Serialize, ns.Serializer, rec)
    return ok and type(text) == "string" and #text or math.huge
end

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
    def.textFields = {}
    for k, check in pairs(def.fields or {}) do
        if TEXT[check] then def.textFields[k] = TEXT[check] end
    end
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
    self:CleanText(store, rec)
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

local function Refuse(self, store, rec, sender, why)
    ns.Debug("rejected", store, rec and rec.id, "from", sender, why)
    self.rejected = (self.rejected or 0) + 1
    self.lastRejected = tostring(store) .. " from " .. tostring(sender) .. " (" .. why .. ")"
    return false
end

-- Whether the record would be allowed if its author were a plain member. A relayed
-- record's author can't be checked (only the player passing it on can), so rights that
-- come from rank are only taken from someone who has them.
function Sync:CanWriteAsMember(store, new, old, author)
    ns.Perm.demoted = author
    local ok = self:CanWrite(store, new, old, author)
    ns.Perm.demoted = nil
    return ok
end

-- Someone passed on a record that says I wrote it, newer than my own copy. I didn't, so
-- my own copy goes out again, newer than the false one, to put it right for everyone online.
function Sync:Reassert(store, mine, falseRv)
    self.reasserted = self.reasserted or {}
    local key = store .. "\001" .. mine.id
    local now, last = U.Now(), self.reasserted[key]
    -- Once a minute is enough, unless an even newer false copy turns up.
    if last and last.t > now - 60 and (falseRv or 0) <= last.rv then return end
    self.reasserted[key] = { t = now, rv = falseRv or 0 }
    local rec = U.Copy(mine)
    rec.rv, rec.au = nil, nil
    ns.After(1 + math.random() * 2, function()
        -- Put numbers the record after the one it replaces: make that the false one.
        local cur = Sync:Records(store)[rec.id]
        if cur then cur.rv = math.max(cur.rv or 0, falseRv or 0) end
        ns.Try("sync:reassert", Sync.Put, Sync, store, rec)
    end)
end

-- relayed = the record came in sync data (PUTS) passed on by sender, not written by them.
function Sync:Apply(store, rec, sender, relayed)
    local def = self.stores[store]
    if not def or type(rec) ~= "table" or type(rec.id) ~= "string" or type(rec.rv) ~= "number" then return false end
    if not self.guildBucket then return false end
    if not self:Valid(store, rec) then return Refuse(self, store, rec, sender, "malformed record") end
    if Size(rec) > (def.maxSize or MAX_RECORD) then return Refuse(self, store, rec, sender, "record too large") end
    -- Officer data is never stored by non-officers, even if it somehow arrives.
    if def.scope == "officer" and not ns.Perm:IsOfficer(ns.Me()) then return false end
    if def.scope == "group" and not ns.Guild:InMyGroup(sender) and not ns.Guild:RankIndex(sender) then return false end
    if not SenderKnown(def, sender) then
        -- Roster not loaded yet (or sender just joined): retry once the roster refreshes.
        if #self.pending < 500 then
            self.pending[#self.pending + 1] = { store = store, rec = rec, sender = sender, relayed = relayed, t = U.Now() }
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
    if relayed and author ~= sender then
        if author == ns.Me() then
            if old and old.au == ns.Me() then self:Reassert(store, old, rec.rv) end
            if old then return Refuse(self, store, rec, sender, "not written by me") end
        end
        -- Rank-based rights must come from the one passing it on; admin stores
        -- (strictRelay) are only taken from someone who may write them.
        local vouched = self:CanWrite(store, rec, old, sender)
        if not vouched and not def.strictRelay then vouched = self:CanWriteAsMember(store, rec, old, author) end
        if not vouched then
            return Refuse(self, store, rec, sender, "author " .. tostring(author) .. " can't be checked")
        end
    end
    if not self:CanWrite(store, rec, old, author) then
        return Refuse(self, store, rec, sender, "author " .. tostring(author) .. ", owner " .. tostring(rec.ow))
    end
    self:CleanText(store, rec)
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
                self:Apply(p.store, p.rec, p.sender, p.relayed)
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
        if not self:Valid(store, r) then
            -- Saved by an older version that took records of any shape.
            remove = true
        elseif r.del then
            remove = (now - (r.rv or 0)) > TOMBSTONE_TTL
        else
            if def.maxAge and (now - (r.rv or 0)) > def.maxAge then remove = true end
            if def.expireField and r[def.expireField] and now > r[def.expireField] then remove = true end
        end
        if remove then records[id] = nil else self:CleanText(store, r) end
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
-- What may be said about officer stores depends on who hears it: the guild channel and
-- members only learn about guild stores, officers also about officer stores.
local PUBLIC_SCOPES = { guild = true }
local function ScopesFor(name)
    return ns.Perm:IsOfficer(ns.Me()) and ns.Perm:IsOfficer(name) and GUILD_SCOPES or PUBLIC_SCOPES
end

-- retry = an automatic repeat after an incomplete sync (see CheckRequests).
function Sync:Hello(requestSync, retry)
    if not self.inGuild then return end
    if requestSync and not retry then self.retries = 0 end
    local _, class = UnitClass("player")
    ns.Comm:Send("HELLO", { v = ns.version, c = class, dg = self:Digest(PUBLIC_SCOPES), rq = requestSync }, "GUILD")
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
    local perPeer, officerPart = {}, {}
    local function Offer(o)
        return type(o) == "table" and Finite(o[1]) and Finite(o[2])
    end
    for name, def in pairs(self.stores) do
        if GUILD_SCOPES[def.scope] and (def.scope ~= "officer" or iAmOfficer) then
            local best, bestRv, bestN = nil, (mine[name] and mine[name][1]) or 0, (mine[name] and mine[name][2]) or 0
            local fullNeeded = (meta.lastSync[name] or 0) == 0
            -- Admin stores are only taken from officers (see Apply), so only ask officers.
            local officersOnly = def.scope == "officer" or def.strictRelay
            local bestOfficer, bestOfficerN = nil, 0
            local same = false
            for peer, dg in pairs(c.offers) do
                local o = type(dg) == "table" and dg[name]
                if Offer(o) then
                    local isOfficer = ns.Perm:IsOfficer(peer)
                    if isOfficer or not officersOnly then
                        if o[1] > bestRv or (fullNeeded and o[2] > bestN) or (o[1] == bestRv and o[2] > bestN) then
                            best, bestRv, bestN = peer, o[1], o[2]
                        end
                        if mine[name] and o[1] == mine[name][1] and o[2] == mine[name][2] then same = true end
                    end
                    if isOfficer and o[2] > bestOfficerN then bestOfficer, bestOfficerN = peer, o[2] end
                end
            end
            if best then
                perPeer[best] = perPeer[best] or {}
                table.insert(perPeer[best], name)
                -- Records an officer wrote are only taken from officers, so when a member
                -- serves this store, an officer is also asked for just those.
                if not ns.Perm:IsOfficer(best) and bestOfficer then
                    officerPart[bestOfficer] = officerPart[bestOfficer] or {}
                    table.insert(officerPart[bestOfficer], name)
                end
            elseif same then
                -- Nobody has more, and someone has exactly what I have: already in step.
                meta.lastSync[name] = U.Now()
            end
        end
    end
    local lastOnline = meta.lastOnline or 0
    local function Since(list)
        local since = {}
        for _, s in ipairs(list or {}) do
            local last = math.min(meta.lastSync[s] or 0, lastOnline > 0 and lastOnline or (meta.lastSync[s] or 0))
            since[s] = math.max(0, last - SINCE_MARGIN)
            if (meta.lastSync[s] or 0) == 0 then since[s] = 0 end
        end
        return since
    end
    local now = U.Now()
    local peers = {}
    for peer in pairs(perPeer) do peers[peer] = true end
    for peer in pairs(officerPart) do peers[peer] = true end
    -- Earlier requests are replaced: anything they still missed is asked for again here.
    self.requests, self.syncing = {}, {}
    for peer in pairs(peers) do
        ns.Debug("sync request to", peer, table.concat(perPeer[peer] or {}, ","), "officer part:", table.concat(officerPart[peer] or {}, ","))
        self.asked[peer] = now
        local id = self:NewID()
        local req = { id = id, t = now, last = now, stores = {}, got = {}, want = {} }
        for _, list in pairs({ perPeer[peer] or {}, officerPart[peer] or {} }) do
            for _, name in ipairs(list) do
                req.stores[name] = true
                self.syncing[name] = self.syncing[name] or { t = now, waiting = {} }
                self.syncing[name].waiting[peer] = true
            end
        end
        self.requests[peer] = req
        ns.Comm:Send("SREQ", { s = Since(perPeer[peer]), o = officerPart[peer] and Since(officerPart[peer]) or nil, id = id }, "WHISPER", peer)
    end
    -- A store counts as synced only once its records have arrived (see StoreProgress).
    self.checkToken = (self.checkToken or 0) + 1
    local token = self.checkToken
    if next(self.requests) then ns.After(STALL / 4, function() Sync:CheckRequests(token) end) end
    meta.lastOnline = now
    ns.Emit("SYNC_REQUESTED")
end

-- Once everything a peer sent for a store has arrived, that peer's part of it is done;
-- when every peer asked for the store is done, it counts as synced from the request time.
-- skipped = the peer didn't serve that store at all: its part ends, but the store is
-- not marked synced, and any other peer's part of it no longer marks it either.
function Sync:StoreProgress(peer, store, skipped)
    local req = self.requests and self.requests[peer]
    if not req or not req.stores[store] then return end
    local want = req.want[store]
    if not skipped and (not want or (req.got[store] or 0) < want) then return end
    req.stores[store] = nil
    local st = self.syncing and self.syncing[store]
    if st then
        st.waiting[peer] = nil
        if skipped then st.skipped = true end
        if not next(st.waiting) then
            self.syncing[store] = nil
        end
        if not next(st.waiting) and not st.skipped then
            local meta = self:Meta()
            if meta then
                meta.lastSync = meta.lastSync or {}
                meta.lastSync[store] = st.t
            end
            ns.Debug("synced", store)
        end
    end
    if not next(req.stores) then self.requests[peer] = nil end
end

-- Peers whose sync answers end with SDONE (they say so in HI with sd = true).
Sync.saysDone = {}
local function SaysDone(peer) return Sync.saysDone[peer] == true end

-- Gives up on requests that went quiet, and asks again if a peer that reports how much it
-- sent didn't get it all to us. A peer on an older version (no SDONE) isn't asked again.
function Sync:CheckRequests(token)
    if not self.requests or token ~= self.checkToken then return end
    local now = U.Now()
    local lost = false
    for peer, req in pairs(self.requests) do
        if now - (req.last or req.t) > STALL then
            if next(req.want) or SaysDone(peer) then
                ns.Debug("sync from", peer, "incomplete")
                lost = true
            else
                -- An older version (no SDONE): as before 2.8.0, its stores count as synced
                -- from the request time once its answer has gone quiet, so it isn't asked
                -- for everything again at every login.
                local meta = self:Meta()
                for store in pairs(req.stores) do
                    local st = self.syncing and self.syncing[store]
                    if meta and st and not st.skipped then
                        st.waiting[peer] = nil
                        if not next(st.waiting) then
                            meta.lastSync = meta.lastSync or {}
                            meta.lastSync[store] = st.t
                            self.syncing[store] = nil
                        end
                    end
                end
            end
            self.requests[peer] = nil
        end
    end
    if next(self.requests) then
        ns.After(STALL / 4, function() Sync:CheckRequests(token) end)
        return
    end
    self.syncing = {}
    if lost and (self.retries or 0) < MAX_RETRIES then
        self.retries = (self.retries or 0) + 1
        ns.After(RETRY_DELAY * self.retries, function() Sync:Hello(true, true) end)
    end
end

-- since = { store = time }: every record changed after that time.
-- officerPart = { store = time }: only the records an officer wrote (asked of an officer
-- when a member serves the rest of that store).
function Sync:ServeRequest(sender, since, officerPart, id)
    local senderOfficer = ns.Perm:IsOfficer(sender)
    if ns.Guild:RankIndex(sender) == nil then return end
    -- One answer at a time per player: a repeat within a few seconds waits for the first.
    local key = sender .. "\001sync"
    local cur = self.serving[key]
    if cur and U.Now() - cur.t < SERVE_REPEAT then return end
    local segs, sent, count = {}, {}, 0
    local function Serve(list, onlyOfficers)
        if type(list) ~= "table" then return end
        for store, ts in pairs(list) do
            local def = self.stores[store]
            if def and GUILD_SCOPES[def.scope] and (def.scope ~= "officer" or senderOfficer) then
                local recs = {}
                for _, r in pairs(self:Records(store)) do
                    if (r.rv or 0) > (tonumber(ts) or 0) and (not onlyOfficers or (r.au and ns.Perm:IsOfficer(r.au))) then
                        recs[#recs + 1] = r
                    end
                end
                count = count + #recs
                sent[store] = (sent[store] or 0) + #recs
                if #recs > 0 then segs[#segs + 1] = { store = store, recs = recs } end
            end
        end
    end
    Serve(since, false)
    Serve(officerPart, true)
    -- Say how many records went out, so the requester knows when it has them all.
    -- Older versions don't send an id and don't expect this.
    local done
    if type(id) == "string" and id ~= "" and #id <= 32 then
        done = { id = id, n = sent }
    else
        id = nil
    end
    self:Queue(key, sender, segs, done, id)
    ns.Debug("serving", count, "records to", sender)
end

-- Sync data waiting to be sent, one job per requester (and kind: guild sync or group data),
-- sent a message at a time, taking turns, while the bulk send queues have room (see
-- SERVE_BACKLOG). Batches are made just before they are sent.
Sync.serving = {}
Sync.serveOrder = {}
function Sync:Queue(key, target, segs, done, id)
    if #segs == 0 and not done then return end
    if not self.serving[key] then
        if #self.serveOrder >= SERVE_MAX_JOBS then
            ns.Debug("too many sync requests; not serving", target)
            return
        end
        self.serveOrder[#self.serveOrder + 1] = key
    end
    -- A new request from the same player replaces what was still waiting for them.
    self.serving[key] = { target = target, segs = segs, seg = 1, pos = 1, done = done, id = id, t = U.Now() }
    if not self.serveTimer then
        self.serveTimer = true
        ns.After(0, function() Sync:ServeStep() end)
    end
end

-- The job's next message: a PUTS of at most 8 records and about BATCH_BYTES bytes, then
-- its SDONE, then nil.
local function NextMessage(job)
    while job.segs[job.seg] do
        local seg = job.segs[job.seg]
        if job.pos > #seg.recs then
            job.seg, job.pos = job.seg + 1, 1
        else
            local batch, bytes = {}, 0
            while seg.recs[job.pos] and #batch < 8 do
                local size = Size(seg.recs[job.pos])
                if #batch > 0 and bytes + size > BATCH_BYTES then break end
                batch[#batch + 1] = seg.recs[job.pos]
                bytes = bytes + size
                job.pos = job.pos + 1
            end
            return "PUTS", { s = seg.store, rs = batch }
        end
    end
    if job.done then
        local d = job.done
        job.done = nil
        return "SDONE", d
    end
end

function Sync:ServeStep()
    self.serveTimer = nil
    local order = self.serveOrder
    local turn = 1
    while #order > 0 and ns.Comm:Backlog(true) < SERVE_BACKLOG do
        if turn > #order then turn = 1 end
        local key = order[turn]
        local job = self.serving[key]
        local t, d
        if job and not ns.Comm:Offline(job.target) then t, d = NextMessage(job) end
        if not t then
            -- Done, or they logged off: forget the rest.
            self.serving[key] = nil
            table.remove(order, turn)
        else
            ns.Comm:Send(t, d, "WHISPER", job.target, true)
            turn = turn + 1
        end
    end
    if #order > 0 then
        self.serveTimer = true
        ns.After(SERVE_STEP, function() Sync:ServeStep() end)
    end
end

-- Group stores: when joining a group, ask group members for current group data.
function Sync:GroupHello()
    if not IsInGroup() then return end
    self.groupAsked = U.Now()
    ns.Comm:Send("GHELLO", { v = ns.version }, "GROUP")
end

function Sync:ServeGroup(sender)
    local candidates = {}
    for _, n in ipairs(ns.Guild:GroupPeers()) do
        if n ~= sender then candidates[#candidates + 1] = n end
    end
    if not ns.Comm:IAmResponder(candidates) then return end
    local segs = {}
    for name, def in pairs(self.stores) do
        if def.scope == "group" then
            local recs = {}
            for _, r in pairs(self:Records(name)) do recs[#recs + 1] = r end
            if #recs > 0 then segs[#segs + 1] = { store = name, recs = recs } end
        end
    end
    self:Queue(sender .. "\001group", sender, segs)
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
    -- Sync data is only taken from someone we asked for it, while their answer comes in.
    local now = U.Now()
    local asked = def.scope == "group" and Sync.groupAsked or Sync.asked[sender]
    if not asked or now - asked > ASKED_WINDOW then
        Sync.rejected = (Sync.rejected or 0) + 1
        Sync.lastRejected = tostring(d.s) .. " from " .. tostring(sender) .. " (not asked for)"
        return
    end
    if def.scope ~= "group" then Sync.asked[sender] = now end
    -- Count what arrived for an open sync request (every record, taken or refused).
    local req = def.scope ~= "group" and Sync.requests and Sync.requests[sender]
    if req and req.stores[d.s] then
        local n = 0
        for _, r in ipairs(d.rs) do if type(r) == "table" then n = n + 1 end end
        req.got[d.s] = (req.got[d.s] or 0) + n
        req.last = now
    end
    local applied = 0
    for _, r in ipairs(d.rs) do
        -- Every record is checked on its own (see Apply): whoever passes a record on must be
        -- able to vouch for it, so nobody can hand out made-up records in someone else's name.
        if type(r) == "table" and Sync:Apply(d.s, r, sender, true) then applied = applied + 1 end
    end
    if applied > 0 then ns.Debug("synced", applied, d.s, "from", sender) end
    if req then Sync:StoreProgress(sender, d.s) end
end)

ns.Comm:RegisterHandler("HELLO", function(sender, d, dist)
    if dist ~= "GUILD" or type(d) ~= "table" or not ns.Guild:Get(sender) then return end
    ns.Comm:NotePeer(sender, d.v, nil, d.c)
    -- Reply with our own digest so the newcomer can pick the best sync source.
    if d.rq then
        local _, class = UnitClass("player")
        local delay = 0.5 + math.random() * 2
        ns.After(delay, function()
            ns.Comm:Send("HI", { v = ns.version, c = class, dg = Sync:Digest(ScopesFor(sender)), sd = true }, "WHISPER", sender)
        end)
    end
    ns.Emit("PEER_HELLO", sender)
end)

ns.Comm:RegisterHandler("HI", function(sender, d, dist)
    if dist ~= "WHISPER" or type(d) ~= "table" or not ns.Guild:Get(sender) then return end
    ns.Comm:NotePeer(sender, d.v, nil, d.c)
    if Sync.collecting and type(d.dg) == "table" then
        Sync.collecting.offers[sender] = d.dg
        Sync.saysDone[sender] = d.sd == true or nil
    end
end)

ns.Comm:RegisterHandler("SREQ", function(sender, d)
    if type(d) ~= "table" then return end
    Sync:ServeRequest(sender, d.s, d.o, d.id)
end)

-- The end of a sync answer: how many records were sent for each store asked for.
ns.Comm:RegisterHandler("SDONE", function(sender, d, dist)
    if dist ~= "WHISPER" or type(d) ~= "table" or type(d.n) ~= "table" then return end
    local req = Sync.requests and Sync.requests[sender]
    if not req or type(d.id) ~= "string" or d.id ~= req.id then return end
    -- Only stores we asked this peer for, and only plausible counts.
    local counts = {}
    for store in pairs(req.stores) do
        local n = d.n[store]
        -- Left out: not served to us (they don't know the store, or don't see us as an
        -- officer). Nothing more is coming from them, but nothing was synced either.
        if n ~= nil and not (Finite(n) and n >= 0 and n <= MAX_SENT and n == math.floor(n)) then return end
        counts[store] = n or false
    end
    req.last = U.Now()
    for store, n in pairs(counts) do
        if n then
            req.want[store] = n
            Sync:StoreProgress(sender, store)
        else
            Sync:StoreProgress(sender, store, true)
        end
    end
end)

local function OnGroupHello(sender, retried)
    if not ns.Guild:InMyGroup(sender) then
        -- My own group list may not have caught up with their joining yet.
        if not retried then ns.After(1.5, function() OnGroupHello(sender, true) end) end
        return
    end
    ns.Guild:NoteGroupPeer(sender)
    ns.After(0.5 + math.random(), function() Sync:ServeGroup(sender) end)
end
ns.Comm:RegisterHandler("GHELLO", function(sender) OnGroupHello(sender) end)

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
    local waiting = {}
    for store in pairs(self.syncing or {}) do waiting[#waiting + 1] = store end
    table.sort(waiting)
    if #waiting > 0 then ns.Print("Still syncing: " .. table.concat(waiting, ", ")) end
end
