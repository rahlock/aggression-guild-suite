-- AGGRESSION :: Modules/Marketplace.lua
-- Crafting Market: members pick an item, see which profession makes it and what
-- materials it needs, say whether they have the materials and post a request.
-- Crafters browse the requests, accept one and mark it complete.
local _, ns = ...
local T, U, UI = ns.Theme, ns.U, ns.UI
local Sync, D, P = ns.Sync, ns.Data, ns.Player

local M = ns:NewModule("market", {
    title = "Crafting Market", icon = "Interface\\Icons\\INV_Misc_Note_05", order = 40, core = true,
})

-- Older versions used crafting/ready too; they display as Accepted.
local OPEN = { open = true, claimed = true, crafting = true, ready = true }
local STATUS = {
    open = { "Open", "gold" }, claimed = { "Accepted", "info" }, crafting = { "Accepted", "info" }, ready = { "Accepted", "info" },
    completed = { "Completed", "good" }, cancelled = { "Cancelled", "faint" },
}

Sync:DefineStore("craftreq", { scope = "guild", maxAge = 60 * 86400, authority = function(sender, new, old)
    if ns.Perm:IsOfficer(sender) then return true end
    local owner = (old and old.ow) or new.ow
    if owner == sender then return true end
    if old and (old.claimer == sender or (not old.claimer and new.claimer == sender)) then return true end
    return false
end })

local function HasMats(r)
    if r.hasMats ~= nil then return r.hasMats end
    if r.mats == "requester" then return true end
    if r.mats then return false end
    return nil
end

function M:Open(filter)
    return Sync:All("craftreq", function(r) return OPEN[r.status] and (not filter or filter(r)) end)
end

function M:OpenCount() return #self:Open() end

function M:CanCraft(r, who)
    who = who or ns.Me()
    if r.crafter then return ns.FullName(r.crafter) == ns.FullName(who) end
    local knows = ns.Professions and ns.Professions:Knows(who, r.recipe or r.item, r.itemID)
    if knows then return true end
    -- No recipe data: anyone with the right profession may help.
    if r.prof then
        return Sync:Get("prof", ns.FullName(who) .. ":" .. r.prof) ~= nil
    end
    return false
end

function M:NeedsMyAttention()
    for _, r in ipairs(self:Open()) do
        if r.ow ~= ns.Me() and ((r.status == "open" and self:CanCraft(r)) or r.claimer == ns.Me()) then return true end
    end
    return false
end

---------------------------------------------------------------------------
-- Actions
---------------------------------------------------------------------------
function M:Create(fields)
    local rec = {
        ow = ns.Me(), class = ns.Player.class, item = fields.item, itemID = fields.itemID, prof = fields.prof,
        recipe = fields.recipe or fields.item, qty = fields.qty or 1, mats = fields.matList, hasMats = fields.hasMats and true or false,
        crafter = fields.crafter and ns.FullName(fields.crafter) or nil, note = fields.note, status = "open", t = U.Now(),
    }
    if type(rec.mats) ~= "table" then rec.mats = nil end
    local ok, err = Sync:Put("craftreq", rec)
    if ok then ns.LogActivity("craft", ns.Short(rec.ow) .. " requested " .. rec.qty .. "x " .. (rec.item or "?")) end
    return ok, err
end

function M:SetStatus(r, status, extra)
    local fields = extra or {}
    fields.status = status
    if status == "completed" or status == "cancelled" then fields.done = U.Now() end
    local ok, err = Sync:Update("craftreq", r.id, fields)
    if not ok and err then UI:Toast({ title = "Crafting Market", text = err }) end
    return ok
end

function M:Accept(r)
    local cur = Sync:Get("craftreq", r.id)
    if not cur or cur.claimer then return false end
    return self:SetStatus(r, "claimed", { claimer = ns.Me(), claimedAt = U.Now() })
end
function M:Release(r) return self:SetStatus(r, "open", { claimer = false }) end
function M:Complete(r) return self:SetStatus(r, "completed") end
function M:Cancel(r) return self:SetStatus(r, "cancelled") end

-- Materials list { {itemID, qty}, ... } for one craft, from the request or the guild recipe index.
function M:MaterialsOf(r)
    if type(r.mats) == "table" and #r.mats > 0 then return r.mats end
    if not ns.Professions then return nil end
    local res = ns.Professions:SearchRecipes(r.itemID and r.itemID > 0 and tostring(r.itemID) or (r.recipe or r.item))
    return res[1] and ns.Professions:Mats(res[1].recipe)
