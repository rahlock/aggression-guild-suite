-- Minimal World of Warcraft API emulation for headless testing of AGGRESSION.
-- Frames are permissive objects: unknown methods are no-ops so UI code can be exercised.
__now = 1000
__frames = {}
__outbox = {}
__chatlog = {}
__sentChat = {}
__timers = {}
__player = __player or { name = "Tester", realm = "TestRealm", class = "WARLOCK", level = 60 }
__roster = __roster or {}
__inGroup = false
__group = {}
__combat = false
__lockdown = false
__errors = {}

function GetTime() return __now end
function GetServerTime() return 1765000000 + math.floor(__now) end
function time(t) if t then return os.time(t) end return 1765000000 + math.floor(__now) end
date = os.date
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
tinsert, tremove = table.insert, table.remove
strsplit = function(sep, s) local out = {} for p in (s .. sep):gmatch("(.-)" .. sep) do out[#out + 1] = p end return unpack(out) end
format = string.format
function hooksecurefunc(a, b, c)
    if type(a) == "string" then
        local orig = _G[a]
        _G[a] = function(...) local r = { orig(...) } b(...) return unpack(r) end
    else
        local orig = a[b]
        a[b] = function(...) local r = { orig(...) } c(...) return unpack(r) end
    end
end
function Mixin(o, ...) for i = 1, select("#", ...) do for k, v in pairs((select(i, ...))) do o[k] = v end end return o end
function CreateColor(r, g, b, a) return { r = r, g = g, b = b, a = a } end
function GetLocale() return "enUS" end
STANDARD_TEXT_FONT = "Fonts\\FRIZQT__.TTF"
function InCombatLockdown() return __combat end
function ReloadUI() end
function Ambiguate(n) return n end
NUM_BAG_SLOTS = 4
BANK_CONTAINER = -1
NUM_BANKBAGSLOTS = 6
LE_PARTY_CATEGORY_HOME, LE_PARTY_CATEGORY_INSTANCE = 1, 2
SOUNDKIT = { IG_MAINMENU_OPTION_CHECKBOX_ON = 856, IG_MAINMENU_OPTION_CHECKBOX_OFF = 857, IG_MAINMENU_OPEN = 850, IG_MAINMENU_CLOSE = 851, RAID_WARNING = 8959, READY_CHECK = 8960 }
function PlaySound() end
RAID_CLASS_COLORS = {}
for _, c in ipairs({ "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "SHAMAN", "MAGE", "WARLOCK", "DRUID" }) do
    RAID_CLASS_COLORS[c] = { r = 0.5, g = 0.5, b = 0.5, colorStr = "ff808080" }
end
Enum = { SendAddonMessageResult = { Success = 0, AddonMessageThrottle = 3, ChannelThrottle = 8, GeneralError = 9 } }

---------------------------------------------------------------------------
-- Frames
---------------------------------------------------------------------------
local Frame = {}
local function noop() end
local FrameMT = { __index = function(t, k)
    local v = rawget(Frame, k)
    if v ~= nil then return v end
    if type(k) == "string" and k:sub(1, 2) == "__" then return nil end
    if type(k) == "string" and k:match("^[A-Z]") then return noop end
    return nil
end }

local function region(self, what)
    if self.__type == "FontString" or self.__type == "Texture" then error(what .. " is not available on a " .. self.__type, 3) end
end
function Frame:SetScript(n, fn) region(self, "SetScript") self.__scripts[n] = fn end
function Frame:EnableMouse() region(self, "EnableMouse") end
function Frame:EnableMouseWheel() region(self, "EnableMouseWheel") end
function Frame:RegisterForClicks() region(self, "RegisterForClicks") end
function Frame:GetScript(n) return self.__scripts[n] end
function Frame:HookScript(n, fn)
    region(self, "HookScript")
    local old = self.__scripts[n]
    self.__scripts[n] = function(...) if old then old(...) end fn(...) end
end
function Frame:RegisterEvent(e) self.__events[e] = true end
function Frame:RegisterUnitEvent(e) self.__events[e] = true end
function Frame:UnregisterEvent(e) self.__events[e] = nil end
function Frame:UnregisterAllEvents() self.__events = {} end
function Frame:IsEventRegistered(e) return self.__events[e] or false end
function Frame:Show()
    if not self.__shown then
        self.__shown = true
        local s = self.__scripts.OnShow
        if s then s(self) end
    end
end
function Frame:Hide()
    if self.__shown then
        self.__shown = false
        local s = self.__scripts.OnHide
        if s then s(self) end
    end
end
function Frame:SetShown(v) if v then self:Show() else self:Hide() end end
function Frame:IsShown() return self.__shown end
function Frame:IsVisible()
    local f = self
    while f do
        if not f.__shown then return false end
        f = f.__parent
    end
    return true
end
local function sizeChanged(self)
    local s = self.__scripts.OnSizeChanged
    if s and not self.__inSize then
        self.__inSize = true
        s(self, self.__w, self.__h)
        self.__inSize = false
    end
end
function Frame:SetSize(w, h) self.__w, self.__h = w, h sizeChanged(self) end
function Frame:SetWidth(w) if w ~= self.__w then self.__w = w sizeChanged(self) end end
function Frame:SetHeight(h) if h ~= self.__h then self.__h = h sizeChanged(self) end end
function Frame:GetWidth() return self.__w or 400 end
function Frame:GetHeight() return self.__h or 300 end
function Frame:GetSize() return self:GetWidth(), self:GetHeight() end
function Frame:GetPoint() return "CENTER", UIParent, "CENTER", 0, 0 end
function Frame:GetCenter() return 500, 400 end
function Frame:GetLeft() return self.__left or 100 end
function Frame:GetBottom() return self.__bottom or 100 end
-- Anchors are recorded so tests can check that nothing is tied to a protected frame.
-- Like the client, moving a frame that is anchored to a protected frame fails in combat.
local function anchoredToProtected(self)
    for _, p in ipairs(self.__points or {}) do
        if type(p) == "table" and p.__protected then return true end
    end
    return false
end
function Frame:SetPoint(point, rel, ...)
    if __combat and anchoredToProtected(self) then error("ADDON_ACTION_BLOCKED: SetPoint on a frame anchored to a protected frame in combat") end
    self.__points = self.__points or {}
    if type(rel) == "table" then self.__points[#self.__points + 1] = rel end
end
function Frame:SetAllPoints(rel)
    if __combat and anchoredToProtected(self) then error("ADDON_ACTION_BLOCKED: SetAllPoints on a frame anchored to a protected frame in combat") end
    self.__points = { type(rel) == "table" and rel or self.__parent }
end
function Frame:ClearAllPoints()
    if __combat and anchoredToProtected(self) then error("ADDON_ACTION_BLOCKED: ClearAllPoints on a frame anchored to a protected frame in combat") end
    self.__points = {}
end
function Frame:SetFrameStrata(s) self.__strata = s end
function Frame:GetFrameStrata() return self.__strata or "MEDIUM" end
function Frame:GetEffectiveScale() return 1 end
function Frame:GetScale() return 1 end
function Frame:GetFrameLevel() return 5 end
function Frame:GetParent() return self.__parent end
function Frame:GetName() return self.__name end
function Frame:IsMouseOver() return false end
function Frame:IsEnabled() return self.__enabled ~= false end
function Frame:SetEnabled(v) self.__enabled = v and true or false end
function Frame:Enable() self.__enabled = true end
function Frame:Disable() self.__enabled = false end
function Frame:SetText(t) self.__text = t and tostring(t) or "" end
function Frame:GetText() return self.__text or "" end
function Frame:Insert(t) self.__text = (self.__text or "") .. t end
function Frame:GetStringWidth() return #(self.__text or "") * 6 end
function Frame:GetStringHeight() return 14 end
function Frame:SetValue(v) self.__value = v local s = self.__scripts.OnValueChanged if s then s(self, v) end end
function Frame:GetValue() return self.__value or 0 end
function Frame:SetMinMaxValues(a, b) self.__min, self.__max = a, b end
function Frame:GetMinMaxValues() return self.__min or 0, self.__max or 0 end
function Frame:GetVerticalScroll() return 0 end
function Frame:GetVerticalScrollRange() return 0 end
function Frame:HasFocus() return false end
function Frame:GetChecked() return self.__checked end
function Frame:SetChecked(v) self.__checked = v end
function Frame:CreateFontString() return __newObj("FontString", nil, self) end
function Frame:CreateTexture() return __newObj("Texture", nil, self) end
function Frame:GetObjectType() return self.__type end
function Frame:GetItem() return nil end
function Frame:GetNumPoints() return 1 end
function Frame:IsMouseEnabled() return true end

function __newObj(ftype, name, parent)
    local o = setmetatable({ __type = ftype, __scripts = {}, __events = {}, __shown = true, __parent = parent, __name = name }, FrameMT)
    if name then _G[name] = o end
    return o
end

function CreateFrame(ftype, name, parent, template)
    local f = __newObj(ftype, name, parent)
    __frames[#__frames + 1] = f
    return f
end

function CreateFont(name)
    local f = __newObj("Font", name)
    return f
end

UIParent = CreateFrame("Frame", "UIParent")
Minimap = CreateFrame("Frame", "Minimap", UIParent)
GameTooltip = CreateFrame("GameTooltip", "GameTooltip", UIParent)
GameTooltip.__shown = false
DEFAULT_CHAT_FRAME = { AddMessage = function(_, msg) __chatlog[#__chatlog + 1] = msg end }
UISpecialFrames = {}
SlashCmdList = {}
BackdropTemplateMixin = {}
function ChatEdit_InsertLink(link) return false end
function GetCursorPosition() return 100, 100 end

---------------------------------------------------------------------------
-- Timers
---------------------------------------------------------------------------
C_Timer = {}
function C_Timer.After(sec, fn) __timers[#__timers + 1] = { due = __now + sec, fn = fn } end
function C_Timer.NewTimer(sec, fn)
    local t = { due = __now + sec, fn = fn }
    function t:Cancel() self.cancelled = true end
    __timers[#__timers + 1] = t
    return t
end
function C_Timer.NewTicker(sec, fn, iterations)
    local t = { due = __now + sec, fn = fn, interval = sec, left = iterations }
    function t:Cancel() self.cancelled = true end
    __timers[#__timers + 1] = t
    return t
end
function __advance(dt)
    local target = __now + dt
    while true do
        local nextT, idx = nil, nil
        for i, t in ipairs(__timers) do
            if not t.cancelled and t.due <= target and (not nextT or t.due < nextT.due) then nextT, idx = t, i end
        end
        if not nextT then break end
        __now = math.max(__now, nextT.due)
        if nextT.interval then
            nextT.due = nextT.due + nextT.interval
            if nextT.left then nextT.left = nextT.left - 1 if nextT.left <= 0 then nextT.cancelled = true end end
        else
            table.remove(__timers, idx)
        end
        local ok, err = pcall(nextT.fn, nextT)
        if not ok then __errors[#__errors + 1] = "timer: " .. tostring(err) end
    end
    __now = target
    for i = #__timers, 1, -1 do if __timers[i].cancelled then table.remove(__timers, i) end end
end

function __fire(event, ...)
    for _, f in ipairs(__frames) do
        if f.__events[event] and f.__scripts.OnEvent then
            local ok, err = pcall(f.__scripts.OnEvent, f, event, ...)
            if not ok then __errors[#__errors + 1] = event .. ": " .. tostring(err) end
        end
    end
end

---------------------------------------------------------------------------
-- Comms
---------------------------------------------------------------------------
C_ChatInfo = {}
function C_ChatInfo.RegisterAddonMessagePrefix() return true end
function C_ChatInfo.SendAddonMessage(prefix, text, dist, target)
    assert(#text <= 255, "addon message too long: " .. #text)
    __outbox[#__outbox + 1] = { prefix = prefix, text = text, dist = dist, target = target }
    return 0
end
function C_ChatInfo.InChatMessagingLockdown() return __lockdown end
function SendChatMessage(msg, chatType, lang, target) __sentChat[#__sentChat + 1] = { msg = msg, type = chatType, target = target } end

---------------------------------------------------------------------------
-- Units, guild, group
---------------------------------------------------------------------------
function GetBuildInfo() return "1.60.0", "69913", "Dec 1 2026", 16001 end
function UnitName(u) if u == "player" then return __player.name, __player.last end local g = __group[u] if g then return g.name, g.last end end
function UnitFullName(u) return UnitName(u) end
function GetUnitName(u, full) if u == "player" then return __player.name end local g = __group[u] return g and g.name end
function UnitClass(u) if u == "player" then return "Class", __player.class end local g = __group[u] return "Class", g and g.class end
function UnitLevel() return __player.level end
function UnitRace() return "Human", "Human" end
function UnitFactionGroup() return "Alliance" end
function UnitGUID() return "Player-1-0001" end
function UnitIsConnected() return true end
function UnitIsDeadOrGhost() return false end
function UnitIsAFK() return false end
function UnitIsGroupLeader(u) return u == "player" and __inGroup end
function UnitIsGroupAssistant() return false end
function UnitGroupRolesAssigned() return "NONE" end
function UnitInRaid() return nil end
function UnitExists(u) return u == "player" or __group[u] ~= nil end
function UnitPowerType() return 0 end
function GetNormalizedRealmName() return __player.realm end
function GetRealmName() return __player.realm end
function IsInGuild() return __player.guild ~= false end
function GetGuildInfo(u) if __player.guild == false then return nil end return "Test Guild", "Rank", __player.rank or 0, nil end
function GetNumGuildMembers() return #__roster, #__roster end
function GetGuildRosterInfo(i)
    local m = __roster[i]
    if not m then return nil end
    return m.name .. "-" .. (m.last or "Smith"), "Rank" .. m.rank, m.rank, 60, m.class, "Orgrimmar", "", "", m.online, 0, m.class, 0, 0, false
end
function GetGuildRosterLastOnline() return 0, 0, 1, 2 end
function GetGuildRosterMOTD() return "Raid tonight!" end
function GuildControlGetNumRanks() return 5 end
function GuildControlGetRankName(i) return "Rank" .. (i - 1) end
C_GuildInfo = { GuildRoster = function() end, CanViewOfficerNote = function() return true end }
function IsInGroup() return __inGroup end
function IsInRaid() return __inGroup and __player.raid end
function GetNumGroupMembers() local n = 0 for _ in pairs(__group) do n = n + 1 end return __inGroup and (n + (__player.raid and 0 or 1)) or 0 end
function GetRaidRosterInfo(i) local g = __group["raid" .. i] if g then return g.name, 0, g.subgroup or 1, 60, "Class", g.class, "Zone", true, false, "NONE" end end
C_PartyInfo = { InviteUnit = function() end }
function SetRaidSubgroup(i, g) local u = __group["raid" .. i] if u then u.subgroup = g end end
function SwapRaidSubgroup(a, b) local x, y = __group["raid" .. a], __group["raid" .. b] if x and y then x.subgroup, y.subgroup = y.subgroup, x.subgroup end end
function InviteUnit() end

---------------------------------------------------------------------------
-- Items, spells, character
---------------------------------------------------------------------------
function GetInventoryItemDurability(slot) return 70, 100 end
function GetInventoryItemLink() return nil end
function GetInventoryItemCount() return 0 end
C_Container = {
    GetContainerNumSlots = function(b) return 16 end,
    GetContainerNumFreeSlots = function(b) return 4, 0 end,
    GetContainerItemInfo = function(b, s) if b == 0 and s == 1 then return { itemID = 13446, stackCount = 5, hyperlink = "|cffffffff|Hitem:13446::::|h[Major Healing Potion]|h|r" } end end,
}
C_Item = {
    GetItemCount = function(id) if id == 13446 then return 5 end if id == 6265 then return 3 end return 0 end,
    GetItemInfo = function(id) return "Item " .. tostring(id), "|cffffffff|Hitem:" .. tostring(id) .. "|h[Item]|h|r", 3 end,
    GetItemInfoInstant = function(v) local id = tostring(v):match("item:(%d+)") return tonumber(id), "Armor", "Cloth", "INVTYPE_CHEST", 134400 end,
    GetItemIconByID = function() return 134400 end,
    RequestLoadItemDataByID = function() end,
    GetItemStats = function() return { ITEM_MOD_STAMINA_SHORT = 10 } end,
    EquipItemByName = function() end,
}
C_Spell = { GetSpellName = function(id) return "Spell" .. id end, GetSpellInfo = function(id) return { name = "Spell" .. id } end }
C_UnitAuras = { GetAuraDataByIndex = function() return nil end }
function GetWeaponEnchantInfo() return false, 0, 0, 0, false, 0 end
function IsPlayerSpell() return false end
function IsSpellKnown() return false end
function GetProfessions() return 1, 2, nil, 3, 4 end
local profs = { { "Alchemy", 275, 300 }, { "Herbalism", 300, 300 }, { "Fishing", 150, 225 }, { "Cooking", 225, 300 } }
function GetProfessionInfo(i) local p = profs[i] return p[1], 134400, p[2], p[3], 0, 0, 0 end
C_TradeSkillUI = {
    GetAllRecipeIDs = function() return { 17187, 17552 } end,
    GetRecipeInfo = function(id) return { recipeID = id, name = "Recipe " .. id, learned = true } end,
    GetRecipeSchematic = function(id) return { outputItemID = 13510 + (id % 2), reagentSlotSchematics = { { quantityRequired = 2, reagents = { { itemID = 8846 } } } } } end,
    GetBaseProfessionInfo = function() return { professionName = "Alchemy", skillLevel = 280, maxSkillLevel = 300 } end,
}
C_QuestLog = { IsQuestFlaggedCompleted = function(id) return id == 7848 end }
C_Reputation = { GetFactionDataByID = function(id) return { name = "Faction" .. id, reaction = 5, currentStanding = 1000 } end }
C_Map = {
    GetBestMapForUnit = function() return 1453 end,
    GetPlayerMapPosition = function() return { GetXY = function() return 0.5, 0.4 end } end,
    GetMapInfo = function(id) return { name = "Stormwind City", mapID = id } end,
    SetUserWaypoint = function() end,
    CanSetUserWaypointOnMap = function() return true end,
}
UiMapPoint = { CreateFromCoordinates = function(m, x, y) return { m, x, y } end }
function GetZoneText() return "Stormwind City" end
function GetRealZoneText() return "Stormwind City" end
function GetSubZoneText() return "Trade District" end
function IsInInstance() return false, "none" end
function GetInstanceInfo() return "Stormwind City", "none", 0, "", 0, 0, false, 0 end
function HasNewMail() return false end
function RequestTimePlayed() end
function GetMoney() return 123456 end
function GetCoinTextureString(c) return tostring(c) end
C_AddOns = { GetAddOnMetadata = function(_, k) if k == "Version" then return "1.0.0" end end }
C_SummonInfo = { GetSummonConfirmSummoner = function() return "Lock" end, GetSummonConfirmAreaName = function() return "Molten Core" end }
function DoReadyCheck() end
function SetRaidTarget() end
function GetReadyCheckStatus() return "ready" end
function UnitHealth() return 1 end
__tipCalls = {}
TooltipDataProcessor = { AddTooltipPostCall = function(_, fn) __tipCalls[#__tipCalls + 1] = fn end }
Enum.TooltipDataType = { Item = 0 }
function IsShiftKeyDown() return false end
function GetPetHappiness() return 3 end
function HasPetUI() return false end
function UnitIsDead() return false end

WorldFrame = CreateFrame("Frame", "WorldFrame")
function ChatEdit_SendText(editBox, addHistory) end
__chatOpen = nil
__moving = false
function IsPlayerMoving() return __moving end
function ChatFrame_OpenChat(text) __chatOpen = text end
function ChatEdit_GetActiveWindow() if __chatOpen then return { text = __chatOpen } end end

-- Attributes, and WoW's rule that protected (secure template) frames cannot be changed in combat.
function Frame:SetAttribute(k, v)
    if self.__protected and __combat then error("ADDON_ACTION_BLOCKED: SetAttribute on a protected frame in combat") end
    self.__attr = self.__attr or {}
    self.__attr[k] = v
end
function Frame:GetAttribute(k) return self.__attr and self.__attr[k] end
local __origCreate = CreateFrame
function CreateFrame(ftype, name, parent, template)
    local f = __origCreate(ftype, name, parent, template)
    if template and tostring(template):find("Secure") then
        if __combat then error("ADDON_ACTION_BLOCKED: creating a protected frame in combat") end
        f.__protected = true
    end
    return f
end
local __show, __hide = Frame.Show, Frame.Hide
function Frame:Show(...)
    if self.__protected and __combat then error("ADDON_ACTION_BLOCKED: Show on a protected frame in combat") end
    if __show then return __show(self, ...) end
    self.__shown = true
end
function Frame:Hide(...)
    if self.__protected and __combat then error("ADDON_ACTION_BLOCKED: Hide on a protected frame in combat") end
    if __hide then return __hide(self, ...) end
    self.__shown = false
end
function Frame:SetAlpha(a) self.__alpha = a end
function Frame:GetAlpha() return self.__alpha or 1 end
function Frame:SetScale(s) self.__scale = s end
function Frame:GetScale() return self.__scale or 1 end
