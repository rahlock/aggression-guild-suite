-- AGGRESSION :: Modules/CraftRequests.lua
-- Crafting requests, kept small: one list (the Crafting tab) and one small dialog.
--   Ask:    Professions > search an item > pick a crafter > Request
--           (or a crafter's recipe list > Request). Item, quantity, crafter (or anyone
--           who can make it), a short note; the materials are shown with what you have.
--   Answer: the Crafting tab. Crafters press Accept, then Done (or Let Go).
--           The requester can Cancel. Finished requests drop off the list.
-- Crafters who can make the item get a pop-up notice; the requester is told when it's
-- accepted and done.
local _, ns = ...
local T, U, UI = ns.Theme, ns.U, ns.UI
local Sync, D, P = ns.Sync, ns.Data, ns.Player

local M = ns:NewModule("craft", { title = "Crafting Requests", icon = "Interface\\Icons\\INV_Misc_Note_05", order = 31, core = true })
ns.CraftRequests = M

M.ACTIVE = { open = true, accepted = true }

-- Requests: { id, ow, item, prof, qty, crafter (optional), note, status, claimer, t, closed }
-- Owners create, change and cancel their own; a crafter may accept an open request meant
-- for them (or for anyone) and then finish or release it; officers may tidy up anything.
Sync:DefineStore("craft", { scope = "guild", maxAge = 14 * 86400, authority = function(sender, new, old)
    if ns.Perm:IsOfficer(sender) then return true end
    local owner = (old and old.ow) or new.ow
    if new.ow ~= owner then return false end
    if owner == sender then return true end
    if not old then return false end
    if old.status == "open" and new.status == "accepted" and new.claimer == sender
        and (not old.crafter or old.crafter == sender) then return true end
    if old.claimer == sender and (new.status == "done" or (new.status == "open" and not new.claimer)) then return true end
    return false
end })

function M:Active()
    return Sync:All("craft", function(r) return M.ACTIVE[r.status] end)
end

-- Whether I know the recipe for an item (from the shared profession data).
function M:ICanCraft(item)
    local entry = ns.Professions:Index().byName[U.Lower(item or "")]
    if not entry then return false end
    for _, c in ipairs(entry.crafters) do if ns.IsMe(c.name) then return true end end
    return false
end

-- Requests I can do something about right now.
function M:ForMe()
    local n = 0
    for _, r in ipairs(self:Active()) do
        if r.status == "open" and r.ow ~= ns.Me() and (r.crafter == ns.Me() or (not r.crafter and self:ICanCraft(r.item))) then n = n + 1 end
    end
    return n
end

function M:Create(fields)
    local now = U.Now()
    local rec = {
        id = Sync:NewID(), ow = ns.Me(), item = fields.item, prof = fields.prof, qty = fields.qty or 1,
        crafter = fields.crafter, note = fields.note, status = "open", t = now,
    }
    return Sync:Put("craft", rec)
end

function M:Accept(id)
    local r = Sync:Get("craft", id)
    if not r or r.status ~= "open" then return nil, "Someone already took this request." end
    return Sync:Update("craft", id, { status = "accepted", claimer = ns.Me() })
end
function M:Release(id) return Sync:Update("craft", id, { status = "open", claimer = false }) end
function M:Done(id) return Sync:Update("craft", id, { status = "done", closed = U.Now() }) end
function M:Cancel(id) return Sync:Update("craft", id, { status = "cancelled", closed = U.Now() }) end

---------------------------------------------------------------------------
-- Notices
---------------------------------------------------------------------------
local function OpenRequests() UI:Open("craft") end

ns.On(M, "STORE_CHANGED", function(_, store, rec, old, sender)
    if store ~= "craft" then return end
    M:Refresh()
    if UI.UpdateTabCounts then UI:UpdateTabCounts() end
    if not sender or type(rec) ~= "table" or rec.del then return end
    local me = ns.Me()
    local what = (rec.qty and rec.qty > 1 and (rec.qty .. "x ") or "") .. tostring(rec.item or "?")
    if not old and rec.status == "open" and rec.ow ~= me
        and (rec.crafter == me or (not rec.crafter and M:ICanCraft(rec.item))) then
        ns.Notify("craft", "Craft request", ns.Short(rec.ow) .. " wants " .. what .. (rec.note and (" - " .. rec.note) or ""),
            { icon = "Interface\\Icons\\INV_Misc_Note_05", onClick = OpenRequests })
    elseif rec.ow == me and old then
        if rec.status == "accepted" and old.status ~= "accepted" then
            ns.Notify("craft", "Craft accepted", ns.Short(rec.claimer) .. " will make your " .. what, { onClick = OpenRequests })
        elseif rec.status == "done" and old.status ~= "done" then
            ns.Notify("craft", "Craft done", "Your " .. what .. " is ready - contact " .. ns.Short(rec.claimer or "the crafter"))
        elseif rec.status == "open" and old.status == "accepted" then
            ns.Notify("craft", "Craft request open again", ns.Short(old.claimer or "The crafter") .. " let go of your " .. what)
        end
    end
end)

