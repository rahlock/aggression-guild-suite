"""End-to-end tests for AGGRESSION 2.0 (classic redesign).

Covers navigation, buttons, scrolling, filters, saved data and sync between clients for
Summons, Attunements (incl. Attune addon integration) and Professions.
"""
import sys
from harness import Client, Network

FAILS = []


def check(cond, msg):
    print(("  ok   " if cond else "  FAIL ") + msg)
    if not cond:
        FAILS.append(msg)


def errs(c):
    e = c.lua.eval("AGGRESSION_API.db.global.errors")
    return c.errors() + ["%s: %s" % (e[i].site, e[i].err) for i in range(1, len(e) + 1)]


DUMP = r"""
local function dump(v, ind)
  local t = type(v)
  if t == "string" then return string.format("%q", v)
  elseif t == "number" or t == "boolean" then return tostring(v)
  elseif t == "table" then
    local parts = {}
    for k, x in pairs(v) do
      if type(x) ~= "function" and type(x) ~= "userdata" then
        parts[#parts + 1] = "[" .. dump(k) .. "]=" .. dump(x)
      end
    end
    return "{" .. table.concat(parts, ",") .. "}"
  end
  return "nil"
end
return dump(AggressionDB)
"""

ATTUNE = r"""
Attune_DB = { toons = {
  ["Charlie Smith"] = { name = "Charlie Smith", class = "PRIEST", level = 60, survey = 1765000000, version = "2.6",
      attuned = { ["30"] = 0, ["40"] = 100, ["50"] = 40, ["60"] = 0 }, done = { ["40-270"] = 1, ["60-10"] = 1 } },
  ["Delta Smith"] = { name = "Delta Smith", class = "ROGUE", level = 60, survey = 0,
      attuned = { ["30"] = 0, ["40"] = 0, ["50"] = 0, ["60"] = 0 }, done = {} },
  ["Bravo Smith"] = { name = "Bravo Smith", class = "MAGE", level = 60, survey = 0, version = "2.6",
      attuned = { ["30"] = 0, ["40"] = 20, ["50"] = 100, ["60"] = 0 }, done = { ["50-70"] = 1 } },
}, survey = {} }
"""

R = [("Alpha", "WARLOCK", 0, True), ("Bravo", "MAGE", 3, True), ("Charlie", "PRIEST", 4, True), ("Delta", "ROGUE", 4, False)]
a = Client("Alpha", "WARLOCK", 0, R)
b = Client("Bravo", "MAGE", 3, R, pre=ATTUNE)
net = Network([a, b])
net.pump(30)
check(not errs(a) and not errs(b), "boot without errors %s" % (errs(a) + errs(b))[:2])

print("== navigation")
check(a.eval("(function() local n = 0 for _, m in ipairs(AGGRESSION_API.moduleList) do if m.BuildPage then n = n + 1 end end return n end)()") == 8, "exactly eight pages are loaded")
check(a.eval("AGGRESSION_API.modules.dashboard") is None and a.eval("AGGRESSION_API.modules.settings") is None, "no Command Center / Settings page")
a.run('SlashCmdList.AGGRESSION("")')
check(a.eval("AGGRESSION_API.UI.main:IsShown()") is True, "/agg opens the window")
check(a.eval("AGGRESSION_API.UI.current") == "members", "opens straight into Members")
check(a.eval("#AGGRESSION_API.UI.main.tabs") == 4, "four bottom tabs (Officer for officers)")
names = [a.eval("AGGRESSION_API.UI.main.tabs[%d]:GetText()" % i) for i in range(1, 5)]
check(names == ["Guild", "Crafting", "Raid", "Officer"], "tab labels %s" % names)
for group, keys in (("crafting", ["professions", "craft"]), ("raid", ["raidcheck", "consumes", "summons"]), ("officer", ["teams"]), ("guild", ["attunements", "members"])):
    a.run("for _, t in ipairs(AGGRESSION_API.UI.main.tabs) do if t.key == '%s' then t:GetScript('OnClick')(t) end end" % group)
    for key in keys:
        a.run("for _, b in ipairs(AGGRESSION_API.UI.main.pageTabs['%s'].buttons) do if b.key == '%s' then b:GetScript('OnClick')(b) end end" % (group, key))
        check(a.eval("AGGRESSION_API.UI.current") == key and a.eval("AGGRESSION_API.modules['%s'].page:IsShown()" % key) is True,
              "%s > %s opens" % (group, key))
check(a.eval("AGGRESSION_API.modules.teams.page:IsShown()") is False, "other pages hidden")
check(a.eval("AGGRESSION_API.modules.market") is None, "Crafting Market module is gone")
a.run("AGGRESSION_API.UI.main.optionsButton:GetScript('OnClick')(AGGRESSION_API.UI.main.optionsButton)")
check(a.eval("AGGRESSION_API.UI.optionsDialog:IsShown()") is True, "Options button opens the options dialog")
a.run("AGGRESSION_API.UI.optionsDialog:Close()")
for c in (a, b):
    c.run("local ns = AGGRESSION_API ns.UI:Open() for _, k in ipairs({'summons','attunements','professions','teams'}) do ns.UI:ShowPage(k) end")
check(not errs(a) and not errs(b), "all pages render on both clients")


def click(c, expr):
    c.run("local b = %s b:GetScript('OnClick')(b, 'LeftButton')" % expr)


def toggle(c, expr):
    """Check boxes flip their state before OnClick runs, like the game does."""
    c.run("local b = %s b:SetChecked(not b:GetChecked()) b:GetScript('OnClick')(b, 'LeftButton')" % expr)


