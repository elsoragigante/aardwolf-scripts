-- aard.eq_report (ported from aard-inveq 0.5.1, inveq.report): text for the console. Lua 5.1, no Mudlet APIs.
--   summary(scanResult)  -> plain lines (inveq scan)
--   build(analysis, scanResult, deepResult, config) -> colored lines (eqcheck)
--   plain(lines)         -> the colored lines as plain strings
local colors = require("aard.colors")
local analyzeMod = require("aard.eq_analyze")
local sender = require("aard.sender")

local M = {}

local function pad(s, n)
  s = tostring(s)
  if #s >= n then return s end
  return s .. string.rep(" ", n - #s)
end

local function lpad(s, n)
  s = tostring(s)
  if #s >= n then return s end
  return string.rep(" ", n - #s) .. s
end

-- Summary of a scan result (see inveq.scan): one line per compared slot with
-- its status, the worn item's score and the number of candidates.
function M.summary(result)
  local out = {}
  local nslots = #(result.slots or {})
  local done = 0
  for _, slot in ipairs(result.slots or {}) do
    if result.compares and result.compares[slot] then done = done + 1 end
  end
  local compared = (done == nslots) and tostring(nslots)
    or string.format("%d of %d", done, nslots)
  out[#out + 1] = string.format("inveq scan: %s, %s slot%s compared, %d error%s%s",
    tostring(result.status), compared, nslots == 1 and "" or "s",
    #(result.errors or {}), #(result.errors or {}) == 1 and "" or "s",
    result.wearableCached and " (wearable table cached)" or "")
  if nslots > 0 then
    out[#out + 1] = pad("slot", 10) .. pad("status", 10) .. lpad("worn", 6) .. lpad("candidates", 12)
    for _, slot in ipairs(result.slots) do
      local c = result.compares[slot]
      if c then
        local worn = c.worn and c.worn.score or "-"
        out[#out + 1] = pad(slot, 10) .. pad(c.status, 10) .. lpad(worn, 6)
          .. lpad(#(c.candidates or {}), 12)
      else
        out[#out + 1] = pad(slot, 10) .. pad("not run", 10)
      end
    end
  end
  if result.invdata then
    out[#out + 1] = string.format("invdata: %d carried item%s", #result.invdata.items,
      #result.invdata.items == 1 and "" or "s")
  end
  for _, e in ipairs(result.errors or {}) do
    out[#out + 1] = "error: " .. e
  end
  return out
end

---------------------------------------------------------------------------
-- eqcheck report.
--
-- A line is an array of segments: { text = "...", color = "green" } or a link
-- { text = "[wear]", color = "cyan", link = "wear 123", hint = "..." }. The
-- glue prints segments with Mudlet's fg()/echo() and echoLink(); a link only
-- sends its command when clicked. Colors are Mudlet color_table names.

M.COLORS = {
  title = "white", slot = "cyan", worn = "grey", item = "green", score = "grey",
  gain = "yellow", id = "dim_grey", note = "grey", warn = "red", link = "cyan",
}

M.FOOTER = "Scores use your compare settings (compare set all)."

local C = M.COLORS

local function seg(text, color) return { text = text, color = color } end

local function plural(n, word)
  return n .. " " .. word .. (n == 1 and "" or "s")
end

-- Full, color-stripped names by object id, from eqdata and invdata.
function M.nameIndex(scanResult)
  local names = {}
  for _, key in ipairs({ "eqdata", "invdata" }) do
    local t = scanResult and scanResult[key]
    for _, item in ipairs((t and t.items) or {}) do
      names[item.id] = item.name or colors.strip(item.rawName or "")
    end
  end
  return names
end

local function nameOf(names, item)
  local n = names[item.id]
  if n == nil or n == "" then n = item.name or "?" end
  return n
end

-- The command a [wear] link sends: `wear <id>`, plus the slot keyword when
-- the slot shares its wear flag with another slot.
-- The text is built by aard.sender.wearCommand (the one place a wear
-- command is spelled), identical to aard-inveq's.
function M.wearCommand(upgrade)
  return sender.wearCommand(upgrade.item.id, upgrade.paired and upgrade.slot or nil)
end

-- Every object id of an entry (several for merged duplicates).
local function idsOf(item)
  if item.ids and #item.ids > 0 then return item.ids end
  return { item.id }
end

-- A carried item: name (lvl N) (score) xN, warnings. The ids follow
-- separately (idSegs), since a [wear] link changes how they are shown.
local function itemSegs(line, names, item)
  line[#line + 1] = seg(nameOf(names, item), C.item)
  if item.level then
    line[#line + 1] = seg(" (lvl " .. tostring(item.level) .. ")", C.note)
  end
  line[#line + 1] = seg(" (" .. tostring(item.score) .. ")", C.score)
  local n = #idsOf(item)
  if n > 1 then line[#line + 1] = seg(" x" .. n, C.gain) end
  for _, w in ipairs(item.warnings or {}) do
    line[#line + 1] = seg(" !" .. w, C.warn)
  end
end

-- The object ids: all of them, or with a link only the first (the one the
-- link wears); the link's hover text then lists them all.
local function idSegs(line, item, withLink)
  local ids = idsOf(item)
  local shown = withLink and { ids[1] } or ids
  local parts = {}
  for i, id in ipairs(shown) do parts[i] = tostring(id) end
  line[#line + 1] = seg("  " .. table.concat(parts, ", "), C.id)
end

-- Hover text of a [wear] link.
function M.linkHint(cmd, item)
  local ids = idsOf(item)
  local hint = "Click to send: " .. cmd
  if #ids > 1 then
    local parts = {}
    for i, id in ipairs(ids) do parts[i] = tostring(id) end
    hint = hint .. " (" .. #ids .. " identical: " .. table.concat(parts, ", ") .. ")"
  end
  return hint
end

local function joinSlots(list) return table.concat(list, ", ") end

-- The line for an off-hand slot skipped because of a shield or held item
-- (0.5.1); nil for slots skipped by ignoreEmptySlots (nothing is printed).
M.SKIP_TEXT = {
  shield = "skipped (a shield is worn; dual wield would remove it)",
  held = "skipped (an item is held; dual wield would remove it)",
}
function M.skipText(s)
  local why = M.SKIP_TEXT[s.reason]
  if not why then return nil end
  return s.slot .. ": " .. why
end

-- Slot number of a keyword (for ordering lines), or a large number.
local function slotNum(scanResult, slot)
  local w = scanResult and scanResult.wearable
  local info = w and w.slots and w.slots[slot]
  return (info and info.num) or 1000
end

function M.build(analysis, scanResult, deepResult, config)
  config = config or {}
  local names = M.nameIndex(scanResult)
  local lines = {}
  local function add(line) lines[#lines + 1] = line end

  local upgrades = analysis.upgrades or {}
  local empties = analysis.empties or {}
  local skipLines = {}
  for _, s in ipairs(analysis.skipped or {}) do
    local text = M.skipText(s)
    if text then skipLines[#skipLines + 1] = { text = text, num = slotNum(scanResult, s.slot) } end
  end
  local fills = 0
  for _, e in ipairs(empties) do fills = fills + #e.candidates end
  if deepResult then
    for _, f in ipairs(deepResult.found or {}) do fills = fills + #f.items end
  end

  add({ seg("eqcheck", C.title) })

  if #upgrades == 0 and fills == 0 then
    add({ seg("No upgrades: nothing you carry beats what you wear or fits an empty slot.", C.title) })
    for _, s in ipairs(skipLines) do add({ seg(s.text, C.note) }) end
  else
    -- Upgrades.
    add({ seg("Upgrades (" .. #upgrades .. ")", C.title) })
    if #upgrades == 0 then add({ seg("  none", C.note) }) end
    for _, u in ipairs(upgrades) do
      local line = { seg("  " .. string.format("%-8s", u.slot) .. " ", C.slot),
        seg(nameOf(names, u.worn), C.worn), seg(" (" .. u.worn.score .. ")", C.score),
        seg(" -> ", C.note) }
      itemSegs(line, names, u.item)
      line[#line + 1] = seg("  +" .. u.gain, C.gain)
      idSegs(line, u.item, config.links)
      if config.links then
        local cmd = M.wearCommand(u)
        line[#line + 1] = seg("  ", C.note)
        line[#line + 1] = { text = "[wear]", color = C.link, link = cmd,
          hint = M.linkHint(cmd, u.item) }
      end
      add(line)
    end

    -- Empty slots.
    if #empties > 0 or #skipLines > 0 or (deepResult and #(deepResult.found or {}) > 0) then
      add({ seg("Empty slots", C.title) })
    end
    -- Skip lines go where their slot is in slot order.
    local nextSkip = 1
    local function skipsBefore(num)
      while skipLines[nextSkip] and skipLines[nextSkip].num < num do
        add({ seg("  " .. skipLines[nextSkip].text, C.note) })
        nextSkip = nextSkip + 1
      end
    end
    for _, e in ipairs(empties) do
      skipsBefore(slotNum(scanResult, e.slots[1]))
      if #e.candidates == 0 then
        add({ seg("  " .. joinSlots(e.slots), C.slot),
          seg(": nothing you carry fits (from compare " .. e.from .. ")", C.note) })
      else
        add({ seg("  " .. joinSlots(e.slots), C.slot),
          seg(" (from compare " .. e.from .. "):", C.note) })
        for _, item in ipairs(e.candidates) do
          local line = { seg("      ", C.note) }
          itemSegs(line, names, item)
          idSegs(line, item, false)
          add(line)
        end
      end
    end
    skipsBefore(math.huge)
    if deepResult then
      for _, f in ipairs(deepResult.found or {}) do
        if #f.items == 0 then
          add({ seg("  " .. joinSlots(f.slots), C.slot),
            seg(": nothing you carry fits (invdetails)", C.note) })
        else
          add({ seg("  " .. joinSlots(f.slots), C.slot), seg(" (from invdetails):", C.note) })
          for _, item in ipairs(f.items) do
            local line = { seg("      ", C.note) }
            itemSegs(line, names, item)
            idSegs(line, item, false)
            add(line)
          end
        end
      end
    end
  end

  -- Deep lookup summary.
  if deepResult then
    local text = string.format("eqcheck deep: %s, %d of %s looked up (%d from cache)",
      tostring(deepResult.status), deepResult.done or 0,
      plural(deepResult.total or 0, "item"), deepResult.fromCache or 0)
    if deepResult.level then
      text = text .. string.format(", level %d: %s above it skipped",
        deepResult.level, plural(deepResult.tooHigh or 0, "item"))
    else
      text = text .. ", level unknown: not filtered"
    end
    add({ seg(text, C.note) })
    for _, e in ipairs(deepResult.errors or {}) do add({ seg("error: " .. e, C.warn) }) end
  else
    local unchecked = analyzeMod.uncheckedSlots(analysis)
    if #unchecked > 0 then
      add({ seg("Not checked: " .. joinSlots(unchecked)
        .. " (no compare table). Type 'eqcheck deep' to look them up with invdetails.", C.note) })
    end
  end

  for _, e in ipairs((scanResult and scanResult.errors) or {}) do
    add({ seg("scan error: " .. e, C.warn) })
  end
  add({ seg(M.FOOTER, C.note) })
  return lines
end

-- Colored lines -> plain strings (for tests and logs).
function M.plain(lines)
  local out = {}
  for i, line in ipairs(lines) do
    local parts = {}
    for _, s in ipairs(line) do parts[#parts + 1] = s.text end
    out[i] = table.concat(parts)
  end
  return out
end

M.HELP = {
  "eqcheck (built into aard-scripts; the old inveq commands still work):",
  "  eqcheck               list upgrades and what fits empty slots (cached while your gear is unchanged)",
  "  eqcheck deep          the same, plus invdetails lookups for slots no compare covers",
  "  eqcheck fresh         ignore every cache and rescan",
  "  aard level            the character level eqcheck deep filters by, and its source (inveq level)",
  "  inveq scan            compare every occupied slot and print one line per slot",
  "  inveq scan refresh    the same, re-reading the wearable table",
  "  aard stop             abort a running eqcheck, scan or recording (inveq stop)",
  "  aard debug on|off     show everything (captured lines, prompts, tags) (inveq debug on|off)",
  "  inveq record <cmd>    send a read-only <cmd> and save its raw output to a file (aard record)",
  "  inveq help            this list",
  "Dual wield: eqcheck does not suggest weapons for an empty second slot while a shield is",
  "  worn or an item is held (dual wield removes them; guardians: secondNeedsNoShield = true).",
  "  Not checked: the second weapon must weigh half of the first or less, and you need the",
  "  dual wield skill. Never suggest a slot: ignoreEmptySlots = { \"second\" }.",
  "Settings: aard-scripts-data/config.lua in the profile folder (see the README).",
}

return M
