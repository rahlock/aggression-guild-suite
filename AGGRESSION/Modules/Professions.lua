-- AGGRESSION :: Modules/Professions.lua
-- Guild profession directory. Skills and recipes are detected automatically when a
-- member opens a profession window and are shared with the guild, including the
-- materials each recipe needs (shown when hovering a recipe). Crafting requests live in
-- the Crafting tab (Modules/CraftRequests.lua); requests are started from here.
local _, ns = ...
local T, U, UI = ns.Theme, ns.U, ns.UI
local Sync, D, P = ns.Sync, ns.Data, ns.Player

local M = ns:NewModule("professions", {
    title = "Professions", icon = "Interface\\Icons\\Trade_BlackSmithing", order = 30, core = true,
})
ns.Professions = M

local V = Sync.V
Sync:DefineStore("prof", { scope = "guild", bulk = true, maxSize = 64 * 1024,
    fields = {
        prof = V.key, recipes = V.list(V.str(400), 1500), skill = V.num, max = V.num, spec = V.str(64),
        class = V.str(20), level = V.num, manual = V.bool, scanned = V.num, auto = V.bool,
    },
    -- id is "<owner>:<profession>"
    check = function(r) return r.ow ~= nil and r.prof ~= nil and r.id == r.ow .. ":" .. tostring(r.prof) end,
    authority = function(sender, new, old)
    if Sync.Auth.Owner(sender, new, old) then return true end
    -- Officers may enter professions by hand for members who do not run AGGRESSION.
    return ns.Perm:IsOfficer(sender) and new.manual and (not old or old.manual) and true or false
end })

