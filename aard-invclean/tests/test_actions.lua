-- invclean.actions: the command builder and allowlist, the category matrix,
-- revalidation, reply judging, and pending batches (pure, no Mudlet).
local T = require("testlib")
local actions = require("invclean.actions")
local classify = require("invclean.classify")
local W = require("actionworld")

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
-- Category matrix.

local function verdictOf(scanResult, ctx, id)
  local item = W.row(scanResult, id)
  local details = ctx.lookup(item)
  return item, details, classify.classify(item, details, ctx.rules, { refused = ctx.refused })
end

T.test("world: each item lands in the intended category", function(c)
  local s, ctx = W.scan(), W.ctx()
  local want = {
    ball = "SELL", skirt = "GEAR", boots = "DISPOSE", helm = "OWNED", box = "DISPOSE",
    pants = "UNKNOWN", potion = "CONSUMABLE", bag = "PROTECTED", token = "KEPT", gem = "PROTECTED",
    orb = "PROTECTED", permit = "PROTECTED", ring = "REVIEW",
  }
  for name, cat in pairs(want) do
    local _, _, v = verdictOf(s, ctx, ID[name])
    c.eq(v.category, cat, name)
  end
end)

-- allowed[kind] per item: K keep, S sell, D dispose.
local MATRIX = {
  ball    = { keep = true,  sell = true,  dispose = false },  -- SELL
  skirt   = { keep = true,  sell = true,  dispose = false },  -- GEAR
  ring    = { keep = true,  sell = true,  dispose = false },  -- REVIEW
  boots   = { keep = true,  sell = false, dispose = true  },  -- DISPOSE nosell armor
  box     = { keep = true,  sell = false, dispose = true  },  -- DISPOSE value 0
  pants   = { keep = true,  sell = false, dispose = false },  -- UNKNOWN (no details)
  potion  = { keep = true,  sell = false, dispose = false },  -- CONSUMABLE (nosell potion!)
  bag     = { keep = true,  sell = false, dispose = false },  -- PROTECTED type
  gem     = { keep = true,  sell = false, dispose = false },  -- PROTECTED unique
  orb     = { keep = true,  sell = false, dispose = false },  -- PROTECTED held
  permit  = { keep = true,  sell = false, dispose = false },  -- PROTECTED name
  helm    = { keep = false, sell = false, dispose = false },  -- OWNED: never
  token   = { keep = false, sell = false, dispose = false },  -- KEPT
}

T.test("category matrix: action x category", function(c)
  local s, ctx = W.scan(), W.ctx()
  for name, want in pairs(MATRIX) do
    local item, details, v = verdictOf(s, ctx, ID[name])
    for _, kind in ipairs({ "keep", "sell", "dispose" }) do
      local ok, why = actions.check(kind, item, details, v)
      c.eq(ok == true, want[kind], name .. " " .. kind .. " (" .. v.category .. ", " .. tostring(why) .. ")")
    end
    c.eq(actions.allowedSet(item, details, v), want, name .. " allowedSet")
  end
end)

