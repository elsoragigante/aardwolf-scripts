-- Session C: VERIFY BEFORE EVERY MUTATING ACTION. Before each keep / sell /
-- dispose ONE read (`invdata`, or `invdata <bag>` where the model has the
-- item), applied to the model; then the item must be unchanged since the
-- plan (place, name, flags, category) and pass aard-invclean's checks. A
-- change the model expected skips the item (re-planned, nothing sent); one
-- it did not expect stops the run (anomaly) and goes to drift.log.
-- verifyEvery N > 1 reads before the first, every Nth, and right after
-- anything unexpected. Tags here are synthetic (tests/icglue.lua).
local T = require("testlib")
local G = require("ic_game")
local IG = require("icglue")

local P = G.PROMPT

local function after(list, from)
  local out = {}
  for i = from + 1, #list do out[#out + 1] = list[i] end
  return out
end

local function confirm(fm)
  local n = #fm.sent
  fm:input("invclean confirm")
  fm:run()
  return after(fm.sent, n)
end

T.test("clean: exactly one invdata before every sell, the model trusted at confirm (invmon on)", function(c)
  local fm, world = G.fresh("every")
  G.prepare(fm, "clean")
  local sent = confirm(fm)
  c.eq(sent, { "invdata", "sell 4100000011", "invdata", "sell 4100000012", "invdata", "sell 4100000013",
    "invdata", "sell 4100000029", "invdata" }, "the last invdata checks the result")
  c.eq(world.gold, 29)
  c.truthy(G.has(fm, "verified: the inventory matches the result above"), G.out(fm))
  local run = fm.env.aard.ic.lastRun
  c.eq({ run.verifies, run.skippedVerifies }, { 4, 0 })
  -- with invmon on and the tags of the sells the model never drifted
  c.eq(fm.env.aard.engine.drifts, 0)
end)