def actions(c, page, row=1, col=None):
    """Text of action buttons in a table row."""
    return c.eval("""(function() local t = %s.list t:Render() local r = t.rows[%d] local out = {}
        for ci, pool in pairs(r.actions) do for _, btn in ipairs(pool) do if btn:IsShown() then out[#out+1] = btn:GetText() end end end
        return table.concat(out, ",") end)()""" % (page, row))


def press(c, page, text, row=1):
    c.run("""local t = %s.list t:Render() local r = t.rows[%d]
        for ci, pool in pairs(r.actions) do for _, btn in ipairs(pool) do if btn:IsShown() and btn:GetText() == "%s" then btn:GetScript('OnClick')(btn) return end end end
        error("no button %s")""" % (page, row, text, text))


print("== summons")
SP = "AGGRESSION_API.modules.summons.page"
b.run('AGGRESSION_API.UI:ShowPage("summons")')
b.run(SP + '.dest:SetValue("Molten Core")')
click(b, SP + ".requestBtn")
net.pump(10)
a.run('AGGRESSION_API.UI:ShowPage("summons")')
check(a.eval(SP + ".list.view[1] and " + SP + ".list.view[1].ow") == "Bravo Smith", "warlock sees Bravo's request")
check(a.eval(SP + ".list.view[1].loc") is not None, "request shows the requester's location")
check(actions(a, SP) == "Summon,Cancel", "warlock (also an officer) gets Summon and Cancel (%s)" % actions(a, SP))
check(actions(b, SP) == "Cancel", "requester gets Cancel (%s)" % actions(b, SP))
check("Molten Core" in b.eval(SP + ".mine:GetText()"), "requester sees their own request status")
OV = "AGGRESSION_API.modules.summons.overlays[1]"
check(a.eval(OV + ":IsShown()") and a.eval(OV + ':GetAttribute("macrotext")') == "/target Bravo Smith", "Summon is a target button over the list button (%r)" % a.eval(OV + ':GetAttribute("macrotext")'))
a.run("__invited = nil C_PartyInfo.InviteUnit = function(n) __invited = n end")
a.run("local o = %s o:GetScript('PreClick')(o, 'LeftButton')" % OV)
net.pump(10)
check(b.eval('AGGRESSION_API.modules.summons:MyRequest().claimer') == "Alpha Smith", "clicking Summon takes the request, synced to requester")
check(any("Summon accepted" in l for l in b.chat()), "requester notified when accepted")
check(a.eval("__invited") is not None, "Summon invites the player to my group (%s)" % a.eval("__invited"))
check(actions(a, SP) == "Summon,Done", "after taking it: Summon, Done, no Let Go (%s)" % actions(a, SP))
# Bravo joins my party: Summon now targets their party unit
a.run("""AGGRESSION_API.Guild.group = { ["Alpha Smith"] = { name = "Alpha Smith", unit = "player" },
  ["Bravo Smith"] = { name = "Bravo Smith", unit = "party1" } }
AGGRESSION_API.Emit("GROUP_UPDATED")""")
a.advance(1)
check(a.eval(OV + ':GetAttribute("macrotext")') == "/target party1", "grouped: targets their party unit (%r)" % a.eval(OV + ':GetAttribute("macrotext")'))
# combat: the target buttons are taken away, the window still closes
a.fire("PLAYER_REGEN_DISABLED")
a.run("__combat = true")
check(not a.eval(OV + ":IsShown()"), "target buttons removed when combat starts")
a.run("AGGRESSION_API.UI.main:Hide()")
check(not errs(a), "window closes in combat without errors")
a.run("__combat = false"); a.fire("PLAYER_REGEN_ENABLED")
a.run('AGGRESSION_API.UI:Open() AGGRESSION_API.UI:ShowPage("summons")')
check(a.eval(OV + ":IsShown()"), "back after combat")
press(a, SP, "Done")
net.pump(10)
check(b.eval("AGGRESSION_API.modules.summons:MyRequest()") is None, "completed request leaves the active list")
check(b.eval("#%s.list.view" % SP) == 0, "list empty after completion")
check(not a.eval(OV + ":IsShown()"), "no Summon target button once the request is done")
a.run("AGGRESSION_API.Guild.group = {} AGGRESSION_API.Emit('GROUP_UPDATED')")
toggle(b, SP + ".showDone")
check(b.eval("#%s.list.view" % SP) == 1 and b.eval("AGGRESSION_API.modules.summons:Status(%s.list.view[1])" % SP) == "done", "'Show finished requests' shows it as Summoned")
toggle(a, SP + ".avail")
net.pump(10)
b.run("AGGRESSION_API.modules.summons:RefreshPage(%s)" % SP)
check(b.eval("(function() for _, r in ipairs(%s.locks.view) do if r.name == 'Alpha Smith' then return r.avail end end end)()" % SP) is True,
      "warlock list shows Alpha as available")
check(b.eval("%s.avail:IsShown()" % SP) is False, "non-warlocks do not get the 'I can summon' box")
b.run(SP + '.dest:SetValue("")')
b.run("AGGRESSION_API.modules.summons:DoRequest(%s)" % SP)
check(b.eval("AGGRESSION_API.modules.summons:MyRequest()") is None, "empty destination is refused")
check("type 123 in guild chat" in b.eval(SP + ".mine:GetText()"), "one-line hint for members")
check(b.eval("#AGGRESSION_API.modules.summons:Places()") >= 7, "quick-pick list of places")

print("== summons from guild chat (123 / agg)")
def gsay(text, who):
    for x in (a, b): x.fire("CHAT_MSG_GUILD", text, who)