T.test("matrix edges: GEAR/REVIEW nosell or value 0 -> dispose only; sellNames+nosell neither", function(c)
  local s, ctx = W.scan(), W.ctx()
  local boots, d = verdictOf(s, ctx, ID.boots)
  for _, cat in ipairs({ "GEAR", "REVIEW" }) do
    c.eq(actions.check("sell", boots, d, { category = cat }), false, cat .. " nosell sell")
    c.eq(actions.check("dispose", boots, d, { category = cat }), true, cat .. " nosell dispose")
  end
  local box, bd = verdictOf(s, ctx, ID.box)
  c.eq(actions.check("sell", box, bd, { category = "REVIEW" }), false, "value 0 sell")
  c.eq(actions.check("dispose", box, bd, { category = "REVIEW" }), true, "value 0 dispose")
  -- SELL by a name rule but nosell: neither sold nor disposed.
  c.eq(actions.check("sell", boots, d, { category = "SELL" }), false)
  c.eq(actions.check("dispose", boots, d, { category = "SELL" }), false)
  -- gearPolicy "sell": nosell armor stays DISPOSE (user decision 1).
  local r = W.rules()
  r.gearPolicy = "sell"
  local v = classify.classify(boots, d, r)
  c.eq(v.category, "DISPOSE")
  -- A sellable item missing details is never sold or disposed, even with a forged verdict.
  local skirt = W.row(s, ID.skirt)
  c.eq(actions.check("sell", skirt, nil, { category = "SELL" }), false, "no details")
  c.eq(actions.check("dispose", skirt, nil, { category = "DISPOSE" }), false, "no details")
  -- A forged verdict cannot override what the details and row say.
  local gem, gd = verdictOf(s, ctx, ID.gem)
  c.eq(actions.check("sell", gem, gd, { category = "SELL" }), false, "unique")
  local orb, od = verdictOf(s, ctx, ID.orb)
  c.eq(actions.check("sell", orb, od, { category = "SELL" }), false, "held")
  local helm, hd = verdictOf(s, ctx, ID.helm)
  for _, k in ipairs({ "keep", "sell", "dispose" }) do
    c.eq(actions.check(k, helm, hd, { category = "SELL" }), false, "owner " .. k)
  end
  local token = W.row(s, ID.token)
  for _, k in ipairs({ "keep", "sell", "dispose" }) do
    c.eq(actions.check(k, token, d, { category = "SELL" }), false, "kept " .. k)
  end
  -- Items in bags: never.
  local earring = W.rowsOf(W.BAG_ROWS, ID.bag)[1]
  for _, k in ipairs({ "keep", "sell", "dispose" }) do
    c.eq(actions.check(k, earring, W.details()[ID.earring], { category = "REVIEW" }), false, "bag " .. k)
  end
end)

T.test("shop refused: SELL becomes DISPOSE 'shop refused'; consumables untouched", function(c)
  local s = W.scan()
  local ctx = W.ctx{ refused = { ["4100000011"] = true, ["4100000012"] = true, ["4100000019"] = true } }
  local ball, bd, v = verdictOf(s, ctx, ID.ball)
  c.eq(v, { category = "DISPOSE", reason = "shop refused" })
  c.eq(actions.check("sell", ball, bd, v), false)
  c.eq(actions.check("dispose", ball, bd, v), true)
  local _, _, sv = verdictOf(s, ctx, ID.skirt)
  c.eq(sv.category, "DISPOSE", "refused gear")
  local _, _, pv = verdictOf(s, ctx, ID.potion)
  c.eq(pv.category, "CONSUMABLE", "a refused id never turns a consumable into DISPOSE")
  local _, _, tv = verdictOf(s, W.ctx{ refused = { ["4100000025"] = true } }, ID.token)
  c.eq(tv.category, "KEPT", "kept wins")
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
  -- Owned now (details changed), no details any more, shop refused now.
  local d = W.details()
  d[ID.ball] = require("invclean.invdetails").parseBlock({ "{invheader}4100000011|3|Trash|3|20||v3|Someone||||||0" })
  local r, why = actions.revalidate("sell", target, s, W.ctx{ details = d })
  c.eq(r, nil)
  c.truthy(string.find(why, "owned", 1, true), why)
  d[ID.ball] = nil
  r, why = actions.revalidate("sell", target, s, W.ctx{ details = d })
  c.truthy(r == nil and string.find(why, "no details", 1, true), tostring(why))
  r, why = actions.revalidate("sell", target, s, W.ctx{ refused = { ["4100000011"] = true } })
  c.truthy(r == nil and string.find(why, "DISPOSE", 1, true), tostring(why))
end)

