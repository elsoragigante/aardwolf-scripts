-- inveq.report: plain-text lines for the console. Lua 5.1, no Mudlet APIs.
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

M.HELP = {
  "inveq commands:",
  "  inveq scan            compare every occupied slot (wearable, eqdata, compares, invdata)",
  "  inveq scan refresh    the same, re-reading the wearable table",
  "  inveq stop            abort a running scan or recording",
  "  inveq debug on|off    show captured lines instead of hiding them",
  "  inveq record <cmd>    send <cmd> and save its raw output to a file",
  "  inveq help            this list",
}

return M
