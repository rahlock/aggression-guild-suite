-- AGGRESSION :: Core/Comm.lua
-- Addon-message transport: prefixes, per-prefix throttled queues, chunking/reassembly,
-- messaging-lockdown handling (instances/encounters), peers and version checking.
--
-- Two prefixes are used so bulk synchronisation never delays realtime traffic:
--   AGGR   control: small realtime messages (claims, pings, hellos)
--   AGGRS  bulk:    store synchronisation
local _, ns = ...
local U = ns.U
local Comm = {}
ns.Comm = Comm

local P = ns.TEST and "AGGT" or "AGGR"
Comm.PREFIX = P
Comm.BULK = P .. "S"
-- The client throttles each prefix separately, so traffic is spread over a small pool.
-- Records resolve by revision (not arrival order), so cross-prefix reordering is safe.
Comm.CONTROL_POOL = { P, P .. "2" }
Comm.BULK_POOL = { P .. "S", P .. "S2", P .. "S3" }
Comm.ALL = {}
for _, p in ipairs(Comm.CONTROL_POOL) do Comm.ALL[p] = true end
for _, p in ipairs(Comm.BULK_POOL) do Comm.ALL[p] = true end
Comm.MAX_PAYLOAD = 240
Comm.handlers = {}
Comm.peers = {}          -- fullName -> { ver, proto, seen, class }
Comm.stats = { sent = 0, recv = 0, bytesOut = 0, bytesIn = 0, dropped = 0, lockdownDeferrals = 0 }

-- Token bucket per prefix: the client throttles each prefix to roughly 10 messages
-- with ~1/sec regeneration. We stay under that to avoid silent drops.
local BUCKET_MAX, BUCKET_RATE = 8, 0.9
local buckets = {}
local queues = {}        -- prefix -> list of { dist, target, text }
Comm._queues = queues
local buffers = {}       -- reassembly: key -> { parts }
-- A message is at most as long as a full send queue (see Send); anything longer, or one
-- whose parts stop coming, is thrown away so it can't grow without end.
local MAX_PARTS, PART_TIMEOUT = 400, 60
-- Messages are only taken from guild members and people in my group. One from someone the
-- rosters don't know yet (they just joined, or the roster hasn't loaded) waits this long
-- for a roster update, within these limits, and is then thrown away.
-- Longer than the 60 s roster poll; one sender may only use a small share of the room.
local HOLD_FOR, HOLD_MAX, HOLD_BYTES = 90, 100, 64 * 1024
local HOLD_PER_SENDER, HOLD_BYTES_PER_SENDER = 10, 16 * 1024
local held, heldBytes = {}, 0
Comm._held = held
-- Pause for a channel after the game refuses a send on it because addon messages are locked
-- down there right now; a part still refused after LOCKDOWN_GIVE_UP seconds is dropped.
local LOCKDOWN_PAUSE, LOCKDOWN_GIVE_UP = 5, 600
Comm.distPaused = {}     -- dist -> GetTime() until which sends on it wait

local function Bucket(prefix)
    local b = buckets[prefix]
    local now = GetTime()
    if not b then
        b = { tokens = BUCKET_MAX, t = now }
        buckets[prefix] = b
    end
    b.tokens = math.min(BUCKET_MAX, b.tokens + (now - b.t) * BUCKET_RATE)
    b.t = now
    return b
end

---------------------------------------------------------------------------
-- Offline whisper targets. Whispering an addon message to someone who just logged off
-- makes the game print "No player named ... is currently playing" once per message part.
-- We skip players the guild roster shows offline, and when the game says someone isn't
-- online we drop what is still queued for them and hide that line (only for names we
-- addon-whispered in the last few seconds, so your own whispers still show it).
---------------------------------------------------------------------------
Comm.whispered = {}      -- lower-case short name -> time of our last addon whisper
Comm.gone = {}           -- lower-case short name -> time the game said they're offline
Comm.GONE_FOR = 60

local function Key(name)
    return (tostring(name or ""):gsub("[%s%-]+", "-"):lower())
end
Comm.Key = Key

function Comm:Offline(target)
    local gone = self.gone[Key(target)]
    local p = self.peers[ns.FullName(target) or ""]
    local seen = p and p.seen
    -- Heard from them since the game said they were gone: they're back.
    if gone and not (seen and seen > gone) and U.Now() - gone < self.GONE_FOR then return true end
    -- The roster can lag behind someone logging in: anyone we heard from lately is online.
    if seen and U.Now() - seen < 120 then return false end
    if ns.Guild and ns.Guild.IsOnline and ns.Guild:IsOnline(target) == false then return true end
    return false
