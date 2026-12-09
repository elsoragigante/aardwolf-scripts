-- Ported from aard-invclean 0.5.0 (tests/test_deep.lua), Session C. Setup:
-- tests/icglue.lua; data in aard-scripts-data; the inventory from the model
-- (seeded by the engine). Changed expectations are marked "Session C".
-- Deep scan, cache, rules and plan through the generated package script and
-- tests/fakemudlet.lua. The fake game answers with fixture 04 (inventory),
-- 01 (keyring), 02 (the bag) and an invdetails block per loot item: the six
-- captured in fixture 05, and synthetic blocks for the ten never captured.
local T = require("testlib")
local IG = require("icglue")
local F = require("ic_fixturedata")

local PROMPT = IG.PROMPT
local INV04 = T.fixture("04_post_hunt_listing.txt")

-- Synthetic headers for the loot items without a capture (format of fixture 05).
local SYNTHETIC = {
  [4001833297] = "4001833297|23|Armor|23|20|feet|magic, anti-evil, v3||||2|||5",
  [4001829149] = "4001829149|34|Armor|33|40|legs|magic, anti-evil, v3||||2|||20",
  [4001829151] = "4001829151|19|Armor|19|20|legs|magic, anti-evil, v3||||2|||10",
  [4001829152] = "4001829152|29|Armor|29|20|feet|magic, anti-evil, v3||||2|||5",
  [4001829153] = "4001829153|27|Armor|27|20|arms|magic, anti-evil, v3||||2|||5",
  [4001829154] = "4001829154|27|Armor|27|20|shield|magic, anti-evil, v3||||2|||0",
  [4001915200] = "4001915200|22|Armor|22|20|legs|magic, anti-evil, v3||||2|||10",
  [4001915201] = "4001915201|28|Armor|28|20|feet|magic, anti-evil, v3||||2|||5",
  [4001915202] = "4001915202|27|Armor|27|20|arms|magic, anti-evil, v3||||2|||5",
  [4001915203] = "4001915203|30|Armor|30|20|shield|magic, anti-evil, v3||||2|||0",
}

local function responses(inventoryText)
  local r = {
    ["invdata"] = (inventoryText or INV04) .. "\n" .. PROMPT,
    ["keyring data"] = T.fixture("01_batch_listing.txt") .. "\n" .. PROMPT,
    ["invdata 3887193971"] = T.fixture("02_batch_details.txt") .. "\n" .. PROMPT,
  }
  local blocks = F.blocks("05_loot_invdetails.txt")
  for id, h in pairs(SYNTHETIC) do blocks[id] = "{invdetails}\n{invheader}" .. h .. "\n{/invdetails}" end
  for id, block in pairs(blocks) do
    -- The opening tag shares the prompt's line, as in fixture 02.
    local responses_text = PROMPT .. block .. "\n" .. PROMPT
    r["invdetails " .. string.format("%.0f", id)] = responses_text
  end
  return r
end

-- Session C setup: tests/icglue.lua (no rules file: the template is written
-- on first use, as in the old tests; the home is reused for reloads).
local function home(name)
  local h = T.root .. "/build/test-ic-deep-" .. name
  os.execute('rm -rf "' .. h .. '"')
  return h
end

local function fresh(h, opts)
  local r = responses(opts and opts.inventory)
  local fm = IG.fresh("deep", { home = h, keepHome = true, rules = false,
    respond = function(cmd) return r[cmd] end })
  fm.r = r
  return fm
end

-- The echoed text without the Session 3 links ([keep], [sell these 2], ...);
-- links have their own tests (test_actions_glue.lua).
local function out(fm)
  local t = table.concat(fm.echoed)
  t = string.gsub(t, " %[mark all %d+ for disposal%]", "")
  t = string.gsub(t, " %[keep%]", "")
  t = string.gsub(t, " %[mark for disposal%]", "")
  t = string.gsub(t, " %[unmark%]", "")
  return t
end

