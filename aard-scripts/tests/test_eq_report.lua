local T = require("testlib")
local analyze = require("aard.eq_analyze")
local report = require("aard.eq_report")
local scanfixture = require("eqscanfixture")

local FOOTER = "Scores use your compare settings (compare set all)."

T.test("snapshot: the fixtures' report, shield worn: second is skipped", function(c)
  local scan = scanfixture.build()
  local lines = report.plain(report.build(analyze.analyze(scan, {}), scan, nil, {}))
  c.eq(lines, {
    "eqcheck",
    "Upgrades (1)",
    "  body     Neophyte's Glyph-woven Shirt (10) -> a constable badge (lvl 17) (35)  +25  4000199195",
    "Empty slots",
    "  medal2, medal3, medal4: nothing you carry fits (from compare medal1)",
    "  second: skipped (a shield is worn; dual wield would remove it)",
    "Not checked: above (no compare table). Type 'eqcheck deep' to look them up with invdetails.",
    FOOTER,
  })
end)

T.test("snapshot: the fixtures' report without shield and held item", function(c)
  local scan = scanfixture.build{ offhandFree = true }
  local lines = report.plain(report.build(analyze.analyze(scan, {}), scan, nil, {}))
  c.eq(lines, {
    "eqcheck",
    "Upgrades (1)",
    "  body     Neophyte's Glyph-woven Shirt (10) -> a constable badge (lvl 17) (35)  +25  4000199195",
    "Empty slots",
    "  medal2, medal3, medal4: nothing you carry fits (from compare medal1)",
    "  second (from compare wielded):",
    "      an ethereal blade (lvl 24) (122)  4000257236",
    "      Ego Crusher (lvl 22) (112)  3997755035",
    "      a Taureathean Battle Mace (lvl 20) (104)  3998886115",
    "Not checked: shield, hold, above (no compare table). Type 'eqcheck deep' to look them up with invdetails.",
    FOOTER,
  })
end)

T.test("snapshot: with eqcheck deep results and a scan error", function(c)
  local scan = scanfixture.build{ offhandFree = true }
  scan.errors = { "compare head: timeout" }
  local d = { status = "ok", total = 34, done = 34, fromCache = 4, tooHigh = 0, errors = {},
    found = { { flag = "above", slots = { "above" }, items = {
      { id = 4000257235, name = "x", level = 24, score = 7, warnings = { "anti-good" } },
    } } } }
  local lines = report.plain(report.build(analyze.analyze(scan, {}), scan, d, {}))
  c.eq({ lines[10], lines[11], lines[12], lines[13], lines[14] }, {
    "  above (from invdetails):",
    "      an ethereal headpiece (lvl 24) (7) !anti-good  4000257235",
    "eqcheck deep: ok, 34 of 34 items looked up (4 from cache), level unknown: not filtered",
    "scan error: compare head: timeout",
    FOOTER,
  })
  d.level, d.tooHigh = 25, 2
  d.found[1].items = {}
  lines = report.plain(report.build(analyze.analyze(scan, {}), scan, d, {}))
  c.eq(lines[10], "  above: nothing you carry fits (invdetails)")
  c.eq(lines[11], "eqcheck deep: ok, 34 of 34 items looked up (4 from cache), level 25: 2 items above it skipped")
end)

T.test("nothing found: one clear line", function(c)
  local a = { upgrades = {}, empties = { { flag = "medal", slots = { "medal2" }, from = "medal1",
    status = "none", candidates = {} } }, unchecked = {} }
  local lines = report.plain(report.build(a, {}, nil, {}))
  c.eq(lines, {
    "eqcheck",
    "No upgrades: nothing you carry beats what you wear or fits an empty slot.",
    FOOTER,
  })
end)

T.test("full names come from eqdata/invdata, not the cut-off compare name", function(c)
  local scan = scanfixture.build()
  local a = { upgrades = { {
    slot = "neck1", paired = true, gain = 5,
    worn = { id = 3887177832, name = "Aylorian Academy training cloa", score = 20 },
    item = { id = 3999840769, name = "(Polished) The Amulet of Rolac", score = 25 },
  } }, empties = {}, unchecked = {} }
  local line = report.plain(report.build(a, scan, nil, {}))[3]
  c.eq(line, "  neck1    Aylorian Academy training cloak (20) -> (Polished) The Amulet of Rolack (25)  +5  3999840769")
end)

T.test("links: off by default; on, a [wear] link that names the slot only when paired", function(c)
  local scan = scanfixture.build()
  local a = analyze.analyze(scan, {})
  local function links(cfg)
    local out = {}
    for _, line in ipairs(report.build(a, scan, nil, cfg)) do
      for _, s in ipairs(line) do
        if s.link then out[#out + 1] = s end
      end
    end
    return out
  end
  c.eq(#links({}), 0)
  local l = links({ links = true })
  c.eq(#l, 1)
  c.eq(l[1].text, "[wear]")
  c.eq(l[1].link, "wear 4000199195")
  c.eq(l[1].hint, "Click to send: wear 4000199195")
  c.eq(report.wearCommand({ slot = "neck2", paired = true, item = { id = 7 } }), "wear 7 neck2")
end)

T.test("every segment has text and a color", function(c)
  local scan = scanfixture.build()
  for _, line in ipairs(report.build(analyze.analyze(scan, {}), scan, nil, { links = true })) do
    for _, s in ipairs(line) do
      c.truthy(type(s.text) == "string" and type(s.color) == "string", "segment")
    end
  end
end)

T.test("duplicates: one line with xN; all ids shown, or in the link's hover text", function(c)
  local item = { id = 11, ids = { 11, 12 }, count = 2, name = "a make-shift shield", level = 24, score = 30 }
  local a = { upgrades = { { slot = "shield", gain = 20, worn = { id = 9, name = "a buckler", score = 10 },
    item = item } },
    empties = { { flag = "medal", slots = { "medal2" }, from = "medal1", status = "ok",
      candidates = { { id = 21, ids = { 21, 22, 23 }, count = 3, name = "a medal", level = 5, score = 4 } } } },
    unchecked = {} }
  local lines = report.plain(report.build(a, {}, nil, {}))
  c.eq(lines[3], "  shield   a buckler (10) -> a make-shift shield (lvl 24) (30) x2  +20  11, 12")
  c.eq(lines[6], "      a medal (lvl 5) (4) x3  21, 22, 23")
  local built = report.build(a, {}, nil, { links = true })
  c.eq(report.plain(built)[3], "  shield   a buckler (10) -> a make-shift shield (lvl 24) (30) x2  +20  11  [wear]")
  local link
  for _, s in ipairs(built[3]) do if s.link then link = s end end
  c.eq(link.link, "wear 11")
  c.eq(link.hint, "Click to send: wear 11 (2 identical: 11, 12)")
end)