---------------------------------------------------------------------------
-- Request dialog
-- opts.choices = list of { recipe, prof, crafters } the item can be picked from
-- opts.crafter = preselected crafter
---------------------------------------------------------------------------
local function MatsText(mats, qty)
    if not mats or #mats == 0 then return "|cff808080not known yet - the crafter will tell you|r" end
    local parts = {}
    for _, m in ipairs(mats) do
        local need, have = m[2] * qty, P:ItemCount(m[1], true)
        parts[#parts + 1] = need .. "x " .. D.ItemName(m[1]) .. (have >= need and " |cff20ff20(have " .. have .. ")|r" or " |cffff2020(have " .. have .. ")|r")
    end
    return table.concat(parts, ", ")
end

function M:RequestDialog(opts)
    opts = opts or {}
    local choices = opts.choices or {}
    if #choices == 0 then
        ns.Print("Search for an item on the Professions tab first, then pick who should craft it.")
        return
    end
    if self.dialog and self.dialog:IsShown() then self.dialog:Close() end
    local f = UI.Modal("Request a Craft", 440, 290)
    self.dialog = f
    local byName = {}
    for _, c in ipairs(choices) do byName[c.recipe.n] = c end

    local function label(text, y)
        local l = UI:Text(f, text, "small")
        l:SetPoint("TOPLEFT", 26, y)
        return l
    end
    label("Item", -40)
    local itemOpts = {}
    for _, c in ipairs(choices) do itemOpts[#itemOpts + 1] = { value = c.recipe.n, text = c.recipe.n } end
    local item = UI:Dropdown(f, 230, itemOpts, choices[1].recipe.n, function() f.update() end)
    item:SetPoint("TOPLEFT", 100, -36)
    label("Quantity", -72)
    local qty = UI:Input(f, 40, "1", function() f.update() end)
    qty:SetPoint("TOPLEFT", 106, -68)
    qty:SetValue("1")
    if qty.SetNumeric then qty:SetNumeric(true) end

    label("Crafter", -104)
    local crafter = UI:Dropdown(f, 230, function()
        local o = { { value = "", text = "Anyone who can make it" } }
        local c = byName[item:GetValue()]
        for _, e in ipairs(c and c.crafters or {}) do
            if not ns.IsMe(e.name) then
                o[#o + 1] = { value = e.name, text = ns.Short(e.name) .. (ns.Guild:IsOnline(e.name) and " (online)" or "") }
            end
        end
        return o
    end, opts.crafter and ns.FullName(opts.crafter) or "")
    crafter:SetPoint("TOPLEFT", 100, -100)

    label("Materials", -136)
    local mats = UI:Wrap(f, "", "smallHighlight")
    mats:SetPoint("TOPLEFT", 106, -136)
    mats:SetWidth(310)
    label("Note", -190)
    local note = UI:Input(f, 300, "Optional, e.g. have mats, online after 8")
    note:SetPoint("TOPLEFT", 106, -186)
    note:SetMaxLetters(80)
    local err = UI:Text(f, "", "smallHighlight")
    err:SetTextColor(T:C("bad"))
    err:SetPoint("BOTTOMLEFT", 26, 46)

    function f.update()
        local c = byName[item:GetValue()]
        local n = U.Clamp(tonumber(qty:GetValue()) or 1, 1, 200)
        mats:SetText(c and MatsText(ns.Professions:Mats(c.recipe), n) or "")
        -- Keep the crafter only if they can make the newly picked item.
        local keep = crafter:GetValue() == ""
        for _, e in ipairs(c and c.crafters or {}) do if e.name == crafter:GetValue() then keep = true end end
        if not keep then crafter:SetValue("") end
        crafter:Update()
    end
    f.update()

    local submit = UI:Button(f, "Send Request", 120, 22, function()
        local c = byName[item:GetValue()]
        if not c then err:SetText("Pick an item.") return end
        local who = crafter:GetValue()
        local ok, e = M:Create({ item = c.recipe.n, prof = c.prof, qty = U.Clamp(tonumber(qty:GetValue()) or 1, 1, 200),
            crafter = who ~= "" and who or nil, note = note:GetValue() ~= "" and note:GetValue() or nil })
        if not ok then err:SetText(e or "Could not send the request.") return end
        f:Close()
        ns.Print("Request sent: " .. c.recipe.n .. (who ~= "" and (" to " .. ns.Short(who)) or " to anyone who can make it") .. ".")
    end)
    submit:SetPoint("BOTTOMRIGHT", f, "BOTTOM", -4, 18)
    local cancel = UI:Button(f, CANCEL or "Cancel", 120, 22, function() f:Close() end)
    cancel:SetPoint("BOTTOMLEFT", f, "BOTTOM", 4, 18)
    f.item, f.qty, f.crafter, f.note, f.mats, f.submit, f.err = item, qty, crafter, note, mats, submit, err
    return f
end

---------------------------------------------------------------------------
-- The Crafting tab
---------------------------------------------------------------------------
local STATUS = { open = { "Open", "gold" }, accepted = { "Accepted", "info" } }

function M:RowActions(r)
    local me = ns.Me()
    local acts = {}
    if r.ow == me then
        acts[#acts + 1] = { "Cancel", function() M:Cancel(r.id) end }
    elseif r.status == "open" and (r.crafter == me or (not r.crafter and self:ICanCraft(r.item))) then
        acts[#acts + 1] = { "Accept", function()
            local ok, e = M:Accept(r.id)
            if not ok and e then ns.Print(e) end
        end }
    elseif r.status == "accepted" and r.claimer == me then
        acts[#acts + 1] = { "Done", function() M:Done(r.id) end }
        acts[#acts + 1] = { "Let Go", function() M:Release(r.id) end }
    end
    return acts
end

function M:BuildView(parent)
    local v = CreateFrame("Frame", nil, parent)
    v.list = UI:Table(v, {
        { key = "item", title = "Item", flex = 1.4, render = function(r)
            return (r.qty and r.qty > 1 and (r.qty .. "x ") or "") .. tostring(r.item)
        end },
        { key = "ow", title = "From", flex = 1, render = function(r) return ns.IsMe(r.ow) and "You" or ns.ColorName(r.ow) end },
        { key = "crafter", title = "Crafter", flex = 1, render = function(r)
            local who = r.claimer or r.crafter
            if not who then return "Anyone", "muted" end
            return ns.IsMe(who) and "You" or ns.ColorName(who)
        end },
        { key = "status", title = "Status", width = 80, render = function(r) local s = STATUS[r.status] return s and s[1] or r.status, s and s[2] end },
        { key = "act", title = "", width = 128, actions = function(r) return M:RowActions(r) end },
    }, {
        defaultSort = "t", defaultDesc = true,
        emptyText = "No open requests. To ask for something, find the item on the Professions tab and press Request.",
        tooltip = function(r)
            local lines = { { "Profession", D.PROF_BY_KEY[r.prof] and D.PROF_BY_KEY[r.prof].name or "?" },
                { "Asked", U.FormatAgo(r.t) } }
            if r.note then lines[#lines + 1] = "|cffffd100Note:|r " .. r.note end
            local entry = ns.Professions:Index().byName[U.Lower(r.item or "")]
            if entry then lines[#lines + 1] = "|cffffd100Materials:|r " .. MatsText(ns.Professions:Mats(entry.recipe), r.qty or 1) end
            return r.item, lines
        end,
        menu = function(r)
            if ns.IsMe(r.ow) then return nil end
            return { { text = ns.Short(r.ow), isTitle = true }, { text = "Whisper", func = function() ns.Whisper(r.ow) end } }
        end,
    })
    v.list:SetAllPoints()
    return v
end


function M:BuildPage(page)
    local bar = UI:Toolbar(page, 26)
    bar:SetPoint("TOPLEFT", 6, 0)
    bar:SetPoint("TOPRIGHT", 0, 0)
    page.search = bar:Add(UI:SearchBox(bar, 230, function() M:RefreshPage(page) end, "Search item or player"))
    page.mine = bar:Add(UI:Check(bar, "Only mine / for me", false, function() M:RefreshPage(page) end), 26)
    page.count = bar:AddRight(UI:Text(bar, "", "smallHighlight", nil, "RIGHT"))
    page.view = self:BuildView(page)
    page.view:SetPoint("TOPLEFT", 0, -32)
    page.view:SetPoint("BOTTOMRIGHT", 0, 30)
    page.hint = UI:Text(page, "", "smallHighlight")
    page.hint:SetPoint("BOTTOMLEFT", 2, 8)
    page.hint:SetPoint("RIGHT", page, "RIGHT", -150, 0)
    page.ask = UI:Button(page, "Request an Item", 130, 22, function()
        UI:Open("professions")
        local pp = ns.Professions.page
        if pp and pp.search then pp.search:SetFocus() end
    end)
    page.ask:SetPoint("BOTTOMRIGHT", 0, 2)
    UI:Tooltip(page.ask, "Request an Item", { "Opens Professions: search the item, pick who should make it (or nobody, for anyone who can) and press Request." })
end

-- Mine: requests I made, or that I'm crafting / can craft.
function M:IsMine(r)
    local me = ns.Me()
    return r.ow == me or r.claimer == me or r.crafter == me or (r.status == "open" and not r.crafter and self:ICanCraft(r.item))
end

function M:RefreshPage(page)
    local q = page.search:GetValue()
    local mine = page.mine:GetValue()
    local rows = {}
    for _, r in ipairs(self:Active()) do
        if (q == "" or U.Match(r.item, q) or U.Match(r.ow, q) or U.Match(r.claimer or r.crafter or "", q)) and (not mine or self:IsMine(r)) then
            rows[#rows + 1] = r
        end
    end
    page.view.list:SetData(rows)
    page.count:SetText(#rows .. (#rows == 1 and " request" or " requests"))
    local forMe = self:ForMe()
    page.hint:SetText(forMe > 0 and string.format("|cff20ff20%d|r %s you can make. Press Accept, then Done when it's crafted.", forMe, forMe == 1 and "request" or "requests")
        or "|cff808080Crafters press Accept, then Done. To ask for something, press Request an Item.|r")
end
