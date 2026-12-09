-- aard.text: the package's user-facing text (help, status, events, reports).
-- Pure Lua 5.1: returns lines; the glue prints them.
local util = require("aard.util")
local invmon = require("aard.invmon")

local M = {}

M.HELP = {
  "aard-scripts (the shared inventory model, and eqcheck and invclean on top of it)",
  "  aard status              model age, counts, invmon state, events, drifts, generations",
  "  aard scan                full scan: invdata, eqdata, keyring data, invdata <bag> per bag",
  "  aard verify              one invdata, compared with the model and applied; drift goes to drift.log",
  "  aard invmon on|off|status  inventory update tags (turned on at the first prompt: autoInvmon)",
  "  aard events              the last 20 inventory events applied",
  "  aard level               the character level eqcheck deep filters by, and its source",
  "  aard record <cmd>        send a read-only <cmd> and save its raw output (aard-scripts-data/recordings)",
  "  aard stop                abort a running scan, verify, toggle, eqcheck or recording",
  "  aard debug on|off        show raw tags and blocks, and debug lines",
  "  aard help                this list",
  "  aard guide               a quick start: hunt, upgrade, sell, dispose, repeat",
  "  eqcheck [deep|fresh]     upgrades and empty-slot candidates (inveq help: the eqcheck commands)",
  "  invclean plan|clean|dispose|...  inventory cleanup (invclean help: the invclean commands)",
  "Settings: <profile>/aard-scripts-data/config.lua. Sends read commands (invdata, eqdata, keyring data,",
  "  invmon, wearable, compare <slot> wearable, invdetails <id>), wear <id> when you click a [wear] link,",
  "  and sell/keep/drop/sacrifice <id> for invclean actions, each after a fresh invdata of that item.",
}

-- The quick-start guide for the game window, from docs/guide.md's markdown
-- (the single source, embedded at build time as aard.guide): heading marks
-- ("## ", "### ") and backticks are removed, everything else is kept as is,
-- one game line per file line. Trailing blank lines are dropped.
function M.guideLines(md)
  local out = {}
  for line in string.gmatch(tostring(md or "") .. "\n", "([^\n]*)\n") do
    line = string.gsub(line, "\r$", "")
    line = string.gsub(line, "^#+%s+", "")
    line = string.gsub(line, "`", "")
    out[#out + 1] = line
  end
  while #out > 0 and out[#out] == "" do out[#out] = nil end
  return out
end

M.GUIDE_HINT = "type aard guide for a quick start"

local INVMON_STATES = {
  on = "on (events keep the model current)",
  off = "off (the model goes stale without events)",
  unknown = "unknown (not set yet)",
  noevents = "no-events mode (invmon did not answer)",
}

function M.invmonState(st)
  local s = INVMON_STATES[st.invmon] or tostring(st.invmon)
  if st.invmonPending then s = s .. ", toggling" end
  if st.invmonSkipped then s = s .. "; not turned on automatically: " .. st.invmonSkipped end
  return s
end

function M.status(st, version)
  local c = st.counts or {}
  local out = {}
  out[#out + 1] = "aard-scripts " .. tostring(version)
  if st.seeded then
    out[#out + 1] = string.format("  model: scanned/verified %s ago%s%s", util.duration(st.age or 0),
      st.stale and (" - STALE: " .. tostring(st.staleWhy)) or "", st.job and (" - running: " .. st.job) or "")
  else
    out[#out + 1] = "  model: not scanned yet (aard scan)" .. (st.job and (" - running: " .. st.job) or "")
  end
  out[#out + 1] = string.format("  items: %d carried (%d bags), %d worn, %d in bags, %d keys; %d dirty%s",
    c.carried or 0, c.bags or 0, c.worn or 0, c.inBags or 0, c.keys or 0, c.dirty or 0,
    (st.vault or 0) > 0 and string.format("; %d remembered in the vault", st.vault) or "")
  out[#out + 1] = "  invmon: " .. M.invmonState(st)
  out[#out + 1] = string.format("  events applied: %d; drifts seen: %d%s", st.eventsApplied or 0, st.drifts or 0,
    st.lastDrift and string.format(" (last: %s, +%d -%d ~%d)", st.lastDrift.label, st.lastDrift.added,
      st.lastDrift.removed, st.lastDrift.changed) or "")
  out[#out + 1] = string.format("  uncertain: %s; needs refresh: %s",
    st.uncertain and ("yes (" .. tostring(st.uncertainWhy) .. ")") or "no", st.needsRefresh and "yes" or "no")
  out[#out + 1] = string.format("  generation %d, gear generation %d, character level %s",
    st.generation or 0, st.gearGeneration or 0, st.charLevel and tostring(st.charLevel) or "unknown")
  return out
end

function M.events(list)
  if #list == 0 then return { "no inventory events applied yet" } end
  local out = { string.format("last %d inventory events (oldest first):", #list) }
  for _, e in ipairs(list) do out[#out + 1] = "  " .. invmon.describe(e) end
  return out
end

local function names(list, max)
  local t = {}
  for i, it in ipairs(list) do
    if i > (max or 5) then t[#t + 1] = "..." break end
    t[#t + 1] = string.format("%s (%s)", tostring(it.name), util.idString(it.id))
  end
  return table.concat(t, ", ")
end

function M.verify(r)
  if r.status ~= "ok" then
    return { "verify " .. tostring(r.status) .. ": " .. tostring(r.error or "") .. " (model unchanged)" }
  end
  local out = {}
  if r.ok then
    out[#out + 1] = "verify: no drift" .. (r.rescanned and " (full rescan)" or "")
      .. ((#r.added + #r.removed + #r.changed) > 0 and
        string.format(" (%d expected differences fixed)", #r.added + #r.removed + #r.changed) or "")
  else
    out[#out + 1] = string.format("verify: DRIFT %d added, %d removed, %d changed%s; applied, written to drift.log",
      #r.added, #r.removed, #r.changed, r.rescanned and " (full rescan)" or "")
  end
  if #r.added > 0 then out[#out + 1] = "  added: " .. names(r.added) end
  if #r.removed > 0 then out[#out + 1] = "  removed: " .. names(r.removed) end
  for i, c in ipairs(r.changed) do
    if i > 5 then out[#out + 1] = "  ..." break end
    out[#out + 1] = string.format("  changed: %s (%s): %s%s", tostring(c.name), util.idString(c.id),
      table.concat(c.fields, ", "), c.expected and " (expected)" or "")
  end
  return out
end

function M.scanDone(counts, sent)
  return string.format("scan done (%d reads): %d carried (%d bags), %d worn, %d in bags, %d keys",
    sent or 0, counts.carried, counts.bags, counts.worn, counts.inBags, counts.keys)
end

return M