end

function Comm:PurgeTarget(target)
    local k = Key(target)
    for _, q in pairs(queues) do
        for i = #q, 1, -1 do
            if q[i].dist == "WHISPER" and Key(q[i].target) == k then
                table.remove(q, i)
                self.stats.dropped = self.stats.dropped + 1
            end
        end
    end
end

local function NotFoundPattern()
    local fmt = ERR_CHAT_PLAYER_NOT_FOUND_S or "No player named '%s' is currently playing."
    return "^" .. fmt:gsub("([%(%)%.%+%-%*%?%[%]%^%$])", "%%%1"):gsub("%%s", "(.+)") .. "$"
end

-- true when this system line is the game telling us an addon whisper had nobody to go to.
function Comm:OnNotFound(text)
    if type(text) ~= "string" or ns.IsSecret(text) then return false end
    local who = text:match(NotFoundPattern())
    if not who then return false end
    local k = Key(who)
    self.gone[k] = U.Now()
    self:PurgeTarget(who)
    local sent = self.whispered[k]
    return sent ~= nil and U.Now() - sent < 10
end

function Comm:Init()
    if self.ready then return end
    self.ready = true
    local reg = C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix or RegisterAddonMessagePrefix
    if reg then
        for p in pairs(self.ALL) do pcall(reg, p) end
    end
    ns:RegisterEvent("CHAT_MSG_ADDON", function(_, _, prefix, text, dist, sender)
        if Comm.ALL[prefix] then Comm:OnReceive(prefix, text, dist, sender) end
    end)
    self.ticker = ns.Ticker(0.25, function() Comm:Pump() end)
    if ChatFrame_AddMessageEventFilter then
        ChatFrame_AddMessageEventFilter("CHAT_MSG_SYSTEM", function(_, _, text)
            local ok, hide = pcall(Comm.OnNotFound, Comm, text)
            if ok and hide then return true end
        end)
    end
    ns.Ticker(300, function() Comm:PrunePeers() Comm:PruneBuffers() Comm:ExpireHeld() end)
    -- Versions saved by older releases, which took them from anyone.
    local seen = ns.db and ns.db.global and ns.db.global.peersSeen
    if type(seen) == "table" then
        for name, v in pairs(seen) do
            if not ns.ValidName(name) or not Comm.CleanVersion(v) then seen[name] = nil end
        end
    end
end

---------------------------------------------------------------------------
-- Lockdown detection (Midnight-style addon message restrictions)
---------------------------------------------------------------------------
function Comm:InLockdown()
    if C_ChatInfo and C_ChatInfo.InChatMessagingLockdown then
        local ok, locked = pcall(C_ChatInfo.InChatMessagingLockdown)
        if ok and locked and not ns.IsSecret(locked) then return true end
    end
    return false
end

-- Which channels are usable right now.
function Comm:CanUse(dist)
    if dist == "GUILD" or dist == "OFFICER" then return IsInGuild() end
    if dist == "RAID" then return IsInRaid() end
    if dist == "PARTY" then return IsInGroup() and not IsInRaid() end
    if dist == "INSTANCE_CHAT" then return IsInGroup(LE_PARTY_CATEGORY_INSTANCE or 2) end
    return true
end

function Comm:GroupChannel()
    if IsInGroup(LE_PARTY_CATEGORY_INSTANCE or 2) and not IsInGroup(LE_PARTY_CATEGORY_HOME or 1) then return "INSTANCE_CHAT" end
    if IsInRaid() then return "RAID" end
    if IsInGroup() then return "PARTY" end
    return nil
end