local function deepSent(fm)
  local out = {}
  for _, cmd in ipairs(fm.sent) do
    local id = string.match(cmd, "^invdetails (%d+)$")
    if id then out[#out + 1] = tonumber(id) end
  end
  return out
end

local function cacheFile(h) return h .. "/aard-scripts-data/cache.lua" end

T.test("invclean deep: the 16 loot items, in order, paced, hidden, cached", function(c)
  local h = home("a")
  local fm = fresh(h)
  local times = {}
  local send = fm.env.send
  fm.env.send = function(cmd, echo)
    if string.find(cmd, "^invdetails") then times[#times + 1] = fm.now end
    return send(cmd, echo)
  end
  fm:input("invclean deep")
  fm:run()
  -- Session C: the model's seeding scan (eqdata too)
  c.eq(fm.sent[1], "invdata")
  c.eq(fm.sent[2], "eqdata")
  c.eq(fm.sent[3], "keyring data")
  c.eq(fm.sent[4], "invdata 3887193971")
  c.eq(deepSent(fm), F.LOOT, "the loot items, inventory order")
  for i = 2, #times do c.truthy(times[i] - times[i - 1] >= 0.15 - 1e-9, "paced " .. i) end
  local text = out(fm)
  c.truthy(string.find(text, "[invclean] deep scan: reading 16 items with invdetails (0 cached)\n", 1, true), "one progress line")
  c.truthy(string.find(text, "[invclean] deep scan done: 16 read, 0 cached, 16 needed details", 1, true), "done")
  c.eq(select(2, string.gsub(text, "deep scan:", "")), 1, "not one line per item")
  c.eq(fm.lostEcho, nil)
  -- Raw invdetails lines of the loot replies are gone from screen. Session C:
  -- the tag on the prompt's line takes the whole line while our read runs
  -- (aard-scripts 0.1.1; aard-invclean cut the tag and kept the prompt).
  -- (Fixture 02's own blocks, which arrive in the bag reply when nothing
  -- waits for them, stay.)
  local cut, hidden = 0, 0
  for i, s in ipairs(fm.screen) do
    if string.find(s.line, "^{invheader}400") or string.find(s.line, "^{statmod}") then
      c.eq(s.deleted, true, s.line)
      hidden = hidden + 1
    end
    if s.line == PROMPT .. "{invdetails}" and string.find(fm.screen[i + 1].line, "^{invheader}400") then
      c.eq(s.deleted, true, "Session C: the whole line")
      cut = cut + 1
    end
  end
  c.eq(cut, 16)
  c.truthy(hidden >= 16, "headers hidden")
  local cc = require("aard.ic_cache").load(cacheFile(h))
  c.eq(cc:count(), 16)
  c.eq(cc:get(F.row(F.inv04, F.ID.skirt)).score, 10)
  c.eq(fm:scriptTimers(), 0)
end)

T.test("the cache survives a reload; a changed level forces a refetch", function(c)
  local h = home("b")
  local fm = fresh(h)
  fm:input("invclean deep")
  fm:run()
  local fm2 = fresh(h)
  fm2:input("invclean deep")
  fm2:run()
  c.eq(deepSent(fm2), {}, "everything cached")
  c.truthy(string.find(out(fm2), "deep scan done: 0 read, 16 cached, 16 needed details", 1, true), "cached")
  fm2:input("invclean cache")
  c.truthy(string.find(out(fm2), "[invclean] cache: 16 items, " .. cacheFile(h), 1, true), "cache info")
  -- The skirt comes back at level 23 and renamed briefcase: both fetched again.
  local changed = string.gsub(INV04, "4001833296,,a businesslike skirt,22,", "4001833296,,a businesslike skirt,23,")
  changed = string.gsub(changed, "4001833299,,a fashionable briefcase,", "4001833299,,a smart briefcase,")
  local fm3 = fresh(h, { inventory = changed })
  fm3:input("invclean deep")
  fm3:run()
  c.eq(deepSent(fm3), { 4001833296, 4001833299 })
end)

T.test("a corrupt cache file is ignored, never a crash", function(c)
  local h = home("c")
  os.execute('mkdir -p "' .. h .. '/aard-scripts-data"')   -- Session C: the new data folder
  local f = assert(io.open(cacheFile(h), "w"))
  f:write("return { version = 1, entries = { [")
  f:close()
  local fm = fresh(h)
  fm:input("invclean cache")
  c.truthy(string.find(out(fm), "cache.lua unreadable, starting empty", 1, true), "warned")
  c.truthy(string.find(out(fm), "cache: 0 items", 1, true), "empty")
  fm:input("invclean deep")
  fm:run()
  c.eq(#deepSent(fm), 16)
  c.eq(require("aard.ic_cache").load(cacheFile(h)):count(), 16, "rewritten")
  fm:input("invclean cache clear")
  c.truthy(string.find(out(fm), "cache cleared", 1, true), "cleared")
  c.eq(io.open(cacheFile(h)), nil, "file removed")
  fm:input("invclean cache")
  c.truthy(string.find(out(fm), "cache: 0 items", 1, true), "empty after clear")
end)

T.test("deepMax stops and reports the remainder; rerunning continues", function(c)
  local h = home("d")
  local fm = fresh(h)
  fm.env.aard.config.deepMax = 5
  fm:input("invclean deep")
  fm:run()
  c.eq(#deepSent(fm), 5)
  c.truthy(string.find(out(fm),
    "11 items still need details (deepMax 5): rerun to continue, cached items are skipped", 1, true), "remainder")
  fm.sent = {}
  fm:input("invclean deep")
  fm:run()
  c.eq(deepSent(fm), { F.LOOT[6], F.LOOT[7], F.LOOT[8], F.LOOT[9], F.LOOT[10] }, "the next five")
  c.truthy(string.find(out(fm), "deep scan: reading 5 items with invdetails (5 cached)", 1, true), "continues")
  fm.env.aard.config.deepMax = 80
end)

T.test("invclean stop aborts a deep scan; what was read is cached", function(c)
  local h = home("e")
  local fm = fresh(h)
  fm:input("invclean deep")
  local guard = 0
  while #deepSent(fm) < 3 and guard < 1000 do
    fm:run(fm.now + 0.05)
    guard = guard + 1
  end
  fm:run(fm.now + 0.12)  -- the third reply arrives
  fm:input("invclean stop")
  local n = #fm.sent
  fm:run()
  c.eq(#fm.sent, n, "nothing sent after stop")
  c.truthy(string.find(out(fm), "[invclean] stopped (3 of 16 read and cached)", 1, true), out(fm))
  c.eq(require("aard.ic_cache").load(cacheFile(h)):count(), 3)
  c.eq(fm:scriptTimers(), 0)
  c.eq(fm.env.aard.ic.scanner:isRunning(), false)
end)

T.test("a deep timeout ends cleanly; the plan still prints, missing items UNKNOWN", function(c)
  local h = home("f")
  local fm = fresh(h)
  fm.r["invdetails 4001833297"] = nil
  fm:input("invclean plan")
  fm:run()
  local text = out(fm)
  c.eq(#deepSent(fm), 3, "stopped at the silent item")
  c.truthy(string.find(text, "note: deep scan timeout after 2 of 16: rerun to continue", 1, true), "note")
  c.truthy(string.find(text, "note: invdetails 4001833297: timeout", 1, true), "which")
  c.truthy(string.find(text, "UNKNOWN (no details yet) (14)", 1, true), "unknowns")
  c.truthy(string.find(text, "  a pair of high-heeled shoes x3  (no details)", 1, true), "collapsed")
  c.eq(fm:scriptTimers(), 0)
end)

T.test("invclean plan on fixture 04: sections, level, no raw tags", function(c)
  local h = home("g")
  local fm = fresh(h)
  fm:gmcpStatus(28)
  fm:input("invclean plan")
  fm:run()
  local text = out(fm)
  c.truthy(string.find(text, "created " .. h .. "/aard-scripts-data/rules.lua from the template", 1, true), "template")
  c.truthy(string.find(text, "\nSELL (0)\n", 1, true), "nothing sold by default")
  c.truthy(string.find(text, "\nMARKED FOR DISPOSAL (0)\n", 1, true), "nothing disposed")
  c.truthy(string.find(text, "\nGEAR (compare with eqcheck first) (15)\n", 1, true), "gear")
  c.truthy(string.find(text, "  a businesslike skirt x2  legs  lvl 22  score 10\n", 1, true), "skirts x2")
  c.truthy(string.find(text, "  a suit jacket  torso  lvl 33  score 30  (above your level)\n", 1, true), "above")
  c.truthy(string.find(text, "  a pair of high-heeled shoes  feet  lvl 28  score 5\n", 1, true), "28 not above")
  c.truthy(string.find(text, "\nREVIEW (1)\n  a bright red ball  Trash\n", 1, true), "ball")
  c.truthy(string.find(text, "\nUNKNOWN (no details yet) (0)\n", 1, true), "all known")
  c.truthy(string.find(text, "\nCONSUMABLE (8): Griffon's Blood", 1, true)
    or string.find(text, "\nCONSUMABLE (8): (!(Griffon's Blood)!)", 1, true), "consumables")
  c.truthy(string.find(text, "\nPROTECTED (2): Aylorian Academy canoe, Vladia's Shopping Bag\n", 1, true), "protected")
  c.truthy(string.find(text, "\nKEPT (2): Daily Blessing Campaign Reset Token, Daily Blessing Reset Token\n", 1, true), "kept")
  c.truthy(string.find(text, "\nIn bags (not planned): 6 items\n", 1, true), "bags")
  c.truthy(string.find(text, "Totals: SELL 0, GEAR 15, REVIEW 1, REFUSED 0, UNKNOWN 0, MARKED 0, OWNED 0, CONSUMABLE 8, PROTECTED 2, KEPT 2", 1, true), "totals")
  c.truthy(string.find(text, "Read-only: the plan sent nothing but invdata/keyring/invdetails.", 1, true), "footer")
  for _, bad in ipairs({ "{invdata", "{invdetails", "{invheader", "{keyring", "sell all" }) do
    c.eq(string.find(text, bad, 1, true), nil, bad)
  end
  c.eq(fm.lostEcho, nil)
  -- Without GMCP nothing is said about levels.
  local fm2 = fresh(h)
  fm2.env.gmcp = nil
  fm2:input("invclean plan")
  fm2:run()
  c.eq(string.find(out(fm2), "above your level", 1, true), nil)
  c.eq(#deepSent(fm2), 0, "second plan uses the cache")
end)

T.test("rules: template, edits, a broken file falls back in one line", function(c)
  local h = home("h")
  local fm = fresh(h)
  fm:input("invclean rules")
  local path = h .. "/aard-scripts-data/rules.lua"
  local text = out(fm)
  c.truthy(string.find(text, "[invclean] rules file: " .. path, 1, true), "path")
  c.truthy(string.find(text, '[invclean]   protectNames: "fishing permit", "entry pass", "Pet Store Employee ID Card", "Newbie Guide", "portal", "school bus"', 1, true), "summary")
  local f = assert(io.open(path, "r"))
  local template = f:read("*a")
  f:close()
  c.eq(template, require("aard.ic_rules").TEMPLATE)

  local function writeRules(s)
    local w = assert(io.open(path, "w"))
    w:write(s)
    w:close()
  end
  writeRules('return { sellNames = { "skirt" }, sellTypes = { 10 } }')
  fm:input("invclean plan")
  fm:run()
  text = out(fm)
  c.truthy(string.find(text, "\nSELL (4)\n  a bright red ball  lvl 3  list value 3  (sellTypes Trash)\n", 1, true), "ball sold")
  c.truthy(string.find(text, "  a businesslike skirt x2  lvl 22  list value 22  (sellNames 'skirt')\n", 1, true), "skirts sold")
  c.truthy(string.find(text, "list value", 1, true), "label")

  writeRules('return { sellNames = { "skirt" ')
  fm.echoed = {}
  fm:input("invclean plan")
  fm:run()
  text = out(fm)
  local msg = string.match(text, "%[invclean%] (rules%.lua has an error, using defaults: [^\n]*)\n")
  c.truthy(msg, "one-line message")
  c.truthy(string.find(text, "\nSELL (0)\n", 1, true), "defaults used")
  c.truthy(string.find(text, "Read-only: the plan", 1, true), "plan still printed")

  writeRules('return { gearPolicy = "everything" }')
  fm.echoed = {}
  fm:input("invclean rules")
  c.truthy(string.find(out(fm), 'rules.lua: gearPolicy must be "review" or "sell"; using defaults', 1, true), "wrong value")
end)
