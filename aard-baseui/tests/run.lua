-- Tests for aard-baseui. Run from anywhere:  luajit aard-baseui/tests/run.lua
-- Plain Lua 5.1 (LuaJIT); needs zip, unzip and xmllint on PATH.
local here = string.match(arg and arg[0] or "", "^(.*)[/\\]") or "."
local root = here .. "/.."
package.path = root .. "/tools/?.lua;" .. package.path
local packager = require("packager")

local passed, failed = 0, 0
local function test(name, fn)
  local ok, err = pcall(fn)
  if ok then
    passed = passed + 1
    print("ok    " .. name)
  else
    failed = failed + 1
    print("FAIL  " .. name .. "\n      " .. tostring(err))
  end
end

local function sh(cmd)
  local p = assert(io.popen(cmd .. " 2>&1"))
  local out = p:read("*a")
  local ok, _, code = p:close()
  -- LuaJIT 2.1 returns (true|nil, "exit", code); Lua 5.1 returns only true
  if code == nil then code = ok and 0 or 1 end
  return out, code
end

-- xmllint --xpath ends its output with one line feed of its own
local function xpathText(out)
  assert(string.sub(out, -1) == "\n", "xmllint output has no trailing line feed")
  return string.sub(out, 1, -2)
end

local function shq(s) return "'" .. string.gsub(s, "'", "'\\''") .. "'" end

-- first differing byte, for a readable failure
local function firstDiff(a, b)
  for i = 1, math.max(#a, #b) do
    if string.byte(a, i) ~= string.byte(b, i) then
      local line = select(2, string.gsub(string.sub(a, 1, i), "\n", "")) + 1
      return string.format("byte %d (line %d): %q vs %q", i, line,
        string.sub(a, i, i + 20), string.sub(b, i, i + 20))
    end
  end
end

local function assertSame(expected, actual, what)
  if expected ~= actual then
    error(string.format("%s differs (%d vs %d bytes) at %s", what, #expected, #actual,
      tostring(firstDiff(expected, actual))), 2)
  end
end

local function unescape(s)
  s = string.gsub(s, "&#(%d+);", function(n) return string.char(tonumber(n)) end)
  s = string.gsub(s, "&lt;", "<")
  s = string.gsub(s, "&gt;", ">")
  s = string.gsub(s, "&quot;", '"')
  s = string.gsub(s, "&apos;", "'")
  s = string.gsub(s, "&amp;", "&")
  return s
end

local source = packager.readFile(root .. "/" .. packager.SOURCE)
local pkg = root .. "/build/" .. packager.PACKAGE .. ".mpackage"
local xmlName = packager.PACKAGE .. ".xml"
local scratch = os.tmpname()
os.remove(scratch)
assert(os.execute("mkdir -p " .. shq(scratch)))

test("source compiles as Lua 5.1", function()
  assert(loadstring(source, "=" .. packager.SOURCE))
end)

test("source's ownPackage matches the package name", function()
  local own = string.match(source, '\nlocal ownPackage = "([^"]*)"\n')
  assert(own == packager.PACKAGE, "ownPackage is " .. tostring(own))
end)

test("the build succeeds", function()
  local out, code = sh("luajit " .. shq(root .. "/tools/build.lua"))
  assert(code == 0, out)
  local f = assert(io.open(pkg, "rb"), "no package at " .. pkg)
  f:close()
end)

test("the zip holds exactly config.lua and the XML, at its root", function()
  local out, code = sh("unzip -Z1 " .. shq(pkg))
  assert(code == 0, out)
  assert(out == "config.lua\n" .. xmlName .. "\n", "listing:\n" .. out)
end)

test("the zip unpacks cleanly", function()
  local out, code = sh("unzip -q -o " .. shq(pkg) .. " -d " .. shq(scratch))
  assert(code == 0, out)
  local out2, code2 = sh("unzip -tq " .. shq(pkg))
  assert(code2 == 0, out2)
end)

test("config.lua names the package and version", function()
  local env = {}
  local chunk = assert(loadfile(scratch .. "/config.lua"))
  setfenv(chunk, env)
  chunk()
  assert(env.mpackage == packager.PACKAGE, tostring(env.mpackage))
  assert(env.version == "1.0.0", tostring(env.version))
  assert(type(env.author) == "string" and type(env.description) == "string")
  assert(string.match(env.created or "", "^%d%d%d%d%-%d%d%-%d%dT"), tostring(env.created))
end)

test("the XML is well-formed (xmllint)", function()
  local out, code = sh("xmllint --noout " .. shq(scratch .. "/" .. xmlName))
  assert(code == 0, out)
end)

test("one folder holding one script, both tagged with the package", function()
  local xml = packager.readFile(scratch .. "/" .. xmlName)
  -- plain substring count: the package name has a "-", a Lua pattern character
  local function count(needle)
    local n, i = 0, 1
    while true do
      local at = string.find(xml, needle, i, true)
      if not at then return n end
      n, i = n + 1, at + 1
    end
  end
  assert(count("<ScriptGroup ") == 1)
  assert(count("<Script ") == 1)
  assert(count("<TriggerGroup") + count("<Trigger ") + count("<AliasGroup") + count("<Alias ") + count("<Timer ") + count("<Key ") == 0)
  assert(count("<packageName>" .. packager.PACKAGE .. "</packageName>") == 2)
  assert(count("<packageName>") == 2)
  local group = string.match(xml, '<ScriptGroup isActive="yes" isFolder="yes">%s*<name>(.-)</name>')
  local item = string.match(xml, '<Script isActive="yes" isFolder="no">%s*<name>(.-)</name>')
  assert(group == "aard-baseui", tostring(group))
  assert(item == "aard-baseui", tostring(item))
end)

test("embedded script equals the source file (Lua unescape)", function()
  local xml = packager.readFile(scratch .. "/" .. xmlName)
  local body = string.match(xml, '<Script isActive="yes" isFolder="no">.-<script>(.-)</script>')
  assert(body, "no <script> in the Script item")
  assertSame(source, unescape(body), "embedded script")
end)

test("embedded script equals the source file (xmllint's own parser)", function()
  local out, code = sh("xmllint --xpath 'string(/MudletPackage/ScriptPackage/ScriptGroup/Script/script)' "
    .. shq(scratch .. "/" .. xmlName))
  assert(code == 0, out)
  assertSame(source, xpathText(out), "xmllint's reading of the script")
end)

test("escaping survives an XML parser: & < > CR, quotes, UTF-8", function()
  local tricky = 'a && b < c > d\r\n"q" \'s\' ]]> <!-- x --> \226\151\144 &amp;\n'
  local path = scratch .. "/tricky.xml"
  local f = assert(io.open(path, "wb"))
  f:write(packager.xml(tricky))
  f:close()
  local out, code = sh("xmllint --xpath 'string(/MudletPackage/ScriptPackage/ScriptGroup/Script/script)' " .. shq(path))
  assert(code == 0, out)
  assertSame(tricky, xpathText(out), "tricky text")
end)

os.execute("rm -rf " .. shq(scratch))
print(string.format("\n%d passed, %d failed", passed, failed))
os.exit(failed == 0 and 0 or 1)
