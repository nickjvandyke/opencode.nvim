---Bounded reconnect retry scheduler with injectable timers.
local M = {}

local uv = vim.uv or vim.loop

M.INTERVAL_MS = 1000
M.MAX_ATTEMPTS = 10

---@class opencode.server.Retry
---@field _schedule fun(delay: integer, fn: fun()): any
---@field _cancel fun(token: any)
---@field interval integer
---@field max_attempts integer
---@field attempts integer
---@field timer any
---@field _exhausted boolean
local Retry = {}
Retry.__index = Retry

---@param delay integer
---@param fn fun()
---@return uv.uv_timer_t
local function default_schedule(delay, fn)
  local timer = uv.new_timer()
  if not timer then
    error("Failed to create reconnect timer")
  end
  timer:start(delay, 0, function()
    timer:stop()
    timer:close()
    vim.schedule(fn)
  end)
  return timer
end

---@param timer uv.uv_timer_t
local function default_cancel(timer)
  if timer and not timer:is_closing() then
    timer:stop()
    timer:close()
  end
end

---@class opencode.server.RetryOpts
---@field schedule? fun(delay: integer, fn: fun()): any
---@field cancel? fun(token: any)
---@field interval? integer
---@field max_attempts? integer

---@param opts? opencode.server.RetryOpts
---@return opencode.server.Retry
function M.new(opts)
  opts = opts or {}
  return setmetatable({
    _schedule = opts.schedule or default_schedule,
    _cancel = opts.cancel or default_cancel,
    interval = opts.interval or M.INTERVAL_MS,
    max_attempts = opts.max_attempts or M.MAX_ATTEMPTS,
    attempts = 0,
    timer = nil,
    _exhausted = false,
  }, Retry)
end

---@return boolean
function Retry:pending()
  return self.timer ~= nil
end

---@return integer
function Retry:attempts_used()
  return self.attempts
end

---@return boolean
function Retry:exhausted()
  return self._exhausted
end

---Schedule the next retry if one is not pending and the budget remains.
---@param fn fun()
---@return integer? delay_ms
function Retry:schedule(fn)
  if self.timer ~= nil then
    return nil
  end
  if self.attempts >= self.max_attempts then
    self._exhausted = true
    return nil
  end
  self.attempts = self.attempts + 1
  local timer
  timer = self._schedule(self.interval, function()
    if self.timer == timer then
      self.timer = nil
    end
    fn()
  end)
  self.timer = timer
  return self.interval
end

---Cancel a pending retry timer without changing the attempt budget.
function Retry:clear()
  local timer = self.timer
  self.timer = nil
  if timer ~= nil then
    self._cancel(timer)
  end
end

---Start a fresh attempt budget and cancel any pending retry.
function Retry:reset()
  self:clear()
  self.attempts = 0
  self._exhausted = false
end

---Cancel any pending retry and reset the attempt budget.
function Retry:cancel()
  self:reset()
end

return M
