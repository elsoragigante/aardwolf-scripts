-- Ported from aard-invclean 0.5.0 (tests/test_actions.lua), Session C: requires renamed
-- (invclean.<x> -> aard.ic_<x>, itemdata/colors -> aard's); setup and expectations unchanged unless marked "Session C".
-- invclean.actions: the command builder and allowlist, the category matrix,
-- revalidation, reply judging, and pending batches (pure, no Mudlet).
local T = require("testlib")
local actions = require("aard.ic_actions")
local classify = require("aard.ic_classify")
local W = require("ic_actionworld")

local ID = W.ID

-- The eight command forms: the four read-only ones and the four by-id ones.
local GOOD = { "invdata", "invdata 3887193971", "keyring data", "invdetails 4001833296",
  "sell 4001833296", "keep 4001833296", "drop 3887166067", "sacrifice 3887166067" }
local BAD = { "sell all", "drop all", "sacrifice all", "keep all", "sell boots", "drop boots",
  "sacrifice boots", "sac 3887166067", "destroy 3887166067", "destroy boots", "confirm",
  "destroy 3887166067 confirm", "unkeep 4001833296", "get all bag", "get 1 3887193971",
  "put 1 3887193971", "give 1 bob", "junk 1", "sell all.4001833296", "sell 2.4001833296",
  "sell 4001833296 ", " sell 4001833296", "sell  4001833296", "sell 4001833296\n",
  "sell 4001833296;sell all", "sell 4001833296\nsell all", "sell 1 2", "sell -1", "sell +1",
  "sell 1e9", "sell 0x10", "SELL 4001833296", "Sell 4001833296", "sell", "sell ",
  "sell 1234567890123456", "keepall 1", "selling 1", "invdata;sell all", "", nil, 42, {} }

T.test("allowlist: exactly the eight forms", function(c)
  for _, cmd in ipairs(GOOD) do c.eq(actions.isAllowed(cmd), true, cmd) end
  for i = 1, #BAD + 2 do
    local cmd = BAD[i]
    c.eq(actions.isAllowed(cmd), false, tostring(cmd))
    c.eq(actions.isMutating(cmd), false, tostring(cmd))
  end
  c.eq(actions.isMutating("invdata"), false, "read-only is not mutating")
  local kinds = {}
  for k in pairs(actions.MUTATING) do kinds[#kinds + 1] = k end
  table.sort(kinds)
  c.eq(kinds, { "drop", "keep", "sacrifice", "sell" })
end)

T.test("build: the only way to make a mutating command; ids digits only", function(c)
  c.eq(actions.build("sell", 4001833296), "sell 4001833296", "number above 2^31")
  c.eq(actions.build("keep", "4001833296"), "keep 4001833296")
  c.eq(actions.build("drop", 3887166067), "drop 3887166067")
  c.eq(actions.build("sacrifice", 3887166067), "sacrifice 3887166067")
  for _, kind in ipairs({ "destroy", "unkeep", "get", "put", "give", "confirm", "dispose",
    "Sell", "sell all", "", 1 }) do
    c.eq(actions.build(kind, 4001833296), nil, tostring(kind))
  end
  local nan = 0 / 0
  for _, id in ipairs({ "all", "all.4001833296", "2.4001833296", "boots", "1 2", "1;drop 2", "1\n",
    "-1", "1.5", "", " 1", "1 ", -1, 0, 1.5, nan, 1 / 0, 2 ^ 60, "1234567890123456", true }) do
    c.eq(actions.build("sell", id), nil, tostring(id))
  end
  c.eq(actions.build("sell", nil), nil, "nil id")
  -- Whatever goes in, what comes out is allowed or nothing.
  for _, kind in ipairs({ "sell", "keep", "drop", "sacrifice", "destroy" }) do
    for _, id in ipairs({ 1, 99, "007", "x", 4001915203 }) do
      local cmd = actions.build(kind, id)
      if cmd then c.eq(actions.isMutating(cmd), true, cmd) end
    end
  end
end)

---------------------------------------------------------------------------
-- Category matrix (0.4.0: MARKED and REFUSED).

local function verdictOf(scanResult, ctx, id)
  local item = W.row(scanResult, id)
  local details = ctx.lookup(item)
  return item, details, actions.verdict(item, details, ctx)
end

local function key(id) return string.format("%.0f", id) end
local function refusedMark(name, id)
  return { kind = "refused", reason = "refused by Xena", keeper = "Xena", time = 100, name = name }
end
-- The world plus: the ring refused by Xena, the skirt2 marked by the user.
local function marksCtx()
  return W.ctx{ marks = {
    [key(ID.ring)] = refusedMark("a silver ring"),
    [key(ID.skirt2)] = { kind = "dispose", reason = "user", name = "a businesslike skirt" },
  } }
end

T.test("world: each item lands in the intended category", function(c)
  local s, ctx = W.scan(), marksCtx()
  local want = {
    ball = "SELL", skirt = "GEAR", skirt2 = "MARKED", boots = "MARKED", helm = "OWNED", box = "MARKED",
    pants = "UNKNOWN", potion = "CONSUMABLE", bag = "PROTECTED", token = "KEPT", gem = "PROTECTED",
    orb = "PROTECTED", permit = "PROTECTED", ring = "REFUSED",
  }
  for name, cat in pairs(want) do
    local _, _, v = verdictOf(s, ctx, ID[name])
    c.eq(v.category, cat, name)
  end
  local _, _, v = verdictOf(s, ctx, ID.boots)
  c.eq({ v.reason, v.auto }, { "nosell", true })
  _, _, v = verdictOf(s, ctx, ID.box)
  c.eq({ v.reason, v.auto }, { "value 0", true })
  _, _, v = verdictOf(s, ctx, ID.skirt2)
  c.eq({ v.reason, v.manual }, { "user", true })
end)

-- allowed[kind] per item.
local MATRIX = {
  ball   = { keep = true,  sell = true,  dispose = false, mark = true,  unmark = false },  -- SELL
  skirt  = { keep = true,  sell = true,  dispose = false, mark = true,  unmark = false },  -- GEAR
  ring   = { keep = true,  sell = true,  dispose = false, mark = true,  unmark = false },  -- REFUSED
  skirt2 = { keep = true,  sell = false, dispose = true,  mark = false, unmark = true  },  -- MARKED user
  boots  = { keep = true,  sell = false, dispose = true,  mark = false, unmark = false },  -- MARKED nosell
  box    = { keep = true,  sell = false, dispose = true,  mark = false, unmark = false },  -- MARKED value 0
  pants  = { keep = true,  sell = false, dispose = false, mark = false, unmark = false },  -- UNKNOWN
  potion = { keep = true,  sell = false, dispose = false, mark = false, unmark = false },  -- CONSUMABLE (nosell!)
  bag    = { keep = true,  sell = false, dispose = false, mark = false, unmark = false },  -- PROTECTED type
  gem    = { keep = true,  sell = false, dispose = false, mark = false, unmark = false },  -- PROTECTED unique
  orb    = { keep = true,  sell = false, dispose = false, mark = false, unmark = false },  -- PROTECTED held
  permit = { keep = true,  sell = false, dispose = false, mark = false, unmark = false },  -- PROTECTED name
  helm   = { keep = false, sell = false, dispose = false, mark = false, unmark = false },  -- OWNED: never
  token  = { keep = false, sell = false, dispose = false, mark = false, unmark = false },  -- KEPT
}

T.test("category matrix: action x category", function(c)
  local s, ctx = W.scan(), marksCtx()
  for name, want in pairs(MATRIX) do
    local item, details, v = verdictOf(s, ctx, ID[name])
    for kind, expected in pairs(want) do
      local ok, why = actions.check(kind, item, details, v)
      c.eq(ok == true, expected, name .. " " .. kind .. " (" .. v.category .. ", " .. tostring(why) .. ")")
    end
    c.eq(actions.allowedSet(item, details, v), want, name .. " allowedSet")
  end
end)

T.test("matrix edges: forged verdicts cannot override details, flags or the row", function(c)
  local s, ctx = W.scan(), W.ctx()
  local boots, d = verdictOf(s, ctx, ID.boots)
  for _, cat in ipairs({ "SELL", "GEAR", "REVIEW", "REFUSED" }) do
    c.eq(actions.check("sell", boots, d, { category = cat }), false, cat .. " nosell never sold")
  end
  local box, bd = verdictOf(s, ctx, ID.box)
  c.eq(actions.check("sell", box, bd, { category = "SELL" }), false, "value 0 never sold")
  local skirt = W.row(s, ID.skirt)
  c.eq(actions.check("sell", skirt, nil, { category = "SELL" }), false, "no details: no sell")
  c.eq(actions.check("dispose", skirt, nil, { category = "MARKED" }), false, "no details: no dispose")
  c.eq(actions.check("mark", skirt, nil, { category = "GEAR" }), false, "no details: no mark")
  local gem, gd = verdictOf(s, ctx, ID.gem)
  c.eq(actions.check("dispose", gem, gd, { category = "MARKED" }), false, "unique")
  local orb, od = verdictOf(s, ctx, ID.orb)
  c.eq(actions.check("dispose", orb, od, { category = "MARKED" }), false, "held")
  local helm, hd = verdictOf(s, ctx, ID.helm)
  for _, k in ipairs({ "keep", "sell", "dispose", "mark", "unmark" }) do
    c.eq(actions.check(k, helm, hd, { category = "MARKED", manual = true }), false, "owner " .. k)
  end
  local token = W.row(s, ID.token)
  for _, k in ipairs({ "keep", "sell", "dispose", "mark", "unmark" }) do
    c.eq(actions.check(k, token, d, { category = "MARKED", manual = true }), false, "kept " .. k)
  end
  local earring = W.rowsOf(W.BAG_ROWS, ID.bag)[1]
  for _, k in ipairs({ "keep", "sell", "dispose", "mark" }) do
    c.eq(actions.check(k, earring, W.details()[ID.earring], { category = "MARKED", manual = true }), false, "bag " .. k)
  end
  c.eq(actions.check("unmark", boots, d, { category = "MARKED", reason = "nosell", auto = true }), false,
    "automatic marks cannot be undone")
end)

T.test("auto marks: nosell, value 0, disposeNames; never protected, kept, owned, consumable", function(c)
  local r = W.rules()
  r.disposeNames = { "silver ring", "healing potion", "gilded helm", "reset token", "rare gem" }
  local auto = actions.autoMarks(W.scan(), W.ctx{ rules = r })
  local got = {}
  for id, a in pairs(auto) do got[#got + 1] = id .. " " .. a.reason end
  table.sort(got)
  c.eq(got, { "4100000015 nosell", "4100000017 value 0", "4100000029 rule" })
end)

---------------------------------------------------------------------------
-- Revalidation.

local function snap(s, id) return actions.snapshot(W.row(s, id)) end

T.test("revalidate: ok, missing, renamed, re-levelled, retyped, now kept, now in a bag", function(c)
  local s, ctx = W.scan(), W.ctx()
  local target = snap(s, ID.ball)
  local ok = actions.revalidate("sell", target, s, ctx)
  c.eq(ok and ok.item.id, ID.ball)

  local function without(id)
    local rows = {}
    for _, r in ipairs(W.ROWS) do
      if not string.find(r, "^" .. string.format("%.0f", id)) then rows[#rows + 1] = r end
    end
    return rows
  end
  local function replaced(id, line)
    local rows = without(id)
    rows[#rows + 1] = line
    return rows
  end
  local cases = {
    { "missing", W.scan(without(ID.ball)), "no longer in the inventory" },
    { "renamed", W.scan(replaced(ID.ball, "4100000011,,a bright blue ball,3,10,0,-1,-1")), "name changed" },
    { "level", W.scan(replaced(ID.ball, "4100000011,,a bright red ball,4,10,0,-1,-1")), "level changed" },
    { "type", W.scan(replaced(ID.ball, "4100000011,,a bright red ball,3,6,0,-1,-1")), "type changed" },
    { "kept", W.scan(replaced(ID.ball, "4100000011,K,a bright red ball,3,10,0,-1,-1")), "kept (KEPT)" },
    { "bag", W.scan(without(ID.ball), { W.BAG_ROWS[1], "4100000011,,a bright red ball,3,10,0,-1,-1" }),
      "now inside a bag" },
    { "unique", W.scan(replaced(ID.ball, "4100000011,,a bright red ball,3,10,1,-1,-1")), "PROTECTED" },
  }
  for _, case in ipairs(cases) do
    local r, why = actions.revalidate("sell", target, case[2], ctx)
    c.eq(r, nil, case[1])
    c.truthy(why and string.find(why, case[3], 1, true), case[1] .. ": " .. tostring(why))
  end
  local d = W.details()
  d[ID.ball] = require("aard.ic_invdetails").parseBlock({ "{invheader}4100000011|3|Trash|3|20||v3|Someone||||||0" })
  local r, why = actions.revalidate("sell", target, s, W.ctx{ details = d })
  c.truthy(r == nil and string.find(why, "owned", 1, true), tostring(why))
  d[ID.ball] = nil
  r, why = actions.revalidate("sell", target, s, W.ctx{ details = d })
  c.truthy(r == nil and string.find(why, "UNKNOWN", 1, true), tostring(why))
  -- Marked meanwhile: no longer sellable; a dispose of it is fine.
  local m = { [key(ID.ball)] = { kind = "dispose", reason = "user" } }
  r, why = actions.revalidate("sell", target, s, W.ctx{ marks = m })
  c.truthy(r == nil and string.find(why, "MARKED", 1, true), tostring(why))
  c.truthy(actions.revalidate("dispose", target, s, W.ctx{ marks = m }), "dispose a marked item")
end)

T.test("revalidate: a stale or crafted target cannot bypass the fresh classification", function(c)
  local s, ctx = W.scan(), W.ctx()
  for _, k in ipairs({ "sell", "dispose", "keep", "mark" }) do
    c.eq(actions.revalidate(k, snap(s, ID.helm), s, ctx), nil, "owned " .. k)
  end
  for _, k in ipairs({ "sell", "dispose", "mark", "unmark" }) do
    c.eq(actions.revalidate(k, snap(s, ID.potion), s, ctx), nil, "consumable " .. k)
  end
  c.truthy(actions.revalidate("keep", snap(s, ID.potion), s, ctx), "consumable keep is fine")
  c.eq(actions.revalidate("sell", snap(s, ID.pants), s, ctx), nil, "unknown sell")
  c.eq(actions.revalidate("mark", snap(s, ID.pants), s, ctx), nil, "unknown mark")
  c.eq(actions.revalidate("dispose", snap(s, ID.ball), s, ctx), nil, "an unmarked item cannot be disposed")
  c.eq(actions.revalidate("sell", snap(s, ID.boots), s, ctx), nil, "nosell cannot be sold")
  c.eq(actions.revalidate("unmark", snap(s, ID.boots), s, ctx), nil, "auto mark cannot be unmarked")
  c.eq(actions.revalidate("keep", { id = ID.earring }, s, ctx), nil, "bag item")
  c.eq(actions.revalidate("keep", { id = "04100000011" }, s, ctx), nil, "leading zero is not the id")
  c.eq(actions.revalidate("keep", { id = "all" }, s, ctx), nil)
  c.eq(actions.revalidate("keep", { id = "4100000011" }, nil, ctx), nil, "no fresh scan")
  c.truthy(actions.revalidate("keep", { id = "4100000011" }, s, ctx), "typed keep by id")
end)

---------------------------------------------------------------------------
-- Replies.

local FIX08 = T.fixture("08_boots_disposal.txt")
local FIX07 = T.fixture("07_unkept_and_boots_refusal.txt")
local DROP_LINE = string.match(FIX08, "You drop [^\n]+")
local SAC_LINE = string.match(FIX08, "The Foundation is not impressed with [^\n]+")
local REFUSE_LINE = string.match(FIX07, "Master Weaponsmith Xena is not interested in [^\n]+")

T.test("judge: expected replies only (lines from fixtures 06-08)", function(c)
  local boots = { name = "Aylorian Academy training boots" }
  local ball = { name = "a bright red ball" }
  c.eq(actions.judge("drop", boots, { DROP_LINE }).outcome, "ok")
  c.eq(actions.judge("sacrifice", boots, { SAC_LINE }).outcome, "ok")
  local ref = actions.judge("sell", boots, { REFUSE_LINE })
  c.eq({ ref.outcome, ref.keeper }, { "refused", "Master Weaponsmith Xena" })
  local sold = actions.judge("sell", ball, { "You sell a bright red ball to Master Weaponsmith Xena for 1 gold." })
  c.eq({ sold.outcome, sold.gold }, { "ok", 1 })
  local kept = actions.judge("keep", { name = "Aylorian Academy canoe" }, {
    "Keep status added to Aylorian Academy canoe.",
    "**NOTE: This is NOT the same as a 'keepflag' which is a trivia point",
    "        option that makes an item not count towards your item limit.", "" })
  c.eq(kept.outcome, "ok")
  -- Unknown: error texts, wrong item, stacks, extra lines, wrong command's reply, nothing.
  local unknown = {
    { "sell", ball, { "You can't do that here." } },
    { "sell", ball, { "You don't see that here." } },
    { "sell", ball, { "You sell a dull dagger to Xena for 5 gold." } },
    { "sell", ball, { "You sell 2 * a bright red ball to Xena for 2 gold." } },
    { "sell", ball, { "You sell a bright red ball to Xena for 1 gold.", "Market: Bid of 6,550,000 gold" } },
    { "sell", ball, { "You sell a bright red ball to Xena for 1 gold.", "You sell a bright red ball to Xena for 1 gold." } },
    { "sell", ball, { "You drop a bright red ball." } },
    { "drop", boots, { SAC_LINE } },
    { "sacrifice", boots, { "Gaia frowns upon your offering." } },
    { "sacrifice", boots, {} },
    { "keep", ball, { "**NOTE: This is NOT the same as a 'keepflag' which is a trivia point" } },
    { "sell", ball, { "**NOTE: This is NOT the same as a 'keepflag' which is a trivia point",
      "You sell a bright red ball to Xena for 1 gold." } },
  }
  for i, u in ipairs(unknown) do
    c.eq(actions.judge(u[1], u[2], u[3]).outcome, "unknown", "case " .. i)
  end
end)

---------------------------------------------------------------------------
-- Batches: clean (sell only), dispose (marked), markall (local).

local function ids(targets)
  local out = {}
  for _, t in ipairs(targets) do out[#out + 1] = t.id end
  return out
end

T.test("clean candidates: SELL, REFUSED, GEAR and REVIEW per settings; exclusions hold", function(c)
  local s, ctx = W.scan(), marksCtx()
  -- ball SELL, skirt GEAR, ring REFUSED; skirt2 MARKED, boots/box MARKED, pants UNKNOWN, rest protected.
  c.eq(ids(actions.candidates("clean", s, ctx, {})), { ID.ball, ID.skirt, ID.ring })
  c.eq(ids(actions.candidates("clean", s, ctx, { cleanGear = false })), { ID.ball, ID.ring })
  -- Without the refusal the ring is REVIEW: cleanReview decides.
  c.eq(ids(actions.candidates("clean", s, W.ctx(), { cleanReview = false })), { ID.ball, ID.skirt, ID.skirt2 })
  c.eq(ids(actions.candidates("clean", s, W.ctx(), { cleanGear = false, cleanReview = false })), { ID.ball })
  c.eq(ids(actions.candidates("clean", s, W.ctx(), {})), { ID.ball, ID.skirt, ID.skirt2, ID.ring })
  -- Never: OWNED, KEPT, PROTECTED, CONSUMABLE, UNKNOWN, MARKED, bag items.
  for _, t in ipairs(actions.candidates("clean", s, ctx, {})) do
    c.truthy(t.category == "SELL" or t.category == "GEAR" or t.category == "REFUSED", t.name)
  end
end)

T.test("dispose candidates: every MARKED item; markall: every REFUSED item", function(c)
  local s, ctx = W.scan(), marksCtx()
  c.eq(ids(actions.candidates("dispose", s, ctx)), { ID.skirt2, ID.boots, ID.box })
  c.eq(ids(actions.candidates("markall", s, ctx)), { ID.ring })
  local p = actions.prepare("dispose", s, ctx, 0)
  c.eq({ p.kind, p.action, #p.targets }, { "dispose", "dispose", 3 })
  c.eq(p.targets[2].reason, "nosell")
end)

T.test("prepare: nothing eligible gives a reason; unknown batches refused", function(c)
  local s = W.scan({ W.ROWS[10], W.ROWS[8] })   -- the kept token and the potion
  for batch, text in pairs(actions.NOTHING) do
    local p, why = actions.prepare(batch, s, W.ctx(), 0, {})
    c.eq(p, nil, batch)
    c.eq(why, text, batch)
  end
  c.eq(actions.prepare("sell", W.scan(), W.ctx(), 0), nil, "no 'sell' batch any more")
  c.eq(actions.prepare("destroy", W.scan(), W.ctx(), 0), nil)
end)

T.test("pending: 60 s expiry; any change to a target invalidates", function(c)
  local s, ctx = W.scan(), W.ctx()
  local p = actions.prepare("dispose", s, ctx, 1000)
  c.eq(actions.checkPending(p, s, ctx, 1060), true)
  local ok, reasons = actions.checkPending(p, s, ctx, 1061)
  c.eq(ok, false)
  c.truthy(string.find(reasons[1], "expired", 1, true))
  c.eq(actions.checkPending(nil, s, ctx, 1000), false)
  local rows = {}
  for _, r in ipairs(W.ROWS) do rows[#rows + 1] = (string.gsub(r, "^4100000017,,", "4100000017,K,")) end
  ok, reasons = actions.checkPending(p, W.scan(rows), ctx, 1001)
  c.eq(ok, false)
  c.truthy(string.find(reasons[1], "a mystery box (id 4100000017): kept", 1, true), reasons[1])
  local more = {}
  for _, r in ipairs(W.ROWS) do more[#more + 1] = r end
  more[#more + 1] = "4100000099,,a new thing,1,10,0,-1,-1"
  c.eq(actions.checkPending(p, W.scan(more), ctx, 1001), true, "an unrelated new item does not matter")
end)

local plain = function(lines)
  return table.concat(require("aard.ic_report").plain(lines), "\n")
end

T.test("confirmation screens: clean (golden, gear reminder only with gear), dispose, markall", function(c)
  local s, ctx = W.scan(), marksCtx()
  local p = actions.prepare("clean", s, ctx, 0, { level = 20 })
  c.eq(plain(actions.confirmLines(p)), table.concat({
    "invclean clean: 3 items would be offered to this shop, one sell command per object id:",
    "  SELL (1)",
    "    a bright red ball  lvl 3  id 4100000011  list value 3",
    "  GEAR (1)",
    "    a businesslike skirt  lvl 22  id 4100000012  score 10  (above your level)  list value 22",
    "  REFUSED (1)",
    "    a silver ring  lvl 12  id 4100000029  list value 50  (refused by Xena)",
    "Count: 3. Total list value: 75 gold (from invdetails; NOT the shop price, shops pay less).",
    "Gear is included: run eqcheck and keep your upgrades first.",
    "clean only sells: nothing is dropped or sacrificed. Items the shop refuses are listed afterwards.",
    "Items are checked again against a fresh invdata before anything is sent.",
    "[confirm]  [cancel]   or type: invclean confirm / invclean cancel (expires in 60 s)",
  }, "\n"))
  local noGear = plain(actions.confirmLines(actions.prepare("clean", s, ctx, 0, { cleanGear = false })))
  c.eq(string.find(noGear, "Gear is included", 1, true), nil, "no reminder without gear")
  c.eq(plain(actions.confirmLines(actions.prepare("dispose", s, ctx, 0))), table.concat({
    "invclean dispose: 3 items marked for disposal:",
    "  a businesslike skirt  lvl 22  id 4100000013  (user)",
    "  Aylorian Academy training boots  lvl 1  id 4100000015  (nosell)",
    "  a mystery box  lvl 5  id 4100000017  (value 0)",
    "Count: 3. These items will be dropped and sacrificed. This cannot be undone.",
    "Items are checked again against a fresh invdata before anything is sent.",
    "[confirm]  [cancel]   or type: invclean confirm / invclean cancel (expires in 60 s)",
  }, "\n"))
  local m = plain(actions.confirmLines(actions.prepare("markall", s, ctx, 0)))
  c.truthy(string.find(m, "Mark 1 item refused by a shop for disposal:\n  a silver ring  lvl 12  id 4100000029  (refused by Xena)\n"
    .. "Count: 1. Marking sends nothing to the game", 1, true), m)
end)