---------------------------------------------------------------------------
-- Sending
---------------------------------------------------------------------------
-- Send(type, data, dist, target, bulk)
--   dist: GUILD, OFFICER, RAID, PARTY, WHISPER, GROUP (auto-picks RAID/PARTY/INSTANCE_CHAT)
function Comm:Send(msgType, data, dist, target, bulk)
    if dist == "GROUP" then
        dist = self:GroupChannel()
        if not dist then return false end
    end
    if not self:CanUse(dist) then return false end
    if dist == "WHISPER" then
        if not target or ns.IsMe(target) then return false end
        target = ns.WhisperName(target)
    end
    local env = { t = msgType, p = ns.PROTOCOL, d = data }
    local text = ns.Serializer:Serialize(env)
    -- Pick the least busy prefix in the pool (counting the bucket's spare tokens).
    local prefix, best
    for _, p in ipairs(bulk and self.BULK_POOL or self.CONTROL_POOL) do
        local load = #(queues[p] or {}) - Bucket(p).tokens
        if not best or load < best then prefix, best = p, load end
    end
    local q = queues[prefix]
    if not q then q = {} queues[prefix] = q end
    local max = self.MAX_PAYLOAD
    self.msgSeq = (self.msgSeq or 0) + 1
    local group = self.msgSeq
    if #text <= max then
        q[#q + 1] = { dist = dist, target = target, text = "S" .. text, at = GetTime() }
    else
        local n = math.ceil(#text / max)
        for i = 1, n do
            local chunk = text:sub((i - 1) * max + 1, i * max)
            local tag = (i == 1) and "F" or (i == n and "L" or "M")
            q[#q + 1] = { dist = dist, target = target, text = tag .. chunk, group = group, at = GetTime() }
        end
    end
    -- Guard against runaway queues (e.g. long lockdowns): keep the newest 400 parts,
    -- dropping whole messages so nobody receives half of one.
    while #q > 400 do
        local g = q[1].group
        repeat
            table.remove(q, 1)
            self.stats.dropped = self.stats.dropped + 1
        until not g or not q[1] or q[1].group ~= g
    end
    self:Pump()
    return true
end

-- Parts waiting in the send queues of the bulk (or control) prefix pool.
function Comm:Backlog(bulk)
    local n = 0
    for _, p in ipairs(bulk and self.BULK_POOL or self.CONTROL_POOL) do n = n + #(queues[p] or {}) end
    return n
end

local function RawSend(prefix, text, dist, target)
    if C_ChatInfo and C_ChatInfo.SendAddonMessage then
        local ok, res = pcall(C_ChatInfo.SendAddonMessage, prefix, text, dist, target)
        if not ok then return "error" end
        if res == nil or res == true or res == 0 then return "ok" end
        local E = Enum and Enum.SendAddonMessageResult
        if E and (res == E.AddonMessageThrottle or res == E.ChannelThrottle or res == E.GeneralError) then return "retry" end
        if E and res == E.Success then return "ok" end
        -- 11 / 12 on Forever (docs/FOREVER-COMPAT.md, C_ChatInfo.SendAddonMessage).
        if res == ((E and (E.AddOnMessageLockdown or E.AddonMessageLockdown)) or 11) then return "lockdown" end
        if res == ((E and E.TargetOffline) or 12) then return "offline" end
        return "drop"
    elseif SendAddonMessage then
        local ok = pcall(SendAddonMessage, prefix, text, dist, target)
        return ok and "ok" or "error"
    end
    return "drop"
end

function Comm:Pump()
    if self.pausedUntil and GetTime() < self.pausedUntil then return end
    if self:InLockdown() then
        self.lockdown = true
        return
    end
    if self.lockdown then
        self.lockdown = false
        ns.Emit("COMM_LOCKDOWN_ENDED")
    end
    for prefix, q in pairs(queues) do
        local b = Bucket(prefix)
        while #q > 0 and b.tokens >= 1 do
            local m = q[1]
            if not self:CanUse(m.dist) or (m.dist == "WHISPER" and self:Offline(m.target)) then
                -- Nobody to send it to: drop it (whole message) without bothering the game,
                -- which would print "No player named ... is currently playing" for each part.
                table.remove(q, 1)
                self.stats.dropped = self.stats.dropped + 1
                while m.group and q[1] and q[1].group == m.group do
                    table.remove(q, 1)
                    self.stats.dropped = self.stats.dropped + 1
                end
            elseif (self.distPaused[m.dist] or 0) > GetTime() then
                -- That channel is locked down for now; this prefix waits, the others go on.
                break
            else
                local r = RawSend(prefix, m.text, m.dist, m.target)
                if r == "lockdown" and GetTime() - (m.at or GetTime()) > LOCKDOWN_GIVE_UP then
                    r = "drop"
                elseif r == "lockdown" then
                    -- Messages are blocked on this channel for now (an instance or encounter):
                    -- keep the part and try again later instead of losing it.
                    self.distPaused[m.dist] = GetTime() + LOCKDOWN_PAUSE
                    self.stats.lockdownDeferrals = self.stats.lockdownDeferrals + 1
                    break
                end
                if r == "offline" and m.dist == "WHISPER" then
                    self.gone[Key(m.target)] = U.Now()
                    self:PurgeTarget(m.target)  -- drops this message too
                    break
                end
                if r == "retry" then
                    m.tries = (m.tries or 0) + 1
                    if m.tries <= 6 then
                        self.pausedUntil = GetTime() + 1.5
                        self.stats.lockdownDeferrals = self.stats.lockdownDeferrals + 1
                        return
                    end
                    r = "drop"
                end
                table.remove(q, 1)
                b.tokens = b.tokens - 1
                if r == "ok" and m.dist == "WHISPER" then self.whispered[Key(m.target)] = U.Now() end
                if r == "ok" then
                    self.stats.sent = self.stats.sent + 1
                    self.stats.bytesOut = self.stats.bytesOut + #m.text
                else
                    self.stats.dropped = self.stats.dropped + 1
                    -- A lost part spoils the whole message: don't send the rest of it.
                    while m.group and q[1] and q[1].group == m.group do
                        table.remove(q, 1)
                        self.stats.dropped = self.stats.dropped + 1
                    end
                end
            end
        end
    end
end

---------------------------------------------------------------------------
-- Receiving
---------------------------------------------------------------------------
function Comm:RegisterHandler(msgType, fn) self.handlers[msgType] = fn end

function Comm:OnReceive(prefix, text, dist, sender)
    if ns.IsSecret(text) or ns.IsSecret(sender) then return end
    sender = ns.FullName(sender)
    if not sender or sender == ns.Me() then return end
    self.stats.bytesIn = self.stats.bytesIn + #text
    local tag, body = text:sub(1, 1), text:sub(2)
    local key = prefix .. "\001" .. sender .. "\001" .. dist
    local full
    if tag == "S" then
        full = body
    elseif tag == "F" then
        buffers[key] = { body, t = GetTime() }
        return
    elseif tag == "M" or tag == "L" then
        local buf = buffers[key]
        if not buf then return end -- missed the start, drop
        if #buf >= MAX_PARTS or GetTime() - buf.t > PART_TIMEOUT then
            buffers[key] = nil
            self.stats.dropped = self.stats.dropped + 1
            return
        end
        buf[#buf + 1] = body
        buf.t = GetTime()
        if tag == "M" then return end
        full = table.concat(buf)
        buffers[key] = nil
    else
        return
    end
    local ok, env = ns.Serializer:Deserialize(full)
    if not ok or type(env) ~= "table" or not env.t then
        -- Usually a part lost in transit (game throttling); the data is sent again on the next sync.
        ns.Debug("dropped a damaged message from", sender, "(part lost in transit; it will sync again)")
        return
    end
    self:Dispatch(sender, env, dist, #full)
end

-- Guild members and people in my group; nobody else may talk to AGGRESSION.
local function Known(sender)
    return ns.Guild:Get(sender) ~= nil or ns.Guild:InMyGroup(sender) or false
end
Comm.Known = Known

function Comm:Dispatch(sender, env, dist, bytes)
    if not Known(sender) then return self:Hold(sender, env, dist, bytes) end
    self.stats.recv = self.stats.recv + 1
    local peer = self.peers[sender]
    if peer then peer.seen = U.Now() end
    local h = self.handlers[env.t]
    if h then ns.Try("comm:" .. env.t, h, sender, env.d, dist, env.p) end
end

local function DropHeld(i)
    heldBytes = heldBytes - held[i].bytes
    table.remove(held, i)
    Comm.stats.unknown = (Comm.stats.unknown or 0) + 1
end

function Comm:Hold(sender, env, dist, bytes)
    self:ExpireHeld()
    if bytes > HOLD_BYTES_PER_SENDER then self.stats.unknown = (self.stats.unknown or 0) + 1 return end
    -- Each sender gets a small share: their own oldest message makes room for a new one.
    local n, nb, first = 0, 0, nil
    for i, m in ipairs(held) do
        if m.sender == sender then n, nb, first = n + 1, nb + m.bytes, first or i end
    end
    while first and (n >= HOLD_PER_SENDER or nb + bytes > HOLD_BYTES_PER_SENDER) do
        nb = nb - held[first].bytes
        n = n - 1
        DropHeld(first)
        first = nil
        for i, m in ipairs(held) do if m.sender == sender then first = i break end end
    end
    -- Still full: the sender holding the most gives up their oldest message.
    while #held > 0 and (#held >= HOLD_MAX or heldBytes + bytes > HOLD_BYTES) do
        local count, top = {}, nil
        for _, m in ipairs(held) do
            count[m.sender] = (count[m.sender] or 0) + m.bytes
            if not top or count[m.sender] > count[top] then top = m.sender end
        end
        for i, m in ipairs(held) do if m.sender == top then DropHeld(i) break end end
    end
    held[#held + 1] = { sender = sender, env = env, dist = dist, bytes = bytes, t = GetTime() }
    heldBytes = heldBytes + bytes
    -- Someone the roster doesn't know may have just joined: ask for a fresh roster.
    local now = GetTime()
    if not self.rosterAsked or now - self.rosterAsked > 10 then
        self.rosterAsked = now
        if ns.Guild and ns.Guild.Request then ns.Guild:Request() end
    end
end

function Comm:ExpireHeld()
    local now = GetTime()
    for i = #held, 1, -1 do
        if now - held[i].t > HOLD_FOR then DropHeld(i) end
    end
end

-- After a roster update: deliver what the sender is now known for, keep the rest waiting.
function Comm:ReleaseHeld()
    self:ExpireHeld()
    if #held == 0 then return end
    local list = {}
    for i = 1, #held do list[i] = held[i] end
    wipe(held)
    heldBytes = 0
    for _, m in ipairs(list) do
        if Known(m.sender) then
            self:Dispatch(m.sender, m.env, m.dist, m.bytes)
        else
            held[#held + 1] = m
            heldBytes = heldBytes + m.bytes
        end
    end
end
ns.On(ns, "ROSTER_UPDATED", function() Comm:ReleaseHeld() end)
ns.On(ns, "GROUP_UPDATED", function() Comm:ReleaseHeld() end)

---------------------------------------------------------------------------
-- Peers & versions
---------------------------------------------------------------------------
local function VersionNumber(v)
    local a, b, c = tostring(v or ""):match("(%d+)%.(%d+)%.?(%d*)")
    return (tonumber(a) or 0) * 10000 + (tonumber(b) or 0) * 100 + (tonumber(c) or 0)
end
Comm.VersionNumber = VersionNumber

-- What other players say about themselves is only kept when it looks right.
local function CleanVersion(v)
    return type(v) == "string" and #v <= 20 and v:match("^%d+%.%d+[%w%.%-]*$") and v or nil
end
local function CleanClass(c)
    return type(c) == "string" and #c <= 20 and c:match("^%u+$") and c or nil
end
Comm.CleanVersion = CleanVersion

function Comm:NotePeer(name, ver, proto, class)
    ver, class = CleanVersion(ver), CleanClass(class)
    local p = self.peers[name] or {}
    p.ver, p.proto, p.seen = ver or p.ver, proto or p.proto, U.Now()
    p.class = class or p.class
    self.peers[name] = p
    ns.db.global.peersSeen[name] = ver
    if ver and VersionNumber(ver) > VersionNumber(ns.version) and not self.warnedVersion then
        self.warnedVersion = true
        ns.Print("A newer version of AGGRESSION (" .. ver .. ") is used by " .. ns.ColorName(name) .. ". You have " .. ns.version .. ".")
    end
    ns.Emit("PEERS_CHANGED")
end

function Comm:PruneBuffers()
    local now = GetTime()
    for key, buf in pairs(buffers) do
        if now - (buf.t or 0) > PART_TIMEOUT then buffers[key] = nil end
    end
end

function Comm:PrunePeers()
    local now = U.Now()
    for name, p in pairs(self.peers) do
        local online = ns.Guild:IsOnline(name)
        -- Offline, or no longer in the guild or my group.
        if (now - (p.seen or 0)) > 1800 and online ~= true then self.peers[name] = nil end
    end
end

-- Online AGGRESSION users (excluding me), sorted by name.
function Comm:OnlinePeers()
    local out = {}
    for name in pairs(self.peers) do
        if ns.Guild:IsOnline(name) ~= false then out[#out + 1] = name end
    end
    table.sort(out)
    return out
end

function Comm:HasAddon(name)
    if ns.IsMe(name) then return true end
    return self.peers[ns.FullName(name)] ~= nil
end

-- Deterministic responder election among online addon users: lowest name wins.
-- Used so only one AGGRESSION client answers chat commands or group requests.
function Comm:IAmResponder(candidates)
    local me = ns.Me()
    local list = candidates or self:OnlinePeers()
    for _, n in ipairs(list) do
        if n < me and n ~= me then return false end
    end
    return true
end
