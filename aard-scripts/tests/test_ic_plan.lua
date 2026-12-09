-- Ported from aard-invclean 0.5.0 (tests/test_plan.lua), Session C: requires renamed
-- (invclean.<x> -> aard.ic_<x>, itemdata/colors -> aard's); setup and expectations unchanged unless marked "Session C".
-- invclean.cache and invclean.plan: cache round trip, stale entries, corrupt
-- files; deep-scan selection; the plan model and its golden text.
local T = require("testlib")
local cache = require("aard.ic_cache")
local plan = require("aard.ic_plan")
local rules = require("aard.ic_rules")
local itemdata = require("aard.itemdata")
local invdetails = require("aard.ic_invdetails")
local F = require("ic_fixturedata")

local ID = F.ID
local dir = T.root .. "/build/test-cache"
os.execute('rm -rf "' .. dir .. '" && mkdir -p "' .. dir .. '"')

T.test("cache: put/get, stale on name/level/type change, save and load", function(c)
  local cc = cache.new()
  local skirt = F.row(F.inv04, ID.skirt)
  cc:put(skirt, F.details[ID.skirt], 100)
  c.eq(cc:get(skirt).score, 10)
  c.eq(cc:get(skirt).flagSet.magic, true)
  c.eq(cc:get(F.with(skirt, { level = 23 })), nil, "level changed")
  c.eq(cc:get(F.with(skirt, { name = "a skirt" })), nil, "name changed")
  c.eq(cc:get(F.with(skirt, { type = 6 })), nil, "type changed")
  c.eq(cc:get(F.row(F.inv04, ID.blouse)), nil, "not cached")
  local token = F.row(F.inv04, ID.campaignToken)
  cc:put(token, F.details[ID.campaignToken], 200)
  local path = dir .. "/cache.lua"
  c.eq(cc:save(path, 300), true)
  local loaded, warn = cache.load(path)
  c.eq(warn, nil)
  c.eq(loaded:count(), 2)
  c.eq(loaded.saved, 300)
  c.eq(loaded:get(skirt).wearloc, "legs")
  c.eq(loaded:get(skirt).stats, { Intelligence = 1, Mana = 5 })
  c.eq(loaded:get(token).owner, "Redmond")
  c.eq(loaded:get(token).flagSet["burn-proof"], true)
  c.eq(loaded.entries["3997374231"].fetched, 200, "id stored in full")
  c.eq({ loaded:span() }, { 100, 200 })
end)

T.test("cache: missing, corrupt, hostile and wrong-shape files give an empty cache", function(c)
  local function write(name, s)
    local f = assert(io.open(dir .. "/" .. name, "w"))
    f:write(s)
    f:close()
    return dir .. "/" .. name
  end
  local cc, warn = cache.load(dir .. "/none.lua")
  c.eq(cc:count(), 0)
  c.eq(warn, nil, "missing is not an error")
  for _, body in ipairs({ "return {", "\0\1\2garbage", "os.exit(1)", "error('x')",
    "return 42", "return { version = 99, entries = {} }", "return { version = 1, entries = 'x' }" }) do
    local cx, w = cache.load(write("bad.lua", body))
    c.eq(cx:count(), 0, body)
    c.truthy(w and string.find(w, "starting empty", 1, true), body .. " -> " .. tostring(w))
  end
  local cx, w = cache.load(write("partial.lua",
    'return { version = 1, entries = { ["1"] = { name = "x", level = 1, type = 7, details = {} }, ["2"] = 5 } }'))
  c.eq(cx:count(), 1)
  c.truthy(w and string.find(w, "1 bad entry ignored", 1, true), tostring(w))
end)

T.test("select: needed items minus cached, capped at max", function(c)
  local r = rules.defaults()
  local s = plan.select(F.inv04, r, cache.new(), 80)
  c.eq(s.needed, 16)
  c.eq(#s.fetch, 16)
  c.eq(s.left, 0)
  local cc = cache.new()
  cc:put(F.row(F.inv04, ID.ball), F.details[ID.ball], 1)
  cc:put(F.row(F.inv04, ID.skirt), F.details[ID.skirt], 1)
  s = plan.select(F.inv04, r, cc, 5)
  c.eq(s.cached, 2)
  c.eq(#s.fetch, 5)
  c.eq(s.left, 9)
  c.eq(s.fetch[1].id, 4001833297, "inventory order, cached ball and skirt skipped")
end)

-- A small constructed scan for the golden text.
local function rowsOf(lines)
  local out = {}
  for _, l in ipairs(lines) do out[#out + 1] = assert(itemdata.parseLine(l), l) end
  return out
end

local function constructed()
  local inv = rowsOf({
    "11,,a bright red ball,3,10,0,-1,-1",
    "12,,a businesslike skirt,22,7,0,-1,-1",
    "13,,a businesslike skirt,22,7,0,-1,-1",
    "14,,a businesslike skirt,19,7,0,-1,-1",
    "15,,training boots,1,7,0,-1,-1",
    "16,,a gilded helm,40,7,0,-1,-1",
    "17,,a mystery box,5,6,0,-1,-1",
    "18,,suit pants,34,7,0,-1,-1",
    "19,H,Academy Healing Potion,1,8,0,-1,-1",
    "20,H,Academy Healing Potion,1,8,0,-1,-1",
    "21,,Master of Riddles,1,14,0,-1,-1",
    "22,,Black Lotus,1,8,0,-1,-1",
    "23,,a pill,1,19,0,-1,-1",
    "24,GH,Vladia's Shopping Bag,1,11,0,-1,-1",
    "25,NK,Daily Blessing Reset Token,1,6,1,-1,-1",
  })
  local d = {}
  for _, h in ipairs({
    "11|3|Trash|3|20||v3|||||||0",
    "12|22|Armor|22|20|legs|magic|||||||10",
    "13|22|Armor|22|20|legs|magic|||||||10",
    "14|19|Armor|19|20|legs|magic|||||||10",
    "15|1|Armor|0|1|feet|nosell|||||||10",
    "16|40|Armor|40|5|head|magic|Someone|||||||12",
    "17|5|Treasure|0|1||v3|||||||0",
  }) do
    local item = invdetails.parseBlock({ "{invheader}" .. h })
    d[item.id] = item
  end
  local bag = rowsOf({ "31,,a fishing permit,10,10,0,-1,-1", "32,,an entry pass,1,10,0,-1,-1" })
  for _, b in ipairs(bag) do b.containerId = 24 end
  return {
    status = "ok", inventory = inv, errors = {},
    keys = rowsOf({ "41,,a small golden key,1,13,0,-1,1194215" }),
    containers = { { item = inv[14], status = "ok", items = bag } },
  }, d
end

local GOLDEN = {
  "invclean plan (read-only)",
  "SELL (1)",
  "  a bright red ball  lvl 3  list value 3  (sellTypes Trash)",
  "GEAR (compare with eqcheck first) (3)",
  "  a businesslike skirt x2  legs  lvl 22  score 10",
  "  a businesslike skirt  legs  lvl 19  score 10",
  "REVIEW (0)",
  "REFUSED (a shop was not interested; another may buy) (0)",
  "UNKNOWN (no details yet) (1)",
  "  suit pants  (no details)",
  "MARKED FOR DISPOSAL (2)",
  "  training boots  (nosell)",
  "  a mystery box  (value 0)",
  "OWNED (needs destroy, by hand only) (1)",
  "  a gilded helm  owner Someone",
  "CONSUMABLE (5): Academy Healing Potion x2, Master of Riddles, Black Lotus, ...",
  "PROTECTED (1): Vladia's Shopping Bag",
  "KEPT (1): Daily Blessing Reset Token",
  "In bags (not planned): 2 items",
  "  Trash (2)",
  "    a fishing permit lvl 10",
  "    an entry pass",
  "Keys on the keyring (not planned): 1",
  "Totals: SELL 1, GEAR 3, REVIEW 0, REFUSED 0, UNKNOWN 1, MARKED 2, OWNED 1, CONSUMABLE 5, PROTECTED 1, KEPT 1",
  "Read-only: the plan sent nothing but invdata/keyring/invdetails. Links act only when clicked.",
}

-- Strip anything that looks like a color code before comparing.
local function stripCodes(lines)
  local out = {}
  for i, l in ipairs(lines) do
    out[i] = (string.gsub(string.gsub(l, "\27%[[%d;]*m", ""), "@x%d%d?%d?", ""))
  end
  return out
end

T.test("plan: golden text for a constructed input", function(c)
  local scan, d = constructed()
  local model = plan.model(scan, { rules = (function()
      local r = rules.defaults(); r.sellTypes = { 10 }; return r end)(),
    lookup = function(item) return d[item.id] end, level = 41 })
  c.eq(stripCodes(plan.plain(plan.build(model))), GOLDEN)
  c.eq(model.counts.GEAR, 3)
  c.eq(model.sections.GEAR[1].ids, { 12, 13 })
end)

T.test("plan: 'all' expands the summary sections; above your level; notes", function(c)
  local scan, d = constructed()
  local model = plan.model(scan, { lookup = function(item) return d[item.id] end, level = 20,
    deepNotes = { "3 items still need details" } })
  local text = stripCodes(plan.plain(plan.build(model, { all = true })))
  local joined = table.concat(text, "\n")
  c.truthy(string.find(joined, "\nCONSUMABLE (5)\n  Academy Healing Potion x2  (type Potion)\n", 1, true), "expanded")
  c.truthy(string.find(joined, "\n  a pill  (type Pill)\n", 1, true), "fifth consumable")
  c.truthy(string.find(joined, "\nKEPT (1)\n  Daily Blessing Reset Token  (kept)\n", 1, true), "kept expanded")
  c.truthy(string.find(joined, "a businesslike skirt x2  legs  lvl 22  score 10  (above your level)", 1, true), "above")
  c.truthy(not string.find(joined, "lvl 19  score 10  (above", 1, true), "19 is not above 20")
  c.truthy(string.find(joined, "\nREVIEW (1)\n  a bright red ball  Trash\n", 1, true), "ball under REVIEW by default")
  c.truthy(string.find(joined, "note: 3 items still need details", 1, true), "note")
  local none = stripCodes(plan.plain(plan.build(plan.model(scan, { lookup = function(item) return d[item.id] end }))))
  c.truthy(not string.find(table.concat(none, "\n"), "above your level", 1, true), "no level: nothing said")
end)

T.test("plan: no command suggestions, no raw tags", function(c)
  local scan, d = constructed()
  local text = table.concat(plan.plain(plan.build(plan.model(scan,
    { lookup = function(item) return d[item.id] end }), { all = true })), "\n")
  for _, bad in ipairs({ "sell all", "drop all", "sell ", "{invdata", "{invdetails", "{invheader" }) do
    c.eq(string.find(text, bad, 1, true), nil, bad)
  end
end)

-- Session 3: the plan with links. Links are segments with `link`; plain()
-- shows them as their label ([keep], [sell these 1]).
local W = require("ic_actionworld")

local GOLDEN_LINKS = {
  "invclean plan (read-only)",
  "[clean up: sell everything eligible]  [dispose marked (3)]",
  "The loop: [keep] what you want, clean up at a shop (sells only), mark what shops refuse, then dispose of the marked items in one go.",
  "SELL (1)",
  "  a bright red ball  lvl 3  list value 3  (sellTypes Trash) [keep] [mark for disposal]",
  "GEAR (compare with eqcheck first) (1)",
  "  a businesslike skirt  legs  lvl 22  score 10  (above your level) [keep] [mark for disposal]",
  "REVIEW (0)",
  "REFUSED (a shop was not interested; another may buy) (1) [mark all 1 for disposal]",
  "  a silver ring  refused by Xena, 2 h ago [keep] [mark for disposal]",
  "UNKNOWN (no details yet) (1)",
  "  suit pants  (no details) [keep]",
  "MARKED FOR DISPOSAL (3)",
  "  a businesslike skirt  (user) [unmark] [keep]",
  "  Aylorian Academy training boots  (nosell) [keep]",
  "  a mystery box  (value 0) [keep]",
  "OWNED (needs destroy, by hand only) (1)",
  "  a gilded helm  owner Someone",
  "CONSUMABLE (1): Academy Healing Potion",
  "PROTECTED (4): Vladia's Shopping Bag, a rare gem, a held orb, ...",
  "KEPT (1): Daily Blessing Reset Token",
  "In bags (not planned): 1 item",
  "  Treasure (1)",
  "    a lost earring lvl 5",
  "Keys on the keyring (not planned): 0",
  "Totals: SELL 1, GEAR 1, REVIEW 0, REFUSED 1, UNKNOWN 1, MARKED 3, OWNED 1, CONSUMABLE 1, PROTECTED 4, KEPT 1",
  "Read-only: the plan sent nothing but invdata/keyring/invdetails. Links act only when clicked.",
}

local MARKS = {
  ["4100000029"] = { kind = "refused", reason = "refused by Xena", keeper = "Xena", time = 1000 },
  ["4100000013"] = { kind = "dispose", reason = "user" },
}

local function linkModel(marks, cleanGear)
  local ctx = W.ctx()
  return plan.model(W.scan(), { rules = ctx.rules, lookup = ctx.lookup, level = 20, marks = marks,
    now = 1000 + 7300, cleanGear = cleanGear })
end

T.test("plan with links: golden text", function(c)
  c.eq(stripCodes(plan.plain(plan.build(linkModel(MARKS), { links = true }))), GOLDEN_LINKS)
  -- Without links there are none.
  local text = table.concat(plan.plain(plan.build(linkModel(MARKS))), "\n")
  c.eq(string.find(text, "[", 1, true), nil)
end)

T.test("plan with links: targets, one item per link, none for OWNED/PROTECTED/CONSUMABLE/KEPT", function(c)
  local model = linkModel(MARKS)
  local links = {}
  for _, line in ipairs(plan.build(model, { links = true, all = true })) do
    for _, sg in ipairs(line) do
      if sg.link then
        links[#links + 1] = sg.link.batch and ("batch " .. sg.link.batch) or (sg.link.kind .. " " .. sg.link.id)
      end
    end
  end
  c.eq(links, { "batch clean", "batch dispose", "keep 4100000011", "mark 4100000011",
    "keep 4100000012", "mark 4100000012", "batch markall", "keep 4100000029", "mark 4100000029",
    "keep 4100000018", "unmark 4100000013", "keep 4100000013", "keep 4100000015", "keep 4100000017" })
  c.eq(model.batch, { clean = 3, dispose = 3, markall = 1 })
  c.eq(linkModel(MARKS, false).batch.clean, 2, "cleanGear false")
  c.eq(model.index["4100000016"].name, "a gilded helm", "index holds every top-level item")
  c.eq(model.index["4100000031"], nil, "never bag contents")
  -- `only`: just the REFUSED section with its links.
  c.eq(stripCodes(plan.plain(plan.build(model, { links = true, only = { "REFUSED" } }))), {
    "REFUSED (a shop was not interested; another may buy) (1) [mark all 1 for disposal]",
    "  a silver ring  refused by Xena, 2 h ago [keep] [mark for disposal]" })
end)
