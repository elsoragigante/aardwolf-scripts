-- aard.eq_recorder (ported from aard-inveq 0.5.1, inveq.recorder): collect the raw reply to one game command, for new
-- fixtures. Lua 5.1, no Mudlet APIs (the glue sends, times and writes).
--
-- The reply ends at the next prompt after output has started, or when no line
-- has arrived for `idle` seconds after output started, or after `max` seconds.
-- A prompt seen before any output (the previous command's prompt) is skipped,
-- unless text follows it on the same line: that is the reply sharing the
-- prompt's line, and the whole line is kept as the game sent it.
--
--   local r = recorder.new{ clock = fn, idle = 2, max = 20, promptPattern = ... }
--   r:start("compare lear wearable")
--   r:feed(line)  -> true when the recording just finished
--   r:tick(now)   -> true when it just finished by idle/max time
--   r.status      "recording" | "done" | "idle" | "timeout" | "cancelled"
--   r.lines       the recorded lines
local M = {}

local Recorder = {}
Recorder.__index = Recorder

M.DEFAULT_PROMPT = "^%[%d+/%d+hp .-%] >"

function M.new(opts)
  opts = opts or {}
  return setmetatable({
    clock = opts.clock or os.time,
    idle = opts.idle or 2,
    max = opts.max or 20,
    promptPattern = opts.promptPattern or M.DEFAULT_PROMPT,
    status = "new",
    lines = {},
  }, Recorder)
end

function Recorder:isActive()
  return self.status == "recording"
end

function Recorder:start(command)
  self.command = command
  self.lines = {}
  self.started = false
  self.status = "recording"
  self.startedAt = self.clock()
  self.lastLineAt = self.startedAt
end

-- Returns true when this line finished the recording.
function Recorder:feed(line)
  if self.status ~= "recording" then return false end
  line = string.gsub(tostring(line or ""), "\r$", "")
  local s, e = string.find(line, self.promptPattern)
  if s then
    local rest = string.sub(line, e + 1)
    local promptOnly = string.find(rest, "^%s*$") ~= nil
    if self.started then
      -- The next prompt: the reply is over. Text after it belongs to whatever
      -- comes next, so it is not recorded.
      self.status = "done"
      return true
    end
    if promptOnly then return false end -- the previous command's prompt
    -- The reply shares a line with the previous prompt. Keep it raw.
  end
  if not self.started and string.find(line, "^%s*$") then
    return false -- blank lines before the reply
  end
  self.started = true
  self.lines[#self.lines + 1] = line
  self.lastLineAt = self.clock()
  return false
end

-- Returns true when the recording just finished by time.
function Recorder:tick(now)
  if self.status ~= "recording" then return false end
  now = now or self.clock()
  if self.started and now - self.lastLineAt >= self.idle then
    self.status = "idle"
    return true
  end
  if now - self.startedAt >= self.max then
    self.status = "timeout"
    return true
  end
  return false
end

function Recorder:cancel()
  if self.status == "recording" then self.status = "cancelled" end
end

-- File contents: the recorded lines, newline-terminated.
function Recorder:text()
  if #self.lines == 0 then return "" end
  return table.concat(self.lines, "\n") .. "\n"
end

-- "compare lear wearable" -> "compare_lear_wearable" (max 40 chars).
function M.slug(command)
  local s = string.lower(tostring(command or ""))
  s = string.gsub(s, "[^%w]+", "_")
  s = string.gsub(s, "^_+", "")
  s = string.gsub(s, "_+$", "")
  if #s > 40 then s = string.sub(s, 1, 40) end
  if s == "" then s = "command" end
  return s
end

-- "<timestamp>_<slug>.txt". timestamp is a string such as "20261207-174500".
function M.fileName(timestamp, command)
  return timestamp .. "_" .. M.slug(command) .. ".txt"
end

return M
