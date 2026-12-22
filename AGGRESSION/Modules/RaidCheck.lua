-- AGGRESSION :: Modules/RaidCheck.lua
-- Raid Check: one window that shows, for everyone in the group, whether they are ready,
-- which raid buffs they have, whether they have a flask and food buff on, and (for members
-- with AGGRESSION) how many of their spec's consumables they carry and their durability.
--
-- Where the data comes from (nothing is ever guessed):
--   * Ready status: the game's ready check (READY_CHECK / READY_CHECK_CONFIRM).
--   * Buffs, flask, food, elixirs: buffs on each player, which the game shows for the whole
--     group. Raid buffs are matched by their English names; consumable buffs by the spell
--     each consumable item casts (from the Consumables lists), plus "Well Fed".
--   * Bags and durability: each AGGRESSION member publishes their own counts for the spec
--     they picked on the Consumables tab ("rcheck" store). WoW Forever blocks addon
--     messages inside instances, so these are sent outside and shown with their age.
-- Pops up by itself when a ready check starts (Options can turn that off), and has its own
-- Ready Check tab in the main window.
local _, ns = ...
local T, U, UI = ns.Theme, ns.U, ns.UI
local Sync, D, P = ns.Sync, ns.Data, ns.Player
-- The last full read of each player's buffs (by name: raid unit numbers change when people
-- leave or join), used while they can't be read (see ScanAuras).
local lastAuras = {}

local M = ns:NewModule("raidcheck", { title = "Ready Check", order = 70, core = true })
ns.RaidCheck = M
M._lastAuras = lastAuras

-- My own numbers, one record per character: { id = me, spec = "CLASS:SPEC", have = {itemKey = n},
-- bags = { [itemID] = n }, wep = 1|0, dur = pct, durLow = pct, t = time }
local V = Sync.V
Sync:DefineStore("rcheck", { scope = "guild", maxAge = 14 * 86400, idIsOwner = true,
    fields = {
        spec = V.str(40), picked = V.bool, bags = V.map(V.num, V.num, 600), dur = V.num, durLow = V.num,
        applied = V.map(V.num, V.bool, 100), wep = V.num, wepUnknown = V.num, t = V.num,
    },
    authority = function(sender, new) return new.id == sender end })

---------------------------------------------------------------------------
-- Raid buffs. Shown only when someone in the group can cast them.
---------------------------------------------------------------------------
M.BUFFS = {
    { key = "fort", name = "Fortitude", class = "PRIEST", icon = "Spell_Holy_WordFortitude",
      ids = { 1243, 21562 }, names = { "Power Word: Fortitude", "Prayer of Fortitude" } },
    { key = "motw", name = "Mark of the Wild", class = "DRUID", icon = "Spell_Nature_Regeneration",
      ids = { 1126, 21849 }, names = { "Mark of the Wild", "Gift of the Wild" } },
    { key = "int", name = "Arcane Intellect", class = "MAGE", icon = "Spell_Holy_MagicalSentry",
      ids = { 1459, 23028 }, names = { "Arcane Intellect", "Arcane Brilliance" } },
    { key = "spirit", name = "Divine Spirit", class = "PRIEST", icon = "Spell_Holy_DivineSpirit", optional = true,
      ids = { 14752, 27681 }, names = { "Divine Spirit", "Prayer of Spirit" } },
    { key = "shadow", name = "Shadow Protection", class = "PRIEST", icon = "Spell_Shadow_AntiShadow", optional = true,
      ids = { 976, 27683 }, names = { "Shadow Protection", "Prayer of Shadow Protection" } },
    { key = "bless", name = "Paladin blessings", class = "PALADIN", icon = "Spell_Magic_MageArmor", multi = true,
      ids = { 20217, 25898, 19740, 25782, 19742, 25894, 1038, 25895, 19977, 25890, 20911, 25899 },
      names = { "Blessing of Kings", "Greater Blessing of Kings", "Blessing of Might", "Greater Blessing of Might",
                "Blessing of Wisdom", "Greater Blessing of Wisdom", "Blessing of Salvation", "Greater Blessing of Salvation",
                "Blessing of Light", "Greater Blessing of Light", "Blessing of Sanctuary", "Greater Blessing of Sanctuary" } },
}
-- Divine Spirit (a talent) and Shadow Protection are shown but never counted as missing.
-- Buffs are matched by name. The names come from the spell ids (checked on Wowhead), so the
-- game gives them in the player's own language; the English names are kept as a fallback.
-- Every rank of a buff has the same name, so the first rank's id is enough.
M.SHOUT_IDS, M.SHOUT_NAMES = { 6673 }, { "Battle Shout" }
M.TRUESHOT_IDS, M.TRUESHOT_NAMES = { 19506 }, { "Trueshot Aura" }
local function NameSet(ids, english)
    local set, complete = {}, true
    for _, n in ipairs(english or {}) do set[n] = true end
    for _, id in ipairs(ids or {}) do
        local n = P.SpellName(id)
        if n then set[n] = true else complete = false end
    end
    return set, complete
end
local nameSets = {}
function M.BuffNames(key, ids, english)
    local c = nameSets[key]
    if c and c.complete then return c.set end
    local set, complete = NameSet(ids, english)
    nameSets[key] = { set = set, complete = complete }
    return set
end

local READY_TEX = {
    ready = "Interface\\RaidFrame\\ReadyCheck-Ready",
    notready = "Interface\\RaidFrame\\ReadyCheck-NotReady",
    waiting = "Interface\\RaidFrame\\ReadyCheck-Waiting",
}
local function Tex(path, size) return "|T" .. path .. ":" .. (size or 14) .. ":" .. (size or 14) .. "|t" end
-- Icon tinted red-grey when missing.
local function BuffIcon(icon, has)
    local path = icon:find("\\") and icon or ("Interface\\Icons\\" .. icon)
    if has then return "|T" .. path .. ":15:15:0:0:64:64:5:59:5:59|t" end
    return "|T" .. path .. ":15:15:0:0:64:64:5:59:5:59:170:60:60|t"
end

---------------------------------------------------------------------------
-- Preparation groups (RaidCheckData.lua): items that do the same job. Any item in a
-- group counts, so a player is never marked missing for picking a different but equally
-- valid option (Mongoose vs Greater Agility, Baked Salmon vs Nightfin Soup, oil vs stone).
-- Buff groups are recognised by the spell each item casts (ItemSpell below), which the game
-- gives in the player's own language.
---------------------------------------------------------------------------
-- The spell an item casts, in the player's language. The global GetItemSpell is gone on
-- Forever; C_Item.GetItemSpell (C_Item VERIFIED present, this function LIKELY) returns
-- name, id. pcall and the type check keep it safe if it isn't there.
local function ItemSpell(id)
    local f = (C_Item and C_Item.GetItemSpell) or GetItemSpell
    if not f then return nil end
    local ok, name = pcall(f, id)
    if ok and type(name) == "string" and not ns.IsSecret(name) then return name end
end
M.ItemSpell = ItemSpell

local pendingItems = 0
local groupBuffNames
local lastBuild = 0
-- The eating / drinking aura is not the food buff (Wowhead: spells 433 Food, 430 Drink).
local function EatingNames()
    local t = { Food = true, Drink = true, ["Food & Drink"] = true, Refreshment = true }
    for _, id in ipairs({ 433, 430 }) do
        local n = P.SpellName(id)
        if n then t[n] = true end
    end
    return t
end
function M:GroupBuffNames()
    if groupBuffNames and (pendingItems == 0 or GetTime() - lastBuild < 2) then return groupBuffNames end
    lastBuild = GetTime()
    local eating = EatingNames()
    local out, pend = {}, 0
    for key, g in pairs(ns.PrepGroups or {}) do
        if g.kind == "buff" then
            out[key] = {}
            for _, id in ipairs(g.items) do
                local name = ItemSpell(id)
                if name then
                    if not eating[name] then out[key][name] = id end
                else
                    pend = pend + 1
                    if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
                end
            end
        end
    end
    -- The buff names Wowhead lists for each item, so a buff is recognised even when the
    -- item isn't in this client's item cache (ItemSpell gives nothing until it is).
    for _, sp in pairs(ns.PrepSpells or {}) do
        local pi = ns.PrepItems[sp[1]]
        local set = pi and out[pi.g]
        if set and sp[2] and not eating[sp[2]] and set[sp[2]] == nil then set[sp[2]] = sp[1] end
    end
    -- Food: any "Well Fed" style buff counts, whatever food gave it.
    out.food = out.food or {}
    out.food["Well Fed"] = out.food["Well Fed"] or true
    for _, id in ipairs(D.FOOD_BUFF_SPELLS or {}) do
        local n = P.SpellName(id)
        if n and not out.food[n] then out.food[n] = true end
    end
    pendingItems = pend
    groupBuffNames = out
    return out
end