if b.eval(SP + ".showDone:GetValue()"): toggle(b, SP + ".showDone")
gsay("123", "Delta-Smith")      # Delta has no AGGRESSION (not a client here)
net.pump(4)
for x, nm in ((a, "warlock"), (b, "member")):
    x.run("AGGRESSION_API.modules.summons:RefreshPage(%s)" % SP)
    rows = x.eval("(function() local o = {} for _, r in ipairs(%s.list.view) do o[#o+1] = r.ow end return table.concat(o, ',') end)()" % SP)
    check(rows == "Delta Smith", "%s sees Delta's request from guild chat (%s)" % (nm, rows))
check(a.eval("#AGGRESSION_API.Sync:All('summon', function(r) return r.chat end)") == 1, "stored once")
check(a.eval("AGGRESSION_API.modules.summons:LocationOf(%s.list.view[1])" % SP) is not None, "location comes from the guild roster")
gsay("123", "Delta-Smith"); net.pump(4)
check(a.eval("#AGGRESSION_API.Sync:All('summon', function(r) return r.chat and AGGRESSION_API.modules.summons:Status(r) == 'open' end)") == 1, "saying it again does not add a second request")
check(actions(a, SP) == "Summon,Cancel", "warlock can take or clear a chat request (%s)" % actions(a, SP))
press(a, SP, "Summon"); net.pump(10)
check(b.eval("AGGRESSION_API.Sync:Get('summon', %s.list.view[1].id).claimer" % SP) == "Alpha Smith", "taking a chat request syncs to others")
press(a, SP, "Done"); net.pump(10)
check(b.eval("#AGGRESSION_API.modules.summons:Active()") == 0, "done clears it everywhere")
gsay("agg", "Charlie-Smith"); net.pump(4)
check(b.eval("AGGRESSION_API.modules.summons:ActiveFor('Charlie Smith') == nil"), "'agg' no longer asks for a summon")
gsay("123!", "Charlie-Smith"); net.pump(4)
check(b.eval("AGGRESSION_API.modules.summons:ActiveFor('Charlie Smith') ~= nil"), "'123' does")
gsay("123", "Delta-Smith"); net.pump(4)
check(b.eval("AGGRESSION_API.modules.summons:ActiveFor('Delta Smith') ~= nil"), "a new 123 after a finished summon asks again")
# only guild chat counts: say, yell, party, raid, whispers and public channels are ignored
a.run("""AGGRESSION_API.Guild.group = { ["Krb Shot"] = { name = "Krb Shot", unit = "party1", class = "HUNTER" } }""")
for ev in ("CHAT_MSG_SAY", "CHAT_MSG_YELL", "CHAT_MSG_PARTY", "CHAT_MSG_PARTY_LEADER", "CHAT_MSG_RAID",
           "CHAT_MSG_RAID_LEADER", "CHAT_MSG_CHANNEL", "CHAT_MSG_WHISPER", "CHAT_MSG_OFFICER", "CHAT_MSG_INSTANCE_CHAT"):
    a.fire(ev, "123", "Krb-Shot"); a.advance(0.2)
    check(a.eval("AGGRESSION_API.modules.summons:ActiveFor('Krb Shot') == nil"), "123 in %s is ignored" % ev)
a.run("__chatlog = {}")
a.fire("CHAT_MSG_GUILD", "123", "Krb-Shot"); a.advance(1)
check(a.eval("AGGRESSION_API.modules.summons:ActiveFor('Krb Shot') ~= nil"), "123 in guild chat from someone in my party works")
check(len([l for l in a.chat() if "Krb Shot typed 123" in str(l)]) == 1, "and the warlock gets one notice")
print("== summon request lights up the player (Summons tab row and raid frame)")
SM = "AGGRESSION_API.modules.summons"
a.run("""function UnitIsUnit(x, y) return x == y end
for i = 1, 3 do local f = CreateFrame("Button", "CompactPartyFrameMember" .. i, UIParent) f.unit = "party" .. i f:Show() end""")
check(a.eval(SM + ":IsHighlighted('Krb Shot')") is True, "the 123 notice lit up Krb")
a.advance(0.6)
check(a.eval(SM + ".glows[1] and " + SM + ".glows[1]:IsShown() and " + SM + ".glows[1].target == CompactPartyFrameMember1"),
      "a glow sits over Krb's party frame")
check(a.eval("#" + SM + ":FramesFor('party1')") == 1, "only the frame showing Krb")
a.run('AGGRESSION_API.UI:Open() AGGRESSION_API.UI:ShowPage("summons") %s:RefreshPage(%s)' % (SM, SP))
tint = a.eval("""(function() local t = %s.list t:Render() for _, r in ipairs(t.rows) do
  if r.data and r.data.ow == 'Krb Shot' then return r.tint:IsShown() end end end)()""" % SP)
