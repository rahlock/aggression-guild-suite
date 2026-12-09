-- AGGRESSION :: Core/Player.lua
-- Read-only helpers for the local character: durability, bags, auras, position, professions.
-- Everything is guarded against secret values and missing APIs.
local _, ns = ...
local U = ns.U
local P = {}
ns.Player = P

local NUM_BAGS = NUM_BAG_SLOTS or 4
local EQUIP_SLOTS = { 1, 3, 5, 6, 7, 8, 9, 10, 16, 17, 18 }

function P:Init()
    local _, class = UnitClass("player")
    self.class = class
    self.level = UnitLevel("player")
    self.faction = UnitFactionGroup("player")
    ns.DB:BindChar()
    ns:RegisterEvent("PLAYER_LEVEL_UP", function(_, _, lvl) P.level = lvl ns.char.level = lvl end)
end

---------------------------------------------------------------------------
-- Durability
---------------------------------------------------------------------------
function P:Durability()
    local cur, max, lowest, broken = 0, 0, 1, 0
    for _, slot in ipairs(EQUIP_SLOTS) do
        local c, m = GetInventoryItemDurability(slot)
        c, m = ns.Clean(c), ns.Clean(m)
        if c and m and m > 0 then
            cur, max = cur + c, max + m
            local pct = c / m
            if pct < lowest then lowest = pct end
            if c == 0 then broken = broken + 1 end
        end
    end
    local avg = max > 0 and (cur / max) or 1
    return math.floor(avg * 100 + 0.5), math.floor(lowest * 100 + 0.5), broken
end

---------------------------------------------------------------------------
-- Bags & items
---------------------------------------------------------------------------
function P:FreeBagSlots()
    local free, total = 0, 0
    for bag = 0, NUM_BAGS do
        local n, f, bagType
        if C_Container then
            n = C_Container.GetContainerNumSlots(bag)
            f, bagType = C_Container.GetContainerNumFreeSlots(bag)
        else
            n = GetContainerNumSlots(bag)
            f, bagType = GetContainerNumFreeSlots(bag)
        end
        if (bagType or 0) == 0 then
            free, total = free + (f or 0), total + (n or 0)
        end
    end
    return free, total
end

function P:ItemCount(itemID, includeBank)
    itemID = tonumber(itemID)
    if not itemID then return 0 end
    local n
    if C_Item and C_Item.GetItemCount then n = C_Item.GetItemCount(itemID, includeBank)
    elseif GetItemCount then n = GetItemCount(itemID, includeBank) end
    return ns.Clean(n, 0) or 0
end

