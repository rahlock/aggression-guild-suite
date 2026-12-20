-- AGGRESSION :: Core/Notify.lua
-- Notifications (toast + sound + chat line) honouring per-category preferences,
-- invites/whispers and item tooltip providers.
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

-- The module behind each notification category (see ns.DeferToLive).
local CATEGORY_MODULE = { summon = "summons", craft = "craft", announce = "consumes" }

-- category: key of settings.notify; opts: { onClick, icon, color, force }
function ns.Notify(category, title, text, opts)
    opts = opts or {}
    local prefs = ns.db.global.settings.notify[category] or { toast = true, chat = true, sound = "none" }
    local st = ns.db.global.settings
    -- With the live copy loaded too, the test copy only writes its chat line: no second
    -- pop-up or sound for the same thing.
    local quiet = ns.DeferToLive(CATEGORY_MODULE[category])
    if prefs.toast and not quiet and st.notifyToasts ~= false and ns.UI and ns.UI.Toast then
        ns.UI:Toast({ title = title, text = text, icon = opts.icon, color = opts.color, onClick = opts.onClick, highlight = opts.highlight })
    end
    if prefs.chat then ns.Print("|cffffffff" .. title .. "|r" .. (text and text ~= "" and (" - " .. text) or "")) end
    if prefs.sound and not quiet and st.notifySounds ~= false then ns.PlaySoundKey(prefs.sound) end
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
    -- The test copy stays quiet when the real AGGRESSION is loaded too, so the tooltip
    -- doesn't get a second block from the test copy's own (separate) data.
    if ns.DeferToLive("professions") then return end
    -- Options: "Show "Crafted by" on item tooltips".
    local st = ns.db.global and ns.db.global.settings
    if st and st.itemTooltip == false then return end
    local added = false
    for _, p in ipairs(ItemTip.providers) do
        if not p.owner.isModule or p.owner.enabled then
            local ok, lines = pcall(p.fn, itemID)
            if ok and lines and #lines > 0 then
                if not added then tooltip:AddLine(" ") tooltip:AddLine("|cffffd100" .. ns.title .. "|r") added = true end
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