check(tint is True, "Krb's row on the Summons tab is highlighted")
# frames get reused: the same frame now shows someone else
a.run("CompactPartyFrameMember1.unit = 'party2' CompactPartyFrameMember2.unit = 'party1'")
a.advance(0.6)
check(a.eval(SM + ".glows[1].target == CompactPartyFrameMember2"), "when frames are reused the glow follows Krb, not the old frame")
# a second request
a.run("""AGGRESSION_API.Guild.group["Zed Shot"] = { name = "Zed Shot", unit = "party3", class = "HUNTER" }""")
a.fire("CHAT_MSG_GUILD", "123", "Zed-Shot"); a.advance(0.6)
lit = a.eval("(function() local o = {} for i, g in ipairs(%s.glows) do if g:IsShown() then o[#o+1] = g.who end end table.sort(o) return table.concat(o, ',') end)()" % SM)
check(lit == "Krb Shot,Zed Shot", "two requests: both players are lit, each on their own frame (%s)" % lit)
check(a.eval("(function() for _, g in ipairs(%s.glows) do if g.who == 'Zed Shot' then return g.target == CompactPartyFrameMember3 end end end)()" % SM), "Zed's glow is on Zed's frame")
# another warlock takes Krb's request
a.run("local r = %s:ActiveFor('Krb Shot') r.claimer = 'Other Lock' r.status = 'claimed' AGGRESSION_API.Emit('STORE_CHANGED', 'summon', r, r, 'Other Lock')" % SM)
a.advance(0.6)
lit = a.eval("(function() local o = {} for i, g in ipairs(%s.glows) do if g:IsShown() then o[#o+1] = g.who end end return table.concat(o, ',') end)()" % SM)
check(lit == "Zed Shot", "taken by another warlock: Krb's highlight goes away, Zed's stays (%s)" % lit)
# hidden raid frames: no glow, but the row still lights up
a.run("CompactPartyFrameMember3:Hide()"); a.advance(0.6)
check(not a.eval("(function() for _, g in ipairs(%s.glows) do if g:IsShown() then return true end end end)()" % SM), "no glow when Zed's frame isn't shown")
check(a.eval(SM + ":IsHighlighted('Zed Shot')") is True, "but Zed is still highlighted on the Summons tab")
# a raid-frame addon through LibGetFrame
a.run("""__lgfFrame = CreateFrame("Button", "SomeAddonUnitButton", UIParent) __lgfFrame.unit = "party3" __lgfFrame:Show()
LibStub = function(name) if name == "LibGetFrame-1.0" then return { GetUnitFrame = function(u) if u == "party3" then return __lgfFrame end end } end end""")
a.advance(0.6)
check(a.eval("(function() for _, g in ipairs(%s.glows) do if g:IsShown() and g.target == __lgfFrame then return true end end end)()" % SM), "raid-frame addons found through LibGetFrame get the glow too")
a.run("LibStub = nil")
# times out
a.advance(130)
check(a.eval(SM + ":IsHighlighted('Zed Shot')") is False and not a.eval("(function() for _, g in ipairs(%s.glows) do if g:IsShown() then return true end end end)()" % SM),
      "the highlight goes away after 2 minutes")
check(a.eval(SM + ".hlTicker") is None, "and stops checking")
check(not errs(a), "no errors %s" % errs(a)[:2])
a.fire("CHAT_MSG_RAID", "123", "Alpha-Smith"); a.advance(1)
check(a.eval("AGGRESSION_API.modules.summons:ActiveFor('Alpha Smith') == nil"), "123 in raid chat is ignored")
a.run("AGGRESSION_API.Guild.group = {}")
for i in (1, 2, 3): a.run("CompactPartyFrameMember%d:Hide()" % i)

print("== 123 again, outside a party, Blizzard's own party frames")
def notices(c, who): return len([l for l in c.chat() if (who + " typed 123") in str(l)])
a.run("for _, r in ipairs(%s:Active()) do %s:Cancel(r.id) end __chatlog = {}" % (SM, SM))
a.fire("CHAT_MSG_GUILD", "123", "Charlie-Smith"); a.advance(0.5)
check(notices(a, "Charlie Smith") == 1, "not in my group: the guild 123 still pops up")
check(a.eval(SM + ":IsHighlighted('Charlie Smith')") is True and not a.eval("(function() for _, g in ipairs(%s.glows) do if g:IsShown() then return true end end end)()" % SM),
      "with no frame to light up, only the Summons row is highlighted, without errors")
for _ in range(5): a.fire("CHAT_MSG_GUILD", "123", "Charlie-Smith"); a.advance(1)
check(notices(a, "Charlie Smith") == 1, "typing 123 again and again within a minute doesn't spam")
a.advance(60); a.fire("CHAT_MSG_GUILD", "123", "Charlie-Smith"); a.advance(0.5)
check(notices(a, "Charlie Smith") == 2, "still waiting a minute later: 123 again reminds the warlock")
check(a.eval("#AGGRESSION_API.Sync:All('summon', function(r) return r.ow == 'Charlie Smith' end)") == 1, "still one request")
a.run("local r = %s:ActiveFor('Charlie Smith') r.claimer = 'Alpha Smith' r.status = 'claimed'" % SM)
a.advance(61); a.fire("CHAT_MSG_GUILD", "123", "Charlie-Smith"); a.advance(0.5)
check(notices(a, "Charlie Smith") == 2, "once a warlock has taken it, 123 again says nothing new")
# Forever's default party frames have no global name: PartyFrame.MemberFrame1..4
a.run("""PartyFrame = CreateFrame("Frame", "PartyFrame", UIParent) PartyFrame:Show()
for i = 1, 4 do local f = CreateFrame("Button", nil, PartyFrame) f.unit = "party" .. i f:Show() PartyFrame["MemberFrame" .. i] = f end
AGGRESSION_API.Guild.group = { ["Fox Smith"] = { name = "Fox Smith", unit = "party2", class = "MAGE" } }""")
a.fire("CHAT_MSG_GUILD", "123", "Fox-Smith"); a.advance(0.6)
check(a.eval("(function() for _, g in ipairs(%s.glows) do if g:IsShown() and g.target == PartyFrame.MemberFrame2 then return true end end end)()" % SM),
      "the glow sits on Blizzard's own party frame for that player")
