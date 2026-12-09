-- Ported from aard-invclean 0.5.0 (tests/test_invfilter.lua), Session C: requires renamed
-- (invclean.<x> -> aard.ic_<x>, itemdata/colors -> aard's); setup and expectations unchanged unless marked "Session C".
-- invclean.invfilter against fixtures 00, 01, 04, 06, 09.
local T = require("testlib")
local invfilter = require("aard.ic_invfilter")

local function names(rows)
  local out = {}
  for i, r in ipairs(rows) do out[i] = r.count .. " " .. r.name .. " (" .. r.level .. ")" end
  return out
end

T.test("04 inv filter looted: 12 rows, keyring line ignored", function(c)
  local r = invfilter.parse(T.fixtureLines("04_post_hunt_listing.txt", 33, 46))
  c.eq(r.status, "ok")
  c.eq(#r.rows, 12)
  c.eq(r.keyring, 6)
  c.eq(r.rows[1], { count = 1, name = "a bright red ball", level = 3, kept = false, tags = {} })
  c.eq(r.rows[4], { count = 3, name = "a smart blouse", level = 27, kept = false, tags = {} })
  local total = 0
  for _, row in ipairs(r.rows) do total = total + row.count end
  c.eq(total, 16)
  -- The whole file: the invdata rows are not filter rows.
  c.eq(#invfilter.parse(T.fixture("04_post_hunt_listing.txt")).rows, 12)
end)

T.test("01 inv filter potion: prompt prefix, tags, odd name", function(c)
  local r = invfilter.parse(T.fixtureLines("01_batch_listing.txt", 43, 47))
  c.eq(r.status, "ok")
  c.eq(names(r.rows), { "1 (!(Griffon's Blood)!) (1)", "2 Academy Black Lotus Potion (1)",
    "1 Academy Refresh Potion (1)", "2 Academy Healing Potion (1)" })
  c.eq(r.rows[1].tags, { "Glow", "Hum" })
end)

T.test("01 empty filters, the rejected timers filter", function(c)
  local pill = invfilter.parse(T.fixtureLines("01_batch_listing.txt", 49, 50))
  c.eq(pill.status, "empty")
  c.eq(pill.rows, {})
  c.eq(pill.keyring, 6)
  local food = invfilter.parse(T.fixtureLines("01_batch_listing.txt", 52, 53))
  c.eq(names(food.rows), { "2 Master of Riddles (1)" })
  local bad = invfilter.parse(T.fixtureLines("01_batch_listing.txt", 61, 61))
  c.eq(bad.status, "error")
  c.eq(bad.error, "That is not a valid inventory filter argument. See 'help ifilter'.")
  local none = invfilter.parse(T.fixtureLines("09_boots_gone.txt", 15, 17))
  c.eq(none.status, "empty")
  local early = invfilter.parse(T.fixtureLines("00_help_and_early_samples.txt", 118, 120))
  c.eq(early.status, "empty")
end)

T.test("06 inv with (K) marks", function(c)
  local r = invfilter.parse(T.fixtureLines("06_keep_sell_session.txt", 68, 91))
  c.eq(#r.rows, 21)
  local kept = 0
  for _, row in ipairs(r.rows) do if row.kept then kept = kept + row.count end end
  c.eq(kept, 12)
  c.eq(r.rows[13], { count = 1, name = "Daily Blessing Campaign Reset Token", level = 1, kept = true,
    tags = { "K", "Nolocate" } })
  c.eq(r.rows[20].name, "Academy Refresh Potion")
  c.eq(r.rows[20].tags, { "K", "Hum" })
end)

T.test("look in bag uses the same row format", function(c)
  local r = invfilter.parse(T.fixtureLines("00_help_and_early_samples.txt", 125, 131))
  c.eq(names(r.rows), { "1 x|| A MAGIC SCHOOL BUS ||x (1)", "1 an entry pass (1)",
    "1 a fishing permit (10)", "1 a Pet Store Employee ID Card (1)",
    "1 an Aardwolf Newbie Guide - Unedited (type read newguide) (1)",
    "1 Aylorian Academy portal (1)" })
end)

T.test("rows: unknown parenthesised prefixes stay in the name; junk", function(c)
  c.eq(invfilter.parseRow("     (Shiny) a rock (2)").name, "(Shiny) a rock")
  c.eq(invfilter.parseRow("( 6) ** Items on Keyring **"), nil)
  c.eq(invfilter.parseRow("You are carrying:"), nil)
  c.eq(invfilter.parseRow("     no level here"), nil)
  c.eq(invfilter.parseRow(nil), nil)
  c.eq(invfilter.parse(nil).status, "ok")
end)