-- A member's professions: primary (max 2, highest skill first) and secondary.
local function SplitProfs(list)
    local primary, secondary = {}, {}
    for _, p in ipairs(list) do
        local def = ns.Data.PROF_BY_KEY[p.prof]
        if def and def.secondary then secondary[#secondary + 1] = p else primary[#primary + 1] = p end
    end
    table.sort(primary, function(a, b) return (a.skill or 0) > (b.skill or 0) end)
    return primary, secondary
end

---------------------------------------------------------------------------
-- Compact recipe encoding: "recipeID|itemID|name|matID:qty,matID:qty"
---------------------------------------------------------------------------
local function Encode(r)
    local s = (r.r or 0) .. "|" .. (r.i or 0) .. "|" .. (tostring(r.n or ""):gsub("|", "/"))
    if r.m and #r.m > 0 then
        local parts = {}
        for _, m in ipairs(r.m) do parts[#parts + 1] = m[1] .. ":" .. (m[2] or 1) end
        s = s .. "|" .. table.concat(parts, ",")
    end
    return s
end
local function Decode(s)
    local r, i, rest = tostring(s):match("^(%d+)|(%d+)|(.*)$")
    if not r then return { r = 0, i = 0, n = tostring(s) } end
    local n, mats = rest:match("^(.-)|([%d:,]*)$")
    local out = { r = tonumber(r), i = tonumber(i), n = n or rest }
    if mats and mats ~= "" then
        out.m = {}
        for id, q in mats:gmatch("(%d+):(%d+)") do out.m[#out.m + 1] = { tonumber(id), tonumber(q) } end
    end
    return out
end
M.Encode = Encode
M.Decode = Decode

-- Only current guild members are listed. Records saved under an old or wrong name
-- (e.g. "Rah" from before full "First Last" names were used) are ignored.
local function IsListed(name)
    if ns.IsMe(name) then return true end
    if not IsInGuild() or next(ns.Guild.members) == nil then return true end
    return ns.Guild.members[name] ~= nil
end
M.IsListed = IsListed

local function RecipeCache()
    ns.db.global.recipeCache = ns.db.global.recipeCache or {}
    return ns.db.global.recipeCache
end

---------------------------------------------------------------------------
-- Index: itemID / name -> crafters (rebuilt lazily when data changes)
---------------------------------------------------------------------------
function M:Index()
    if self.index and not self.indexDirty then return self.index end
    local byItem, byName, recipeCount = {}, {}, {}
    for _, p in ipairs(Sync:All("prof", function(r) return IsListed(r.ow) end)) do
        for _, s in ipairs(p.recipes or {}) do
            local r = Decode(s)
            local entry = { name = p.ow, prof = p.prof, skill = p.skill, spec = p.spec, recipe = r }
            if r.i and r.i > 0 then
                byItem[r.i] = byItem[r.i] or {}
                table.insert(byItem[r.i], entry)
            end
            local key = U.Lower(r.n)
            if key ~= "" then
                byName[key] = byName[key] or { recipe = r, prof = p.prof, crafters = {} }
                if r.m and not byName[key].recipe.m then byName[key].recipe = r end
                table.insert(byName[key].crafters, entry)
                recipeCount[key] = (recipeCount[key] or 0) + 1
            end
        end
    end
    -- Every recipe in the game (Modules/RecipeData.lua), so anything can be requested even if
    -- no crafter has shared it yet. Shared recipes keep their crafters; built-in ones add
    -- the materials and the skill needed.
    for prof, list in pairs(ns.RecipeData or {}) do
        for _, d in ipairs(list) do
            local key = U.Lower(d[1])
            local mats = {}
            for k = 1, #d[4], 2 do mats[#mats + 1] = { d[4][k], d[4][k + 1] } end
            local e = byName[key]
            if not e then
                byName[key] = { recipe = { n = d[1], i = d[2], r = 0, m = mats, s = d[3] }, prof = prof, crafters = {} }
            else
                if not e.recipe.m then e.recipe.m = mats end
                e.recipe.s = d[3]
            end
        end
    end
    self.index = { byItem = byItem, byName = byName, count = recipeCount }
    self.indexDirty = false
    return self.index
end

function M:CraftersOfItem(itemID)
    local list = {}
    for i, c in ipairs(self:Index().byItem[tonumber(itemID) or 0] or {}) do list[i] = c end
    -- Online first, then highest skill, then by name, so the order is always the same
    -- (ties used to come out in a different order each time the tooltip refreshed).
    table.sort(list, function(a, b)
        local ao, bo = ns.Guild:IsOnline(a.name) and 1 or 0, ns.Guild:IsOnline(b.name) and 1 or 0
        if ao ~= bo then return ao > bo end
        if (a.skill or 0) ~= (b.skill or 0) then return (a.skill or 0) > (b.skill or 0) end
        return tostring(a.name) < tostring(b.name)
    end)
    return list
end

-- Searches recipes by name/item name. Returns list of { recipe, prof, crafters }
function M:SearchRecipes(text)
    local out = {}
    local idx = self:Index()
    local id = P.ItemID(text)
    if id and idx.byItem[id] then
        local list = idx.byItem[id]
        out[#out + 1] = { recipe = list[1].recipe, prof = list[1].prof, crafters = list }
        return out
    end
    for key, v in pairs(idx.byName) do
        if U.Match(key, text) then out[#out + 1] = v end
    end
    table.sort(out, function(a, b) return a.recipe.n < b.recipe.n end)
    return out
end

---------------------------------------------------------------------------
-- Publishing my professions
---------------------------------------------------------------------------
function M:Publish(profKey, fields)
    local id = ns.Me() .. ":" .. profKey
    local cur = Sync:Get("prof", id)
    local rec = cur and U.Copy(cur) or { id = id, prof = profKey, recipes = {} }
    local changed = not cur
    -- Only real changes count (skill, recipes...). The scan time and the "auto" flag change
    -- on every scan, so they never trigger a save, a guild update or a chat message.
    local IGNORE = { scanned = true, auto = true }
    for k, v in pairs(fields) do
        if k == "recipes" then
            local a, b = table.concat(v, "\n"), table.concat(rec.recipes or {}, "\n")
            if U.Hash(a) ~= U.Hash(b) then changed = true end
        elseif not IGNORE[k] and rec[k] ~= v then
            changed = true
        end
        rec[k] = v
    end
    rec.class, rec.level = P.class, UnitLevel("player")
    if changed then
        -- Leveling history
        if fields.skill and (not cur or cur.skill ~= fields.skill) then
            local h = ns.char.profHistory
            h[profKey] = h[profKey] or {}
            table.insert(h[profKey], { t = U.Now(), skill = fields.skill })
            while #h[profKey] > 60 do table.remove(h[profKey], 1) end
        end
        Sync:Put("prof", rec)
    end
    return rec, changed
end

-- Whether the game says my character doesn't have this primary profession.
local function NotMine(profKey, found, complete)
    local def = D.PROF_BY_KEY[profKey]
    return complete and def and not def.secondary and not found[profKey] or false
end

-- Before 2.7.2, opening someone else's linked or guild profession window saved their
-- recipes as mine. Takes my scanned records back for primary professions I don't have
-- (also ones I have since unlearned). The delete is shared, so every member's copy goes.
-- Professions entered by hand (never scanned, no recipes) are left alone. A profession must
-- be missing in two checks at least CONFIRM seconds apart, so a list that wasn't fully
-- loaded can't delete a real one.
local CONFIRM = 30
function M:RemoveWrongRecords(found, complete)
    local before = self.missing or {}
    self.missing = {}
    if not complete then return end
    local me, now = ns.Me(), U.Now()
    for _, r in ipairs(Sync:All("prof", function(r) return r.ow == me end)) do
        if NotMine(r.prof, found, complete) and (r.auto or #(r.recipes or {}) > 0) then
            local since = before[r.id]
            if since and now - since >= CONFIRM then
                Sync:Delete("prof", r.id)
            else
                self.missing[r.id] = since or now
                if not since then ns.After(CONFIRM + 5, function() M:DetectSkills() end) end
            end
        end
    end
end

-- Skill levels from the profession API (also covers gathering professions).
function M:DetectSkills()
    local found, complete = P:DetectProfessions()
    self:RemoveWrongRecords(found, complete)
    for key, info in pairs(found) do
        local real = (info.skill or 0) > 0
        local fields = { skill = real and info.skill or nil, max = real and info.max or nil, auto = true }
        if info.spec then fields.spec = info.spec end
        self:Publish(key, fields)
    end
    return found
end

-- Scans the open trade skill window (modern C_TradeSkillUI first, classic API second).
-- Whether the open profession window shows someone else's (a linked or guild profession);
-- those recipes aren't mine and must never be shared as mine. The C_TradeSkillUI functions
-- are the ones Blizzard's Forever UI uses for this (docs/FOREVER-COMPAT.md); each is still
-- feature-checked.
local function ViewingOther()
    local TS = C_TradeSkillUI or {}
    -- A list with gaps would stop ipairs early, so missing functions are tested in the loop.
    local checks = { TS.IsTradeSkillLinked or false, TS.IsTradeSkillGuild or false,
        TS.IsTradeSkillGuildMember or false, TS.IsNPCCrafting or false, IsTradeSkillLinked or false }
    for _, f in ipairs(checks) do
        if type(f) == "function" then
            local ok, yes = pcall(f)
            if ok and yes and not ns.IsSecret(yes) then return true end
        end
    end
    return false
end

function M:ScanTradeSkill()
    if ViewingOther() then return nil end
    local profKey, skill, max, recipes = nil, nil, nil, {}
    local cache = RecipeCache()
    if C_TradeSkillUI and C_TradeSkillUI.GetAllRecipeIDs then
        local base = C_TradeSkillUI.GetBaseProfessionInfo and C_TradeSkillUI.GetBaseProfessionInfo()
        local child = C_TradeSkillUI.GetChildProfessionInfo and C_TradeSkillUI.GetChildProfessionInfo()
        local info = (child and child.professionName and child.professionName ~= "" and child) or base
        if info then
            local p = D.ProfessionFromName(ns.Clean(info.parentProfessionName) or ns.Clean(info.professionName))
                or D.ProfessionFromName(ns.Clean(base and base.professionName))
            profKey = p and p.key
            skill, max = ns.Clean(info.skillLevel), ns.Clean(info.maxSkillLevel)
        end
        if profKey then
            for _, id in ipairs(C_TradeSkillUI.GetAllRecipeIDs() or {}) do
                local ri = C_TradeSkillUI.GetRecipeInfo(id)
                if ri and ri.learned and not ns.IsSecret(ri.name) then
                    local itemID
                    local mats = {}
                    local sch = C_TradeSkillUI.GetRecipeSchematic and C_TradeSkillUI.GetRecipeSchematic(id, false)
                    if sch then
                        itemID = sch.outputItemID
                        for _, slot in ipairs(sch.reagentSlotSchematics or {}) do
                            local rg = slot.reagents and slot.reagents[1]
                            if rg and rg.itemID then mats[#mats + 1] = { rg.itemID, slot.quantityRequired or 1 } end
                        end
                    end
                    if not itemID and C_TradeSkillUI.GetRecipeOutputItemData then
                        local od = C_TradeSkillUI.GetRecipeOutputItemData(id)
                        itemID = od and od.itemID
                    end
                    local r = { r = id, i = itemID or 0, n = ri.name, m = mats }
                    recipes[#recipes + 1] = Encode(r)
                    cache[id] = { i = itemID, n = ri.name, prof = profKey, mats = mats }
                end
            end
        end
    end
    if not profKey and GetTradeSkillLine and GetNumTradeSkills then
        local name, rank, maxRank = GetTradeSkillLine()
        local p = D.ProfessionFromName(ns.Clean(name))
        if p then
            profKey, skill, max = p.key, ns.Clean(rank), ns.Clean(maxRank)
            for i = 1, (GetNumTradeSkills() or 0) do
                local rname, rtype = GetTradeSkillInfo(i)
                if rname and rtype ~= "header" and rtype ~= "subheader" then
                    local link = GetTradeSkillItemLink(i)
                    local itemID = P.ItemID(link) or 0
                    local mats = {}
                    for j = 1, (GetTradeSkillNumReagents(i) or 0) do
                        local _, _, count = GetTradeSkillReagentInfo(i, j)
                        local rid = P.ItemID(GetTradeSkillReagentItemLink(i, j))
                        if rid then mats[#mats + 1] = { rid, count or 1 } end
                    end
                    local key = 0
                    recipes[#recipes + 1] = Encode({ r = key, i = itemID, n = rname, m = mats })
                    cache["n:" .. U.Lower(rname)] = { i = itemID, n = rname, prof = p.key, mats = mats }
                end
            end
        end
    end
    if not profKey or #recipes == 0 then return nil end
    -- Whatever the window says about itself, a profession my character doesn't have is never
    -- shared as mine.
    local found, complete = P:DetectProfessions()
    if NotMine(profKey, found, complete) then return nil end
    -- On Forever C_TradeSkillUI reports skillLevel 0 (FOREVER-COMPAT B3, needs a client
    -- check): a 0 (or missing) skill is never published; GetProfessionInfo's is used.
    if type(skill) ~= "number" or skill <= 0 or type(max) ~= "number" or max <= 0 then
        local known = found[profKey]
        if known and (known.skill or 0) > 0 then
            skill, max = known.skill, known.max
        else
            skill, max = nil, nil
        end
    end
    table.sort(recipes)
    -- Shared quietly: no chat message.
    local rec = self:Publish(profKey, { skill = skill, max = max, recipes = recipes, scanned = U.Now(), auto = true })
    return rec
end

-- Materials for a recipe from the local cache (own recipes) - returns list of {itemID, qty}
function M:Mats(recipe)
    if recipe.m and #recipe.m > 0 then return recipe.m end
    local cache = RecipeCache()
    local c = (recipe.r and recipe.r > 0 and cache[recipe.r]) or cache["n:" .. U.Lower(recipe.n or "")]
    if c and c.mats and #c.mats > 0 then return c.mats end
    -- Look for a cached copy received from another crafter.
    for _, v in pairs(cache) do
        if type(v) == "table" and v.n and U.Lower(v.n) == U.Lower(recipe.n or "") and v.mats and #v.mats > 0 then return v.mats end
    end
    return nil
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
function M:OnEnable()
    local function scan() ns.Debounce("tradescan", 2, function() M:ScanTradeSkill() end) end
    self:RegisterEvent("TRADE_SKILL_SHOW", scan)
    self:RegisterEvent("TRADE_SKILL_LIST_UPDATE", scan)
    self:RegisterEvent("TRADE_SKILL_DATA_SOURCE_CHANGED", scan)
    self:RegisterEvent("CRAFT_SHOW", scan)
    self:RegisterEvent("SKILL_LINES_CHANGED", function() ns.Debounce("skilldetect", 5, function() M:DetectSkills() end) end)
    self:RegisterEvent("CHAT_MSG_SKILL", function() ns.Debounce("skilldetect", 5, function() M:DetectSkills() end) end)
    ns.On(self, "SYNC_BOUND", function() ns.After(12, function() M:DetectSkills() end) end)
    if ns.Sync.guildBucket then ns.After(12, function() M:DetectSkills() end) end
end

ns.On(M, "STORE_CHANGED", function(_, store)
    if store == "prof" or store == "*" then
        M.indexDirty = true
        M:Refresh()
    end
end)

ns.ItemTooltip:Register(M, function(itemID)
    local list = M:CraftersOfItem(itemID)
    if #list == 0 then return nil end
    local names = {}
    for i = 1, math.min(5, #list) do
        local c = list[i]
        local on = ns.Guild:IsOnline(c.name) and "" or "|cff777777"
        names[#names + 1] = on .. ns.Short(c.name) .. "|r"
    end
    return { { "Crafted by", table.concat(names, ", ") .. (#list > 5 and (" +" .. (#list - 5)) or "") } }
end)




---------------------------------------------------------------------------
-- Directory rows: every guild member with their two main professions
---------------------------------------------------------------------------
function M:MemberRows()
    local byOwner = {}
    for _, p in ipairs(Sync:All("prof")) do
        byOwner[p.ow] = byOwner[p.ow] or {}
        table.insert(byOwner[p.ow], p)
    end
    local rows, seen = {}, {}
    local function add(name, m)
        if seen[name] then return end
        seen[name] = true
        local primary, secondary = SplitProfs(byOwner[name] or {})
        rows[#rows + 1] = {
            id = name, name = name, class = (m and m.class) or ns.Guild:ClassOf(name), level = m and m.level or 0,
            online = ns.Guild:IsOnline(name), lastOnline = m and m.lastOnline,
            p1 = primary[1], p2 = primary[2], secondary = secondary, records = byOwner[name] or {},
            known = #primary + #secondary > 0,
        }
    end
    for name, m in pairs(ns.Guild.members) do add(name, m) end
    for name in pairs(byOwner) do if IsListed(name) then add(name, nil) end end
    return rows
end

local function ProfName(p) return p and D.PROF_BY_KEY[p.prof] and D.PROF_BY_KEY[p.prof].name or "?" end

local function ProfCell(p, known)
    if not p then
        if known then return "None", "faint" end
        return "Unknown", "faint"
    end
    return ProfName(p) .. " (" .. (p.skill or "?") .. ")", "text"
end

-- Recipes of one member, optionally filtered by text; returns { recipe, prof, owner }
function M:RecipesOf(name, text)
    local out = {}
    for _, p in ipairs(Sync:All("prof", function(r) return r.ow == name end)) do
        for _, s in ipairs(p.recipes or {}) do
            local r = Decode(s)
            if not text or text == "" or U.Match(r.n, text) then out[#out + 1] = { id = p.prof .. r.n, recipe = r, prof = p.prof, owner = name, name = r.n } end
        end
    end
    return out
end

---------------------------------------------------------------------------
-- Manual professions (for members without AGGRESSION, or if detection fails)
---------------------------------------------------------------------------
function M:CanEdit(name) return ns.IsMe(name) or ns.Perm:IsOfficer() end

function M:RegisterDialog(player)
    local target = ns.FullName(player) or ns.Me()
    local opts = { { value = "", text = "None" } }
    for _, p in ipairs(D.PROFESSIONS) do
        if not p.secondary then opts[#opts + 1] = { value = p.key, text = p.name } end
    end
    local primary = SplitProfs(Sync:All("prof", function(r) return r.ow == target end))
    UI:Form({
        title = "Professions: " .. ns.Short(target), width = 340,
        values = {
            p1 = primary[1] and primary[1].prof or "", s1 = primary[1] and primary[1].skill or "",
            p2 = primary[2] and primary[2].prof or "", s2 = primary[2] and primary[2].skill or "",
        },
        fields = {
            { key = "p1", label = "Profession 1", type = "dropdown", options = opts },
            { key = "s1", label = "Skill level", type = "number" },
            { key = "p2", label = "Profession 2", type = "dropdown", options = opts },
            { key = "s2", label = "Skill level", type = "number" },
            { type = "label", label = "Opening a profession window in game updates this automatically.", height = 26 },
        },
        submit = SAVE or "Save",
        onSubmit = function(v)
            if v.p1 ~= "" and v.p1 == v.p2 then return "Pick two different professions." end
            local keep = {}
            for _, pair in ipairs({ { v.p1, v.s1 }, { v.p2, v.s2 } }) do
                local key, skill = pair[1], pair[2]
                if key ~= "" then
                    keep[key] = true
                    local id = target .. ":" .. key
                    local old = Sync:Get("prof", id)
                    local rec = old and U.Copy(old) or { id = id, prof = key, recipes = {} }
                    rec.ow, rec.skill = target, skill or rec.skill
                    rec.class = ns.Guild:ClassOf(target)
                    if not ns.IsMe(target) then rec.manual = true end
                    local ok, err = Sync:Put("prof", rec)
                    if not ok then return err end
                end
            end
            -- Remove primary professions that were replaced.
            for _, p in ipairs(primary) do
                if not keep[p.prof] then Sync:Delete("prof", p.id) end
            end
            M:Refresh()
        end,
    })
end

---------------------------------------------------------------------------
-- Recipes dialog
---------------------------------------------------------------------------
function M:RecipesDialog(name)
    local f = UI.Modal("Recipes: " .. ns.Short(name), 520, 440)
    local search = UI:SearchBox(f, 200, nil, "Search recipes")
    search:SetPoint("TOPLEFT", 30, -36)
    local tbl = UI:Table(f, {
        { key = "name", title = "Item", flex = 1.4 },
        { key = "prof", title = "Profession", width = 110, render = function(r) return D.PROF_BY_KEY[r.prof] and D.PROF_BY_KEY[r.prof].name or "?", "muted" end },
        { key = "act", title = "", width = 76, actions = function(r)
            if ns.IsMe(name) then return {} end
            return { { "Request", function()
                f:Close()
                ns.CraftRequests:RequestDialog({ choices = { { recipe = r.recipe, prof = r.prof, crafters = { { name = name } } } }, crafter = name })
            end } }
        end },
    }, {
        defaultSort = "name",
        emptyText = "No recipes shared yet. Recipes appear after this member opens their profession window with AGGRESSION installed.",
        tooltip = function(r)
            local mats = M:Mats(r.recipe)
            local lines = {}
            for _, m in ipairs(mats or {}) do lines[#lines + 1] = { D.ItemName(m[1]), "x" .. m[2] } end
            if #lines == 0 then lines[1] = "Materials not known yet." end
            return r.name, lines
        end,
    })
    tbl:SetPoint("TOPLEFT", 18, -62)
    tbl:SetPoint("BOTTOMRIGHT", -18, 50)
    local function update() tbl:SetData(M:RecipesOf(name, search:GetValue())) end
    search.onChange = function() update() end
    update()
    local close = UI:Button(f, CLOSE or "Close", 110, 22, function() f:Close() end)
    close:SetPoint("BOTTOM", 0, 18)
    return f
end

---------------------------------------------------------------------------
-- Page
---------------------------------------------------------------------------
function M:BuildPage(page)
    local bar = UI:Toolbar(page, 26)
    bar:SetPoint("TOPLEFT", 6, 0)
    bar:SetPoint("TOPRIGHT", 0, 0)
    page.search = bar:Add(UI:SearchBox(bar, 230, function() ns.Debounce("profsearch", 0.25, function() M:RefreshPage(page) end) end,
        "Search member, profession or item"))
    page.prof = bar:Add(UI:Dropdown(bar, 130, function()
        local o = { { value = "", text = "All professions" } }
        for _, p in ipairs(D.PROFESSIONS) do o[#o + 1] = { value = p.key, text = p.name } end
        return o
    end, "", function() M:RefreshPage(page) end), 30)
    page.online = bar:Add(UI:Check(bar, "Online only", false, function() M:RefreshPage(page) end), 26)
    page.known = bar:Add(UI:Check(bar, "Hide unknown", true, function() M:RefreshPage(page) end), 6)
    page.count = bar:AddRight(UI:Text(bar, "", "smallHighlight", nil, "RIGHT"))

    page.list = UI:Table(page, {
        { key = "name", title = "Members", flex = 1, render = function(r) return ns.ColorName(r.name, r.class) end },
        { key = "p1", title = "Profession 1 (Level)", flex = 1.2, render = function(r) return ProfCell(r.p1, r.known) end,
            sort = function(r) return r.p1 and ProfName(r.p1) or "~" end },
        { key = "p2", title = "Profession 2 (Level)", flex = 1.2, render = function(r) return ProfCell(r.p2, r.known) end,
            sort = function(r) return r.p2 and ProfName(r.p2) or "~" end },
        { key = "online", title = "Status", width = 90, render = function(r)
            if r.online then return "Online", "good" end
            return "Offline", "faint"
        end, sort = function(r) return r.online and 1 or 0 end },
    }, {
        selectable = true, defaultSort = "online", defaultDesc = true,
        emptyText = "No members found. Professions appear when members with AGGRESSION log in, or an officer can enter them.",
        onClick = function() M:UpdateButtons(page) end,
        onDoubleClick = function(r) M:RecipesDialog(r.name) end,
        tooltip = function(r)
            local lines = {}
            for _, p in ipairs({ r.p1, r.p2 }) do
                if p then lines[#lines + 1] = { ProfName(p), (p.skill or "?") .. (p.max and ("/" .. p.max) or "") .. "  " .. #(p.recipes or {}) .. " recipes" } end
            end
            for _, p in ipairs(r.secondary or {}) do lines[#lines + 1] = { ProfName(p), tostring(p.skill or "?") } end
            if r.matches and #r.matches > 0 then
                lines[#lines + 1] = " "
                lines[#lines + 1] = "|cffffd100Can craft:|r"
                for i = 1, math.min(8, #r.matches) do lines[#lines + 1] = "  " .. r.matches[i] end
                if #r.matches > 8 then lines[#lines + 1] = "  ... and " .. (#r.matches - 8) .. " more" end
            end
            if #lines == 0 then lines[1] = "No profession data yet." end
            if not r.online and r.lastOnline then lines[#lines + 1] = "|cff808080Last online " .. U.FormatAgo(r.lastOnline) .. "|r" end
            return ns.Short(r.name), lines
        end,
        menu = function(r)
            local items = { { text = ns.Short(r.name), isTitle = true } }
            items[#items + 1] = { text = "View recipes", func = function() M:RecipesDialog(r.name) end }
            if not ns.IsMe(r.name) then
                if r.online then items[#items + 1] = { text = "Whisper", func = function() ns.Whisper(r.name) end } end
            end
            if M:CanEdit(r.name) then items[#items + 1] = { text = "Set professions", func = function() M:RegisterDialog(r.name) end } end
            return items
        end,
    })
    page.list:SetPoint("TOPLEFT", 0, -32)
    page.list:SetPoint("BOTTOMRIGHT", 0, 30)

    page.hint = UI:Text(page, "", "smallHighlight")
    page.hint:SetPoint("BOTTOMLEFT", 2, 8)
    page.hint:SetPoint("RIGHT", page, "RIGHT", -320, 0)

    page.setBtn = UI:Button(page, "Set Professions", 120, 22, function()
        local r = page.list.selected
        M:RegisterDialog(r and r.name or ns.Me())
    end)
    page.setBtn:SetPoint("BOTTOMRIGHT", 0, 2)
    page.whisperBtn = UI:Button(page, WHISPER or "Whisper", 90, 22, function()
        local r = page.list.selected
        if r then ns.Whisper(r.name) end
    end)
    page.whisperBtn:SetPoint("RIGHT", page.setBtn, "LEFT", -4, 0)
    page.recipesBtn = UI:Button(page, "View Recipes", 110, 22, function()
        local r = page.list.selected
        if r then M:RecipesDialog(r.name) end
    end)
    page.recipesBtn:SetPoint("RIGHT", page.whisperBtn, "LEFT", -4, 0)
    page.requestBtn = UI:Button(page, "Request", 90, 22, function() M:RequestFromSearch(page) end)
    page.requestBtn:SetPoint("RIGHT", page.recipesBtn, "LEFT", -4, 0)
    UI:Tooltip(page.requestBtn, "Request a craft", { "Asks for a crafted item. With an item searched above (and a crafter picked), it's filled in for you." })

end

-- Items the Request button offers: what the selected member can make that matches the
-- search, or everything in the guild that matches it.
function M:RequestChoices(page)
    local q = U.Trim(page.search:GetValue())
    if #q < 2 then return {}, nil end
    local sel = page.list.selected
    local crafter = sel and not ns.IsMe(sel.name) and sel.name or nil
    local out = {}
    for _, res in ipairs(self:SearchRecipes(q)) do
        local ok = not crafter
        for _, c in ipairs(res.crafters) do if c.name == crafter then ok = true end end
        if ok then out[#out + 1] = res end
    end
    return out, crafter
end

function M:RequestFromSearch(page)
    local choices, crafter = self:RequestChoices(page)
    return ns.CraftRequests:RequestDialog({ choices = choices, crafter = crafter })
end

function M:UpdateButtons(page)
    local r = page.list.selected
    local other = r and not ns.IsMe(r.name)
    page.whisperBtn:SetEnabled(other and r.online and true or false)
    page.recipesBtn:SetEnabled(r and true or false)
    page.setBtn:SetEnabled((not r) or self:CanEdit(r.name))
    page.setBtn:SetText(r and not ns.IsMe(r.name) and "Set Professions" or "My Professions")
end

function M:RefreshPage(page)
    local q = page.search:GetValue()
    local pf = page.prof:GetValue()
    local onlineOnly, hideUnknown = page.online:GetValue(), page.known:GetValue()
    -- Members who know a recipe matching the search text.
    local recipeMatch = {}
    local matchedRecipes = 0
    if #q >= 2 then
        for _, res in ipairs(self:SearchRecipes(q)) do
            if (pf == "" or res.prof == pf) and #res.crafters > 0 then
                matchedRecipes = matchedRecipes + 1
                for _, c in ipairs(res.crafters) do
                    recipeMatch[c.name] = recipeMatch[c.name] or {}
                    table.insert(recipeMatch[c.name], res.recipe.n)
                end
            end
        end
    end
    local rows = {}
    local crafters = 0
    for _, r in ipairs(self:MemberRows()) do
        local hasProf = pf == ""
        if not hasProf then
            for _, p in ipairs(r.records) do if p.prof == pf then hasProf = true end end
        end
        local textOK = q == "" or U.Match(r.name, q) or (r.p1 and U.Match(ProfName(r.p1), q)) or (r.p2 and U.Match(ProfName(r.p2), q))
        local secondaryOK = false
        for _, p in ipairs(r.secondary) do if U.Match(ProfName(p), q) then secondaryOK = true end end
        r.matches = recipeMatch[r.name]
        if r.matches then table.sort(r.matches) crafters = crafters + 1 end
        if hasProf and (textOK or secondaryOK or r.matches) and (not onlineOnly or r.online) and (not hideUnknown or r.known) then
            rows[#rows + 1] = r
        end
    end
    page.list:SetData(rows)
    page.count:SetText(#rows .. " members")
    if matchedRecipes > 0 then
        page.hint:SetText(string.format("|cffffd100%d|r %s can craft items matching \"%s\". Hover a member to see the recipes.",
            crafters, crafters == 1 and "member" or "members", q))
    elseif #q >= 2 then
        page.hint:SetText("|cff808080No shared recipe matches \"" .. q .. "\".|r")
    else
        page.hint:SetText("|cff808080Type an item name to find who can craft it.|r")
    end
    self:UpdateButtons(page)
end

ns.On(M, "ROSTER_UPDATED", function() M.indexDirty = true end)