check(not errs(a), "no errors %s" % errs(a)[:2])
a.run("AGGRESSION_API.Guild.group = {} PartyFrame = nil")
# A 123 request that reaches a warlock through sync (they didn't see the chat line).
a.run("__chatlog = {}")
a.run("""AGGRESSION_API.Emit("STORE_CHANGED", "summon", { id = "chatx", chat = true, ow = "Marco Rogue", status = "open", t = 1 }, nil, "Bravo Smith")""")
log = " ".join(str(l) for l in a.chat())
check("nil" not in log and "Marco Rogue typed 123 for a summon" in log, "a synced 123 request says 'typed 123', not 'to nil' (%s)" % log[-80:])
a.run("""__specs = {} local orig = AGGRESSION_API.UI.Toast
AGGRESSION_API.UI.Toast = function(self, spec) __specs[#__specs + 1] = spec __lastToast = orig(self, spec) return __lastToast end""")
a.run("""AGGRESSION_API.Emit("STORE_CHANGED", "summon", { id = "chaty", ow = "Echo Smith", dest = "Molten Core", status = "open", t = 1 }, nil, "Echo Smith")""")
check(a.eval("__specs[#__specs].highlight ~= nil") and a.eval("__lastToast.glow ~= nil and __lastToast.stripe ~= nil"), "summon pop-up is highlighted")
a1 = a.eval("__lastToast.glow:GetAlpha()"); a.advance(0.4); a.run("__lastToast:GetScript('OnUpdate')(__lastToast, 0.4)")
check(a.eval("__lastToast.glow:GetAlpha()") != a1, "and its glow pulses")
a.run("AGGRESSION_API.UI:Toast({ title = 'x', text = 'y' }) __plain = __specs[#__specs]")
check(a.eval("__lastToast.glow") is None, "other pop-ups stay plain")
for txt in ("1234", "agg", "agg is the best", "who needs 123", "aggro"):
    check(not a.eval("AGGRESSION_API.modules.summons.IsChatRequest(%r)" % txt), "'%s' is not a request" % txt)
for x in (a, b):
    x.run("for _, r in ipairs(AGGRESSION_API.modules.summons:Active()) do AGGRESSION_API.modules.summons:Cancel(r.id) end")
net.pump(10)

print("== professions")
a.fire("TRADE_SKILL_SHOW")
for c in (a, b):
    c.advance(20)
net.pump(20)
# crafting / reopening the window again and again: no more chat lines or guild updates
check(not [l for l in a.chat() if "Updated your" in l], "scanning a profession prints nothing in chat")
said = 0
a.drain_outbox()
for _ in range(5):
    a.fire("TRADE_SKILL_LIST_UPDATE"); a.advance(5)
sent_puts = [m for m in a.drain_outbox() if "PUT" in str(m) or "prof" in str(m)]
check(len([l for l in a.chat() if "Updated your" in l]) == said, "rescanning the same profession prints nothing new")
check(len(sent_puts) == 0, "...and sends nothing to the guild (%d)" % len(sent_puts))
PP = "AGGRESSION_API.modules.professions.page"
b.run('AGGRESSION_API.UI:ShowPage("professions")')
row = "(function() for _, r in ipairs(%s.list.view) do if r.name == 'Alpha Smith' then return r end end end)()" % PP
check(b.eval(row) is not None, "Alpha listed in the directory")
cell = b.eval("(function() local r = %s return (r.p1 and r.p1.prof or '') .. '/' .. (r.p2 and r.p2.prof or '') end)()" % row)
check(cell in ("ALCHEMY/HERBALISM", "HERBALISM/ALCHEMY"), "two main professions shown (%s)" % cell)
b.run("%s.list:Render()" % PP)
heads = [b.eval("%s.list.headerButtons[%d].text:GetText()" % (PP, i)) for i in range(1, 5)]
check(heads == ["Members", "Profession 1 (Level)", "Profession 2 (Level)", "Status"], "directory columns %s" % heads)
check(b.eval("#%s.list.view" % PP) == 2, "'Hide unknown' hides members without data")
toggle(b, PP + ".known")
check(b.eval("#%s.list.view" % PP) == 4, "unchecking it lists every member")
cells = b.eval("(function() local t = %s.list for i = 1, #t.view do if t.view[i].name == 'Delta Smith' then t.offset = 0 t:Render() for j = 1, t.visible do if t.rows[j].data == t.view[i] then return t.rows[j].cells[2]:GetText() .. '|' .. t.rows[j].cells[4]:GetText() end end end end end)()" % PP)
check(cells == "Unknown|Offline", "member without data shows Unknown, not a fake profession (%s)" % cells)
b.run(PP + '.search:SetValue("Recipe 17187") AGGRESSION_API.modules.professions:RefreshPage(%s)' % PP)
check(b.eval("#%s.list.view" % PP) == 1 and b.eval("%s.list.view[1].name" % PP) == "Alpha Smith", "item search finds the crafter")
check("can craft" in b.eval(PP + ".hint:GetText()"), "hint explains who can craft it")
b.run(PP + '.search:SetValue("") ' + PP + '.prof:SetValue("MINING") AGGRESSION_API.modules.professions:RefreshPage(%s)' % PP)
check(b.eval("#%s.list.view" % PP) == 0, "profession filter works")
b.run(PP + '.prof:SetValue("ALCHEMY") AGGRESSION_API.modules.professions:RefreshPage(%s)' % PP)
check(b.eval("#%s.list.view" % PP) == 2, "profession filter keeps alchemists")
b.run(PP + '.prof:SetValue("") ' + PP + '.online:SetValue(true) AGGRESSION_API.modules.professions:RefreshPage(%s)' % PP)
check(b.eval("#%s.list.view" % PP) == 3, "online only hides offline members")
b.run(PP + '.online:SetValue(false) AGGRESSION_API.modules.professions:RefreshPage(%s)' % PP)
mats = b.eval('(function() local r = AGGRESSION_API.Professions:SearchRecipes("Recipe 17187")[1] local m = AGGRESSION_API.Professions:Mats(r.recipe) return m and (m[1][1] .. "x" .. m[1][2]) end)()')
check(mats == "8846x2", "recipe materials are shared with the guild (%s)" % mats)
b.run("AGGRESSION_API.modules.professions:RecipesDialog('Alpha Smith')")
check(not errs(b), "View Recipes dialog opens")
# officer sets professions for a member without the addon
a.run('AGGRESSION_API.Professions:RegisterDialog("Charlie Smith") local f = AGGRESSION_API.UI.lastForm f.widgets.p1:SetValue("ENGINEERING") f.widgets.s1:SetValue("250") f.widgets.p2:SetValue("MINING") f.widgets.s2:SetValue("240") f.submit:GetScript("OnClick")(f.submit, "LeftButton")')
net.pump(15)
check(b.eval('AGGRESSION_API.Sync:Get("prof","Charlie Smith:ENGINEERING").skill') == 250, "officer entered Charlie's professions; synced")
check(b.eval('(AGGRESSION_API.Sync:Put("prof", {id="Charlie Smith:MINING", ow="Charlie Smith", prof="MINING", skill=1, manual=true})) == nil'),
      "members cannot edit other people's professions")