T.test("revalidate: a stale or crafted target cannot bypass the fresh classification", function(c)
  local s, ctx = W.scan(), W.ctx()
  -- A link carrying the helm's id (OWNED) for sell, dispose, keep.
  for _, k in ipairs({ "sell", "dispose", "keep" }) do
    c.eq(actions.revalidate(k, snap(s, ID.helm), s, ctx), nil, "owned " .. k)
  end
  c.eq(actions.revalidate("sell", snap(s, ID.potion), s, ctx), nil, "consumable sell")
  c.eq(actions.revalidate("dispose", snap(s, ID.potion), s, ctx), nil, "consumable dispose")
  c.truthy(actions.revalidate("keep", snap(s, ID.potion), s, ctx), "consumable keep is fine")
  c.eq(actions.revalidate("sell", snap(s, ID.pants), s, ctx), nil, "unknown sell")
  c.eq(actions.revalidate("dispose", snap(s, ID.ball), s, ctx), nil, "SELL item cannot be disposed")
  c.eq(actions.revalidate("sell", snap(s, ID.boots), s, ctx), nil, "nosell cannot be sold")
  -- A snapshot whose name matches but whose id is a bag item.
  c.eq(actions.revalidate("keep", { id = ID.earring }, s, ctx), nil, "bag item")
  -- Ids: exact digits only.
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
    { "sacrifice", boots, { "Gaia gives you 3 gold coins for your sacrifice of Aylorian Academy training boots." } },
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
-- Pending batches.

T.test("prepare: the SELL / DISPOSE items that pass the checks; total list value", function(c)
  local s, ctx = W.scan(), W.ctx()
  local p = actions.prepare("sell", s, ctx, 100)
  c.eq(#p.targets, 1)
  c.eq(p.targets[1].id, ID.ball)
  c.eq(p.total, 3)
  local d = actions.prepare("dispose", s, ctx, 100)
  local ids = {}
  for _, t in ipairs(d.targets) do ids[#ids + 1] = t.id end
  c.eq(ids, { ID.boots, ID.box }, "boots and box; never the potion, helm, or anything in the bag")
  -- Nothing eligible: nil and a reason.
  local none, why = actions.prepare("sell", W.scan({ W.ROWS[2] }), ctx, 100)
  c.eq(none, nil)
  c.truthy(string.find(why, "nothing eligible", 1, true), why)
  c.eq(actions.prepare("destroy", s, ctx, 100), nil)
  -- gearPolicy "sell" makes the skirts SELL too.
  local r = W.rules()
  r.gearPolicy = "sell"
  c.eq(#actions.prepare("sell", s, W.ctx{ rules = r }, 100).targets, 3)
end)

T.test("pending: 60 s expiry; any change to a target invalidates", function(c)
  local s, ctx = W.scan(), W.ctx()
  local p = actions.prepare("dispose", s, ctx, 1000)
  c.eq(actions.checkPending(p, s, ctx, 1060), true)
  local ok, reasons = actions.checkPending(p, s, ctx, 1061)
  c.eq(ok, false)
  c.truthy(string.find(reasons[1], "expired", 1, true))
  c.eq(actions.checkPending(nil, s, ctx, 1000), false)
  -- The box got kept by hand meanwhile.
  local rows = {}
  for _, r in ipairs(W.ROWS) do
    rows[#rows + 1] = (string.gsub(r, "^4100000017,,", "4100000017,K,"))
  end
  ok, reasons = actions.checkPending(p, W.scan(rows), ctx, 1001)
  c.eq(ok, false)
  c.truthy(string.find(reasons[1], "a mystery box (id 4100000017): kept", 1, true), reasons[1])
  -- An unrelated change (a new item) does not affect the batch.
  local more = {}
  for _, r in ipairs(W.ROWS) do more[#more + 1] = r end
  more[#more + 1] = "4100000099,,a new thing,1,10,0,-1,-1"
  c.eq(actions.checkPending(p, W.scan(more), ctx, 1001), true)
end)

T.test("confirmation screen: every item with level and id, count, list value caveat, links", function(c)
  local s, ctx = W.scan(), W.ctx()
  local p = actions.prepare("sell", s, ctx, 0)
  local text = table.concat(require("invclean.report").plain(actions.confirmLines(p)), "\n")
  c.eq(text, table.concat({
    "invclean sell: 1 item would be sent, one command per object id:",
    "  a bright red ball  lvl 3  id 4100000011  list value 3",
    "Count: 1. This will sell exactly these items.",
    "Total list value: 3 gold (from invdetails; NOT the shop price, shops pay less).",
    "Items are checked again against a fresh invdata before anything is sent.",
    "[confirm]  [cancel]   or type: invclean confirm / invclean cancel (expires in 60 s)",
  }, "\n"))
  local d = actions.prepare("dispose", s, ctx, 0)
  local dt = table.concat(require("invclean.report").plain(actions.confirmLines(d)), "\n")
  c.truthy(string.find(dt, "invclean dispose: 2 items would be sent", 1, true), dt)
  c.truthy(string.find(dt, "dispose of (drop, then sacrifice) exactly these items", 1, true), dt)
  c.eq(string.find(dt, "list value", 1, true), nil, "no value for dispose")
end)