-- Items on a spec list that are in no group get a group of their own.
M.synth = {}
local BUFF_CATS = { flask = true, elixir = true, food = true, juju = true, world = true }
function M:GroupOf(it)
    local p = it.i and ns.PrepItems and ns.PrepItems[it.i]
    if p then return p.g end
    local key = "item:" .. tostring(it.i or it.n)
    if not self.synth[key] then
        local col = (it.c == "food" and "food") or (it.c == "weapon" and "weapon") or "consumes"
        local kind = (it.c == "weapon" and "weapon") or (BUFF_CATS[it.c] and "buff") or "bags"
        self.synth[key] = { key = key, name = it.n, col = col, kind = kind, items = { it.i }, icon = it.ic }
        if it.i and ns.PrepItems then ns.PrepItems[it.i] = ns.PrepItems[it.i] or { n = it.n, ic = it.ic, g = key } end
    end
    return key
end

function M:Group(key) return (ns.PrepGroups and ns.PrepGroups[key]) or self.synth[key] end

local ORDER = {}
for i, k in ipairs(ns.PrepOrder or {}) do ORDER[k] = i end
local COL_ORDER = { consumes = 1, food = 2, weapon = 3 }

-- A spec's required preparations: one entry per group (no duplicates), from the must-have
-- items on its list (officers can change the lists in the Consumables tab).
function M:Requirements(specKey)
    local keys, seen = {}, {}
    if not specKey or not ns.Consumes then return keys end
    for _, it in ipairs(ns.Consumes:List(specKey)) do
        if it.m then
            local k = self:GroupOf(it)
            if not seen[k] then seen[k] = true keys[#keys + 1] = k end
        end
    end
    table.sort(keys, function(a, b)
        local ga, gb = self:Group(a), self:Group(b)
        local ca, cb = COL_ORDER[ga.col] or 9, COL_ORDER[gb.col] or 9
        if ca ~= cb then return ca < cb end
        return (ORDER[a] or 999) < (ORDER[b] or 999)
    end)
    return keys
end

-- Every item worth counting in bags: all group items plus my spec's items.
local function BagCount(id)
    local f = (C_Item and C_Item.GetItemCount) or GetItemCount
    if not f then return 0 end
    local ok, n = pcall(f, id)
    if ok and type(n) == "number" and not ns.IsSecret(n) then return n end
    return 0
end

---------------------------------------------------------------------------
-- Ready check state
---------------------------------------------------------------------------
M.ready = {}        -- name -> "ready" | "notready" | "waiting"
M.checkEnds = nil   -- time the current ready check ends
M.initiator = nil

function M:Settings()
    local s = ns.db.global.settings
    if s.raidCheckAuto == nil then s.raidCheckAuto = true end
    return s
end

---------------------------------------------------------------------------
-- My own record (bags + durability), published to the guild.
---------------------------------------------------------------------------
function M.Durability()
    local cur, max, low = 0, 0, nil
    for slot = 1, 18 do
        local c, m = GetInventoryItemDurability(slot)
        c, m = ns.Clean(c), ns.Clean(m)
        if c and m and m > 0 then
            cur, max = cur + c, max + m
            local pct = math.floor(c / m * 100 + 0.5)
            if not low or pct < low then low = pct end
        end
    end
    if max == 0 then return nil, nil end
    return math.floor(cur / max * 100 + 0.5), low
end

function M:MySpecKey()
    local sel = ns.char.consumeSel
    local class = ns.Player.class
    if sel and sel.class == class and sel.role then return ns.Consumes.ListKey(class, sel.role), true end
    local roles = ns.Consumes.ROLES[class]
    if roles and roles[1] then return ns.Consumes.ListKey(class, roles[1]), false end
end

local scanTip
local function WeaponTooltipLines()
    local lines = {}
    for _, slot in ipairs({ 16, 17 }) do
        if C_TooltipInfo and C_TooltipInfo.GetInventoryItem then
            local ok, data = pcall(C_TooltipInfo.GetInventoryItem, "player", slot)
            if ok and data and data.lines then
                for _, l in ipairs(data.lines) do
                    local t = l.leftText
                    if type(t) == "string" and not ns.IsSecret(t) then lines[#lines + 1] = t end
                end
            end
        else
            if not scanTip then
                scanTip = CreateFrame("GameTooltip", ns.G .. "ScanTip", nil, "GameTooltipTemplate")
            end
            scanTip:SetOwner(WorldFrame, "ANCHOR_NONE")
            scanTip:ClearLines()
            local ok = pcall(scanTip.SetInventoryItem, scanTip, "player", slot)
            if ok then
                for i = 1, 30 do
                    local fs = _G[ns.G .. "ScanTipTextLeft" .. i]
                    local t = fs and fs:GetText()
                    if type(t) == "string" and not ns.IsSecret(t) then lines[#lines + 1] = t end
                end
            end
            scanTip:Hide()
        end
    end
    return lines
end

-- { [itemID] = true } for each weapon oil / stone / imbue item that is in use right now.
function M.AppliedWeaponItems()
    local applied = {}
    local lines = WeaponTooltipLines()
    local held = ns.Clean(GetInventoryItemID and GetInventoryItemID("player", 17))
    local _, auraNames = P:Auras("player")
    for _, key in ipairs({ "weapon", "imbue" }) do
        local g = ns.PrepGroups and ns.PrepGroups[key]
        for _, id in ipairs(g and g.items or {}) do
            local pi = ns.PrepItems[id]
            local names = { pi and pi.n }
            local spell = ItemSpell(id)
            if spell then names[#names + 1] = spell end
            if held == id then applied[id] = true end
            for _, n in ipairs(names) do
                if n and auraNames[n] then applied[id] = true end
                for _, l in ipairs(lines) do
                    -- temporary enhancement lines end with the time left, e.g. "(29 min)"
                    if n and l:find(n, 1, true) and l:find("%(") then applied[id] = true end
                end
            end
        end
    end
    return applied
end

-- My record: spec, what is in my bags (bags only: the bank doesn't come to the raid),
-- weapon enhancement on or not, durability.
function M:BuildMine()
    local key, picked = self:MySpecKey()
    local rec = { id = ns.Me(), spec = key, picked = picked or nil, bags = {} }
    local ids = {}
    for id in pairs(ns.PrepItems or {}) do ids[id] = true end
    if key and ns.Consumes then
        for _, it in ipairs(ns.Consumes:List(key)) do if it.i then ids[it.i] = true end end
    end
    for id in pairs(ids) do
        local n = BagCount(id)
        if n > 0 then rec.bags[id] = n end
    end
    rec.dur, rec.durLow = M.Durability()
    -- Which weapon enhancements are applied right now, item by item: read from the
    -- weapon tooltips (a temporary enhancement shows as e.g. "Brilliant Wizard Oil (29 min)";
    -- in WoW Forever spellstones and firestones are applied to the weapon the same way),
    -- or a buff with the item's spell name. A stone held in the off-hand (older rules) also counts.
    rec.applied = M.AppliedWeaponItems()
    local hasMH, _, hasOH = P:WeaponEnchants()
    local any = hasMH or hasOH or next(rec.applied) ~= nil
    rec.wep = any and 1 or 0
    if (hasMH or hasOH) and next(rec.applied) == nil then rec.wepUnknown = 1 end
    return rec
end

local function SameRecord(a, b)
    if not a or not b then return false end
    if a.spec ~= b.spec or a.wep ~= b.wep then return false end
    for k in pairs(a.applied or {}) do if not (b.applied or {})[k] then return false end end
    for k in pairs(b.applied or {}) do if not (a.applied or {})[k] then return false end end
    -- durability in 5% steps so walking around doesn't resend
    if math.floor((a.dur or -5) / 5) ~= math.floor((b.dur or -5) / 5) then return false end
    for k, v in pairs(a.bags or {}) do if (b.bags or {})[k] ~= v then return false end end
    for k, v in pairs(b.bags or {}) do if (a.bags or {})[k] ~= v then return false end end
    return true
end

function M:Publish()
    if not ns.Me() or not ns.Consumes then return end
    local rec = self:BuildMine()
    local old = Sync:Get("rcheck", rec.id)
    if SameRecord(rec, old) then return end
    rec.t = U.Now()
    Sync:Put("rcheck", rec)
end

function M:RecordFor(name)
    local r = Sync:Get("rcheck", name)
    if r and not r.del then return r end
end

---------------------------------------------------------------------------
-- Rows
---------------------------------------------------------------------------
function M:Members()
    local list = {}
    local group = ns.Guild.group or {}
    if next(group) then
        for name, g in pairs(group) do list[#list + 1] = { name = name, unit = g.unit, class = g.class, subgroup = g.subgroup or 1 } end
    else
        list[1] = { name = ns.Me(), unit = "player", class = ns.Player.class, subgroup = 1 }
    end
    -- Saved buff reads of players no longer in the group are dropped.
    local here = {}
    for _, m in ipairs(list) do here[m.name] = true end
    for who in pairs(lastAuras) do if not here[who] then lastAuras[who] = nil end end
    -- I'm always first; everyone else by raid group, then name.
    table.sort(list, function(a, b)
        local am, bm = ns.IsMe(a.name), ns.IsMe(b.name)
        if am ~= bm then return am end
        if a.subgroup ~= b.subgroup then return a.subgroup < b.subgroup end
        return a.name < b.name
    end)
    return list
end

function M:Composition(members)
    local n = {}
    for _, m in ipairs(members) do if m.class then n[m.class] = (n[m.class] or 0) + 1 end end
    return n
end

-- Which buffs apply to this player given the group's classes.
-- Buffs that count as missing for this player: someone in the group can give them.
function M:Counts(b, comp)
    return not b.optional and (comp[b.class] or 0) > 0
end

-- Whether auras are secret right now (see Player.lua).
function M.AurasSecret() return P.AurasSecret() end


-- Buffs on a unit: spell ids, names, the icon of each name, and whether this is a fresh
-- read. When auras are secret (or a read fails) the last good read is returned with
-- readable = false, so the window shows "can't be read" instead of everyone missing all.
local function ScanAuras(unit, who)
    who = who or unit
    local getter = C_UnitAuras and C_UnitAuras.GetAuraDataByIndex
    local function Last()
        local l = lastAuras[who]
        if l then return l.ids, l.names, l.icons, false end
        return {}, {}, {}, false
    end
    if not getter or M.AurasSecret() then return Last() end
    local ids, names, icons = {}, {}, {}
    for i = 1, 60 do
        local ok, aura = pcall(getter, unit, i, "HELPFUL")
        if not ok then return Last() end
        if not aura then break end
        local id, name, icon = ns.Clean(aura.spellId), ns.Clean(aura.name), ns.Clean(aura.icon)
        if id then ids[id] = true icons[id] = icon end
        if name then names[name] = true icons[name] = icon end
    end
    lastAuras[who] = { ids = ids, names = names, icons = icons }
    return ids, names, icons, true
end

function M:RowFor(m, comp)
    local ids, names, icons, readable = ScanAuras(m.unit, m.name)
    local row = { id = m.name, name = m.name, class = m.class, unit = m.unit, readable = readable, subgroup = m.subgroup }
    row.online = m.unit == "player" or ns.Clean(UnitIsConnected(m.unit), true)
    row.ready = self.ready[m.name]
    -- raid buffs
    row.buffs, row.missing = {}, {}
    for _, b in ipairs(self.BUFFS) do
        local count, icon, which = 0, nil, nil
        for n in pairs(M.BuffNames(b.key, b.ids, b.names)) do
            if names[n] then count = count + 1 icon = icon or icons[n] which = which and (which .. ", " .. n) or n end
        end
        local has = count > 0
        row.buffs[#row.buffs + 1] = { def = b, has = has, icon = icon, count = count, which = which, counts = self:Counts(b, comp) }
        if not has and self:Counts(b, comp) then row.missing[#row.missing + 1] = b end
    end
    -- consumables that are active as buffs, by group
    row.active = {}
    for key, set in pairs(self:GroupBuffNames()) do
        for n, id in pairs(set) do
            if names[n] then
                row.active[key] = { name = n, icon = icons[n], item = type(id) == "number" and id or nil }
                break
            end
        end
    end
    -- ...and by spell id, which doesn't depend on names or the item cache at all.
    for id in pairs(ids) do
        local sp = ns.PrepSpells and ns.PrepSpells[id]
        local pi = sp and ns.PrepItems[sp[1]]
        if pi and not row.active[pi.g] then
            row.active[pi.g] = { name = sp[2], icon = icons[id], item = sp[1] }
        end
    end
    for id in pairs(ids) do
        if U.Contains(D.FOOD_BUFF_SPELLS or {}, id) and not row.active.food then row.active.food = { name = "Well Fed" } end
    end
    row.flask = row.active.flask ~= nil
    row.food = row.active.food ~= nil
    row.elixirs = 0
    for key in pairs(row.active) do
        local g = self:Group(key)
        if g and g.col == "consumes" and key ~= "flask" then row.elixirs = row.elixirs + 1 end
    end
    -- bags / weapon / durability from their AGGRESSION
    local rec = self:RecordFor(m.name)
    if ns.IsMe(m.name) then rec = self:BuildMine() rec.t = U.Now() end
    row.rec = rec
    row.wep = rec and rec.wep
    -- their spec's required preparations: active, in bags (ready), or missing
    row.reqs, row.prepMissing = {}, {}
    if rec and rec.spec then
        for _, key in ipairs(self:Requirements(rec.spec)) do
            local g = self:Group(key)
            local a = row.active[key]
            local best, bestN, total = nil, 0, 0
            for _, id in ipairs(g.items) do
                local n = (rec.bags or {})[id] or 0
                if n > 0 then
                    total = total + n
                    if n > bestN then best, bestN = id, n end
                end
            end
            local st
            if g.kind == "weapon" then
                local on = false
                for _, id in ipairs(g.items) do if (rec.applied or {})[id] then on = true end end
                -- an enhancement is on but its name couldn't be read: count it as the oil / stone
                if not on and key == "weapon" and rec.wepUnknown == 1 then on = true end
                st = (on and "active") or (total > 0 and "ready") or "missing"
                if on then
                    for _, id in ipairs(g.items) do
                        if (rec.applied or {})[id] then a = { name = ns.PrepItems[id] and ns.PrepItems[id].n } break end
                    end
                end
            elseif a then st = "active"
            elseif total > 0 then st = "ready"
            else st = "missing" end
            local pi = best and ns.PrepItems[best]
            local first = ns.PrepItems[g.items[1]]
            local req = {
                key = key, group = g, state = st, count = total,
                icon = (a and a.icon) or (pi and pi.ic) or (first and first.ic) or g.icon,
                item = (a and a.name) or (pi and pi.n),
            }
            row.reqs[#row.reqs + 1] = req
            if st == "missing" then row.prepMissing[#row.prepMissing + 1] = req end
        end
    end
    row.bshout, row.trueshot = false, false
    for n in pairs(M.BuffNames("shout", M.SHOUT_IDS, M.SHOUT_NAMES)) do if names[n] then row.bshout = true end end
    for n in pairs(M.BuffNames("trueshot", M.TRUESHOT_IDS, M.TRUESHOT_NAMES)) do if names[n] then row.trueshot = true end end
    -- Missing: raid buffs someone can give, plus their spec's preparations (members with
    -- AGGRESSION) or just flask and food (everyone else: only their buffs can be seen).
    if rec and rec.spec then
        row.miss = #row.missing + #row.prepMissing
    else
        row.miss = #row.missing + (row.flask and 0 or 1) + (row.food and 0 or 1)
    end
    return row
end

function M:Rows()
    local members = self:Members()
    local comp = self:Composition(members)
    local rows = {}
    for _, m in ipairs(members) do rows[#rows + 1] = self:RowFor(m, comp) end
    return rows, comp
end

-- Raid size for the totals: the raid's size in a raid instance (10, 20 or 40),
-- otherwise how many are in the group.
function M:RaidSize(rows)
    if GetInstanceInfo then
        local _, itype, _, _, maxPlayers = GetInstanceInfo()
        itype, maxPlayers = ns.Clean(itype), ns.Clean(maxPlayers)
        if itype == "raid" and type(maxPlayers) == "number" and maxPlayers > 0 then
            return math.max(maxPlayers, #rows)
        end
    end
    return #rows
end

function M:Summary(rows)
    local s = { n = self:RaidSize(rows), ready = 0, buffs = 0, flask = 0, food = 0, cons = 0, consN = 0, bshout = 0, trueshot = 0 }
    for _, r in ipairs(rows) do
        if r.bshout then s.bshout = s.bshout + 1 end
        if r.trueshot then s.trueshot = s.trueshot + 1 end
        if r.ready == "ready" then s.ready = s.ready + 1 end
        if #r.missing == 0 then s.buffs = s.buffs + 1 end
        if r.flask then s.flask = s.flask + 1 end
        if r.food then s.food = s.food + 1 end
        if r.rec and r.rec.spec then
            s.consN = s.consN + 1
            if #r.prepMissing == 0 then s.cons = s.cons + 1 end
        end
    end
    return s
end

---------------------------------------------------------------------------
-- "Report missing": a short summary put in the chat box for the raid leader to send.
---------------------------------------------------------------------------
function M:MissingText(rows)
    local groups = {}
    local order = {}
    local function add(label, name, raw)
        if not groups[label] then groups[label] = {} order[#order + 1] = label end
        table.insert(groups[label], raw and name or ns.Short(name))
    end
    for _, r in ipairs(rows) do
        if r.online and r.readable then
            if r.ready == "notready" then add("Not ready", r.name) end
            for _, b in ipairs(r.missing) do add(b.name, r.name) end
            if r.rec and r.rec.spec then
                -- Flask, food and weapon by name; the rest of their spec's list as one
                -- "Consumes" entry with how many are missing (details in the tooltip),
                -- so the message fits in one chat line.
                local other = 0
                for _, q in ipairs(r.prepMissing) do
                    local k = q.key
                    if k == "flask" or k == "food" or k == "weapon" then add(q.group.name, r.name)
                    else other = other + 1 end
                end
                if other > 0 then add("Consumes", ns.Short(r.name) .. " (" .. other .. ")", true) end
            else
                if not r.flask then add("Flask", r.name) end
                if not r.food then add("Food buff", r.name) end
            end
        end
    end
    if #order == 0 then return nil end
    -- most important first
    local PRI = { ["Not ready"] = 1, Flask = 20, ["Food buff"] = 21, ["Weapon oil / stone"] = 22, Consumes = 30 }
    local pos = {}
    for i, l in ipairs(order) do pos[l] = i end
    table.sort(order, function(x, y)
        local px, py = PRI[x] or 10, PRI[y] or 10
        if px ~= py then return px < py end
        return pos[x] < pos[y]
    end)
    local parts = {}
    for _, label in ipairs(order) do parts[#parts + 1] = label .. ": " .. table.concat(groups[label], ", ") end
    local text = "Missing - " .. table.concat(parts, " | ")
    if #text > 240 then text = text:sub(1, 236) .. "..." end
    return text
end

function M:ReportMissing()
    local rows = self:Rows()
    local text = self:MissingText(rows)
    if not text then ns.Print("Nobody is missing anything.") return end
    local prefix = IsInRaid() and "/ra " or (IsInGroup() and "/p " or "/s ")
    if type(_G.ChatFrame_OpenChat) == "function" then
        _G.ChatFrame_OpenChat(prefix .. text)
    else
        ns.Print(text)
    end
end

---------------------------------------------------------------------------
-- Window: a compact grid with one icon per raid buff and per consumable. Bright icon =
-- has it, dark red icon = missing, grey = can't tell (no AGGRESSION / out of range).
---------------------------------------------------------------------------
local ROW_H, ICON, CELL = 26, 20, 24
local MAX_ROWS, MAX_BUFFS, MAX_CONS, MAX_FOOD, MAX_WEP = 20, 6, 8, 2, 3   -- MAX_BUFFS = #M.BUFFS
local RAID_ROWS = 40                       -- the tab shows as many rows as fit, up to a full raid
-- Column widths add up to the tab's 800 px, so the tab draws at full size (see BuildPage).
local X_READY, X_NAME, NAME_W = 4, 28, 114
-- Player > Raid buffs > Consumes (flask, elixirs, other must-haves in bags) > Food > Weapon > Durability > Missing
local X_BUFFS = X_NAME + NAME_W + 6
local X_CONS = X_BUFFS + MAX_BUFFS * CELL + 10
local X_FOOD = X_CONS + MAX_CONS * CELL + 14     -- "+3" goes in the gap
local X_WEP = X_FOOD + MAX_FOOD * CELL + 10
local X_DUR = X_WEP + math.max(MAX_WEP * CELL + 10, 70)   -- room for the "Weapon" heading
local DUR_W, MISS_W = 66, 54
local X_MISS = X_DUR + DUR_W + 4
local GRID_W = X_MISS + MISS_W
local BAR_W = 18                           -- scroll bar, only there when the list is longer
local WIDTH = GRID_W + BAR_W + 40
local TOP, HEAD, FOOT = 80, 26, 52
local TAB_TOP = 42                         -- the tab: two text lines, then the grid

local FLASK_ICON = "INV_Potion_97"
local FOOD_ICON = "INV_Misc_Food_64"
local ELIXIR_ICON = "INV_Potion_32"
local WEAPON_ICON = "INV_Stone_SharpeningStone_05"

local function IconPath(icon)
    if type(icon) == "number" then return icon end
    if not icon or icon == "" then return "Interface\\Icons\\INV_Misc_QuestionMark" end
    return icon:find("\\") and icon or ("Interface\\Icons\\" .. icon)
end

-- state: true = has it, false = missing, nil = unknown. Missing also gets a red X, so it
-- doesn't depend on seeing the red tint.
local function SetIcon(t, icon, state)
    if state == false and not t.cross then
        t.cross = t:GetParent():CreateTexture(nil, "OVERLAY")
        t.cross:SetTexture(READY_TEX.notready)
        t.cross:SetSize(12, 12)
        t.cross:SetPoint("BOTTOMRIGHT", t, "BOTTOMRIGHT", 2, -2)
    end
    if t.cross then t.cross:SetShown(state == false) end
    t:SetTexture(IconPath(icon))
    t:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    if state == true then
        t:SetDesaturated(false) t:SetVertexColor(1, 1, 1) t:SetAlpha(1)
    elseif state == false then
        t:SetDesaturated(true) t:SetVertexColor(1, 0.3, 0.3) t:SetAlpha(0.85)
    else
        t:SetDesaturated(true) t:SetVertexColor(0.55, 0.55, 0.55) t:SetAlpha(0.45)
    end
    t:Show()
end

local function HideIcon(t)
    t:Hide()
    if t.cross then t.cross:Hide() end
end

local function DurColor(p)
    if not p then return 0.5, 0.5, 0.5 end
    if p >= 50 then return 0.25, 1, 0.25 elseif p >= 25 then return 1, 0.82, 0 end
    return 1, 0.3, 0.3
end

local function HeaderIcon(parent, x, y, icon, title, lines)
    local h = CreateFrame("Frame", nil, parent)
    h:SetSize(ICON, ICON)
    h:SetPoint("TOPLEFT", x, y)
    h:EnableMouse(true)
    h.tex = h:CreateTexture(nil, "ARTWORK")
    h.tex:SetAllPoints()
    SetIcon(h.tex, icon, true)
    UI:Tooltip(h, function() return h.title or title, h.lines or lines end)
    return h
end

-- Right-click menu of a player, like the other lists.
function M:RowMenu(r)
    local items = { { text = ns.Short(r.name), isTitle = true } }
    if not ns.IsMe(r.name) and r.online then
        items[#items + 1] = { text = "Whisper", func = function() ns.Whisper(r.name) end }
    end
    if ns.Guild:Get(r.name) then
        items[#items + 1] = { text = "View profile", func = function() ns.Members:ProfileDialog(r.name) end }
    end
    return #items > 1 and items or nil
end

local function MakeRow(grid, i)
    local rf = CreateFrame("Button", nil, grid)
    rf:SetHeight(ROW_H)
    rf:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
    rf:SetPoint("RIGHT", 0, 0)
    rf.bg = rf:CreateTexture(nil, "BACKGROUND")
    rf.bg:SetAllPoints()
    rf.bg:SetColorTexture(1, 1, 1, 0.04)
    -- my own row: gold stripe on the left (with a gold wash, set in RenderRows)
    rf.meEdge = rf:CreateTexture(nil, "BORDER")
    rf.meEdge:SetPoint("TOPLEFT")
    rf.meEdge:SetPoint("BOTTOMLEFT")
    rf.meEdge:SetWidth(3)
    rf.meEdge:SetColorTexture(1, 0.82, 0, 1)
    rf.meEdge:Hide()
    rf:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    local function tex(x)
        local t = rf:CreateTexture(nil, "ARTWORK")
        t:SetSize(ICON, ICON)
        t:SetPoint("LEFT", x, 0)
        return t
    end
    local function count(t)
        local fs = rf:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
        fs:SetPoint("BOTTOMRIGHT", t, "BOTTOMRIGHT", 2, -1)
        return fs
    end
    rf.ready = tex(X_READY)
    rf.name = rf:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")   -- room for a first and last name
    rf.name:SetPoint("LEFT", X_NAME, 0)
    rf.name:SetWidth(NAME_W)
    rf.name:SetJustifyH("LEFT")
    rf.name:SetWordWrap(false)
    rf.buffs, rf.buffN = {}, {}
    for j = 1, MAX_BUFFS do
        rf.buffs[j] = tex(X_BUFFS + (j - 1) * CELL)
        rf.buffN[j] = count(rf.buffs[j])
    end
    local function cells(x, n)
        local t, c = {}, {}
        for j = 1, n do t[j] = tex(x + (j - 1) * CELL) c[j] = count(t[j]) end
        return t, c
    end
    rf.cons, rf.consN = cells(X_CONS, MAX_CONS)
    rf.consMore = rf:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    rf.consMore:SetPoint("LEFT", X_CONS + MAX_CONS * CELL, 0)
    rf.food, rf.foodN = cells(X_FOOD, MAX_FOOD)
    rf.wep, rf.wepN = cells(X_WEP, MAX_WEP)
    rf.noAddon = rf:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    rf.noAddon:SetPoint("LEFT", X_CONS, 0)
    rf.noAddon:SetText("no addon")
    rf.wepUnknown = rf:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    rf.wepUnknown:SetPoint("LEFT", X_WEP + 4, 0)
    rf.wepUnknown:SetText("?")
    rf.dur = rf:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    rf.dur:SetPoint("CENTER", rf, "LEFT", X_DUR + DUR_W / 2, 0)
    rf.miss = rf:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    rf.miss:SetPoint("CENTER", rf, "LEFT", X_MISS + MISS_W / 2, 0)
    UI:Tooltip(rf, function() if rf.data then return M:RowTooltip(rf.data) end end)
    rf:SetScript("OnClick", function(self, btn)
        local items = btn == "RightButton" and self.data and M:RowMenu(self.data)
        if items then UI:Menu("cursor", items) end
    end)
    rf:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    return rf
end

-- The pop-up window. The same view is also built into the Ready Check tab.
M.views = {}
function M:Window()
    if self.win then return self.win end
    local name = ns.G .. "RaidCheck"
    local f = UI.DialogFrame(UIParent, (ns.TEST and "Ready Check |cffff5050TEST|r" or "Ready Check"), WIDTH, 400, name)
    f:SetFrameStrata("HIGH")
    f:SetToplevel(true)
    -- the pop-up is a smaller copy of the tab, near the top of the screen; drag to move
    f:SetScale(0.8)
    local pos = self:Settings().readyPos
    if pos then f:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4]) else f:SetPoint("TOP", UIParent, "TOP", 0, -120) end
    f:SetScript("OnDragStop", function(w)
        w:StopMovingOrSizing()
        local p1, _, p2, x, y = w:GetPoint()
        M:Settings().readyPos = { p1, p2, x, y }
        M:PlaceSecure()
        UI:LayoutToasts()
    end)
    UI:EscapeCloses(name)
    f:Hide()
    self:BuildView(f, false)
    -- Notices step aside while this window is open (a frame later, once it has its place).
    UI.toastAvoid = f
    local function step() ns.After(0, function() UI:LayoutToasts() end) end
    f:HookScript("OnShow", step)
    f:HookScript("OnHide", step)
    self.win = f
    return f
end

-- Builds the ready check view on `f`: a dialog window (embedded = false) or a frame
-- inside the main window's tab (embedded = true, no dialog header or margins).
function M:BuildView(f, embedded)
    local dy = embedded and 28 or 0      -- the tab has no dialog title bar
    local mx = embedded and 2 or 18      -- side / bottom margins
    f.embedded = embedded
    f.offset = 0
    f.status = UI:Text(f, "", "large")
    f.status:SetPoint("TOPLEFT", mx + 4, -32 + dy)
    f.summary = UI:Text(f, "", "smallHighlight", nil, "RIGHT")
    f.summary:SetPoint("TOPRIGHT", embedded and -4 or -38, -36 + dy)
    f.comp = UI:Text(f, "", "disable")
    f.comp:SetPoint("TOPLEFT", mx + 4, -54 + dy)
    f.comp:SetPoint("RIGHT", -22, 0)

    -- Ready / Not Ready in the middle of the top row, only while I still have to answer
    f.readyBtn = UI:Button(f, "|cff40ff40READY|r", 120, 24, function() M:Answer(true) end)
    f.readyBtn:SetPoint("TOPRIGHT", f, "TOP", -3, -28 + dy)
    f.notReadyBtn = UI:Button(f, "|cffff5050NOT READY|r", 120, 24, function() M:Answer(false) end)
    f.notReadyBtn:SetPoint("LEFT", f.readyBtn, "RIGHT", 6, 0)
    -- On the left of the top row (after the timer), so it never runs into the totals.
    f.answered = UI:Text(f, "", "normal")
    f.answered:SetPoint("TOPLEFT", f.status, "TOPRIGHT", 10, -2)

    -- Grid: header band with labels + icons, then rows.
    local box = UI:Inset(f)
    local bx, by = embedded and 0 or 16, embedded and 30 or FOOT
    local boxTop = embedded and -TAB_TOP or -TOP
    box:SetPoint("TOPLEFT", bx, boxTop)
    box:SetPoint("BOTTOMRIGHT", -bx, by)
    f.box = box
    f.bar = UI:ScrollBar(f, function(v)
        if f.barSync or v == f.offset then return end
        f.offset = v
        M:RenderRows(f)
    end)
    f.bar:SetPoint("TOPRIGHT", -bx, boxTop)
    f.bar:SetPoint("BOTTOMRIGHT", -bx, by)
    f.bar:Hide()
    -- Makes room for the scroll bar only while there is something to scroll.
    function f.SetScroll(max, off)
        f.barSync = true
        f.bar:SetRange(max)
        f.bar:SetValue(off)
        f.barSync = nil
        local w = max > 0 and BAR_W or 0
        if w ~= f.barW then
            f.barW = w
            box:SetPoint("BOTTOMRIGHT", -bx - w, by)
        end
    end
    local function label(text, x, w, justify, title, lines)
        local fs = UI:Text(box, text, "normal", nil, justify or "LEFT")
        fs:SetPoint("TOPLEFT", x + 4, -5)
        if w then fs:SetWidth(w) end
        if title then
            local hit = CreateFrame("Frame", nil, box)
            hit:SetPoint("TOPLEFT", fs, "TOPLEFT", -2, 2)
            hit:SetPoint("BOTTOMRIGHT", fs, "BOTTOMRIGHT", 2, -2)
            hit:EnableMouse(true)
            UI:Tooltip(hit, title, lines)
        end
        return fs
    end
    label("Player", X_NAME)
    label("Raid buffs", X_BUFFS, nil, nil, "Raid buffs", { "Bright: they have it.", "Red: missing, and someone in your group can give it.", "Grey: not on them, but nobody in your group can give it (or can't be read right now)." })
    label("Consumes", X_CONS, nil, nil, "Consumes", { "Their spec's must-haves: flask, elixirs, potions and more.", "Any item that does the same job counts (e.g. Mongoose or Greater Agility).", "Bright with a green number: active now. Number: how many in bags. Red: missing.", "Players without AGGRESSION: the flask and elixirs they have on." })
    label("Food", X_FOOD, nil, nil, "Food", { "Any food buff counts (Well Fed from any raid food).", "Bright: buff on. Number: food in bags." })
    label("Weapon", X_WEP, nil, nil, "Weapon", { "Oil or stone, and an imbue (spellstone, firestone or poison): the two stack.", "Each item they carry is shown: bright when it's applied to the weapon, shaded when it's only in bags.", "Only for members with AGGRESSION (WoW doesn't show other players' weapon enhancements)." })
    label("Durability", X_DUR, DUR_W, "CENTER", "Durability", { "Average durability of their equipped armor and weapons.", "Only for members with AGGRESSION." })
    label("Missing", X_MISS, MISS_W, "CENTER", "Missing", { "How many things they're missing: raid buffs someone in the group can give, a flask and a food buff.", "Report Missing lists them in chat." })
    f.hbuff = {}   -- no icon row under the column names
    local line = box:CreateTexture(nil, "ARTWORK")
    line:SetColorTexture(1, 0.82, 0, 0.25)
    line:SetHeight(1)
    line:SetPoint("TOPLEFT", 4, -HEAD + 2)
    line:SetPoint("TOPRIGHT", -4, -HEAD + 2)

    f.grid = CreateFrame("Frame", nil, box)
    f.grid:SetPoint("TOPLEFT", 4, -HEAD)
    f.grid:SetPoint("BOTTOMRIGHT", -4, 4)
    f.grid:EnableMouseWheel(true)
    f.grid:SetScript("OnMouseWheel", function(_, delta)
        local max = math.max(0, #(M.rows or {}) - M:MaxRows(f))
        f.offset = U.Clamp((f.offset or 0) - delta * 3, 0, max)
        M:RenderRows(f)
    end)
    f.rowFrames = {}
    f.empty = UI:Text(f.grid, "Nobody in your group.", "disable")
    f.empty:SetPoint("TOP", 0, -10)

    f.report = UI:Button(f, "Report Missing", 120, 22, function() M:ReportMissing() end)
    f.report:SetPoint("BOTTOMLEFT", mx, embedded and 2 or 18)
    UI:Tooltip(f.report, "Report Missing", { "Puts a short list of who is missing what in your chat box (raid or party). Press Enter to send it." })
    f.refresh = UI:Button(f, "Refresh", 80, 22, function() M:Publish() M:Refresh() end)
    f.refresh:SetPoint("LEFT", f.report, "RIGHT", 6, 0)
    f.more = UI:Text(f, "", "disable")
    f.more:SetPoint("LEFT", f.refresh, "RIGHT", 10, 0)
    f.note = UI:Text(f, "", "disable", nil, "RIGHT")
    f.note:SetPoint("TOPRIGHT", embedded and -4 or -38, -56 + dy)

    f:SetScript("OnShow", function() M:PlaceSecure() M:Refresh() end)
    f:HookScript("OnHide", function()
        if not InCombatLockdown() then M:HideSecure() M:PlaceSecure() end
    end)
    table.insert(self.views, f)
    return f
end

-- Rows that fit: the window grows up to MAX_ROWS; the tab shows what fits its height.
function M:MaxRows(f)
    if not f.embedded then return MAX_ROWS end
    local h = (f.grid and f.grid:GetHeight()) or 0
    return math.max(1, math.min(RAID_ROWS, math.floor(h / ROW_H)))
end

-- Ready Check tab in the main window: full size at the normal window size and up, and only as
-- much smaller as needed when the window is narrower than the grid.
function M:BuildPage(page)
    local c = CreateFrame("Frame", nil, page)
    local NEED = GRID_W + 8 + BAR_W
    c:SetPoint("TOPLEFT", 0, 0)
    local function size()
        local w, h = page:GetWidth() or 800, page:GetHeight() or 450
        local scale = math.min(1, math.max(0.5, w / NEED))
        c:SetScale(scale)
        c:SetSize(w / scale, h / scale)
        -- After a resize: re-fit the rows and move the secure buttons (not every frame of the drag).
        if c.grid then
            ns.Debounce("raidcheck-resize", 0.2, function()
                if not page:IsVisible() then return end
                M:RenderRows(c)
                if not InCombatLockdown() then M:PlaceSecure() end
            end)
        end
    end
    size()
    page:HookScript("OnSizeChanged", size)
    self:BuildView(c, true)
    page.view = c
end

function M:RefreshPage(page) self:PlaceSecure() self:Refresh() end

---------------------------------------------------------------------------
-- Start Ready Check / Countdown buttons. WoW Forever only lets these run from untainted
-- code, so they are protected macro buttons (/readycheck, and /pull 15, /dbm pull 15 or
-- /countdown 15). Protected
-- buttons can't be shown, hidden or moved in combat, so they live on UIParent, sit on top
-- of the window, and are taken down when combat starts (WoW still allows that in
-- PLAYER_REGEN_DISABLED) so the window itself stays free in combat.
---------------------------------------------------------------------------
M.COUNTDOWN = 15

-- The countdown goes through the raid's boss-mod addon when there is one, so its pull
-- timer (bar, sounds, "Pull in 15") starts for everyone: BigWigs (/pull), DBM (/dbm pull).
-- Without one it's WoW's own /countdown. BigWigs and DBM both start WoW's countdown too.
local function IsLoaded(name)
    local fn = (C_AddOns and C_AddOns.IsAddOnLoaded) or IsAddOnLoaded
    return fn and (fn(name)) and true or false
end
function M:PullTool()
    if IsLoaded("BigWigs") or IsLoaded("BigWigs_Core") then return "BigWigs", "/pull " .. self.COUNTDOWN end
    if IsLoaded("DBM-Core") then return "DBM", "/dbm pull " .. self.COUNTDOWN end
    return nil, "/countdown " .. self.COUNTDOWN
end

local function SecureMacroButton(text, macro, width, tipTitle, tipLines)
    local b = CreateFrame("Button", nil, UIParent, "SecureActionButtonTemplate,UIPanelButtonTemplate")
    b:SetSize(width, 22)
    b:SetText(text)
    b:RegisterForClicks("AnyUp", "AnyDown")
    b:SetAttribute("type", "macro")
    b:SetAttribute("macrotext", macro)
    b:SetFrameStrata("DIALOG")
    b:Hide()
    b:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(tipTitle)
        for _, l in ipairs(tipLines) do GameTooltip:AddLine(l, 1, 1, 1, true) end
        GameTooltip:Show()
    end)
    b:HookScript("OnLeave", function() GameTooltip:Hide() end)
    return b
end

-- The buttons go on the pop-up window when it is open, otherwise on the tab.
function M:PlaceSecure()
    if InCombatLockdown() then return end
    local f
    if self.win and self.win:IsVisible() then f = self.win
    elseif self.page and self.page.view and self.page.view:IsVisible() then f = self.page.view end
    if not f then self:HideSecure() return end
    if not self.startBtn then
        self.startBtn = SecureMacroButton("Start Ready Check", "/readycheck", 140, "Start Ready Check",
            { "Asks everyone in the group if they are ready.", "Raid leader or assistant only." })
        local tool, macro = M:PullTool()
        self.countBtn = SecureMacroButton("Countdown " .. M.COUNTDOWN, macro, 120, "Countdown " .. M.COUNTDOWN,
            { "Starts a " .. M.COUNTDOWN .. " second countdown on everyone's screen"
                .. (tool and (", as a " .. tool .. " pull timer (" .. macro .. ").") or "."), "Raid leader or assistant only." })
    end
    self.countBtn:ClearAllPoints()
    if f.embedded then
        self.countBtn:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -2, 2)
    else
        self.countBtn:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -20, 18)
    end
    self.startBtn:ClearAllPoints()
    self.startBtn:SetPoint("RIGHT", self.countBtn, "LEFT", -6, 0)
    local sc = (f:GetEffectiveScale() or 1) / (UIParent:GetEffectiveScale() or 1)
    self.startBtn:SetScale(sc)
    self.countBtn:SetScale(sc)
    self.startBtn:Show()
    self.countBtn:Show()
end

function M:HideSecure()
    if InCombatLockdown() then return end
    for _, b in ipairs({ self.startBtn, self.countBtn }) do
        if b then b:Hide() b:ClearAllPoints() end
    end
end

function M:RenderRows(f)
    f = f or self.win
    if not f then return end
    local rows = self.rows or {}
    local hb = self.headerBuffs or {}
    local maxRows = self:MaxRows(f)
    local maxOff = math.max(0, #rows - maxRows)
    local off = U.Clamp(f.offset or 0, 0, maxOff)
    f.offset = off
    f.SetScroll(maxOff, off)
    f.more:SetText(off < maxOff and ("+" .. (maxOff - off) .. " more below") or "")
    f.empty:SetShown(#rows == 0)
    local lastGroup
    for i = 1, math.max(maxRows, #f.rowFrames) do
        local r = i <= maxRows and rows[i + off] or nil
        local rf = f.rowFrames[i]
        if r and not rf then rf = MakeRow(f.grid, i) f.rowFrames[i] = rf end
        if rf then
            if not r then
                rf:Hide()
                rf.data = nil
            else
                rf.data = r
                rf:Show()
                -- alternate shading per raid group
                local g = r.subgroup or 1
                local mine = ns.IsMe(r.name)
                if mine then rf.bg:SetColorTexture(1, 0.82, 0, 0.13)
                else rf.bg:SetColorTexture(1, 1, 1, (g % 2 == 0) and 0.07 or 0.025) end
                rf.meEdge:SetShown(mine)
                lastGroup = g
                -- ready
                if r.ready then
                    rf.ready:SetTexture(READY_TEX[r.ready] or READY_TEX.waiting)
                    rf.ready:SetTexCoord(0, 1, 0, 1)
                    rf.ready:SetDesaturated(false) rf.ready:SetVertexColor(1, 1, 1) rf.ready:SetAlpha(1)
                    rf.ready:Show()
                else
                    rf.ready:Hide()
                end
                -- name
                if r.online then
                    rf.name:SetText(ns.ColorName(r.name, r.class))
                else
                    rf.name:SetText("|cff808080" .. ns.Short(r.name) .. " (offline)|r")
                end
                -- raid buffs, lined up under the header icons
                local byKey = {}
                for _, b in ipairs(r.buffs) do byKey[b.def.key] = b end
                local known = r.readable and r.online
                for j = 1, MAX_BUFFS do
                    local t, def = rf.buffs[j], hb[j]
                    local b = def and byKey[def.key]
                    rf.buffN[j]:SetText("")
                    if not def or not b then HideIcon(t)
                    elseif b.has then
                        SetIcon(t, b.icon or def.icon, true)
                        if def.multi and b.count > 1 then rf.buffN[j]:SetText(b.count) end
                    elseif known and b.counts then SetIcon(t, def.icon, false)
                    else SetIcon(t, def.icon, nil) end
                end
                -- Consumes / Food / Weapon cells
                local rec = r.rec
                local function cell(t, n, icon, st, count)
                    if st == "active" then
                        SetIcon(t, icon, true)
                        n:SetText(count and count > 0 and ("|cff40ff40" .. count .. "|r") or "")
                    elseif st == "ready" then
                        -- in bags but not used yet: shaded
                        SetIcon(t, icon, true)
                        t:SetDesaturated(true)
                        t:SetAlpha(0.6)
                        n:SetText(count and count > 0 and count or "")
                    elseif st == "missing" then
                        SetIcon(t, icon, false)
                        n:SetText("")
                    else
                        SetIcon(t, icon, nil)
                        n:SetText("")
                    end
                end
                local function clear(texs, nums, from)
                    for j = from, #texs do HideIcon(texs[j]) nums[j]:SetText("") end
                end
                local byCol = { consumes = {}, food = {}, weapon = {} }
                if rec and rec.spec then
                    for _, q in ipairs(r.reqs) do
                        if q.group.kind == "weapon" and q.state ~= "missing" then
                            -- one icon per weapon item they carry or have applied (e.g. Wizard Oil,
                            -- Spellstone, Firestone): bright when in use, shaded when only in bags
                            local items = {}
                            for _, id in ipairs(q.group.items) do
                                local n = (rec.bags or {})[id] or 0
                                local on = (rec.applied or {})[id]
                                if n > 0 or on then items[#items + 1] = { id = id, n = n, on = on } end
                            end
                            table.sort(items, function(x, y)
                                if (x.on and 1 or 0) ~= (y.on and 1 or 0) then return x.on and true or false end
                                return x.n > y.n
                            end)
                            if #items == 0 then table.insert(byCol.weapon, q) end
                            for _, it in ipairs(items) do
                                local pi = ns.PrepItems[it.id]
                                table.insert(byCol.weapon, { state = it.on and "active" or "ready", icon = pi and pi.ic, count = it.n })
                            end
                        else
                            table.insert(byCol[q.group.col] or byCol.consumes, q)
                        end
                    end
                elseif known then
                    -- no AGGRESSION: only what their buffs show
                    local fl = r.active.flask
                    table.insert(byCol.consumes, { state = fl and "active" or "missing", icon = (fl and fl.icon) or FLASK_ICON })
                    for _, key in ipairs(ns.PrepOrder or {}) do
                        local a, g = r.active[key], M:Group(key)
                        if a and key ~= "flask" and g.col == "consumes" then
                            table.insert(byCol.consumes, { state = "active", icon = a.icon or ELIXIR_ICON })
                        end
                    end
                    local fd = r.active.food
                    table.insert(byCol.food, { state = fd and "active" or "missing", icon = (fd and fd.icon) or FOOD_ICON })
                end
                local function fill(texs, nums, list, max, more)
                    for j = 1, max do
                        local q = list[j]
                        if q then cell(texs[j], nums[j], q.icon, q.state, q.count) end
                    end
                    clear(texs, nums, math.min(#list, max) + 1)
                    if more then
                        -- more than fit: show how many, and whether any of those are missing
                        local extra, bad = #list - max, 0
                        for j = max + 1, #list do if list[j].state == "missing" then bad = bad + 1 end end
                        more:SetText(extra > 0 and ((bad > 0 and "|cffff5050" or "|cffbfbfbf") .. "+" .. extra .. "|r") or "")
                    end
                end
                fill(rf.cons, rf.consN, byCol.consumes, MAX_CONS, rf.consMore)
                fill(rf.food, rf.foodN, byCol.food, MAX_FOOD)
                fill(rf.wep, rf.wepN, byCol.weapon, MAX_WEP)
                rf.noAddon:Hide()
                rf.wepUnknown:Hide()
                -- durability, missing count
                local dur = rec and rec.dur
                -- left empty when we have no number (member without AGGRESSION)
                rf.dur:SetText(dur and (dur .. "%") or "")
                rf.dur:SetTextColor(DurColor(dur))
                rf.miss:SetText(known and tostring(r.miss) or "")
                if not known then rf.miss:SetTextColor(0.5, 0.5, 0.5)
                elseif r.miss == 0 then rf.miss:SetTextColor(0.25, 1, 0.25)
                else rf.miss:SetTextColor(1, 0.3, 0.3) end
            end
        end
    end
end

function M:Refresh()
    local any
    for _, v in ipairs(self.views) do if v:IsVisible() then any = true end end
    if not any then return end
    local rows, comp = self:Rows()
    self.rows = rows
    local s = self:Summary(rows)
    for _, v in ipairs(self.views) do
        if v:IsVisible() then self:RefreshView(v, rows, comp, s) end
    end
end

function M:RefreshView(f, rows, comp, s)
    -- header buffs: those someone in the group can give
    local hb = self.BUFFS
    self.headerBuffs = hb
    for j = 1, MAX_BUFFS do
        local h, b = f.hbuff[j], hb[j]
        if not h then
            -- (no header icons)
        elseif b then
            local n = comp[b.class] or 0
            SetIcon(h.tex, b.icon, n > 0 or nil)
            local lines = { "Given by " .. ns.Members.ClassName(b.class):lower() .. "s." }
            if b.optional then lines[#lines + 1] = "Shown, but not counted as missing."
            elseif n == 0 then lines[#lines + 1] = "Nobody in your group can give this, so it isn't counted." end
            h.title, h.lines = b.name, lines
            h:Show()
        else
            h:Hide()
        end
    end
    if not f.embedded then
        local n = math.max(1, math.min(#rows, MAX_ROWS))
        f:SetHeight(TOP + HEAD + n * ROW_H + 8 + FOOT)
    end
    f.offset = U.Clamp(f.offset or 0, 0, math.max(0, #rows - self:MaxRows(f)))
    self:RenderRows(f)

    local left = self.checkEnds and (self.checkEnds - GetTime()) or nil
    local active = left and left > 0
    if active then
        f.status:SetText(T:Wrap("gold", math.ceil(left) .. "s left"))
    elseif not next(self.ready) then
        f.status:SetText(T:Wrap("faint", "No ready check running"))
    else
        f.status:SetText(s.ready < #rows and T:Wrap("faint", "Ready check finished") or "")
    end
    local function frac(a, b, label)
        local c = (a >= b) and "|cff40ff40" or "|cffffd100"
        return label .. " " .. c .. a .. "/" .. b .. "|r"
    end
    local parts = {}
    if next(self.ready) then parts[#parts + 1] = frac(s.ready, s.n, "Ready") end
    parts[#parts + 1] = frac(s.buffs, s.n, "Buffs")
    parts[#parts + 1] = frac(s.flask, s.n, "Flasks")
    parts[#parts + 1] = frac(s.food, s.n, "Food")
    if s.consN > 0 then parts[#parts + 1] = frac(s.cons, s.consN, "Consumes") end
    f.summary:SetText(table.concat(parts, "   "))
    f.comp:SetText(self:CompositionText(comp, s))
    local mine = self.ready[ns.Me()]
    -- After a click the buttons wait for the game to confirm the answer (a blocked call
    -- shouldn't be repeated by clicking again); they come back if nothing is confirmed.
    local pending = self.answering and GetTime() - self.answering.t <= self.ANSWER_WAIT
    if pending then ns.After(self.ANSWER_WAIT + 0.1, function() M:Refresh() end) end
    local waiting = active and mine == "waiting" and not pending
    f.readyBtn:SetShown(waiting and true or false)
    f.notReadyBtn:SetShown(waiting and true or false)
    f.summary:SetShown(not waiting)      -- the buttons need its room
    if active and mine == "ready" then f.answered:SetText("|cff40ff40You are ready.|r")
    elseif active and mine == "notready" then f.answered:SetText("|cffff5050You are not ready.|r")
    else f.answered:SetText("") end
    -- Everyone answered ready: point at the countdown.
    if not active and next(self.ready) and s.ready >= #rows and #rows > 0 then
        f.answered:SetText("|cff40ff40Everyone is ready!|r")
    end
    if self.countBtn and not InCombatLockdown() and self.countBtn:IsShown() then
        local everyone = not active and next(self.ready) and s.ready >= #rows and #rows > 0
        if self.countBtn.LockHighlight then
            if everyone then self.countBtn:LockHighlight() else self.countBtn:UnlockHighlight() end
        end
    end
    f.note:SetText("")
end

function M:Open()
    local f = self:Window()
    f:Show()
    self:Refresh()
end

function M:Toggle()
    local f = self:Window()
    if f:IsShown() then f:Hide() else self:Open() end
end

-- Short tooltip: only what matters. Green = on, grey = in bags, red = missing.
local GREEN, GREY, RED = "|cff40ff40", "|cffa0a0a0", "|cffff5050"
function M:RowTooltip(r)
    local lines = {}
    local rec = r.rec
    if rec and rec.spec then
        local C = ns.Consumes
        lines[#lines + 1] = "|cffffd100" .. (C.ListTitle and C.ListTitle(rec.spec) or rec.spec) .. "|r"
    end
    if not r.readable then lines[#lines + 1] = GREY .. "Buffs can't be read right now.|r" end
    -- raid buffs: only the ones they have, or are missing while someone could give them
    for _, b in ipairs(r.buffs or {}) do
        if b.has then lines[#lines + 1] = { b.def.name, GREEN .. (b.def.multi and b.which or "on") .. "|r" }
        elseif b.counts then lines[#lines + 1] = { b.def.name, r.readable and (RED .. "missing|r") or (GREY .. "?|r") } end
    end
    if rec and rec.spec then
        for _, q in ipairs(r.reqs or {}) do
            local v
            if q.state == "active" then
                v = GREEN .. (q.item or "on") .. "|r"
            elseif q.state == "ready" then
                v = GREY .. (q.item or "") .. (q.count > 1 and (" x" .. q.count) or "") .. "|r"
            else
                v = r.readable and (RED .. "missing|r") or (GREY .. "?|r")
            end
            lines[#lines + 1] = { q.group.name, v }
        end
        if rec.durLow and rec.durLow < 100 then lines[#lines + 1] = { "Lowest durability", rec.durLow .. "%" } end
        lines[#lines + 1] = GREEN .. "on|r   " .. GREY .. "in bags|r   " .. RED .. "missing|r" ..
            ((not ns.IsMe(r.name) and rec.t) and ("   " .. GREY .. U.FormatAgo(rec.t) .. "|r") or "")
    else
        local unknown = r.readable and (RED .. "missing|r") or (GREY .. "?|r")
        lines[#lines + 1] = { "Flask", r.flask and (GREEN .. r.active.flask.name .. "|r") or unknown }
        lines[#lines + 1] = { "Food buff", r.food and (GREEN .. "on|r") or unknown }
        for key, a in pairs(r.active or {}) do
            if key ~= "flask" and key ~= "food" then
                local g = M:Group(key)
                lines[#lines + 1] = { g and g.name or key, GREEN .. a.name .. "|r" }
            end
        end
        if not ns.IsMe(r.name) then lines[#lines + 1] = GREY .. "No AGGRESSION: only buffs can be seen.|r" end
    end
    return ns.Short(r.name), lines
end

local CLASS_WORD = { WARRIOR = "Warrior", HUNTER = "Hunter", SHAMAN = "Shaman", PALADIN = "Paladin" }
-- "Battle Shout: 2 Warriors   Trueshot Aura: 1 Hunter   Totems: 1 Shaman"
function M:CompositionText(comp, s)
    local parts = {}
    local function add(label, class, have)
        local n = comp[class] or 0
        -- class colour (dimmed when nobody of that class is in the group)
        local c = n > 0 and ("|c" .. ns.ClassHex(class)) or "|cff808080"
        local t = T:Wrap("gold", label .. ":") .. " " .. c .. n .. " " .. CLASS_WORD[class] .. (n == 1 and "" or "s") .. "|r"
        parts[#parts + 1] = t
    end
    add("Battle Shout", "WARRIOR", s and s.bshout)
    add("Trueshot Aura", "HUNTER", s and s.trueshot)
    add("Totems", "SHAMAN")
    return table.concat(parts, "     ")
end

-- Inside a dungeon or raid instance (the pop-up only opens there; out in the world a
-- ready check doesn't need the whole buff window).
function M.InInstance()
    if not IsInInstance then return true end
    local inside, kind = IsInInstance()
    inside, kind = ns.Clean(inside, false), ns.Clean(kind)
    return inside and (kind == "party" or kind == "raid") or false
end

-- My answer to the ready check. C_PartyInfo.ConfirmReadyCheck is used first; the global
-- is only a deprecation shim to it on Forever. Whether an addon button may call it is
-- UNVERIFIED (FOREVER-COMPAT R1), and a blocked call can't be caught, so Blizzard's own
-- ready-check frame is only hidden, and my row only changes, once the game confirms the
-- answer (READY_CHECK_CONFIRM for me). Until then the player can still answer there.
M.ANSWER_WAIT = 10
function M:Answer(ready)
    local modern = C_PartyInfo and C_PartyInfo.ConfirmReadyCheck
    local f = modern or ConfirmReadyCheck
    if type(f) ~= "function" then return end
    self.answering = { ready = ready and true or false, t = GetTime() }
    if modern then pcall(f, ready and true or false) else pcall(f, ready and 1 or nil) end
    self:Refresh()
end

-- The game confirmed someone's answer; when it is mine and I just answered from our
-- window, Blizzard's frame isn't needed any more.
function M:OnConfirm(name, isReady)
    self.ready[name] = isReady and "ready" or "notready"
    if name == ns.Me() then
        local a = self.answering
        self.answering = nil
        if a and GetTime() - a.t <= self.ANSWER_WAIT and ReadyCheckFrame and ReadyCheckFrame.Hide then
            pcall(ReadyCheckFrame.Hide, ReadyCheckFrame)
        end
    end
    self:Refresh()
end

---------------------------------------------------------------------------
-- Countdown logo: WoW's own countdown stays as it is. From 10 seconds, when WoW shows its
-- big numbers in the middle of the screen, a see-through AGGRESSION logo sits behind them,
-- then fades out at the end. It follows the game's countdown event, so it is in sync with
-- WoW's numbers and also works inside raids. Options can turn it off.
---------------------------------------------------------------------------
M.LOGO_ALPHA = 0.35
M.LOGO_FROM = 10
M.LOGO_FADE = 4   -- fades out over the last 4 seconds
function M:CountdownFrame()
    if self.cd then return self.cd end
    local f = CreateFrame("Frame", nil, UIParent)
    f:SetSize(260, 260)
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    -- low strata so WoW's numbers draw on top of the logo
    f:SetFrameStrata("BACKGROUND")
    f.logo = f:CreateTexture(nil, "ARTWORK")
    f.logo:SetTexture(UI.MEDIA .. "Logo")
    f.logo:SetAllPoints()
    f:Hide()
    f:SetScript("OnUpdate", function(self)
        local left = (self.endAt or 0) - GetTime()
        if left > M.LOGO_FROM then
            self:SetAlpha(0)
        elseif left > 0 then
            -- fade in over the first half second, then fade out slowly over the last
            -- seconds so it's gone by the time the pull happens
            local a = math.min(1, (M.LOGO_FROM - left) * 2)
            if left < M.LOGO_FADE then a = math.min(a, left / M.LOGO_FADE) end
            self:SetAlpha(M.LOGO_ALPHA * a)
        else
            self:Hide()
        end
    end)
    self.cd = f
    return f
end

function M:StartCountdown(seconds)
    if self:Settings().countdownLogo == false or ns.DeferToLive("raidcheck") then return end
    seconds = ns.Clean(seconds)
    if type(seconds) ~= "number" or seconds <= 0 then return end
    local f = self:CountdownFrame()
    f.endAt = GetTime() + seconds
    f:SetAlpha(0)
    f:Show()
end

function M:CancelCountdown()
    if self.cd then self.cd:Hide() end
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
local function NameOf(unit)
    return ns.UnitFullName and ns.UnitFullName(unit)
end

function M:OnReadyCheck(initiator, timeLeft)
    for k in pairs(self.ready) do self.ready[k] = nil end
    for _, m in ipairs(self:Members()) do
        local st = GetReadyCheckStatus and ns.Clean(GetReadyCheckStatus(m.unit))
        self.ready[m.name] = st or "waiting"
    end
    local who = initiator and ns.FullName(ns.Clean(initiator))
    self.initiator = who
    if who then self.ready[who] = "ready" end
    self.checkEnds = GetTime() + (ns.Clean(timeLeft) or 35)
    if self.ticker then self.ticker:Cancel() end
    self.ticker = C_Timer.NewTicker(1, function()
        M:Refresh()
        if not M.checkEnds or GetTime() > M.checkEnds then
            if M.ticker then M.ticker:Cancel() M.ticker = nil end
        end
    end)
    self:Publish()
    -- Pops up right away, unless the Ready Check tab is already open.
    local tabOpen = self.page and self.page.view and self.page.view:IsVisible()
    -- With the live copy loaded too, only the live copy pops up.
    if self:Settings().raidCheckAuto and not tabOpen and M.InInstance() and not ns.DeferToLive("raidcheck") then self:Open() else self:Refresh() end
end

function M:OnEnable()
    self:RegisterEvent("READY_CHECK", function(_, _, initiator, timeLeft)
        ns.Try("rc-start", M.OnReadyCheck, M, initiator, timeLeft)
    end)
    self:RegisterEvent("READY_CHECK_CONFIRM", function(_, _, unit, isReady)
        local name = NameOf(unit)
        if name then M:OnConfirm(name, ns.Clean(isReady) and true or false) end
    end)
    self:RegisterEvent("READY_CHECK_FINISHED", function()
        for name, st in pairs(M.ready) do if st == "waiting" then M.ready[name] = "notready" end end
        M.checkEnds = nil
        M:Refresh()
    end)
    self:RegisterEvent("PLAYER_REGEN_DISABLED", function() M:HideSecure() end)
    self:RegisterEvent("START_PLAYER_COUNTDOWN", function(_, _, initiatedBy, timeRemaining)
        ns.Try("rc-countdown", M.StartCountdown, M, timeRemaining)
    end)
    self:RegisterEvent("CANCEL_PLAYER_COUNTDOWN", function() M:CancelCountdown() end)
    self:RegisterEvent("PLAYER_REGEN_ENABLED", function() M:PlaceSecure() end)
    self:RegisterEvent("UNIT_AURA", function() ns.Debounce("rc-aura", 0.5, function() M:Refresh() end) end)
    self:RegisterEvent("UPDATE_INVENTORY_DURABILITY", function() ns.Debounce("rc-publish", 20, function() M:Publish() end) end)
    self:RegisterEvent("BAG_UPDATE_DELAYED", function() ns.Debounce("rc-publish", 20, function() M:Publish() end) end)
    self:RegisterEvent("UNIT_INVENTORY_CHANGED", function(_, _, unit)
        if unit == "player" then ns.Debounce("rc-publish", 20, function() M:Publish() end) end
    end)
    self:RegisterEvent("GET_ITEM_INFO_RECEIVED", function()
        if pendingItems > 0 then ns.Debounce("rc-items", 1, function() groupBuffNames = nil M:Refresh() end) end
    end)
    ns.On(self, "GROUP_UPDATED", function() M:Refresh() end)
    ns.On(self, "STORE_CHANGED", function(_, store) if store == "rcheck" or store == "*" then M:Refresh() end end)
    ns.After(15, function() M:Publish() end)
end