b.run('local s = AGGRESSION_API.Sync s.guildBucket.stores.prof = s.guildBucket.stores.prof or {} s:Records("prof")["Alpha:TAILORING"] = {id="Alpha:TAILORING", ow="Alpha", prof="TAILORING", skill=296, rv=1, au="Alpha"}')
b.run('AGGRESSION_API.Professions.indexDirty = true')
check(b.eval('(function() local n = 0 for _, r in ipairs(AGGRESSION_API.Professions:MemberRows()) do if r.name == "Alpha" then n = n + 1 end end return n end)()') == 0,
      "old first-name-only records are not shown as a second member")

print("== crafting requests (inside Professions)")
check(a.eval("AGGRESSION_API.Sync.stores.craftreq") is None, "the old Crafting Market store is gone")
CR = "AGGRESSION_API.CraftRequests"
b.run('AGGRESSION_API.UI:ShowPage("professions")')
check(b.eval("AGGRESSION_API.UI.main.tabs[2]:GetText()") == "Crafting", "Crafting tab, no count while nothing is open")
b.run(PP + '.search:SetValue("Recipe 17187") AGGRESSION_API.modules.professions:RefreshPage(%s)' % PP)
b.run("local t = %s.list t:Render() t.rows[1]:GetScript('OnClick')(t.rows[1], 'LeftButton')" % PP)
check(b.eval(PP + ".requestBtn:IsEnabled()") is True, "search + crafter picked: Request is enabled")
b.run("%s.requestBtn:GetScript('OnClick')(%s.requestBtn)" % (PP, PP))
D = CR + ".dialog"
check(b.eval(D + ".item:GetValue()") == "Recipe 17187" and b.eval(D + ".crafter:GetValue()") == "Alpha Smith", "dialog: item and crafter filled in")
b.run(D + '.qty:SetValue("2") ' + D + '.update()')
check(b.eval(D + ".reagents[1].count:GetText()").endswith("/4|r"), "materials for the quantity, with what I have (%s)" % b.eval(D + ".reagents[1].count:GetText()"))
b.run(D + '.note:SetValue("have mats, online after 8") ' + "%s.submit:GetScript('OnClick')(%s.submit)" % (D, D))
net.pump(10)
rid = a.eval("(%s:Active()[1] or {}).id" % CR)
check(rid is not None and a.eval("AGGRESSION_API.Sync:Get('craft', '%s').qty" % rid) == 2, "request reaches the crafter")
check(any("Craft request" in l and "Recipe 17187" in l for l in a.chat()), "crafter gets a notice")
a.run('AGGRESSION_API.UI:ShowPage("craft")')
CP = "AGGRESSION_API.modules.craft.page"
check(a.eval("#%s.view.list.view" % CP) == 1 and a.eval("AGGRESSION_API.UI.main.tabs[2]:GetText()") == "Crafting (1)", "Crafting tab lists it and shows the count")
check("you can make" in a.eval(CP + ".hint:GetText()"), "hint says it's for me")
a.run(CP + ".mine:SetValue(true) AGGRESSION_API.modules.craft:RefreshPage(%s)" % CP)
check(a.eval("#%s.view.list.view" % CP) == 1, "'Only mine / for me' keeps requests I can make")
b.run('AGGRESSION_API.UI:ShowPage("craft")')

check(a.eval("%s:RowActions(%s:Active()[1])[1][1]" % (CR, CR)) == "Accept", "crafter sees Accept")
check(b.eval("%s:RowActions(%s:Active()[1])[1][1]" % (CR, CR)) == "Cancel", "requester sees Cancel")
check(a.eval("AGGRESSION_API.Sync:CanWrite('craft', { id = '%s', ow = 'Bravo Smith', status = 'accepted', claimer = 'Delta Smith' }, AGGRESSION_API.Sync:Get('craft', '%s'), 'Delta Smith')" % (rid, rid)) is False,
      "someone else can't take a request meant for Alpha")