-- Iterates bag (and optionally bank) slots: fn(itemID, count, link, bag, slot)
function P:ForEachItem(fn, includeBank)
    local bags = {}
    for b = 0, NUM_BAGS do bags[#bags + 1] = b end
    if includeBank then
        bags[#bags + 1] = BANK_CONTAINER or -1
        local first = (NUM_BAG_SLOTS or 4) + 1
        for b = first, first + (NUM_BANKBAGSLOTS or 6) - 1 do bags[#bags + 1] = b end
    end
    for _, bag in ipairs(bags) do
        local n = C_Container and C_Container.GetContainerNumSlots(bag) or 0
        for slot = 1, n do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            if info and info.itemID and not ns.IsSecret(info.itemID) then
                fn(info.itemID, info.stackCount or 1, info.hyperlink, bag, slot)
            end
        end
    end
end

-- itemID from a link or "item:123" or plain number
function P.ItemID(v)
    if not v then return nil end
    if type(v) == "number" then return v end
    local id = tostring(v):match("item:(%d+)") or tostring(v):match("^%s*(%d+)%s*$")
    if id then return tonumber(id) end
    if C_Item and C_Item.GetItemInfoInstant then
        local ok, res = pcall(C_Item.GetItemInfoInstant, v)
        if ok and res then return res end
    end
    return nil
end

---------------------------------------------------------------------------
-- Auras (only meaningful out of combat; secret aura data is skipped)
---------------------------------------------------------------------------
function P:Auras(unit)
    unit = unit or "player"
    local ids, names = {}, {}
    local getter = C_UnitAuras and C_UnitAuras.GetAuraDataByIndex
    if not getter then return ids, names, false end
    for i = 1, 60 do
        local ok, aura = pcall(getter, unit, i, "HELPFUL")
        if not ok or not aura then break end
        local id, name = ns.Clean(aura.spellId), ns.Clean(aura.name)
        if id then ids[id] = true end
        if name then names[name] = true end
    end
    return ids, names, true
end

local spellNameCache = {}
function P.SpellName(id)
    if spellNameCache[id] ~= nil then return spellNameCache[id] or nil end
    local name
    if C_Spell and C_Spell.GetSpellName then name = C_Spell.GetSpellName(id)
    elseif C_Spell and C_Spell.GetSpellInfo then
        local info = C_Spell.GetSpellInfo(id)
        name = info and info.name
    end
    name = ns.Clean(name)
    spellNameCache[id] = name or false
    return name
end

-- True when the unit has any aura from the id list (or any of the given names).
function P:HasAny(ids, names, spellIDs, fallbackNames)
    for _, id in ipairs(spellIDs or {}) do
        if ids[id] then return true end
        local n = P.SpellName(id)
        if n and names[n] then return true end
    end
    for _, n in ipairs(fallbackNames or {}) do if names[n] then return true end end
    return false
end

function P:WeaponEnchants()
    if not GetWeaponEnchantInfo then return nil end
    local hasMH, mhExp, _, _, hasOH, ohExp = GetWeaponEnchantInfo()
    return ns.Clean(hasMH, false), ns.Clean(mhExp, 0), ns.Clean(hasOH, false), ns.Clean(ohExp, 0)
end

function P:HasOffhandWeapon()
    local link = GetInventoryItemLink("player", 17)
    if not link then return false end
    local _, _, _, equipLoc = C_Item.GetItemInfoInstant(link)
    return equipLoc == "INVTYPE_WEAPON" or equipLoc == "INVTYPE_WEAPONOFFHAND"
end

---------------------------------------------------------------------------
-- Position
---------------------------------------------------------------------------
function P:Position()
    local mapID = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
    mapID = ns.Clean(mapID)
    local x, y
    if mapID then
        local ok, pos = pcall(C_Map.GetPlayerMapPosition, mapID, "player")
        if ok and pos then
            local px, py = pos:GetXY()
            x, y = ns.Clean(px), ns.Clean(py)
        end
    end
    local zone = ns.Clean(GetRealZoneText and GetRealZoneText() or GetZoneText(), "")
    local sub = ns.Clean(GetSubZoneText(), "")
    return { mapID = mapID, x = x, y = y, zone = zone, sub = sub }
end

function P.FormatPos(p)
    if not p then return "unknown" end
    local s = p.zone or "?"
    if p.sub and p.sub ~= "" and p.sub ~= p.zone then s = p.sub .. ", " .. s end
    if p.x and p.y then s = s .. string.format(" (%.1f, %.1f)", p.x * 100, p.y * 100) end
    return s
end

function P:SetWaypoint(mapID, x, y)
    if not (mapID and x and y and C_Map and C_Map.SetUserWaypoint and UiMapPoint) then return false end
    if C_Map.CanSetUserWaypointOnMap and not C_Map.CanSetUserWaypointOnMap(mapID) then return false end
    local ok = pcall(C_Map.SetUserWaypoint, UiMapPoint.CreateFromCoordinates(mapID, x, y))
    return ok
end

function P:InstanceInfo()
    local inInstance, itype = IsInInstance()
    local name, _, difficulty, _, maxPlayers, _, _, instanceID = GetInstanceInfo()
    return {
        inside = ns.Clean(inInstance, false), type = ns.Clean(itype, "none"),
        name = ns.Clean(name, ""), difficulty = ns.Clean(difficulty, 0),
        size = ns.Clean(maxPlayers, 0), id = ns.Clean(instanceID, 0),
    }
end

---------------------------------------------------------------------------
-- Professions (auto-detection where the client supports it)
---------------------------------------------------------------------------
function P:DetectProfessions()
    local out = {}
    if GetProfessions and GetProfessionInfo then
        local list = { GetProfessions() }
        for i = 1, 6 do
            local idx = list[i]
            if idx then
                local ok, name, _, skill, max = pcall(GetProfessionInfo, idx)
                if ok and name then
                    local p = ns.Data.ProfessionFromName(ns.Clean(name))
                    if p then out[p.key] = { key = p.key, skill = ns.Clean(skill, 0), max = ns.Clean(max, 0) } end
                end
            end
        end
    end
    -- Specialisations
    if IsPlayerSpell then
        for spell, info in pairs(ns.Data.PROF_SPEC_SPELLS) do
            local ok, known = pcall(IsPlayerSpell, spell)
            if ok and known and out[info[1]] then out[info[1]].spec = info[2] end
        end
    end
    return out
end
