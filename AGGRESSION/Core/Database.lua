-- AGGRESSION :: Core/Database.lua
-- SavedVariables layout and migrations.
--   AggressionDB.global          account-wide settings and caches
--   AggressionDB.guilds[gkey]    shared (synced) guild stores, one bucket per guild
--   AggressionDB.chars[fullName] per-character data (readiness, reminders, playtime...)
local _, ns = ...
local U = ns.U
local DB = {}
ns.DB = DB

DB.SCHEMA = 3

DB.globalDefaults = {
    settings = {
        debug = false,
        welcome = true,
        scale = 1,
        alpha = 1,
        modules = {},          -- module key -> enabled
        moduleSettings = {},   -- module key -> { setting = value }
        minimap = { hide = false, angle = 215 },
        notify = {             -- notification preferences by category
            summon = { toast = true, sound = "RAID_WARNING", chat = true },
            craft = { toast = true, sound = "TELL_MESSAGE", chat = true },
            announce = { toast = true, sound = "IG_QUEST_LIST_COMPLETE", chat = true },
            event = { toast = true, sound = "READY_CHECK", chat = true },
            lfg = { toast = true, sound = "IG_MAINMENU_OPEN", chat = false },
            assign = { toast = true, sound = "RAID_WARNING", chat = true },
            supply = { toast = true, sound = "AUCTION_WINDOW_OPEN", chat = true },
            reminder = { toast = true, sound = "READY_CHECK", chat = true },
            officer = { toast = true, sound = "IG_QUEST_LIST_COMPLETE", chat = true },
        },
        frame = { w = 1040, h = 660 },
        dashboard = {},        -- widget key -> enabled
        dashboardOrder = {},
    },
    guilds = {},
    seenWelcome = false,
    errors = {},
    itemNames = {},            -- cached item names for offline display
    customInstances = {},
    peersSeen = {},            -- name -> version (for version reporting)
}

DB.charDefaults = {
    created = 0,
    modules = {},
    playtime = { total = 0, days = {} },
    deaths = {},
    reminders = {},
    checklist = {},
    shopping = {},
    equipSets = {},
    profHistory = {},
    readiness = { preset = "GENERIC", role = nil, custom = {} },
    position = nil,
}

function DB:Init()
    if ns.TEST and _G[ns.SV] == nil and type(_G.AggressionDB) == "table" then
        -- First run of the test copy: start from a copy of the live data.
        _G[ns.SV] = U.Copy(_G.AggressionDB)
    end
    _G[ns.SV] = _G[ns.SV] or {}
    local db = _G[ns.SV]
    db.global = U.Defaults(db.global or {}, DB.globalDefaults)
    db.guilds = db.guilds or {}
    db.chars = db.chars or {}
    db.schema = db.schema or DB.SCHEMA
    self:Migrate(db)
    ns.db = db
    -- character bucket is bound now (name is known at ADDON_LOADED in modern clients)
    self:BindChar()
end

function DB:BindChar()
    local me = ns.Me()
    local db = _G[ns.SV]
    db.chars[me] = U.Defaults(db.chars[me] or {}, DB.charDefaults)
    if db.chars[me].created == 0 then db.chars[me].created = U.Now() end
    ns.char = db.chars[me]
    local _, class = UnitClass("player")
    ns.char.class = class
    ns.char.level = UnitLevel("player")
end

function DB:Migrate(db)
    if db.schema < 2 then
        -- v2: notification table moved under settings.notify
        db.global.settings.notify = db.global.settings.notify or U.Copy(DB.globalDefaults.settings.notify)
    end
    if db.schema < 3 then
        for _, g in pairs(db.guilds) do g.stores = g.stores or {} g.meta = g.meta or {} end
    end
    db.schema = DB.SCHEMA
end

-- Wipes everything for this guild (keeps per-character data).
function DB:ResetGuildData(gkey)
    local db = _G[ns.SV]
    if db.guilds[gkey] then db.guilds[gkey] = { stores = {}, meta = {} } end
end

function DB:ResetAll()
    _G[ns.SV] = nil
    ReloadUI()
end
