-- The quick-start guide (0.3.1): docs/guide.md is the single source of
-- `aard guide`, the top of the root README.md and the start of the release
-- notes. These tests fail when the copies drift.
local T = require("testlib")
local packager = require("packager")
local notes = require("notes")
local text = require("aard.text")
local fakemudlet = require("fakemudlet")
local ic_report = require("aard.ic_report")

local function guide() return packager.guide(T.root) end

local function load(name, opts)
  opts = opts or {}
  local home = T.root .. "/build/test-home-guide-" .. name
  if not opts.keep then os.execute('rm -rf "' .. home .. '"') end
  if opts.config then
    os.execute('mkdir -p "' .. home .. '/aard-scripts-data"')
    local f = io.open(home .. "/aard-scripts-data/config.lua", "w")
    f:write(opts.config)
    f:close()
  end
  local fm = fakemudlet.new{ home = home, responses = {} }
  fm:load(packager.script(T.root, "test"))
  return fm, home
end

local function count(fm, s)
  local n = 0
  for _, e in ipairs(fm.echoed) do
    if string.find(e, s, 1, true) then n = n + 1 end
  end
  return n
end

T.test("guide.md: under 25 lines, the loop and the troubleshooting block", function(c)
  local lines = text.guideLines(guide())
  c.truthy(#lines <= 25, "lines: " .. #lines)
  c.eq(lines[1], "How to use it")
  c.truthy(string.find(guide(), "\n### If something looks wrong\n", 1, true))
end)

T.test("the package embeds guide.md as aard.guide", function(c)
  local fm = load("embed")
  c.eq(fm.env.require("aard.guide"), guide())
end)

T.test("aard guide prints guide.md's text (heading marks and backticks removed), nothing else, sends nothing", function(c)
  local fm = load("print")
  local before = #fm.echoed
  fm:input("aard guide")
  local out = {}
  for i = before + 1, #fm.echoed do out[#out + 1] = fm.echoed[i] end
  local want = {}
  for line in string.gmatch(guide(), "([^\n]*)\n") do
    line = string.gsub(string.gsub(line, "^#+ ", ""), "`", "")
    want[#want + 1] = line .. "\n"
  end
  while want[#want] == "\n" do want[#want] = nil end
  c.eq(table.concat(out), table.concat(want))
  c.eq(out[1], "How to use it\n")
  c.truthy(string.find(table.concat(out), "3. Run eqcheck and click the [wear] links", 1, true))
  c.eq(fm.sent, {})
end)

T.test("aard help mentions aard guide", function(c)
  local fm = load("help")
  fm:input("aard help")
  c.eq(count(fm, "aard guide               a quick start"), 1)
end)

T.test("first load after a fresh install: the hint once, never again", function(c)
  local fm = load("hint")
  c.eq(count(fm, text.GUIDE_HINT), 1, "first load")
  fm:uninstall("aard-scripts")
  local fm2 = load("hint", { keep = true })
  c.eq(count(fm2, text.GUIDE_HINT), 0, "second load (reinstall into the same profile)")
  local fm3 = load("hint", { keep = true })
  c.eq(count(fm3, text.GUIDE_HINT), 0, "third load")
end)

T.test("no hint when config.lua already exists (not a fresh install)", function(c)
  local fm = load("hint-config", { config = "return { }\n" })
  c.eq(count(fm, text.GUIDE_HINT), 0)
end)

T.test("the root README.md carries guide.md verbatim between the guide markers, before Install", function(c)
  local f = assert(io.open(T.root .. "/../README.md", "rb"))
  local readme = f:read("*a")
  f:close()
  local s = string.find(readme, "<!-- guide:start", 1, true)
  local e = string.find(readme, "<!-- guide:end -->", 1, true)
  c.truthy(s and e, "markers")
  local after = string.find(readme, "\n", s, true) + 1
  c.eq(string.sub(readme, after, e - 1), guide())
  local install = string.find(readme, "## Install", 1, true)
  c.truthy(install and install > e, "Install comes after the guide")
  local title = string.find(readme, "# Aardwolf-scripts", 1, true)
  c.eq(title, 1)
end)

T.test("release notes: guide.md first, then the CHANGELOG section, then the install paragraph", function(c)
  local f = assert(io.open(T.root .. "/CHANGELOG.md", "rb"))
  local changelog = f:read("*a")
  f:close()
  local g = guide()
  local text1 = notes.build{ guide = g, changelog = changelog, full = packager.VERSION .. "-beta.1",
    base = packager.VERSION, repo = "o/r" }
  c.eq(string.sub(text1, 1, #g), g, "begins with guide.md")
  local section = notes.section(changelog, packager.VERSION)
  c.truthy(section, "CHANGELOG has the packager version")
  local si = string.find(text1, section, 1, true)
  local ii = string.find(text1, "## Install", 1, true)
  c.truthy(si and si > #g and ii and ii > si, "order: guide, section, install")
  c.truthy(string.find(text1, "https://github.com/o/r/blob/main/aard-scripts/README.md", 1, true))
  -- forVersion reads the same files
  c.eq(notes.forVersion(T.root, "v" .. packager.VERSION .. "-beta.1", "o/r"), text1)
end)

T.test("release notes: the -beta.N section wins; no section uses the fallback", function(c)
  local cl = "# Changelog\n\n## [1.2.3-beta.2] - x\n\n- beta two\n\n## [1.2.3] - y\n\n- plain\n"
  c.eq(notes.section(cl, "1.2.3-beta.2"), "- beta two")
  c.eq(notes.section(cl, "1.2.3"), "- plain")
  c.eq(notes.section(cl, "9.9.9"), nil)
  local t = notes.build{ guide = "G\n", changelog = cl, full = "1.2.3-beta.1", base = "1.2.3" }
  c.truthy(string.find(t, "G\n\n- plain\n\n## Install", 1, true) == 1)
  t = notes.build{ guide = "G\n", changelog = cl, full = "9.9.9", base = "9.9.9",
    fallback = function() return "commits" end }
  c.truthy(string.find(t, "G\n\ncommits\n\n## Install", 1, true) == 1)
end)

T.test("every command the guide names exists with that spelling", function(c)
  local cmds = {}
  for cmd in string.gmatch(guide(), "`([^`]+)`") do cmds[#cmds + 1] = cmd end
  c.eq(#cmds, 12)
  local help = table.concat(text.HELP, "\n") .. "\n" .. table.concat(ic_report.HELP, "\n")
  for _, cmd in ipairs(cmds) do
    c.truthy(string.find(help, "  " .. cmd, 1, true), "listed in help: " .. cmd)
  end
  -- typed into the package: none is unknown or falls back to a help list
  local fm = load("commands")
  for _, cmd in ipairs(cmds) do
    if not string.find(cmd, "<id>", 1, true) and cmd ~= "aard help" then
      local before = #fm.echoed
      fm:input(cmd)
      local out = {}
      for i = before + 1, #fm.echoed do out[#out + 1] = fm.echoed[i] end
      out = table.concat(out)
      c.eq(string.find(out, "unknown command", 1, true), nil, cmd)
      c.eq(string.find(out, "Commands:", 1, true), nil, cmd .. " (invclean help fallback)")
    end
  end
end)