a.run("%s:Accept('%s')" % (CR, rid)); net.pump(10)
check(b.eval("AGGRESSION_API.Sync:Get('craft', '%s').status" % rid) == "accepted" and any("Craft accepted" in l for l in b.chat()), "accept syncs; requester told")
check(a.eval("table.concat((function() local t = {} for _, x in ipairs(%s:RowActions(%s:Active()[1])) do t[#t+1] = x[1] end return t end)(), ',')" % (CR, CR)) == "Done,Let Go", "crafter then sees Done / Let Go")
a.run("%s:Done('%s')" % (CR, rid)); net.pump(10)
check(b.eval("#%s:Active()" % CR) == 0 and any("Craft done" in l for l in b.chat()), "done: off the list, requester told")
# from a crafter's recipe list, to anyone
b.run('AGGRESSION_API.Professions:RecipesDialog("Alpha Smith")')
check(not errs(b), "recipes dialog opens")
b.run("%s:RequestDialog({ choices = AGGRESSION_API.Professions:SearchRecipes('Recipe 17187') })" % CR)
b.run(D + ".crafter:SetValue('') %s.submit:GetScript('OnClick')(%s.submit)" % (D, D)); net.pump(10)
check(a.eval("#%s:Active()" % CR) == 1 and a.eval("%s:Active()[1].crafter" % CR) is None, "request to anyone who can make it")
b.run("%s:Cancel(%s:Active()[1].id)" % (CR, CR)); net.pump(10)
check(a.eval("#%s:Active()" % CR) == 0, "requester cancels")
# New Request on the Crafting tab: type and pick the item in the box
b.run('AGGRESSION_API.UI:ShowPage("craft")')
b.run("AGGRESSION_API.modules.craft.page.ask:GetScript('OnClick')(AGGRESSION_API.modules.craft.page.ask)")
check(b.eval(D + ".search ~= nil") is True and b.eval("AGGRESSION_API.UI.current") == "craft", "New Request opens a box with an item search, right on the Crafting tab")
n_all = b.eval("(function() local n = 0 for _ in pairs(AGGRESSION_API.Professions:Index().byName) do n = n + 1 end return n end)()")
check(n_all > 0 and b.eval("#%s.results.view" % D) == n_all, "the box opens listing everything the guild can craft (%s)" % n_all)
check(n_all > 2000, "every recipe in the game is listed, not just shared ones (%s)" % n_all)
for name, prof in (("flask of the titans", "ALCHEMY"), ("enchant bracer - deflection", "ENCHANTING"), ("arcanite reaper", "BLACKSMITHING"),
                   ("runecloth bag", "TAILORING"), ("devilsaur gauntlets", "LEATHERWORKING"), ("thorium grenade", "ENGINEERING")):
    e = "AGGRESSION_API.Professions:Index().byName['%s']" % name
    check(b.eval(e + ".prof") == prof and b.eval("#" + e + ".recipe.m") > 0, "%s: %s with materials" % (name, prof))
check(b.eval("AGGRESSION_API.Professions:Index().byName['flask of the titans'].recipe.m[1][1]") == 8846, "Flask of the Titans needs Gromsblood (8846)")
b.run(D + ".submit:GetScript('OnClick')(%s.submit)" % D)
check("Pick the item" in b.eval(D + ".err:GetText()"), "can't send without an item")
b.run(D + '.search:SetValue("17187") ' + D + '.search.onChange(%s.search, "17187")' % D)
check(b.eval("#%s.results.view" % D) == 1 and b.eval(D + ".reagents[1]:IsShown()") is True, "typing finds the guild recipe and shows its materials")
check(b.eval(D + ".reagents[1].count:GetText()").endswith("0/2|r") and b.eval(D + ".reagents[1].itemID") == 8846 and b.eval(D + ".reagents[2]:IsShown()") is False,
      "reagent icon with have/need on it (%s)" % b.eval(D + ".reagents[1].count:GetText()"))
b.run(D + ".submit:GetScript('OnClick')(%s.submit)" % D); net.pump(10)
check(a.eval("#%s:Active()" % CR) == 1, "request sent from the search box")
b.run("%s:Cancel(%s:Active()[1].id)" % (CR, CR)); net.pump(10)

print("== attunements")
for c in (a, b):
    c.advance(30)
net.pump(25)
AT = "AGGRESSION_API.modules.attunements"
st = lambda c, who, raid: c.eval("(function() for _, r in ipairs(%s:Rows()) do if r.name == '%s' then local s = r.raids['%s'] return s.state .. ':' .. tostring(s.pct) end end end)()" % (AT, who, raid))
check(st(b, "Alpha Smith", "mc") == "done:100", "Alpha's MC (own scan) synced")
check(st(b, "Alpha Smith", "ony").startswith("progress"), "Alpha's Onyxia shown as not complete")
check(st(b, "Charlie Smith", "ony") == "done:100", "Charlie's Onyxia read from Attune_DB")
check(st(b, "Charlie Smith", "bwl") == "progress:40", "Charlie's BWL 40%% from Attune (%s)" % st(b, "Charlie Smith", "bwl"))
check(st(b, "Charlie Smith", "naxx") == "progress:0", "Charlie's Naxx: surveyed, not started")
check(st(b, "Charlie Smith", "mc") == "unknown:nil", "Charlie's MC unknown (Attune has no MC on Forever)")
check(st(b, "Delta Smith", "ony") == "unknown:nil", "unsurveyed Attune record (all zero) stays Unknown")
check(st(a, "Bravo Smith", "bwl") == "done:100", "Bravo's own Attune progress is shared through AGGRESSION")
check(st(a, "Charlie Smith", "ony") == "unknown:nil", "without Attune data, non-AGGRESSION members are Unknown")
rep = b.eval("(function() for _, r in ipairs(%s:Rows()) do if r.name == 'Charlie Smith' then local s = r.reps[529] return s.standing .. tostring(s.min) end end end)()" % AT)
check(rep == "6true", "Argent Dawn minimum standing (Honored+) from Attune (%s)" % rep)
rep = b.eval("(function() for _, r in ipairs(%s:Rows()) do if r.name == 'Alpha Smith' then local s = r.reps[529] return s.standing end end end)()" % AT)
check(rep == 5, "Alpha's reputation synced from own scan")
AP = AT + ".page"
b.run('AGGRESSION_API.UI:ShowPage("attunements")')
b.run("%s.raidTable:Render()" % AP)
heads = [b.eval("%s.raidTable.headerButtons[%d].text:GetText()" % (AP, i)) for i in range(1, 7)]
check(heads == ["Member", "Level", "Molten Core", "Onyxia", "Blackwing Lair", "Naxxramas"], "raid columns %s" % heads)
texts = b.eval("""(function() local t = %s.raidTable for j = 1, t.visible do local r = t.rows[j] if r.data and r.data.name == 'Charlie Smith' then
    return r.cells[3]:GetText() .. '|' .. r.cells[4]:GetText() .. '|' .. r.cells[5]:GetText() .. '|' .. r.cells[6]:GetText() end end end)()""" % AP)
