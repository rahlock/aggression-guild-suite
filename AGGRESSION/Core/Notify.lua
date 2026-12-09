-- AGGRESSION :: Core/Notify.lua
-- Notifications (toast + sound + chat line) honouring per-category preferences,
-- activity feed, safe chat sending and item tooltip providers.
local _, ns = ...
local U = ns.U

---------------------------------------------------------------------------
-- Notifications
---------------------------------------------------------------------------
function ns.PlaySoundKey(key)
    if not key or key == "none" then return end
    for _, s in ipairs(ns.Data.SOUNDS) do
        if s.key == key and s.id then
            local id = (SOUNDKIT and SOUNDKIT[s.key]) or s.id
            pcall(PlaySound, id)
            return
        end
    end
end

-- category: key of settings.notify; opts: { onClick, icon, color, force }
function ns.Notify(category, title, text, opts)
    opts = opts or {}
    local prefs = ns.db.global.settings.notify[category] or { toast = true, chat = true, sound = "none" }
    local st = ns.db.global.settings
    if prefs.toast and st.notifyToasts ~= false and ns.UI and ns.UI.Toast then
        ns.UI:Toast({ title = title, text = text, icon = opts.icon, color = opts.color, onClick = opts.onClick })
    end
    if prefs.chat then ns.Print("|cffffffff" .. title .. "|r" .. (text and text ~= "" and (" - " .. text) or "")) end
    if prefs.sound and st.notifySounds ~= false then ns.PlaySoundKey(prefs.sound) end
    ns.Emit("ACTIVITY", { t = U.Now(), cat = category, title = title, text = text })
end

---------------------------------------------------------------------------
-- Activity feed (dashboard "current guild activities")
---------------------------------------------------------------------------
ns.activity = {}
ns.On(ns, "ACTIVITY", function(_, entry)
    table.insert(ns.activity, 1, entry)
    while #ns.activity > 40 do table.remove(ns.activity) end
end)
function ns.LogActivity(cat, title, text)
    ns.Emit("ACTIVITY", { t = U.Now(), cat = cat, title = title, text = text })
end

---------------------------------------------------------------------------
-- Chat sending (respects messaging lockdown; never errors)
---------------------------------------------------------------------------
function ns.SendChat(msg, chatType, target)
    if not msg or msg == "" then return false end
    if ns.Comm:InLockdown() then
        ns.Print("Chat is restricted right now (encounter in progress). Message not sent.")
        return false
    end
    if chatType == "GUILD" and not IsInGuild() then return false end
    if (chatType == "RAID" and not IsInRaid()) or (chatType == "PARTY" and not IsInGroup()) then return false end
    if chatType == "GROUP" then
        chatType = IsInRaid() and "RAID" or (IsInGroup() and "PARTY" or nil)
        if not chatType then return false end
    end
    local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
    -- Chat messages are limited to 255 characters; split on spaces when longer.
    local parts = {}
    while #msg > 250 do
        local cut = msg:sub(1, 250):match("^.*() ") or 250
        parts[#parts + 1] = msg:sub(1, cut)
        msg = msg:sub(cut + 1)
    end
    parts[#parts + 1] = msg
    if chatType == "WHISPER" then target = ns.WhisperName(target) end
    for _, p in ipairs(parts) do
        local ok = pcall(send, p, chatType, nil, target)
        if not ok then return false end
    end
    return true
end

---------------------------------------------------------------------------
-- Item tooltip augmentation: modules register providers returning extra lines
-- for an itemID ({left, right} pairs or strings). Installed once, lazily.
---------------------------------------------------------------------------
local ItemTip = { providers = {} }
ns.ItemTooltip = ItemTip
function ItemTip:Register(owner, fn) self.providers[#self.providers + 1] = { owner = owner, fn = fn } end

local function Augment(tooltip, itemID)
    if not itemID or ns.IsSecret(itemID) or not ns.db then return end
    local added = false
    for _, p in ipairs(ItemTip.providers) do
        if not p.owner.isModule or p.owner.enabled then
            local ok, lines = pcall(p.fn, itemID)
            if ok and lines and #lines > 0 then
                if not added then tooltip:AddLine(" ") tooltip:AddLine("|cffffd100AGGRESSION|r") added = true end
                for _, l in ipairs(lines) do
                    if type(l) == "table" then tooltip:AddDoubleLine(l[1], l[2], 0.75, 0.75, 0.78, 1, 1, 1)
                    else tooltip:AddLine(l, 0.85, 0.85, 0.88, true) end
                end
            end
        end
    end
end

function ItemTip:Install()
    if self.installed then return end
    self.installed = true
    if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
        TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip, data)
            if tooltip ~= GameTooltip and tooltip ~= ItemRefTooltip then return end
            local id = data and ns.Clean(data.id)
            Augment(tooltip, id)
        end)
    elseif GameTooltip and GameTooltip.HookScript then
        GameTooltip:HookScript("OnTooltipSetItem", function(tt)
            local _, link = tt:GetItem()
            Augment(tt, ns.Player.ItemID(link))
        end)
    end
end
ns.On(ns, "LOGIN", function() ItemTip:Install() end)

function ns.Invite(name)
    if not name then return end
    local fn = (C_PartyInfo and C_PartyInfo.InviteUnit) or InviteUnit
    if fn then pcall(fn, ns.WhisperName(name)) end
end

-- Opens the chat box ready to whisper a guild member.
function ns.Whisper(name)
    if not name then return end
    local target = ns.WhisperName(name)
    if ChatFrame_SendTell then pcall(ChatFrame_SendTell, target)
    elseif ChatFrameUtil and ChatFrameUtil.SendTell then pcall(ChatFrameUtil.SendTell, target) end
end
