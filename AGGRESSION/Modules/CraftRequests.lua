-- AGGRESSION :: Modules/CraftRequests.lua
-- Crafting requests, kept small: one list (Crafting > Requests) and one small dialog.
--   Ask:    Crafting > Requests > New Request (type the item, pick it), or Crafters > search an
--           item > Request, or a crafter's recipe list > Request. Item, quantity, crafter (or anyone
--           who can make it), a short note; the materials are shown with what you have.
--   Answer: Crafting > Requests. Crafters press Accept, then Done (or Let Go).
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
local V = Sync.V
local CRAFT_STATUS = { open = true, accepted = true, done = true, cancelled = true }
Sync:DefineStore("craft", { scope = "guild", maxAge = 14 * 86400,
    fields = {
        ow = V.name, item = V.str(120), prof = V.key, qty = V.int(1, 1000), crafter = V.nameOrFalse,
        note = V.str(200), status = V.oneOf(CRAFT_STATUS), claimer = V.nameOrFalse, t = V.num, closed = V.num,
    },
    check = function(r) return r.ow ~= nil and r.status ~= nil end,
    authority = function(sender, new, old)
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

-- Count shown on the tab: requests still open or being made.
function M:TabCount() return #self:Active() end

-- Whether I can make an item: I've shared that recipe, or (for recipes nobody has
-- shared) I have the profession at the skill the recipe needs.
function M:ICanCraft(item)
    local entry = ns.Professions:Index().byName[U.Lower(item or "")]
    if not entry then return false end
    for _, c in ipairs(entry.crafters) do if ns.IsMe(c.name) then return true end end
    if #entry.crafters > 0 then return false end
    local mine = Sync:Get("prof", ns.Me() .. ":" .. tostring(entry.prof))
    return mine ~= nil and (tonumber(mine.skill) or 0) >= (entry.recipe.s or 1)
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

-- Item names/icons arrive from the server a moment after they're first asked for.
function M:OnEnable()
    self:RegisterEvent("GET_ITEM_INFO_RECEIVED", function()
        local f = M.dialog
        if f and f:IsShown() and f.update then ns.Debounce("craft-items", 0.3, function() if f:IsShown() then f.update() end end) end
    end)
end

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
    -- Without a preset item (New Request on Crafting > Requests) the box has an item search.
    local searching = #choices == 0
    if self.dialog and self.dialog:IsShown() then self.dialog:Close() end
    local top = searching and 132 or 0
    local f = UI.Modal("Request a Craft", 460, 350 + top)
    self.dialog = f
    local cur

    local function label(text, y)
        local l = UI:Text(f, text, "small")
        l:SetPoint("TOPLEFT", 26, y)
        return l
    end
    label("Item", -40)
    local item, search, results
    if searching then
        search = UI:SearchBox(f, 250, nil, "Type an item name")
        search:SetPoint("TOPLEFT", 104, -36)
        results = UI:Table(f, {
            { key = "name", title = "Item", flex = 1.5, render = function(r) return r.recipe.n end, sort = function(r) return r.recipe.n end },
            { key = "prof", title = "Profession", width = 100, render = function(r) return D.PROF_BY_KEY[r.prof] and D.PROF_BY_KEY[r.prof].name or "?", "muted" end },
            { key = "n", title = "Crafters", width = 60, align = "CENTER", render = function(r)
                if #r.crafters == 0 then return "-", "faint" end
                return #r.crafters
            end, sort = function(r) return #r.crafters end },
        }, { selectable = true, defaultSort = "name", rowHeight = 16,
            emptyText = "Nothing matches that name.",
            onClick = function(r) cur = r f.update() end })
        results:SetPoint("TOPLEFT", 22, -62)
        results:SetPoint("TOPRIGHT", -22, -62)
        results:SetHeight(120)
        search.onChange = function(_, text)
            -- Everything the guild can craft; typing narrows it down.
            local list = ns.Professions:SearchRecipes(U.Trim(text or ""))
            results:SetData(list)
            -- One match (or an exact name): pick it straight away.
            cur = nil
            for _, r in ipairs(list) do if U.Lower(r.recipe.n) == U.Lower(U.Trim(text)) then cur = r end end
            if #list == 1 then cur = list[1] end
            results.selected = cur
            results:Render()
            f.update()
        end
    else
        local itemOpts, byName = {}, {}
        for _, c in ipairs(choices) do itemOpts[#itemOpts + 1] = { value = c.recipe.n, text = c.recipe.n } byName[c.recipe.n] = c end
        cur = choices[1]
        item = UI:Dropdown(f, 250, itemOpts, cur.recipe.n, function(_, v) cur = byName[v] f.update() end)
        item:SetPoint("TOPLEFT", 100, -36)
    end

    local y = -72 - top
    label("Quantity", y)
    local qty = UI:Input(f, 40, "1", function() f.update() end)
    qty:SetPoint("TOPLEFT", 106, y + 4)
    qty:SetValue("1")
    if qty.SetNumeric then qty:SetNumeric(true) end

    label("Crafter", y - 32)
    local crafter = UI:Dropdown(f, 250, function()
        local o = { { value = "", text = "Anyone who can make it" } }
        for _, e in ipairs(cur and cur.crafters or {}) do
            if not ns.IsMe(e.name) then
                o[#o + 1] = { value = e.name, text = ns.Short(e.name) .. (ns.Guild:IsOnline(e.name) and " (online)" or "") }
            end
        end
        return o
    end, opts.crafter and ns.FullName(opts.crafter) or "")
    crafter:SetPoint("TOPLEFT", 100, y - 28)

    label("Materials", y - 64)
    -- Reagents like the profession window: icon with have/need on it, name beside it.
    local mats = UI:Text(f, "", "disable")
    mats:SetPoint("TOPLEFT", 106, y - 64)
    f.reagents = {}
    for i = 1, 6 do
        local b = CreateFrame("Button", nil, f)
        b:SetSize(165, 30)
        b:SetPoint("TOPLEFT", 100 + ((i - 1) % 2) * 170, y - 58 - math.floor((i - 1) / 2) * 32)
        b.icon = b:CreateTexture(nil, "ARTWORK")
        b.icon:SetSize(28, 28)
        b.icon:SetPoint("LEFT", 0, 0)
        b.count = b:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
        b.count:SetPoint("BOTTOMRIGHT", b.icon, "BOTTOMRIGHT", 0, 1)
        b.name = UI:Wrap(b, "", "smallHighlight")
        b.name:SetPoint("LEFT", b.icon, "RIGHT", 5, 0)
        b.name:SetWidth(128)
        b:SetScript("OnEnter", function(self)
            if not self.itemID then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            if GameTooltip.SetItemByID then GameTooltip:SetItemByID(self.itemID) else GameTooltip:SetText(D.ItemName(self.itemID)) end
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", function() GameTooltip:Hide() end)
        b:Hide()
        f.reagents[i] = b
    end
    label("Note", y - 168)
    local note = UI:Input(f, 320, "Optional, e.g. have mats, online after 8")
    note:SetPoint("TOPLEFT", 106, y - 164)
    note:SetMaxLetters(80)
    local err = UI:Text(f, "", "smallHighlight")
    err:SetTextColor(T:C("bad"))
    err:SetPoint("BOTTOMLEFT", 26, 46)

    function f.update()
        local n = U.Clamp(tonumber(qty:GetValue()) or 1, 1, 200)
        local list = cur and ns.Professions:Mats(cur.recipe) or {}
        for i, b in ipairs(f.reagents) do
            local m = list[i]
            b.itemID = m and m[1]
            if m then
                local need, have = m[2] * n, P:ItemCount(m[1], true)
                b.icon:SetTexture(D.ItemIcon(m[1]))
                b.count:SetText((have >= need and "|cffffffff" or "|cffff2020") .. have .. "/" .. need .. "|r")
                b.name:SetText(D.ItemName(m[1]))
            end
            b:SetShown(m ~= nil)
        end
        mats:SetText(not cur and "Pick an item first." or (#list == 0 and "Not known yet - the crafter will tell you.") or "")
        -- Keep the crafter only if they can make the picked item.
        local keep = crafter:GetValue() == ""
        for _, e in ipairs(cur and cur.crafters or {}) do if e.name == crafter:GetValue() then keep = true end end
        if not keep then crafter:SetValue("") end
        crafter:Update()
        err:SetText("")
    end
    f.update()

    local submit = UI:Button(f, "Send Request", 120, 22, function()
        if not cur then err:SetText("Pick the item from the list.") return end
        local who = crafter:GetValue()
        local ok, e = M:Create({ item = cur.recipe.n, prof = cur.prof, qty = U.Clamp(tonumber(qty:GetValue()) or 1, 1, 200),
            crafter = who ~= "" and who or nil, note = note:GetValue() ~= "" and note:GetValue() or nil })
        if not ok then err:SetText(e or "Could not send the request.") return end
        f:Close()
        ns.Print("Request sent: " .. cur.recipe.n .. (who ~= "" and (" to " .. ns.Short(who)) or " to anyone who can make it") .. ".")
    end)
    submit:SetPoint("BOTTOMRIGHT", f, "BOTTOM", -4, 18)
    local cancel = UI:Button(f, CANCEL or "Cancel", 120, 22, function() f:Close() end)
    cancel:SetPoint("BOTTOMLEFT", f, "BOTTOM", 4, 18)
    f.item, f.search, f.results, f.qty, f.crafter, f.note, f.mats, f.submit, f.err = item, search, results, qty, crafter, note, mats, submit, err
    if search then search.onChange(search, "") search:SetFocus() end
    return f
end

---------------------------------------------------------------------------
-- Crafting > Requests
---------------------------------------------------------------------------
local STATUS = { open = { "Open", "gold" }, accepted = { "Accepted", "info" } }

function M:RowActions(r)
    local me = ns.Me()
    local acts = {}
    if r.ow == me then
        acts[#acts + 1] = { "Cancel", function()
            UI:Confirm("Cancel your request for " .. tostring(r.item) .. "?" .. (r.claimer and ("\n" .. ns.Short(r.claimer) .. " has already accepted it.") or ""),
                function()
                    -- It may have been finished while the question was open.
                    local cur = Sync:Get("craft", r.id)
                    local ok = cur and M.ACTIVE[cur.status] and M:Cancel(r.id)
                    if not ok then UI:Toast({ title = "Crafting", text = "This request is already closed.", color = "bad" }) end
                end)
        end }
    elseif r.status == "open" and (r.crafter == me or (not r.crafter and self:ICanCraft(r.item))) then
        acts[#acts + 1] = { "Accept", function()
            local ok, e = M:Accept(r.id)
            if not ok then UI:Toast({ title = "Crafting", text = e or "Could not accept this request.", color = "bad" }) end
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
        { key = "t", title = "Asked", width = 72, render = function(r) return U.FormatAgo(r.t), "muted" end },
        { key = "status", title = "Status", width = 80, render = function(r) local s = STATUS[r.status] return s and s[1] or r.status, s and s[2] end },
        { key = "act", title = "", width = 128, actions = function(r) return M:RowActions(r) end },
    }, {
        defaultSort = "t", defaultDesc = true,
        emptyText = "No open requests. Press New Request to ask for something.",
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
    page.ask = UI:Button(page, "New Request", 120, 22, function() M:RequestDialog() end)
    page.ask:SetPoint("BOTTOMRIGHT", 0, 2)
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
        or "|cff808080Hover a request for its materials and note.|r")
end
