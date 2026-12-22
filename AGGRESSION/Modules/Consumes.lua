-- AGGRESSION :: Modules/Consumes.lua
-- Raid consumables checklist by class AND raid role. Pick a class, pick a role, tick off
-- what you have packed. Lists come from ConsumesData.lua (built-in) and can be edited by
-- officers in game; officer edits sync to the whole guild. Tick marks are saved per
-- character and per role.
local _, ns = ...
local T, U, UI = ns.Theme, ns.U, ns.UI
local Sync, D, P = ns.Sync, ns.Data, ns.Player

local M = ns:NewModule("consumes", {
    title = "Consumables", icon = "Interface\\Icons\\INV_Potion_97", order = 60, core = true,
})
ns.Consumes = M

-- Specs per class (internally still called "roles"), from ConsumesData.lua.
M.ROLES, M.ROLE_NAMES = {}, {}
for class, specs in pairs(ns.ConsumesSpecs or {}) do
    M.ROLES[class] = {}
    for _, sp in ipairs(specs) do
        table.insert(M.ROLES[class], sp.key)
        M.ROLE_NAMES[sp.key] = sp.name
    end
end
M.CLASS_ORDER = { "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "SHAMAN", "MAGE", "WARLOCK", "DRUID" }
-- Same sections as the guild's consumables page.
M.CATEGORIES = {
    { key = "flask", name = "Flask" },
    { key = "elixir", name = "Elixirs and Scrolls" },
    { key = "food", name = "Food" },
    { key = "weapon", name = "Weapon" },
    { key = "juju", name = "Jujus and Blasted Lands" },
    { key = "potion", name = "Potions and Runes" },
    { key = "explosive", name = "Explosives" },
    { key = "resist", name = "Resistance and Absorbs" },
    { key = "slaying", name = "Damage Against One Creature Type" },
    { key = "world", name = "World Buffs" },
    { key = "other", name = "Other" },
}
M.CAT_NAME = {}
for _, c in ipairs(M.CATEGORIES) do M.CAT_NAME[c.key] = c.name end

-- One record per list: { id = "CLASS:ROLE", items = { {k, n, i, c, q, m, note} }, by = officer }
local V = Sync.V
local ITEM = V.shape({ k = V.str(120), n = V.str(120), c = V.str(40), i = V.num, ic = V.str(120), q = V.num, m = V.bool, note = V.str(200) })
-- Officer lists: only taken from officers when passed on (strictRelay).
Sync:DefineStore("consumes", { scope = "guild", strictRelay = true,
    fields = { items = V.list(ITEM, 200), by = V.name },
    authority = Sync.Auth.Officer })

local function ClassName(c) return ns.Members and ns.Members.ClassName(c) or c end
function M.ListKey(class, role) return class .. ":" .. role end
function M.ListTitle(key)
    local c, r = key:match("^(%u+):(%u+)$")
    return ClassName(c) .. " - " .. (M.ROLE_NAMES[r] or r or "?")
end
function M.ItemKey(it) return it.k or U.Lower(it.n or "") end

-- Quantity 0 means "only when needed" (resistance potions, fight-specific items).
function M.QtyText(it)
    local q = it.q or 1
    if q <= 0 then return "-", "faint" end
    return q
end

---------------------------------------------------------------------------
-- How many you have: bags (live) + bank. The bank can only be read while it is open,
-- so its contents are saved for this character each time it is opened or changed there.
---------------------------------------------------------------------------
local function Count(id, includeBank)
    local f = (C_Item and C_Item.GetItemCount) or GetItemCount
    if f then
        local ok, n = pcall(f, id, includeBank and true or false)
        if ok and type(n) == "number" and not ns.IsSecret(n) then return n end
    end
    return 0
end
local function BagCount(id) return Count(id, false) end

-- Some clients know the bank's contents without it being open. When the game reports
-- bank items, that count is used; otherwise the count from the last bank visit.
local function LiveBank(id)
    local n = Count(id, true) - Count(id, false)
    if n > 0 and not M.bankOpen then M.liveBank = true end
    return n
end

function M:BankData() return ns.char.bank end

function M:SnapshotBank()
    if not self.bankOpen then return end
    local counts = {}
    P:ForEachItem(function(id, n, _, bag)
        if P.IsBankBag(bag) then counts[id] = (counts[id] or 0) + (n or 1) end
    end, true)
    ns.char.bank = { counts = counts, t = U.Now() }
    self:Refresh()
end

-- bags, bank (nil if the bank has not been seen yet on this character)
function M.Have(it)
    local id = M.ItemID(it)
    if not id then return nil, nil end
    local live = LiveBank(id)
    if live > 0 then return BagCount(id), live end
    -- Otherwise: what was in the bank the last time it was opened on this character.
    local bank = ns.char.bank
    return BagCount(id), bank and (bank.counts[id] or 0) or nil
end

function M:BankKnown() return M.liveBank or ns.char.bank ~= nil end

function M.HaveTotal(it)
    local bags, bank = M.Have(it)
    if not bags then return nil end
    return bags + (bank or 0)
end

-- Ready by count: at least one in your bags or bank. How many to bring is up to you.
function M.HasEnough(it)
    local n = M.HaveTotal(it)
    return n ~= nil and n > 0
end

-- How many you have: red at 0, green from 1.
function M.HaveText(it)
    local n = M.HaveTotal(it)
    if not n then return "?", "faint" end
    return tostring(n), n > 0 and "good" or "bad"
end

-- "[icon] Name" plus a grey "(optional)" tag; mandatory items are white, optional grey.
-- Item ID for a list entry: the list's own ID, or one learned by name (game item data,
-- the guild's recipe scans, or items seen in bags). Learned IDs are remembered.
local function NameCache()
    ns.db.global.itemIds = ns.db.global.itemIds or {}
    return ns.db.global.itemIds
end

function M.LearnItem(id, name)
    if id and name and not ns.IsSecret(name) then NameCache()[U.Lower(name)] = id end
end

function M.ItemID(it)
    if it.i then return it.i end
    local key = U.Lower(it.n or "")
    local cache = NameCache()
    if cache[key] then return cache[key] end
    local id
    if ns.Professions then
        local hit = ns.Professions:Index().byName[key]
        if hit and hit.recipe.i and hit.recipe.i > 0 then id = hit.recipe.i end
    end
    if not id and C_Item and C_Item.GetItemInfoInstant then
        local ok, found = pcall(C_Item.GetItemInfoInstant, it.n)
        if ok and type(found) == "number" then id = found end
    end
    if id then cache[key] = id end
    return id
end

local function Icon(it)
    -- Icon name stored with the list entry: always available, no item data needed.
    if it.ic then return "Interface\\Icons\\" .. it.ic end
    local id = M.ItemID(it)
    local icon = id and D.ItemIcon(id)
    if (not icon or icon == 134400) and C_Item and C_Item.GetItemInfoInstant then
        local ok, _, _, _, _, tex = pcall(C_Item.GetItemInfoInstant, id or it.n)
        if ok and tex then icon = tex end
    end
    if icon and icon ~= 134400 then return icon end
end

function M.ItemText(it)
    local icon = Icon(it)
    local s = icon and ("|T" .. icon .. ":16:16:0:0|t " .. it.n) or it.n
    if not it.m then s = s .. "  |cff808080(optional)|r" end
    if it.note then s = s .. "  |cff808080- " .. it.note .. "|r" end
    return s
end

-- The list for a class:role. Officer edits win over the built-in data.
function M:List(key)
    local rec = Sync:Get("consumes", key)
    if rec and type(rec.items) == "table" then return rec.items, "guild", rec end
    local def = ns.ConsumesDefaults and ns.ConsumesDefaults[key]
    if def and #def > 0 then return def, "builtin" end
    return {}, nil
end

---------------------------------------------------------------------------
-- Per-character progress: ns.char.consumes[key][itemKey] = true
---------------------------------------------------------------------------
function M:Progress(key)
    ns.char.consumes = ns.char.consumes or {}
    ns.char.consumes[key] = ns.char.consumes[key] or {}
    return ns.char.consumes[key]
end

function M:SetPrepared(key, itemKey, value)
    self:Progress(key)[itemKey] = value and true or nil
    self:Refresh()
end

function M:ClearProgress(key)
    ns.char.consumes = ns.char.consumes or {}
    ns.char.consumes[key] = {}
    self:Refresh()
end

-- done, total, mandatoryDone, mandatoryTotal
function M:Count(key)
    local items = self:List(key)
    local prog = self:Progress(key)
    local d, t, md, mt = 0, 0, 0, 0
    for _, it in ipairs(items) do
        t = t + 1
        local ok = (prog[M.ItemKey(it)] or M.HasEnough(it)) and true or false
        if ok then d = d + 1 end
        if it.m then mt = mt + 1 if ok then md = md + 1 end end
    end
    return d, t, md, mt
end

-- Rows for the checklist table, ordered by category.
function M:Rows(key) return self:RowsFor((self:List(key)), key) end

function M:RowsFor(items, key)
    local rows = {}
    for _, cat in ipairs(self.CATEGORIES) do
        local group, order = {}, {}
        for idx, it in ipairs(items) do
            if (it.c or "other") == cat.key or (cat.key == "other" and not M.CAT_NAME[it.c or ""]) then
                group[#group + 1] = it
                order[it] = idx
            end
        end
        if #group > 0 then
            -- Mandatory first, otherwise keep the list's own order.
            table.sort(group, function(a, b)
                if (a.m and 1 or 0) ~= (b.m and 1 or 0) then return a.m and true or false end
                return order[a] < order[b]
            end)
            for _, it in ipairs(group) do rows[#rows + 1] = { id = M.ItemKey(it), item = it, key = key } end
        end
    end
    return rows
end

ns.On(M, "STORE_CHANGED", function(_, store, rec, old, sender)
    if store ~= "consumes" and store ~= "*" then return end
    M:Refresh()
    if store == "consumes" and sender and rec and not rec.del and M.selectedKey == rec.id then
        ns.Notify("announce", "Consumables updated", M.ListTitle(rec.id) .. " list was updated by " .. ns.Short(rec.by or sender))
    end
end)

function M:OnEnable()
    -- Learn item IDs by name from bags, so items without a built-in ID still get icons.
    local function scanBags()
        P:ForEachItem(function(id)
            local name = C_Item and C_Item.GetItemInfo and C_Item.GetItemInfo(id)
            if name then M.LearnItem(id, name) end
        end, false)
        M:Refresh()
    end
    self:RegisterEvent("BAG_UPDATE_DELAYED", function()
        if M.bankOpen then ns.Debounce("consumes-bank", 0.5, function() M:SnapshotBank() end) end
        ns.Debounce("consumes-bags", 2, scanBags)
    end)
    self:RegisterEvent("BANKFRAME_OPENED", function()
        M.bankOpen = true
        ns.After(0.5, function() M:SnapshotBank() end)
    end)
    self:RegisterEvent("PLAYERBANKSLOTS_CHANGED", function()
        ns.Debounce("consumes-bank", 0.5, function() M:SnapshotBank() end)
    end)
    self:RegisterEvent("BANKFRAME_CLOSED", function() M.bankOpen = false end)
    ns.After(10, scanBags)
end

---------------------------------------------------------------------------
-- Officer editor
---------------------------------------------------------------------------
function M:EditDialog(key)
    if not ns.Perm:IsOfficer() then return end
    local items = U.Copy((self:List(key)))
    local f = UI.Modal("Edit List: " .. M.ListTitle(key), 600, 470)
    self.editor = f
    local tbl = UI:Table(f, {
        { key = "n", title = "Consumable", flex = 1.4, render = function(r) return r.item.n end },
        { key = "c", title = "Category", width = 140, render = function(r) return M.CAT_NAME[r.item.c] or "Other", "muted" end },
        { key = "q", title = "Qty", width = 40, align = "CENTER", render = function(r) return M.QtyText(r.item) end },
        { key = "m", title = "Type", width = 76, render = function(r) return r.item.m and "Mandatory" or "Optional", r.item.m and "gold" or "faint" end },
        { key = "act", title = "", width = 130, actions = function(r)
            return {
                { "Edit", function() f.load(r.item) end },
                { "Remove", function()
                    U.Remove(items, r.item)
                    if f.editing == r.item then f.load(nil) end
                    f.update()
                end },
            }
        end },
    }, { noSort = true, emptyText = "This list is empty. Add consumables below." })
    tbl:SetPoint("TOPLEFT", 22, -34)
    tbl:SetPoint("TOPRIGHT", -22, -34)
    tbl:SetHeight(210)
    function f.update()
        local rows = {}
        for _, r in ipairs(M:RowsFor(items, key)) do rows[#rows + 1] = r end
        tbl:SetData(rows)
    end

    local y = -258
    local hdr = UI:Text(f, "Add a consumable", "normal")
    f.hdr = hdr
    hdr:SetPoint("TOPLEFT", 26, y)
    y = y - 22
    local nl = UI:Text(f, "Name or item link:", "small")
    nl:SetPoint("TOPLEFT", 28, y - 4)
    local name = UI:Input(f, 300, "Type a name or shift-click an item")
    name:SetMaxLetters(0)
    name:SetPoint("TOPLEFT", 150, y)
    y = y - 28
    local cl = UI:Text(f, "Category:", "small")
    cl:SetPoint("TOPLEFT", 28, y - 4)
    local catOpts = {}
    for _, c in ipairs(M.CATEGORIES) do catOpts[#catOpts + 1] = { value = c.key, text = c.name } end
    local cat = UI:Dropdown(f, 170, catOpts, "flask")
    cat:SetPoint("TOPLEFT", 162, y + 2)
    local ql = UI:Text(f, "Qty:", "small")
    ql:SetPoint("TOPLEFT", 380, y - 4)
    local qty = UI:Input(f, 40, "1")
    qty:SetNumeric(true)
    qty:SetValue("1")
    qty:SetPoint("TOPLEFT", 416, y)
    y = y - 28
    local mand = UI:Check(f, "Mandatory (untick for optional; quantity 0 = only when needed)", true)
    mand:SetPoint("TOPLEFT", 24, y)
    y = y - 28
    local notel = UI:Text(f, "Note (optional):", "small")
    notel:SetPoint("TOPLEFT", 28, y - 4)
    local note = UI:Input(f, 300, "")
    note:SetPoint("TOPLEFT", 150, y)
    local err = UI:Text(f, "", "smallHighlight")
    err:SetTextColor(T:C("bad"))
    err:SetPoint("BOTTOMLEFT", 26, 46)
    local add
    -- Load an item into the form for editing (nil = back to "add" mode).
    function f.load(it)
        f.editing = it
        hdr:SetText(it and ("Edit: " .. it.n) or "Add a consumable")
        add:SetText(it and "Update" or "Add")
        name:SetValue(it and it.n or "")
        cat:SetValue(it and it.c or "flask")
        qty:SetValue(tostring(it and it.q or 1))
        mand:SetValue(it == nil or it.m)
        note:SetValue(it and it.note or "")
        err:SetText("")
    end
    add = UI:Button(f, "Add", 80, 22, function()
        local raw = name:GetText() or ""
        local id = P.ItemID(raw)
        local n = U.Trim(raw:match("%[(.-)%]") or raw)
        if n == "" then err:SetText("Type the consumable's name.") return end
        if id and not raw:find("%[") then n = D.ItemName(id) end
        local k = U.Lower(n)
        local editing = f.editing
        for _, it in ipairs(items) do
            if it ~= editing and M.ItemKey(it) == k then err:SetText(n .. " is already on the list.") return end
        end
        local it = editing or {}
        -- Keep the original key when editing so members' ticks stay attached.
        it.k = editing and M.ItemKey(editing) or k
        it.n, it.c = n, cat:GetValue()
        local same = editing and U.Lower(editing.n) == k
        it.i = id or (same and editing.i) or nil
        if not same then it.ic = nil end
        it.q = U.Clamp(tonumber(qty:GetValue()) or 1, 0, 999)
        it.m = mand:GetValue()
        it.note = U.Trim(note:GetText()) ~= "" and U.Trim(note:GetText()) or nil
        if not editing then items[#items + 1] = it end
        f.load(nil)
        f.update()
    end)
    add:SetPoint("LEFT", note, "RIGHT", 10, 0)
    f.name, f.cat, f.qty, f.mand, f.note, f.add, f.items = name, cat, qty, mand, note, add, items

    local save = UI:Button(f, SAVE or "Save", 110, 22, function()
        local ok, e = Sync:Put("consumes", { id = key, items = items, by = ns.Me() })
        if not ok then err:SetText(e or "Could not save.") return end
        f:Close()
        M:Refresh()
    end)
    save:SetPoint("BOTTOMRIGHT", f, "BOTTOM", -4, 18)
    f.save = save
    local cancel = UI:Button(f, CANCEL or "Cancel", 110, 22, function() f:Close() end)
    cancel:SetPoint("BOTTOMLEFT", f, "BOTTOM", 4, 18)
    if Sync:Get("consumes", key) and ns.ConsumesDefaults[key] then
        local revert = UI:Button(f, "Use Built-in List", 130, 22, function()
            UI:Confirm("Go back to the built-in list for " .. M.ListTitle(key) .. "? This removes the edited list for the whole guild.", function()
                local ok, e = Sync:Delete("consumes", key)
                if not ok then err:SetText(e or "Could not change the list.") return end
                f:Close()
                M:Refresh()
            end)
        end)
        f.revert = revert
        revert:SetPoint("BOTTOMLEFT", 22, 18)
    end
    f.update()
    return f
end

---------------------------------------------------------------------------
-- Page
---------------------------------------------------------------------------
function M:Selected(page)
    return page.class:GetValue(), page.role:GetValue()
end

local function RoleOptions(class)
    local o = {}
    for _, r in ipairs(M.ROLES[class] or {}) do
        local key = M.ListKey(class, r)
        local d, t = M:Count(key)
        o[#o + 1] = { value = r, text = M.ROLE_NAMES[r] .. (t > 0 and string.format(" (%d/%d)", d, t) or "") }
    end
    return o
end

function M:BuildPage(page)
    local bar = UI:Toolbar(page, 26)
    bar:SetPoint("TOPLEFT", 4, 0)
    bar:SetPoint("TOPRIGHT", 0, 0)
    local myClass = ns.Player.class
    local saved = ns.char.consumeSel or {}
    local startClass = M.ROLES[saved.class or ""] and saved.class or (M.ROLES[myClass or ""] and myClass) or "WARRIOR"
    bar:Add(UI:Label(bar, "1. Class:"))
    local classOpts = {}
    for _, c in ipairs(M.CLASS_ORDER) do classOpts[#classOpts + 1] = { value = c, text = ClassName(c) } end
    page.class = bar:Add(UI:Dropdown(bar, 110, classOpts, startClass, function(_, v)
        local roles = M.ROLES[v]
        page.role:SetValue(roles[1])
        M:RefreshPage(page)
    end), 26)
    page.roleLabel = bar:Add(UI:Label(bar, "2. Spec:"), 40)
    page.role = bar:Add(UI:Dropdown(bar, 110, function() return RoleOptions(page.class:GetValue()) end, nil, function() M:RefreshPage(page) end), 26)
    local roles = M.ROLES[startClass]
    page.role:SetValue(U.Contains(roles, saved.role) and saved.role or roles[1])
    page.progress = bar:AddRight(UI:Text(bar, "", "smallHighlight", nil, "RIGHT"))

    page.step = UI:Text(page, "3. Items you have in your bags or bank tick themselves. Tick the rest yourself.", "smallHighlight")
    page.step:SetPoint("TOPLEFT", 4, -32)

    page.list = UI:Table(page, {
        { key = "n", title = "Consumable", flex = 1.6, render = function(r) return M.ItemText(r.item), r.item.m and "text" or "muted" end },
        { key = "c", title = "Category", width = 170, render = function(r) return M.CAT_NAME[r.item.c] or "Other", "muted" end },
        { key = "q", title = "Have", width = 60, align = "CENTER", render = function(r) return M.HaveText(r.item) end },
        { key = "ready", title = "Ready", width = 56, check = function(r) return (M:Progress(r.key)[M.ItemKey(r.item)] or M.HasEnough(r.item)) and true or false end,
            onCheck = function(r, v) M:SetPrepared(r.key, M.ItemKey(r.item), v) end },
    }, {
        noSort = true, rowHeight = 20,
        tooltipItem = function(r) return r.item and M.ItemID(r.item) end,
        tooltip = function(r)
            if not r.item then return nil end
            local bags, bank = M.Have(r.item)
            local lines = { { "Category", M.CAT_NAME[r.item.c] or "Other" },
                { "In bags", bags and tostring(bags) or "?" },
                { "In bank", bank and tostring(bank) or "not checked yet" },
                r.item.m and "Mandatory for this spec." or "Optional." }
            if bags and not bank then lines[#lines + 1] = "Open your bank once so AGGRESSION can count it." end
            if r.item.note then lines[#lines + 1] = r.item.note end
            return r.item.n, lines
        end,
        emptyText = "",
    })
    page.list:SetPoint("TOPLEFT", 0, -50)
    page.list:SetPoint("BOTTOMRIGHT", 0, 30)

    page.source = UI:Text(page, "", "disable")
    page.source:SetPoint("BOTTOMLEFT", 2, 8)
    page.edit = UI:Button(page, "Edit List", 100, 22, function()
        local c, r = M:Selected(page)
        M:EditDialog(M.ListKey(c, r))
    end)
    page.edit:SetPoint("BOTTOMRIGHT", 0, 2)
    page.clear = UI:Button(page, "Clear My Ticks", 120, 22, function()
        local c, r = M:Selected(page)
        UI:Confirm("Untick everything on your " .. M.ListTitle(M.ListKey(c, r)) .. " checklist?", function() M:ClearProgress(M.ListKey(c, r)) end)
    end)
    page.clear:SetPoint("RIGHT", page.edit, "LEFT", -4, 0)
end

function M:RefreshPage(page)
    local class, role = self:Selected(page)
    if not M.ROLES[class] then return end
    if not U.Contains(M.ROLES[class], role) then role = M.ROLES[class][1] page.role:SetValue(role) end
    page.role:Update()
    local key = M.ListKey(class, role)
    self.selectedKey = key
    local prev = ns.char.consumeSel
    ns.char.consumeSel = { class = class, role = role }
    if ns.RaidCheck and (not prev or prev.class ~= class or prev.role ~= role) then
        ns.Debounce("rc-publish", 5, function() ns.RaidCheck:Publish() end)
    end
    local rows = self:Rows(key)
    page.list:SetData(rows)
    local officer = ns.Perm:IsOfficer()
    page.edit:SetShown(officer)
    page.role:SetEnabled(#M.ROLES[class] > 1)
    local d, t, md, mt = self:Count(key)
    page.clear:SetEnabled(d > 0)
    if t == 0 then
        page.progress:SetText("")
        page.list:SetEmptyText("No consumables have been set up for " .. M.ListTitle(key) .. " yet."
            .. (officer and "\nPress Edit List to add them." or "\nAn officer will add this list soon."))
    else
        page.progress:SetText(string.format("Ready: %d / %d   |cffffd100Mandatory: %d / %d|r", d, t, md, mt))
    end
    local _, src, rec = self:List(key)
    local b = self:BankData()
    local bankNote = M.liveBank and " Bank items are counted too."
        or (b and (" Bank counted " .. U.FormatAgo(b.t) .. ".") or " Open your bank once to count it too.")
    if src == "guild" then
        page.source:SetText("List set by " .. ns.Short(rec.by or "an officer") .. (rec.rv and (", " .. U.FormatAgo(rec.rv)) or "") .. "." .. bankNote)
    elseif src == "builtin" then
        page.source:SetText("Built-in list." .. bankNote)
    else
        page.source:SetText("")
    end
end
