import json, os
HERE = os.path.dirname(os.path.abspath(__file__))
import re
exec(open(os.path.join(HERE, 'consumes_src.py')).read())
IDS = {}
WH = json.load(open(os.path.join(HERE, 'wowhead_ids.json')))
CLASS_ORDER = ["WARRIOR","PALADIN","HUNTER","ROGUE","PRIEST","SHAMAN","MAGE","WARLOCK","DRUID"]
def slug(s): return re.sub(r'[^A-Z0-9]+','_',s.upper()).strip('_')
def q(s): return '"' + s.replace('\\','\\\\').replace('"','\\"') + '"'
out = []
out.append('''-- AGGRESSION :: Modules/ConsumesData.lua
-- Built-in raid consumable lists for every class and spec.
--
-- Source: the "Forever Raid Consumables" page the guild leader provided
-- (claude.ai/artifact/Qn3ZG8M9RASaw23VtSZpkV), read on 2026-12-09.
--   * Recommended items (the page's count is above 0) are mandatory (m = true) with that count.
--   * Items the page lists with a count of 0 (fight dependent, not measured, or no gain in the
--     page's simulation) are optional (m = false); note says why.
--   * Healer lists are the page's "usual healer kit" (healers are not simulated there).
--   * Prices, DPS values and other cost figures from the page are intentionally left out.
-- Item IDs and icon names (i / ic) come from Wowhead's WoW Forever database (wowhead.com/forever).
--
-- To change a list for the whole guild, officers can use Edit List in game. To change the
-- built-in lists, edit this file: one entry per spec, fields as below.
--   { n = name, i = item ID (optional), c = category, q = quantity, m = mandatory, note = text }
local _, ns = ...

-- Specs per class, in the page's order. Keys are used to save each member's ticks.
ns.ConsumesSpecs = {''')
for cls in CLASS_ORDER:
    specs = [s for (c,s) in SPECS if c == cls]
    out.append('    %s = { %s },' % (cls, ', '.join('{ key = %s, name = %s }' % (q(slug(s)), q(s)) for s in specs)))
out.append('}\n\nns.ConsumesDefaults = {')
for cls in CLASS_ORDER:
    for (c,s), items in SPECS.items():
        if c != cls: continue
        out.append('    [%s] = {' % q(cls + ':' + slug(s)))
        seen=set()
        for (cat,name,count,note) in items:
            assert name not in seen, (s,name); seen.add(name)
            parts = ['n = %s' % q(name)]
            wid, wic = WH[name]
            parts.append('i = %d' % wid)
            if wic: parts.append('ic = %s' % q(wic))
            parts += ['c = %s' % q(cat), 'q = %d' % count, 'm = %s' % ('true' if count > 0 else 'false')]
            if note: parts.append('note = %s' % q(note))
            out.append('        { %s },' % ', '.join(parts))
        out.append('    },')
out.append('}\n')
open(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'AGGRESSION', 'Modules', 'ConsumesData.lua'), 'w').write('\n'.join(out))
print(sum(len(v) for v in SPECS.values()), "entries")
