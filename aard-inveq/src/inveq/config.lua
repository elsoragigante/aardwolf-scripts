-- inveq.config: default settings. Lua 5.1, no Mudlet APIs.
-- Change values here and rebuild, or set them at runtime: inveq.config.timeout = 8
local M = {}

-- Seconds to wait for one block (wearable, eqdata, a compare, invdata) to finish.
M.timeout = 5

-- Minimum seconds between two commands sent by a scan.
M.sendDelay = 0.25

-- Slot keywords a scan never compares, even when something is worn there.
M.ignore = { "sleeping" }

-- The game's prompt. Lines containing it are never hidden. Lua pattern for:
--   ^\[\d+/\d+hp .*\] >
M.promptPattern = "^%[%d+/%d+hp .-%] >"

-- Recorder: stop when no line has arrived for this many seconds after output
-- started, or after maxSeconds in total.
M.recordIdle = 2
M.recordMax = 20

-- Name of the installed Mudlet package (config.lua `mpackage`).
M.packageName = "aard-inveq"

return M