end

local function MatsText(mats, qty, withHave)
    if not mats or #mats == 0 then return nil end
    local parts = {}
    for _, m in ipairs(mats) do
        local need = m[2] * (qty or 1)
        local s = need .. "x " .. D.ItemName(m[1])
        if withHave then
            local have = P:ItemCount(m[1], true)
            s = s .. (have >= need and " |cff20ff20(have " .. have .. ")|r" or " |cffff2020(have " .. have .. ")|r")
        end
        parts[#parts + 1] = s
    end
    return table.concat(parts, ", ")
end

---------------------------------------------------------------------------
-- Notifications
---------------------------------------------------------------------------
local function NotifyCrafter(rec)
    if rec.ow ~= ns.Me() and M:CanCraft(rec) then
        ns.Notify("craft", "Craft request: " .. (rec.qty or 1) .. "x " .. (rec.item or "?"),
            "from " .. ns.Short(rec.ow) .. (HasMats(rec) and " - has the materials" or ""),
            { icon = rec.itemID and D.ItemIcon(rec.itemID), onClick = function() UI:Open("market") end })
    end
end

ns.On(M, "STORE_CHANGED", function(_, store, rec, old, sender)
    if store ~= "craftreq" and store ~= "*" then return end
    M:Refresh()
    if store ~= "craftreq" or not sender or not rec or rec.del then return end
    if not old and rec.status == "open" then NotifyCrafter(rec) end
    if rec.ow == ns.Me() and old and old.status ~= rec.status then
        if rec.status == "claimed" then ns.Notify("craft", "Craft accepted", ns.Short(rec.claimer) .. " will craft " .. (rec.item or "your request"))
        elseif rec.status == "completed" then ns.Notify("craft", "Craft completed", (rec.item or "Your request") .. " - contact " .. ns.Short(rec.claimer or rec.crafter or "the crafter"))
        elseif rec.status == "open" and old.claimer then ns.Notify("craft", "Craft request open again", (rec.item or "") .. " was released by the crafter") end
    end
end)

function M:OnEnable()
    self:RegisterEvent("GET_ITEM_INFO_RECEIVED", function()
        ns.Debounce("market-items", 0.5, function()
            M:Refresh()
            if M.dialog and M.dialog:IsShown() and M.dialog.update then M.dialog.update() end
        end)
    end)
end

---------------------------------------------------------------------------
-- New request dialog
-- opts: { recipe = decoded recipe, prof, crafter, item }
---------------------------------------------------------------------------
function M:RequestDialog(opts)
    opts = opts or {}
    if M.dialog and M.dialog:IsShown() then M.dialog:Close() end
    local f = UI.Modal("Request a Craft", 560, 470)
    M.dialog = f
    local sel = opts.recipe and { recipe = opts.recipe, prof = opts.prof } or nil

    -- 1. Item picker -----------------------------------------------------------
    local l1 = UI:Text(f, "1. Choose the item", "normal")
    l1:SetPoint("TOPLEFT", 24, -34)
    local search = UI:SearchBox(f, 240, nil, "Type an item name")
    search:SetPoint("TOPLEFT", 30, -54)
    local results = UI:Table(f, {
        { key = "name", title = "Item", flex = 1.5, render = function(r) return r.recipe.n end, sort = function(r) return r.recipe.n end },
        { key = "prof", title = "Profession", width = 110, render = function(r) return D.PROF_BY_KEY[r.prof] and D.PROF_BY_KEY[r.prof].name or "?", "muted" end },
        { key = "n", title = "Crafters", width = 64, align = "CENTER", render = function(r) return #r.crafters end, sort = function(r) return #r.crafters end },
    }, { selectable = true, defaultSort = "name", rowHeight = 16,
        emptyText = "Type at least two letters. Only recipes shared by guild members are listed.",
        onClick = function(r) sel = r f.update() end })
    results:SetPoint("TOPLEFT", 22, -78)
    results:SetPoint("TOPRIGHT", -22, -78)
    results:SetHeight(128)
    search.onChange = function(_, text)
        if #U.Trim(text) >= 2 then results:SetData(ns.Professions:SearchRecipes(text)) else results:SetData({}) end
    end
    if opts.item then search:SetValue(opts.item) search.onChange(search, opts.item) end
    if not opts.recipe and opts.crafter and ns.Professions then
        -- Started from a crafter: list what they can make.
        local list = {}
        for _, r in ipairs(ns.Professions:RecipesOf(ns.FullName(opts.crafter))) do
            list[#list + 1] = { recipe = r.recipe, prof = r.prof, crafters = { { name = r.owner } } }
        end
        results:SetData(list)
        results:SetEmptyText(ns.Short(opts.crafter) .. " has not shared any recipes yet. Type the item name below instead.")
    end

    -- 2. Details ----------------------------------------------------------------
    local l2 = UI:Text(f, "2. Check the details", "normal")
    l2:SetPoint("TOPLEFT", 24, -214)
    local info = UI:Wrap(f, "", "smallHighlight")
    info:SetPoint("TOPLEFT", 28, -234)
    info:SetWidth(500)
    info:SetHeight(58)

    local profLbl = UI:Text(f, "Profession:", "small")
    profLbl:SetPoint("TOPLEFT", 28, -298)
    local profOpts = {}
    for _, p in ipairs(D.PROFESSIONS) do if p.craft then profOpts[#profOpts + 1] = { value = p.key, text = p.name } end end
    local profDD = UI:Dropdown(f, 130, profOpts, opts.prof)
    profDD:SetPoint("LEFT", profLbl, "RIGHT", 22, 0)
    profDD.placeholderText = "Choose..."
    profDD:Update()
    local qtyLbl = UI:Text(f, "Quantity:", "small")
    qtyLbl:SetPoint("LEFT", profDD, "RIGHT", 36, 0)
    local qty = UI:Input(f, 40, "1", function() f.update() end)
    qty:SetPoint("LEFT", qtyLbl, "RIGHT", 10, 0)
    qty:SetValue("1")
    qty:SetNumeric(true)

    local crafterLbl = UI:Text(f, "Crafter:", "small")
    crafterLbl:SetPoint("TOPLEFT", 28, -330)
    local crafterDD = UI:Dropdown(f, 150, function()
        local o = { { value = "", text = "Anyone who can" } }
        local seen = {}
        if sel then
            for _, c in ipairs(sel.crafters or {}) do
                if not ns.IsMe(c.name) and not seen[c.name] then
                    seen[c.name] = true
                    o[#o + 1] = { value = c.name, text = ns.Short(c.name) .. (ns.Guild:IsOnline(c.name) and " (online)" or "") }
                end
            end
        end
        if opts.crafter and not seen[ns.FullName(opts.crafter)] then o[#o + 1] = { value = ns.FullName(opts.crafter), text = ns.Short(opts.crafter) } end
        return o
    end, opts.crafter and ns.FullName(opts.crafter) or "")
    crafterDD:SetPoint("LEFT", crafterLbl, "RIGHT", 34, 0)

    local hasMats = UI:Check(f, "I have the materials", false)
    hasMats:SetPoint("TOPLEFT", 24, -354)
    local noteLbl = UI:Text(f, "Note:", "small")
    noteLbl:SetPoint("TOPLEFT", 28, -388)
    local note = UI:Input(f, 420, "Optional, e.g. when you are online")
    note:SetPoint("LEFT", noteLbl, "RIGHT", 14, 0)

    local err = UI:Text(f, "", "smallHighlight")
    err:SetTextColor(T:C("bad"))
    err:SetPoint("BOTTOMLEFT", 26, 46)

    function f.update()
        local n = tonumber(qty:GetValue()) or 1
        if sel then
            local prof = D.PROF_BY_KEY[sel.prof]
            profDD:SetValue(sel.prof)
            profDD:SetEnabled(false)
            local mats = ns.Professions:Mats(sel.recipe)
            local lines = { "|cffffd100Item:|r " .. sel.recipe.n, "|cffffd100Required profession:|r " .. (prof and prof.name or "?") }
            lines[#lines + 1] = "|cffffd100Materials:|r " .. (MatsText(mats, n, true) or "|cff808080not known yet (the crafter will tell you)|r")
            info:SetText(table.concat(lines, "\n"))
            -- Tick automatically when every material is already in my bags/bank.
            if mats and not hasMats.userSet then
                local all = true
                for _, m in ipairs(mats) do if P:ItemCount(m[1], true) < m[2] * n then all = false end end
                hasMats:SetValue(all)
            end
        else
            profDD:SetEnabled(true)
            local typed = U.Trim(search:GetValue())
            if typed ~= "" then
                info:SetText("|cffffd100Item:|r " .. typed .. "\n|cff808080Nobody in the guild has shared this recipe yet. Pick the profession that makes it.|r")
            else
                info:SetText("|cff808080Pick an item from the list above to see the required profession and materials.|r")
            end
        end
        crafterDD:Update()
    end
    hasMats.onChange = function(self) self.userSet = true end
    search:HookScript("OnTextChanged", function(_, user)
        if user then
            sel = nil
            results.selected = nil
            f.update()
        end
    end)
    f.update()

    local submit = UI:Button(f, "Submit Request", 130, 22, function()
        local itemName = sel and sel.recipe.n or U.Trim(search:GetValue())
        if itemName == "" then err:SetText("Choose or type the item you need.") return end
        local prof = sel and sel.prof or profDD:GetValue()
        if not prof or prof == "" then err:SetText("Choose the profession that makes this item.") return end
        local n = U.Clamp(tonumber(qty:GetValue()) or 1, 1, 200)
        local crafter = crafterDD:GetValue()
        local ok, e = M:Create({
            item = itemName, itemID = sel and sel.recipe.i > 0 and sel.recipe.i or nil, prof = prof, recipe = itemName, qty = n,
            matList = sel and ns.Professions:Mats(sel.recipe) or nil, hasMats = hasMats:GetValue(),
            crafter = crafter ~= "" and crafter or nil, note = note:GetValue() ~= "" and note:GetValue() or nil,
        })
        if not ok then err:SetText(e or "Could not post the request.") return end
        f:Close()
        UI:Open("market")
    end)
    submit:SetPoint("BOTTOMRIGHT", f, "BOTTOM", -4, 18)
    local cancel = UI:Button(f, CANCEL or "Cancel", 130, 22, function() f:Close() end)
    cancel:SetPoint("BOTTOMLEFT", f, "BOTTOM", 4, 18)
    f.submit, f.search, f.results, f.hasMats, f.qty, f.crafterDD, f.profDD, f.note = submit, search, results, hasMats, qty, crafterDD, profDD, note
    search:SetFocus()
    return f
end

---------------------------------------------------------------------------
-- Board
---------------------------------------------------------------------------
function M:RowActions(r)
    local me = ns.Me()
    local a = {}
    if not OPEN[r.status] then return a end
    if r.claimer == me then
        a[#a + 1] = { "Complete", function() M:Complete(r) end }
        a[#a + 1] = { "Release", function() M:Release(r) end }
    elseif r.status == "open" and r.ow ~= me then
        a[#a + 1] = { "Accept", function() M:Accept(r) end, (M:CanCraft(r) or not r.crafter) }
    end
    if r.ow == me then
        if r.claimer and r.claimer ~= me then a[#a + 1] = { "Complete", function() M:Complete(r) end } end
        a[#a + 1] = { "Cancel", function() M:Cancel(r) end }
    end
    return a
end

local FILTERS = {
    { value = "open", text = "Open requests" },
    { value = "craft", text = "Requests I can craft" },
    { value = "mine", text = "My requests" },
    { value = "accepted", text = "Accepted by me" },
    { value = "done", text = "Completed" },
}

function M:BuildPage(page)
    local bar = UI:Toolbar(page, 26)
    bar:SetPoint("TOPLEFT", 0, 0)
    bar:SetPoint("TOPRIGHT", 0, 0)
    bar:Add(UI:Button(bar, "New Request", 110, 22, function() M:RequestDialog() end))
    bar:Add(UI:Label(bar, "Show:"), 16)
    page.filter = bar:Add(UI:Dropdown(bar, 150, FILTERS, "open", function() M:RefreshPage(page) end), 24)
    page.search = bar:Add(UI:SearchBox(bar, 170, function() M:RefreshPage(page) end, "Search item or name"), 30)
    page.count = bar:AddRight(UI:Text(bar, "", "smallHighlight", nil, "RIGHT"))

    page.list = UI:Table(page, {
        { key = "item", title = "Item", flex = 1.4, render = function(r) return (r.qty and r.qty > 1 and (r.qty .. "x ") or "") .. (r.item or "?") end },
        { key = "prof", title = "Required Profession", width = 130, render = function(r)
            local p = r.prof and D.PROF_BY_KEY[r.prof]
            return p and p.name or "Unknown", p and "text" or "faint"
        end },
        { key = "ow", title = "Requested By", width = 110, render = function(r) return ns.ColorName(r.ow, r.class) end },
        { key = "crafter", title = "Crafter", width = 110, render = function(r)
            if r.claimer then return ns.ColorName(r.claimer) end
            if r.crafter then return ns.Short(r.crafter) .. " (asked)", "muted" end
            return "Anyone", "faint"
        end, sort = function(r) return r.claimer or r.crafter or "~" end },
        { key = "status", title = "Status", width = 76, render = function(r) local s = STATUS[r.status] or { r.status, "text" } return s[1], s[2] end },
        { key = "act", title = "", width = 140, actions = function(r) return M:RowActions(r) end },
    }, {
        selectable = true, defaultSort = "t", defaultDesc = true,
        emptyText = "No crafting requests here. Press New Request to ask the guild for a craft.",
        onClick = function() M:ShowDetail(page) end,
        menu = function(r)
            local items = { { text = (r.qty or 1) .. "x " .. (r.item or "?"), isTitle = true } }
            for _, act in ipairs(M:RowActions(r)) do if act[3] ~= false then items[#items + 1] = { text = act[1], func = act[2] } end end
            for _, who in ipairs({ r.ow, r.claimer }) do
                if who and not ns.IsMe(who) and ns.Guild:IsOnline(who) then
                    items[#items + 1] = { text = "Whisper " .. ns.Short(who), func = function() ns.Whisper(who) end }
                end
            end
            return items
        end,
    })
    page.list:SetPoint("TOPLEFT", 0, -32)
    page.list:SetPoint("BOTTOMRIGHT", 0, 92)

    page.detail = UI:DetailPanel(page)
    page.detail:SetPoint("TOPLEFT", page.list, "BOTTOMLEFT", 0, -6)
    page.detail:SetPoint("BOTTOMRIGHT", 0, 0)
end

function M:ShowDetail(page)
    local r = page.list.selected
    if not r then
        page.detail:Set("Select a request", "Click a request to see the materials and notes. Crafters press |cffffd100Accept|r to take a request and |cffffd100Complete|r when it is done.")
        return
    end
    local mats = self:MaterialsOf(r)
    local hm = HasMats(r)
    local lines = {
        "|cffffd100Materials:|r " .. (MatsText(mats, r.qty) or "|cff808080not known|r") ..
            "    |cffffd100Requester has materials:|r " .. (hm == true and "|cff20ff20Yes|r" or hm == false and "|cffff2020No|r" or "|cff808080Not stated|r"),
        "|cffffd100Requested:|r " .. U.FormatAgo(r.t) .. " by " .. ns.ColorName(r.ow, r.class) ..
            (r.claimer and ("    |cffffd100Accepted by:|r " .. ns.ColorName(r.claimer)) or ""),
    }
    if r.note and r.note ~= "" then lines[#lines + 1] = "|cffffd100Note:|r " .. r.note end
    page.detail:Set((r.qty or 1) .. "x " .. (r.item or "?"), table.concat(lines, "\n"))
end

function M:RefreshPage(page)
    local mode = page.filter:GetValue()
    local q = page.search:GetValue()
    local me = ns.Me()
    local rows = Sync:All("craftreq", function(r)
        if q ~= "" and not (U.Match(r.item, q) or U.Match(r.ow, q) or U.Match(r.claimer or "", q)) then return false end
        if mode == "open" then return OPEN[r.status] end
        if mode == "craft" then return r.status == "open" and r.ow ~= me and M:CanCraft(r) end
        if mode == "mine" then return r.ow == me and r.status ~= "cancelled" end
        if mode == "accepted" then return r.claimer == me and OPEN[r.status] end
        if mode == "done" then return r.status == "completed" end
        return true
    end)
    page.list:SetData(rows)
    page.count:SetText(#rows .. (#rows == 1 and " request" or " requests"))
    self:ShowDetail(page)
end
