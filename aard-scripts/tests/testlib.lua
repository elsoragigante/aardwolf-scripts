-- Tiny test helpers for tests/run.lua. Lua 5.1.
local T = { passed = 0, failed = 0, failures = {}, current = "" }

function T.file(name)
  T.current = name
  print("== " .. name)
end

local function show(v)
  if type(v) == "string" then return string.format("%q", v) end
  if type(v) == "table" then
    local parts = {}
    for i = 1, #v do parts[#parts + 1] = show(v[i]) end
    return "{" .. table.concat(parts, ", ") .. "}"
  end
  return tostring(v)
end

local function deepEqual(a, b)
  if type(a) ~= type(b) then return false end
  if type(a) ~= "table" then return a == b end
  for k, v in pairs(a) do
    if not deepEqual(v, b[k]) then return false end
  end
  for k in pairs(b) do
    if a[k] == nil then return false end
  end
  return true
end

-- T.test("name", function(check) check.eq(actual, expected, "label") end)
function T.test(name, fn)
  local errors = {}
  local check = {}
  function check.eq(actual, expected, label)
    if not deepEqual(actual, expected) then
      errors[#errors + 1] = string.format("%s: expected %s, got %s",
        label or "value", show(expected), show(actual))
    end
  end
  function check.truthy(v, label)
    if not v then errors[#errors + 1] = (label or "value") .. ": expected truthy, got " .. show(v) end
  end
  local ok, err = pcall(fn, check)
  if not ok then errors[#errors + 1] = "error: " .. tostring(err) end
  if #errors == 0 then
    T.passed = T.passed + 1
    print("  ok   " .. name)
  else
    T.failed = T.failed + 1
    print("  FAIL " .. name)
    for _, e in ipairs(errors) do print("       " .. e) end
    T.failures[#T.failures + 1] = T.current .. ": " .. name
  end
end

-- aard-inveq's and aard-invclean's ported tests name their fixtures
-- without the from-inveq/ or from-invclean/ folder: a name not found at the
-- top is looked up there (the two sets share no file name).
function T.fixture(name)
  local path = T.root .. "/fixtures/" .. name
  local f = io.open(path, "rb")
  for _, dir in ipairs({ "from-inveq", "from-invclean" }) do
    if f then break end
    path = T.root .. "/fixtures/" .. dir .. "/" .. name
    f = io.open(path, "rb")
  end
  assert(f, "missing fixture " .. path)
  local s = f:read("*a")
  f:close()
  return s
end

-- Lines from..to (1-based, inclusive) of a fixture, as one string.
function T.fixtureLines(name, from, to)
  local util = require("aard.util")
  local lines = util.toLines(T.fixture(name))
  local out = {}
  for i = from, to or #lines do out[#out + 1] = lines[i] end
  return table.concat(out, "\n")
end

function T.report()
  print(string.format("\n%d passed, %d failed", T.passed, T.failed))
  return T.failed == 0
end

return T