T.test("changed flags between the list and the action (no tag): not sent, the run stops, drift.log", function(c)
  local fm, world, h = G.fresh("flags")
  G.prepare(fm, "clean")
  -- kept by hand while invmon missed it: the model does not know
  world.setFlags("4100000029", "K")
  local sent = confirm(fm)
  c.eq(G.mutating(fm), { "sell 4100000011", "sell 4100000012", "sell 4100000013" })
  c.eq(sent[#sent - 1], "invdata", "the verify before the ring")
  c.truthy(G.has(fm, "Stopped: the inventory changed in a way the model did not expect before 'sell 4100000029': "
    .. "flags changed (none -> K); nothing sent"), G.out(fm))
  c.truthy(world.has("4100000029"), "the ring is still there")
  local drift = G.readFile(h .. "/aard-scripts-data/drift.log") or ""
  c.truthy(string.find(drift, "invclean verify before sell", 1, true), drift)
  c.truthy(string.find(drift, "~ 4100000029 a silver ring: flags", 1, true), drift)
  local log = G.readFile(h .. "/aard-scripts-data/actions.log")
  c.truthy(string.find(log, "VERIFY sell 4100000029: flags changed (none -> K)", 1, true), log)
end)

T.test("an item sold by hand during the run (with its tag): skipped and re-planned, the rest goes on", function(c)
  local fm, world = G.fresh("gone")
  G.prepare(fm, "clean")
  world.reply["sell 4100000011"] = function(cmd)
    -- the ring leaves too (another window, a script): the game prints its tag
    world.remove("4100000029")
    return "{invmon}3,4100000029,-1,-1\n" .. world.default(cmd)
  end
  confirm(fm)
  c.eq(G.mutating(fm), { "sell 4100000011", "sell 4100000012", "sell 4100000013" })
  c.truthy(G.has(fm, "Skipped (failed the check right before sending; nothing sent):\n"
    .. "  a silver ring (id 4100000029): changed since the plan: no longer in the inventory; re-planned, nothing sent\n"),
    G.out(fm))
  c.eq(string.find(G.out(fm), "Stopped:", 1, true), nil, "not an anomaly: the model knew")
  c.eq(fm.env.aard.engine.drifts, 0)
end)

T.test("an item gone without a tag: the verify finds it, the run stops", function(c)
  local fm, world = G.fresh("gone2")
  G.prepare(fm, "clean")
  local reads = 0
  world.reply["invdata"] = function(cmd)
    reads = reads + 1
    -- gone while invmon missed it (no tag), seen by the second verify read
    if reads == 2 then world.remove("4100000012") end
    return world.default(cmd)
  end
  confirm(fm)
  c.eq(G.mutating(fm), { "sell 4100000011" })
  c.truthy(G.has(fm, "Stopped: the inventory changed in a way the model did not expect before 'sell 4100000012': "
    .. "no longer in the inventory; nothing sent"), G.out(fm))
  c.truthy(G.has(fm, "Not sent (2):"), G.out(fm))
end)

T.test("an item moved into a bag between the list and the action: invdata <bag> read, not sent", function(c)
  local fm, world = G.fresh("bag")
  G.prepare(fm, "clean")
  -- put the ring into the bag (invmon_01's tag form)
  world.putInBag("4100000029")
  G.tag(fm, "{invmon}6,4100000029,4100000024,-1")
  c.eq(fm.env.aard.api.location(4100000029), "bag")
  local sent = confirm(fm)
  -- Session C: the batch was checked against the model at confirm already
  c.truthy(G.has(fm, "a silver ring (id 4100000029): now inside a bag"), G.out(fm))
  c.eq(G.mutating(fm), {})
  -- and mid-run: the move arrives while the run is under way
  local fm2, world2 = G.fresh("bag2")
  G.prepare(fm2, "clean")
  world2.reply["sell 4100000011"] = function(cmd)
    world2.putInBag("4100000029")
    return "{invmon}6,4100000029,4100000024,-1\n" .. world2.default(cmd)
  end
  local sent2 = confirm(fm2)
  c.eq(G.mutating(fm2), { "sell 4100000011", "sell 4100000012", "sell 4100000013" })
  local bagRead = false
  for _, cmd in ipairs(sent2) do if cmd == "invdata 4100000024" then bagRead = true end end
  c.truthy(bagRead, "the verify read the bag the model has it in")
  c.truthy(G.has(fm2, "a silver ring (id 4100000029): changed since the plan: now inside a bag; re-planned, nothing sent"),
    G.out(fm2))
  c.eq(string.find(G.out(fm2), "Stopped:", 1, true), nil)
  local _ = sent
end)

T.test("verifyEvery 3: before the 1st and the 4th action; the others against the model", function(c)
  local fm = G.fresh("every3", { config = "return { verifyEvery = 3 }" })
  G.prepare(fm, "clean")
  local sent = confirm(fm)
  c.eq(sent, { "invdata", "sell 4100000011", "sell 4100000012", "sell 4100000013", "invdata", "sell 4100000029",
    "invdata" })
  local run = fm.env.aard.ic.lastRun
  c.eq({ run.verifies, run.skippedVerifies }, { 2, 2 })
  local log = G.readFile(fm.env.aard.dataDir() .. "/actions.log")
  c.truthy(string.find(log, "VERIFY sell 4100000012: no read (verifyEvery 3), checked against the model", 1, true), log)
end)

T.test("verifyEvery 3: anything unexpected (loot during the run) forces the next read at once", function(c)
  local fm, world = G.fresh("every3b", { config = "return { verifyEvery = 3 }" })
  G.prepare(fm, "clean")
  world.reply["sell 4100000011"] = function(cmd)
    -- loot arrives (invmon_02's tag form): not one of our targets
    table.insert(world.rows, 1, "4002503233,,Jagged Bone Spear,23,5,0,-1,-1")
    return "{invitem}4002503233,,Jagged Bone Spear,23,5,0,-1,-1\n{invmon}4,4002503233,-1,-1\n" .. world.default(cmd)
  end
  local sent = confirm(fm)
  c.eq(sent, { "invdata", "sell 4100000011", "invdata", "sell 4100000012", "sell 4100000013", "invdata",
    "sell 4100000029", "invdata" })
end)

T.test("verifyEvery 3 without invmon events: a step without a read trusts the model (the trade-off)", function(c)
  local fm, world = G.fresh("every3c", { config = "return { verifyEvery = 3 }", invmon = "off" })
  G.prepare(fm, "clean")
  world.reply["sell 4100000011"] = function(cmd)
    world.setFlags("4100000012", "K")   -- kept by hand; without invmon nobody tells the model
    return world.default(cmd)
  end
  -- a kept item cannot be sold (synthetic refusal text)
  world.reply["sell 4100000012"] = "You can't let go of that.\n\n" .. P
  confirm(fm)
  -- the second action is not read before (verifyEvery 3): the model still
  -- says unkept, so it is sent; the reply is unknown and stops the run.
  -- With verifyEvery 1 the read before it would have caught the K flag.
  c.eq(G.mutating(fm), { "sell 4100000011", "sell 4100000012" })
  c.truthy(G.has(fm, "Stopped: unrecognized reply after 'sell 4100000012'"), G.out(fm))
  local fm1, world1 = G.fresh("every1c", { invmon = "off" })
  G.prepare(fm1, "clean")
  world1.reply["sell 4100000011"] = function(cmd)
    world1.setFlags("4100000012", "K")
    return world1.default(cmd)
  end
  confirm(fm1)
  c.eq(G.mutating(fm1), { "sell 4100000011" }, "verifyEvery 1: caught before the send")
  c.truthy(G.has(fm1, "flags changed (none -> K)"), G.out(fm1))
end)

T.test("timing (virtual clock): the cost of a read before every action", function(c)
  local function measure(every)
    local fm = G.fresh("timing" .. every, { config = "return { verifyEvery = " .. every .. " }" })
    G.prepare(fm, "clean")
    confirm(fm)
    local run = fm.env.aard.ic.lastRun
    return run.endedAt - run.startedAt, run.verifies
  end
  local t1, v1 = measure(1)
  local t4, v4 = measure(4)
  c.eq({ v1, v4 }, { 4, 1 })
  c.truthy(t1 > t4, "slower with a read before every action")
  -- 0.1 s simulated latency per reply, 300 ms actionDelayMs between actions
  print(string.format("       timing (mock, 0.1 s latency, actionDelayMs 300): 4 sells, verifyEvery 1: %.2f s "
    .. "(%d reads); verifyEvery 4: %.2f s (%d read); +%.2f s per extra read. Real timing: unmeasured.",
    t1, v1, t4, v4, (t1 - t4) / 3))
  c.truthy(math.abs((t1 - t4) / 3 - 0.1) < 0.05, "about one round trip per read")
end)

T.test("[keep] link and keep <id>: one invdata, then keep (no second read)", function(c)
  local fm = G.fresh("keep")
  fm:input("invclean plan")
  fm:run()
  local n = #fm.sent
  fm:input("invclean keep 4100000011")
  fm:run()
  c.eq(after(fm.sent, n), { "invdata", "keep 4100000011", "invdata" })
  c.truthy(G.has(fm, "Kept:\n  a bright red ball (id 4100000011)\n"), G.out(fm))
end)

T.test("[keep] link on an item whose flags changed since the plan: not done", function(c)
  local fm, world = G.fresh("keepflags")
  fm:input("invclean plan")
  fm:run()
  world.setFlags("4100000011", "G")   -- a glow appeared, no tag
  for i = #fm.links, 1, -1 do
    if fm.links[i].text == "[keep]" and string.find(fm.links[i].command, "4100000011", 1, true) then
      fm:click(i)
      break
    end
  end
  fm:run()
  c.eq(G.mutating(fm), {})
  c.truthy(G.has(fm, "not done: a bright red ball: flags changed (none -> G)"), G.out(fm))
end)

T.test("the bare prompt between a verify read and its action is hidden; the action's reply stays", function(c)
  local fm = G.fresh("prompt")
  G.prepare(fm, "clean")
  local first = #fm.screen + 1
  confirm(fm)
  local bare, shown = 0, {}
  for i = first, #fm.screen do
    local s = fm.screen[i]
    if not s.deleted then
      shown[#shown + 1] = s.shown
      if s.shown == P then bare = bare + 1 end
    end
  end
  c.truthy(G.has(fm, "Sold 4 items for 29 gold"), G.out(fm))
  local sold = 0
  for _, l in ipairs(shown) do if string.find(l, "^You sell ") then sold = sold + 1 end end
  c.eq(sold, 4, "every sell reply shown")
  -- each sell reply ends with its own prompt (kept: the user's prompt); the
  -- read's closing prompt before each sell is gone
  c.eq(bare, 5, table.concat(shown, " | "))
end)