check(texts == "Unknown|Attuned|Not Attuned (40%)|Not Attuned", "Charlie's row reads Unknown/Attuned/Not Attuned (40%%)/Not Attuned (%s)" % texts)
check(b.eval("#%s.raidTable.view" % AP) == 4, "all level-60 members listed")
b.run(AP + ".onlineOnly:SetValue(true) %s:RefreshPage(%s)" % (AT, AP))
check(b.eval("#%s.raidTable.view" % AP) == 3, "online only")
b.run(AP + ".onlineOnly:SetValue(false) " + AP + '.search:SetValue("char") %s:RefreshPage(%s)' % (AT, AP))
check(b.eval("#%s.raidTable.view" % AP) == 1, "member search")
b.run(AP + '.search:SetValue("") %s:RefreshPage(%s)' % (AT, AP))
b.run(AP + '.view:Select("reps")')
check(b.eval(AP + ".repTable:IsShown()") is True and b.eval(AP + ".raidTable:IsShown()") is False, "Reputations view toggles")
b.run("%s.repTable:Render()" % AP)
check("Attune" in b.eval(AP + ".sourceLines[1]"), "page says Attune data is used")
check("0 guild members with the Attune addon" in a.eval('(function() AGGRESSION_API.UI:ShowPage("attunements") return %s.sourceLines[1] end)()' % AP), "page counts Attune users (none heard yet on Alpha)")
b.run(AP + ".only60:SetValue(true) %s:RefreshPage(%s)" % (AT, AP))

print("== scrolling")
a.run("""local t = AGGRESSION_API.modules.professions.page.list local rows = {}
  for i = 1, 60 do rows[i] = { id = 'r' .. i, name = string.format('Member%02d', i), records = {}, secondary = {}, level = 60 } end
  AGGRESSION_API.UI:ShowPage('professions') t:SetData(rows) t.sortKey = 'name' t.sortDesc = false t:Refresh()""")
vis = a.eval("AGGRESSION_API.modules.professions.page.list.visible")
a.run("local t = AGGRESSION_API.modules.professions.page.list t.body:GetScript('OnMouseWheel')(t.body, -1)")
check(a.eval("AGGRESSION_API.modules.professions.page.list.offset") == 3, "mouse wheel scrolls three rows")
check(a.eval("AGGRESSION_API.modules.professions.page.list.rows[1].data.name") == "Member04", "rows re-render after scrolling")
a.run("local t = AGGRESSION_API.modules.professions.page.list t:Scroll(1000)")
check(a.eval("AGGRESSION_API.modules.professions.page.list.offset") == 60 - vis, "scrolling stops at the end")
a.run("local t = AGGRESSION_API.modules.professions.page.list t.bar.slider:SetValue(5)")
check(a.eval("AGGRESSION_API.modules.professions.page.list.offset") == 5, "scroll bar drives the list")
a.run("local h = AGGRESSION_API.modules.professions.page.list.headerButtons[1] h:GetScript('OnClick')(h)")
check(a.eval("AGGRESSION_API.modules.professions.page.list.view[1].name") == "Member60", "clicking a header reverses the sort")

print("== saved data")
saved = a.lua.execute(DUMP)
a2 = Client("Alpha", "WARLOCK", 0, R, pre="AggressionDB = " + saved)
check(a2.eval('AGGRESSION_API.Sync:Get("prof","Charlie Smith:ENGINEERING") ~= nil'), "professions survive a reload")
check(a2.eval('#AGGRESSION_API.Sync:All("summon")') >= 1, "summon history survives a reload")
check(a2.eval("AGGRESSION_API.char.lastTab") in ("professions", "attunements", "teams", "summons"), "last tab remembered")
a2.run("SlashCmdList.AGGRESSION('')")
check(a2.eval("AGGRESSION_API.UI.current") == a2.eval("AGGRESSION_API.char.lastTab"), "reopens on the last used tab")
a2.run("SlashCmdList.AGGRESSION('')")
check(a2.eval("AGGRESSION_API.UI.main:IsShown()") is False, "/agg again closes the window")
check(a2.eval("SLASH_AGGRESSION1") == "/agg" and a2.eval("SLASH_AGGRESSION2") is None, "only /agg is registered")
check(not errs(a2), "reloaded client has no errors %s" % errs(a2)[:2])

print("== compatibility")
a.run('AGGRESSION_API.Sync:Apply("attdef", {id="x", rv=1, name="old"}, "Bravo Smith")')
check(not errs(a), "data from older versions is ignored safely")
check(not errs(a) and not errs(b), "no runtime errors overall %s" % (errs(a) + errs(b))[:3])
print("\n%d failure(s)" % len(FAILS))
sys.exit(1 if FAILS else 0)
