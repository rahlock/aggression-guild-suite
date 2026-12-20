-- AGGRESSION :: Core/Init.lua
-- Namespace, utilities, event dispatch, internal message bus, timers and the module registry.
local addonName, ns = ...

ns.name = addonName
-- The same code runs as the live addon (folder AGGRESSION, /agg) or as a separate test
-- copy (folder AGGRESSION_Test, /aggr). The test copy uses its own saved variables,
-- frame names and addon-message prefixes so the two never interfere.
ns.TEST = addonName ~= "AGGRESSION"
ns.G = ns.TEST and "AggressionTest" or "Aggression"
ns.SV = ns.TEST and "AggressionTestDB" or "AggressionDB"
ns.title = ns.TEST and "AGGRESSION TEST" or "AGGRESSION"
ns.PROTOCOL = 1
do
    local v
    if C_AddOns and C_AddOns.GetAddOnMetadata then
        v = C_AddOns.GetAddOnMetadata(addonName, "Version")
    elseif GetAddOnMetadata then
        v = GetAddOnMetadata(addonName, "Version")
    end
    ns.version = v or "1.0.0"
end

-- Expose a single, deliberately small global for debugging and other addons.
if ns.TEST then AGGRESSION_TEST_API = ns else AGGRESSION_API = ns end

-- Live and test copies loaded together: anything that acts on the world or pops up
-- (pop-ups, sounds, the countdown logo, invites, raid moves, surveys) is done by the live
-- copy only. True in the test copy when the live AGGRESSION is loaded and, if a module
-- key is given, has that module enabled. Always false in the live copy.
function ns.DeferToLive(moduleKey)
    if not ns.TEST then return false end
    local live = _G.AGGRESSION_API
    if type(live) ~= "table" or live == ns then return false end
    if not moduleKey then return true end
    local m = type(live.modules) == "table" and live.modules[moduleKey]
    return type(m) == "table" and m.enabled == true
end

