-- Plain Lua 5.1 test runner (no busted needed).
-- Run from anywhere:  luajit aard-invclean/tests/run.lua   (or lua5.1 ...)
-- Exit code 0 when every test passes, 1 otherwise.

local here = string.match(arg and arg[0] or "", "^(.*)[/\\]") or "."
local root = here .. "/.."
package.path = root .. "/src/?.lua;" .. here .. "/?.lua;" .. root .. "/tools/?.lua;" .. package.path

local T = require("testlib")
T.root = root

local files = {
  "test_util",
  "test_itemdata",
  "test_invdetails",
  "test_messages",
  "test_invfilter",
  "test_screen",
  "test_config",
  "test_capture",
  "test_scan",
  "test_report",
  "test_rules",
  "test_classify",
  "test_plan",
  "test_actions",
  "test_execute",
  "test_actionlog",
  "test_marks",
  "test_safety",
  "test_glue",
  "test_deep",
  "test_actions_glue",
  "test_inveq",

  "test_build",
}
for _, name in ipairs(files) do
  T.file(name)
  require(name)
end

os.exit(T.report() and 0 or 1)
