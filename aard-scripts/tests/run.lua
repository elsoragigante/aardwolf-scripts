-- Plain Lua 5.1 test runner (no busted needed).
-- Run from anywhere:  luajit aard-scripts/tests/run.lua
-- Exit code 0 when every test passes, 1 otherwise.

local here = string.match(arg and arg[0] or "", "^(.*)[/\\]") or "."
local root = here .. "/.."
package.path = root .. "/src/?.lua;" .. here .. "/?.lua;" .. root .. "/tools/?.lua;" .. package.path

local T = require("testlib")
T.root = root

local files = {
  "test_prompt",
  "test_config",
  "test_itemdata",
  "test_screen",
  "test_model",
  "test_invmon",
  "test_toggle",
  "test_scan",
  "test_verify",
  "test_engine",
  "test_safety",
  "test_glue",
  "test_build",
  "test_guide",
  -- aard-inveq 0.5.1's suite, ported (Session B)
  "test_eq_colors",
  "test_eq_wearable",
  "test_eq_itemdata",
  "test_eq_compare",
  "test_eq_invdetails",
  "test_eq_slots",
  "test_eq_analyze",
  "test_eq_deep",
  "test_eq_report",
  "test_eq_screen",
  "test_eq_levelwatch",
  "test_eq_config",
  "test_eq_capture",
  "test_eq_scan",
  "test_eq_recorder",
  "test_eq_glue",
  "test_eq_api",
  "test_eq_dualwield",
  -- Session B: new
  "test_eq_cache",
  "test_eq_wear",
  "test_eq_shim",
  -- aard-invclean 0.5.0's suite, ported (Session C)
  "test_ic_util",
  "test_ic_itemdata",
  "test_ic_invdetails",
  "test_ic_messages",
  "test_ic_invfilter",
  "test_ic_screen",
  "test_ic_config",
  "test_ic_capture",
  "test_ic_scan",
  "test_ic_report",
  "test_ic_rules",
  "test_ic_classify",
  "test_ic_plan",
  "test_ic_actions",
  "test_ic_execute",
  "test_ic_actionlog",
  "test_ic_marks",
  "test_ic_safety",
  "test_ic_glue",
  "test_ic_deep",
  "test_ic_actions_glue",
  "test_ic_inveq",
  "test_ic_build",
  -- Session C: new
  "test_ic_verify",
  "test_ic_replies",
  "test_ic_unverified",
  "test_ic_coexist",
  "test_ic_eq",
  -- first real captures with invmon on (0.3.0 in Mudlet)
  "test_ic_captures",
}
for _, name in ipairs(files) do
  T.file(name)
  require(name)
end

os.exit(T.report() and 0 or 1)
