-- Seeding scan replay with the older packages' fixtures (copied into
-- fixtures/from-inveq and fixtures/from-invclean).
local T = require("testlib")
local itemdata = require("aard.itemdata")
local model = require("aard.model")
local world = require("world")
local seed = require("seed")

local P = world.PROMPT

-- invdata + keyring: aard-invclean fixture 01; the bag: fixture 02;
-- eqdata: aard-inveq's eqdata.txt (another day, same character).
local function oldResponses()
  local f01 = T.fixture("from-invclean/01_batch_listing.txt")
  return {
    ["invdata"] = world.extract(f01, "{invdata}", "{/invdata}") .. "\n" .. P,
    ["keyring data"] = "Your keyring holds: (other output before the block)\n" .. P
      .. world.extract(f01, "{keyring}", "{/keyring}") .. "\n" .. P,
    ["invdata 3887193971"] = P .. world.extract(T.fixture("from-invclean/02_batch_details.txt"),
      "{invdata 3887193971}", "{/invdata}") .. "\n" .. P,
    ["eqdata"] = T.fixture("from-inveq/eqdata.txt") .. "\n" .. P,
  }
end

local function parsed(name, kind, cid)
  return itemdata.find(itemdata.parse(T.fixture(name)), kind, cid).items
end

local function sameRows(c, items, rows, label)
  c.eq(#items, #rows, label .. " count")
  for i, row in ipairs(rows) do
    local it = items[i]
    c.eq({ it.id, it.flagString, it.rawName, it.name, it.level, it.type, it.unique, it.wearloc },
      { row.id, row.flagString, row.rawName, row.name, row.level, row.type, row.unique, row.wearloc },
      label .. " row " .. i)
  end
end

T.test("seeding replay: the model equals the parsed data", function(c)
  local w = world.new{ responses = oldResponses(), config = { autoInvmon = false } }
  local res
  w.engine:scan(function(ok, r) res = { ok, r } end)
  w:run()
  c.eq(res[1], true)
  c.eq(w.sent, { "invdata", "eqdata", "keyring data", "invdata 3887193971" })
  local m = w.engine.model
  sameRows(c, m:carried(), parsed("from-invclean/01_batch_listing.txt", "invdata"), "carried")
  sameRows(c, m:worn(), parsed("from-inveq/eqdata.txt", "eqdata"), "worn")
  sameRows(c, m:keyring(), parsed("from-invclean/01_batch_listing.txt", "keyring"), "keyring")
  sameRows(c, m:contents(3887193971), parsed("from-invclean/02_batch_details.txt", "invdata", 3887193971), "bag")
  c.eq(m:counts(), { carried = 12, worn = 25, inBags = 6, keys = 6, total = 49, dirty = 0, bags = 1 })
  -- Key timers became absolute expiries at the scan time.
  local key = m:get(3992813839)
  c.truthy(math.abs(m:timeLeft(key, key.updatedAt) - 655771) < 1, "time left at the read = the timer field")
  c.truthy(math.abs(m:timeLeft(key, key.updatedAt + 86400) - (655771 - 86400)) < 1, "a day later")
  -- Every raw line was hidden except the "Your keyring holds" text.
  for _, s in ipairs(w.screen) do
    if string.find(s.line, "keyring holds", 1, true) then
      c.eq(s.action, "keep", "other text stays")
    end
  end
end)

T.test("container_01: a kept item put into a bag keeps K in {invdata <bag>} and in {invdata}; the seed reproduces it", function(c)
  -- First the bag read while the potion is inside, then the top level after it came out.
  local text = T.fixture("container_01_keep_survives_put_get.txt")
  local resp = seed.responses()
  resp["invdata 3887193971"] = world.extract(text, "{invdata 3887193971}", "{/invdata}") .. "\n" .. P
  resp["invdata"] = world.extract(text, "{invdata}", "{/invdata}") .. "\n" .. P
  -- (1) while the potion is in the bag: a top level without it.
  local top = string.gsub(resp["invdata"], "3887164451,KH,[^\n]*\n", "", 1)
  local w = world.new{ responses = { ["invdata"] = top, ["invdata 3887193971"] = resp["invdata 3887193971"],
    ["invdata 4001805053"] = resp["invdata 4001805053"], ["eqdata"] = resp["eqdata"], ["keyring data"] = resp["keyring data"] },
    config = { autoInvmon = false } }
  w.engine:scan(function() end)
  w:run()
  local p = w.engine.model:get(seed.POTION)
  c.eq({ model.location(p), p.flagString, p.flags.K }, { "bag", "KH", true })
  -- (2) the real event sequence of the capture, as tags: get from the bag.
  w:line("{invmon}5,3887164451,3887193971,-1")
  p = w.engine.model:get(seed.POTION)
  c.eq({ model.location(p), p.flagString, p.dirty }, { "carried", "KH", false })
  -- (3) the capture's own {invdata} afterwards agrees: verify finds no drift.
  w.responses["invdata"] = resp["invdata"]
  local rep
  w.engine:verify(function(r) rep = r end)
  w:run()
  c.eq({ rep.status, rep.ok, #rep.added, #rep.removed, #rep.changed }, { "ok", true, 0, 0, 0 })
end)

T.test("atomic replace: a timeout or a stop leaves the old model intact", function(c)
  local w = seed.world()
  local m = w.engine.model
  local before = m:counts()
  local g = m.generation
  w.responses["invdata 3887193971"] = nil   -- that bag never answers
  local res
  w.engine:scan(function(ok, why) res = { ok, why } end)
  w:run()
  c.eq(res[1], false)
  c.truthy(string.find(res[2], "invdata 3887193971: timeout", 1, true))
  c.eq(m:counts(), before)
  c.eq(m.generation, g, "nothing changed")
  -- Stop in the middle.
  w.responses = seed.responses()
  w.engine:scan(function(ok, why) res = { ok, why } end)
  w:advance(0.05)
  c.eq(w.engine:stop(), true)
  w:run()
  c.eq(res, { false, "stopped" })
  c.eq(m:counts(), before)
  c.eq(w.engine.job, nil)
end)

T.test("events during a scan are applied after the replace", function(c)
  local w = seed.world()
  local resp = seed.responses()
  -- The put happens right after invdata was read and before the bag read.
  w.responses["eqdata"] = function()
    w:line("{invmon}6,3887164451,3887193971,-1")
    return resp["eqdata"]
  end
  w.engine:scan(function() end)
  w:run()
  local p = w.engine.model:get(seed.POTION)
  c.eq(model.location(p), "bag", "the event is replayed on the new model")
end)

T.test("scan refuses while busy; seeding sends only read commands", function(c)
  local w = seed.world{ seed = false }
  w.engine:scan(function() end)
  local res
  w.engine:scan(function(ok, why) res = { ok, why } end)
  c.eq(res, { false, "busy (seed)" })
  w:run()
  for _, cmd in ipairs(w.sent) do
    c.truthy(cmd == "invdata" or cmd == "eqdata" or cmd == "keyring data" or string.find(cmd, "^invdata %d+$"), cmd)
  end
end)

-- Seen in Mudlet (fixtures/mudlet_01_session_a_checklist.txt): each opening
-- tag arrives on the previous prompt's line, and 0.1.0 left one bare prompt
-- per read on screen.
T.test("a scan leaves no prompt behind when the tags share the prompt's line", function(c)
  local resp = seed.responses()
  local glued = {}
  for cmd, text in pairs(resp) do
    -- "[...] > {invdata}" as the game sends it, then a final prompt.
    glued[cmd] = P .. string.gsub(text, "\n\n" .. string.gsub(P, "%p", "%%%0") .. "$", "") .. "\n" .. P
  end
  local w = world.new{ responses = glued, config = { autoInvmon = false } }
  local ok
  w.engine:scan(function(x) ok = x end)
  w:run()
  c.eq(ok, true)
  local kept = {}
  for _, s in ipairs(w.screen) do
    if s.action ~= "delete" then kept[#kept + 1] = s.line end
  end
  c.eq(kept, { P }, "only the prompt after the last read stays")
  c.eq(w.engine.model:counts().carried, 15)
end)