---------------------------------------------------------------------------
-- Secret-value guards (WoW Forever runs Midnight's secret value rules)
---------------------------------------------------------------------------
local issecret = issecretvalue
function ns.IsSecret(v)
    if issecret then
        local ok, res = pcall(issecret, v)
        return ok and res or false
    end
    return false
end

-- Returns v when it is a plain (non-secret) value, else the fallback.
function ns.Clean(v, fallback)
    if v == nil or ns.IsSecret(v) then return fallback end
    return v
end

---------------------------------------------------------------------------
-- Generic utilities
---------------------------------------------------------------------------
local U = {}
ns.U = U

function U.Trim(s) return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", "")) end

function U.Count(t)
    local n = 0
    if t then for _ in pairs(t) do n = n + 1 end end
    return n
end

function U.Copy(t, seen)
    if type(t) ~= "table" then return t end
    seen = seen or {}
    if seen[t] then return seen[t] end
    local c = {}
    seen[t] = c
    for k, v in pairs(t) do c[U.Copy(k, seen)] = U.Copy(v, seen) end
    return c
end

-- Fill missing keys of dst from defaults (deep), never overwriting user values.
function U.Defaults(dst, defaults)
    if type(dst) ~= "table" then dst = {} end
    for k, v in pairs(defaults) do
        if dst[k] == nil then
            dst[k] = U.Copy(v)
        elseif type(v) == "table" and type(dst[k]) == "table" and not v[1] then
            U.Defaults(dst[k], v)
        end
    end
    return dst
end

-- Deep comparison of plain values/tables.
function U.Equal(a, b)
    if a == b then return true end
    if type(a) ~= "table" or type(b) ~= "table" then return false end
    for k, v in pairs(a) do if not U.Equal(v, b[k]) then return false end end
    for k in pairs(b) do if a[k] == nil then return false end end
    return true
end

function U.Keys(t)
    local out = {}
    for k in pairs(t or {}) do out[#out + 1] = k end
    table.sort(out, function(a, b) return tostring(a) < tostring(b) end)
    return out
end

function U.Contains(list, value)
    for _, v in ipairs(list or {}) do if v == value then return true end end
    return false
end

function U.Remove(list, value)
    for i = #list, 1, -1 do if list[i] == value then table.remove(list, i) end end
end

function U.Lower(s) return string.lower(tostring(s or "")) end

-- Case-insensitive plain substring match.
function U.Match(hay, needle)
    if not needle or needle == "" then return true end
    return U.Lower(hay):find(U.Lower(needle), 1, true) ~= nil
end

function U.Clamp(v, lo, hi) if v < lo then return lo elseif v > hi then return hi end return v end

-- 32-bit djb2 hash, used for deterministic ids so duplicate events merge.
function U.Hash(s)
    local h = 5381
    s = tostring(s)
    for i = 1, #s do h = (h * 33 + s:byte(i)) % 4294967296 end
    return h
end

local B36 = "0123456789abcdefghijklmnopqrstuvwxyz"
function U.Base36(n)
    n = math.floor(tonumber(n) or 0)
    if n == 0 then return "0" end
    local out = ""
    while n > 0 do
        local r = n % 36
        out = B36:sub(r + 1, r + 1) .. out
        n = math.floor(n / 36)
    end
    return out
end

function U.Now()
    if GetServerTime then return GetServerTime() end
    return time()
end

function U.FormatAgo(ts)
    if not ts or ts == 0 then return "never" end
    local d = U.Now() - ts
    if d < 0 then d = 0 end
    if d < 60 then return "just now" end
    if d < 3600 then return math.floor(d / 60) .. "m ago" end
    if d < 86400 then return math.floor(d / 3600) .. "h ago" end
    return math.floor(d / 86400) .. "d ago"
end

---------------------------------------------------------------------------
-- Names and colours
---------------------------------------------------------------------------
-- WoW Forever has no realms: every character has a first and last name ("Cline Gloomhaunt").
-- UnitName returns the last name where other clients return the realm, and GetRealmName() is
-- only a server label. Names arrive as "First Last", "First-Last" or "First-Last-ServerLabel".
-- AGGRESSION stores "First Last" (the same key Attune and Gargul use); whispers and invites
-- need "First-Last". On other clients the usual "Name-Realm" form is used.
do
    local build = select(4, GetBuildInfo())
    ns.isForever = build and build >= 16000 and build < 20000 or false
end

local function SquashLabel(v) return (tostring(v or ""):gsub("[%s%-]", ""):lower()) end
local function IsServerLabel(v)
    if not v or v == "" then return false end
    local label = SquashLabel(GetRealmName and GetRealmName())
    return label ~= "" and SquashLabel(v) == label
end

function ns.Realm()
    local r = GetNormalizedRealmName and GetNormalizedRealmName()
    if r and r ~= "" and not ns.IsSecret(r) then return r end
    return nil
end

-- Canonical storage key for a player name.
function ns.FullName(name)
    if not name or name == "" or ns.IsSecret(name) then return nil end
    name = U.Trim(tostring(name))
    if ns.isForever then
        local before, after = name:match("^(.*)%-(.+)$")
        if before and before ~= "" and IsServerLabel(after) then name = before end
        if not name:find(" ", 1, true) then
            local first, last = name:match("^([^%-]+)%-(.+)$")
            if first and last then name = first .. " " .. last end
        end
        return name
    end
    if not name:find("-", 1, true) then
        local realm = ns.Realm()
        if realm then name = name .. "-" .. realm end
    end
    return name
end

-- Whether a value from another player can be used as a character name: a short string of
-- letters (any alphabet), with single spaces, hyphens or apostrophes between them. Anything
-- else (control characters, slashes, digits, punctuation) is never a real character name,
-- so it is refused before it reaches a macro, an invite or the screen.
function ns.ValidName(name)
    if type(name) ~= "string" or ns.IsSecret(name) then return false end
    if #name < 2 or #name > 64 then return false end
    if name:find("^[%s%-']") or name:find("[%s%-']$") then return false end
    local letters = name:gsub("[ %-']", "")
    return letters ~= "" and not letters:find("[^%a\128-\255]")
end

-- Text another player wrote, made safe to show: chat escape codes (colours, links, textures,
-- atlases and the like) and control characters are removed, spaces are collapsed and the
-- result is cut to at most max bytes without splitting a character. The same input always
-- gives the same output, and cleaning clean text changes nothing, so a record cleaned on
-- one client stays identical when it is passed on. Not for our own colour-coded strings.
function ns.SafeText(s, max)
    if type(s) ~= "string" then
        if s == nil or ns.IsSecret(s) then return "" end
        s = tostring(s)
    end
    max = max or 200
    if #s <= max and not s:find("[%c|]") and not s:find("^%s") and not s:find("%s$") and not s:find("%s%s") then return s end
    -- Links keep their visible [text]; every other escape (|r, |h, |n, ||, ...) goes.
    s = s:gsub("|[HTAK][^|]*|[htak]", ""):gsub("|[HTAK][^|]*$", "")
         :gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|cn[%w_]*:", "")
         :gsub("|.", ""):gsub("|", ""):gsub("%c", " "):gsub("%s+", " ")
    s = U.Trim(s)
    if #s > max then
        s = s:sub(1, max)
        -- Drop a character cut in half (UTF-8 lead byte plus fewer continuation bytes).
        s = s:gsub("[\192-\255][\128-\191]*$", function(tail)
            local b = tail:byte(1)
            local need = b >= 240 and 4 or b >= 224 and 3 or 2
            return #tail == need and tail or ""
        end)
        s = U.Trim(s)
    end
    return s
end

-- Name as the chat / invite / whisper APIs want it.
function ns.WhisperName(name)
    name = ns.FullName(name)
    if not name then return nil end
    if ns.isForever then
        local first, last = name:match("^(%S+)%s+(.+)$")
        if first and last then return first .. "-" .. last end
    end
    return name
end

-- Canonical name of a unit ("player", "raid3", ...).
function ns.UnitFullName(unit)
    local first, extra = UnitName(unit)
    first, extra = ns.Clean(first), ns.Clean(extra)
    if not first or first == "" then return nil end
    if ns.isForever then
        if extra and extra ~= "" and not IsServerLabel(extra) and not first:find(" ", 1, true) then
            return first .. " " .. extra
        end
        return first
    end
    if extra and extra ~= "" then return first .. "-" .. extra end
    return ns.FullName(first)
end

-- Display name: Forever shows "First Last"; other clients drop the realm.
function ns.Short(name)
    if not name or ns.IsSecret(name) then return "?" end
    if ns.isForever then return ns.FullName(name) or tostring(name) end
    return (tostring(name):match("^([^-]+)")) or tostring(name)
end

function ns.Me()
    if not ns._me then ns._me = ns.UnitFullName("player") end
    return ns._me or "Unknown"
end

function ns.IsMe(name) return name and ns.FullName(name) == ns.Me() end

function ns.ClassHex(classFile)
    if classFile and C_ClassColor and C_ClassColor.GetClassColor then
        local c = C_ClassColor.GetClassColor(classFile)
        if c and c.GenerateHexColor then return c:GenerateHexColor() end
    end
    local c = classFile and RAID_CLASS_COLORS and RAID_CLASS_COLORS[classFile]
    if c then
        if c.colorStr then return c.colorStr end
        return string.format("ff%02x%02x%02x", c.r * 255, c.g * 255, c.b * 255)
    end
    return "ffd0d0d4"
end

function ns.ClassRGB(classFile)
    local c = classFile and RAID_CLASS_COLORS and RAID_CLASS_COLORS[classFile]
    if c then return c.r, c.g, c.b end
    return 0.82, 0.82, 0.84
end

-- Class-coloured short name. Looks the class up in the guild roster when not given.
function ns.ColorName(name, classFile)
    if not name then return "|cff888888?|r" end
    if not classFile and ns.Guild then classFile = ns.Guild:ClassOf(name) end
    return "|c" .. ns.ClassHex(classFile) .. ns.Short(name) .. "|r"
end

function ns.Hex(r, g, b) return string.format("ff%02x%02x%02x", r * 255, g * 255, b * 255) end

---------------------------------------------------------------------------
-- Output
---------------------------------------------------------------------------
local PREFIX = ns.TEST and "|cffff5050[AGGRESSION TEST]|r " or "|cffffd100[AGGRESSION]|r "
function ns.Print(...)
    local parts = {}
    for i = 1, select("#", ...) do parts[#parts + 1] = tostring((select(i, ...))) end
    DEFAULT_CHAT_FRAME:AddMessage(PREFIX .. table.concat(parts, " "))
end

function ns.Debug(...)
    if ns.db and ns.db.global.settings.debug then
        local parts = {}
        for i = 1, select("#", ...) do parts[#parts + 1] = tostring((select(i, ...))) end
        DEFAULT_CHAT_FRAME:AddMessage("|cff8a8f99[AGGR dbg]|r " .. table.concat(parts, " "))
    end
end

-- Runs fn in protected mode; errors are reported once per site instead of breaking the addon.
local reported = {}
function ns.Try(site, fn, ...)
    local ok, err = pcall(fn, ...)
    if not ok then
        if not reported[site] or (ns.db and ns.db.global.settings.debug) then
            reported[site] = true
            ns.Print("|cffff5555error in " .. tostring(site) .. ":|r " .. tostring(err))
        end
        if ns.db then
            local log = ns.db.global.errors
            log[#log + 1] = { t = U.Now(), site = site, err = tostring(err) }
            while #log > 50 do table.remove(log, 1) end
        end
    end
    return ok, err
end

---------------------------------------------------------------------------
-- Event dispatch: one frame, handler tables keyed by owner.
---------------------------------------------------------------------------
local eventFrame = CreateFrame("Frame")
ns.eventFrame = eventFrame
local handlers = {} -- event -> { owner -> fn }

local function OwnerActive(owner)
    if owner == ns or type(owner) ~= "table" or not owner.isModule then return true end
    return owner.enabled
end

eventFrame:SetScript("OnEvent", function(_, event, ...)
    local list = handlers[event]
    if not list then return end
    for owner, fn in pairs(list) do
        if OwnerActive(owner) then
            ns.Try(event .. ":" .. tostring(owner.key or "core"), fn, owner, event, ...)
        end
    end
end)

function ns.RegisterEventFor(owner, event, fn)
    if type(fn) == "string" then
        local method = fn
        fn = function(self, ...) return self[method](self, ...) end
    end
    fn = fn or function(self, ev, ...) return self[ev](self, ...) end
    handlers[event] = handlers[event] or {}
    handlers[event][owner] = fn
    local ok = pcall(eventFrame.RegisterEvent, eventFrame, event)
    if not ok then ns.Debug("event not available:", event) end
end

function ns.UnregisterEventFor(owner, event)
    if handlers[event] then
        handlers[event][owner] = nil
        if not next(handlers[event]) then
            handlers[event] = nil
            pcall(eventFrame.UnregisterEvent, eventFrame, event)
        end
    end
end

function ns:RegisterEvent(event, fn) ns.RegisterEventFor(ns, event, fn) end

---------------------------------------------------------------------------
-- Internal message bus
---------------------------------------------------------------------------
local listeners = {} -- msg -> { {owner, fn} }
function ns.On(owner, msg, fn)
    listeners[msg] = listeners[msg] or {}
    table.insert(listeners[msg], { owner = owner, fn = fn })
end

function ns.Emit(msg, ...)
    local list = listeners[msg]
    if not list then return end
    for i = 1, #list do
        local l = list[i]
        if OwnerActive(l.owner) then ns.Try("msg:" .. msg, l.fn, l.owner, ...) end
    end
end

---------------------------------------------------------------------------
-- Timers
---------------------------------------------------------------------------
function ns.After(sec, fn)
    C_Timer.After(sec, function() ns.Try("timer", fn) end)
end

function ns.Ticker(sec, fn)
    return C_Timer.NewTicker(sec, function() ns.Try("ticker", fn) end)
end

local debounces = {}
-- Collapses bursts of calls into one call after `delay` seconds.
function ns.Debounce(key, delay, fn)
    if debounces[key] then return end
    debounces[key] = true
    C_Timer.After(delay, function()
        debounces[key] = nil
        ns.Try("debounce:" .. key, fn)
    end)
end

---------------------------------------------------------------------------
-- Module registry
---------------------------------------------------------------------------
ns.modules = {}
ns.moduleList = {}

local Module = {}
Module.__index = Module

function Module:RegisterEvent(event, fn) ns.RegisterEventFor(self, event, fn) end
function Module:UnregisterEvent(event) ns.UnregisterEventFor(self, event) end
function Module:On(msg, fn) ns.On(self, msg, fn) end
function Module:Setting(key)
    local s = ns.db.global.settings.moduleSettings[self.key]
    return s and s[key]
end
-- Request a page refresh if this module's page is visible (debounced).
function Module:Refresh()
    if self.page and self.page:IsShown() and self.RefreshPage then
        ns.Debounce("refresh:" .. self.key, 0.15, function()
            if self.page and self.page:IsShown() then self:RefreshPage(self.page) end
        end)
    end
    ns.Emit("MODULE_UPDATED", self.key)
end

function ns:NewModule(key, def)
    local m = setmetatable(def or {}, Module)
    m.key = key
    m.isModule = true
    m.enabled = false
    m.order = m.order or 100
    m.defaultEnabled = (m.defaultEnabled ~= false)
    ns.modules[key] = m
    table.insert(ns.moduleList, m)
    return m
end

function ns:InitializeModules()
    table.sort(ns.moduleList, function(a, b)
        if a.order == b.order then return a.key < b.key end
        return a.order < b.order
    end)
    for _, m in ipairs(ns.moduleList) do
        if m.OnInitialize then ns.Try("init:" .. m.key, m.OnInitialize, m) end
    end
end

function ns:EnableModules()
    local saved = ns.db.global.settings.modules
    for _, m in ipairs(ns.moduleList) do
        local want = saved[m.key]
        if want == nil then want = m.defaultEnabled end
        if m.core then want = true end
        if want then
            m.enabled = true
            if m.OnEnable then ns.Try("enable:" .. m.key, m.OnEnable, m) end
        end
    end
end

---------------------------------------------------------------------------
-- Boot sequence
---------------------------------------------------------------------------
ns:RegisterEvent("ADDON_LOADED", function(_, _, name)
    if name ~= addonName then return end
    ns.DB:Init()
    ns:InitializeModules()
    ns.Emit("DB_READY")
end)

ns:RegisterEvent("PLAYER_LOGIN", function()
    ns._me = nil
    ns.Player:Init()
    ns.Guild:Init()
    ns.Comm:Init()
    ns:EnableModules()
    ns.UI:InitMinimap()
    ns.Emit("LOGIN")
    if ns.db.global.settings.welcome ~= false and not ns.db.global.seenWelcome then
        ns.db.global.seenWelcome = true
        ns.Print("v" .. ns.version .. " loaded. Type |cffffd100" .. (ns.TEST and "/aggr" or "/agg") .. "|r or click the minimap button to open AGGRESSION.")
    end
end)

ns:RegisterEvent("PLAYER_LOGOUT", function()
    ns.Emit("LOGOUT")
    if ns.Sync and ns.Sync.gkey and ns.db then
        local meta = ns.Sync:Meta()
        if meta then meta.lastOnline = U.Now() end
    end
end)
