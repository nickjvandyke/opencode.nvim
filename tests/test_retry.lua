local MiniTest = require("mini.test")
local eq = MiniTest.expect.equality
local Retry = require("opencode.server.retry")

local function fake_clock()
  local clock = { timers = {}, canceled = {} }
  local function schedule(delay, fn)
    local timer = { delay = delay, fn = fn, canceled = false }
    table.insert(clock.timers, timer)
    return timer
  end
  local function cancel(timer)
    timer.canceled = true
    table.insert(clock.canceled, timer)
  end
  return clock, schedule, cancel
end

local T = MiniTest.new_set()

T["retries once per second for up to 10 attempts"] = function()
  local clock, schedule, cancel = fake_clock()
  local retry = Retry.new({ schedule = schedule, cancel = cancel })
  local delays = {}
  for _ = 1, 10 do
    local delay = retry:schedule(function() end)
    table.insert(delays, delay)
    local timer = retry.timer
    assert(timer, "expected pending timer")
    eq(timer.delay, 1000)
    timer.fn()
    eq(retry:pending(), false)
  end
  eq(delays, { 1000, 1000, 1000, 1000, 1000, 1000, 1000, 1000, 1000, 1000 })
  eq(retry:attempts_used(), 10)
  eq(retry:exhausted(), false)

  local final_delay = retry:schedule(function() end)
  eq(final_delay, nil)
  eq(retry:exhausted(), true)
  eq(retry:pending(), false)
  eq(#clock.timers, 10)
end

T["single-flight ignores extra retry requests"] = function()
  local _, schedule, cancel = fake_clock()
  local retry = Retry.new({ schedule = schedule, cancel = cancel })
  local first = retry:schedule(function() end)
  eq(first, 1000)
  local second = retry:schedule(function() end)
  eq(second, nil, { fail_reason = "expected only one pending retry" })
  eq(retry:attempts_used(), 1)
end

T["reset starts a fresh 10-attempt budget"] = function()
  local _, schedule, cancel = fake_clock()
  local retry = Retry.new({ schedule = schedule, cancel = cancel })
  for _ = 1, 10 do
    retry:schedule(function() end)
    retry.timer.fn()
  end
  eq(retry:schedule(function() end), nil)
  eq(retry:exhausted(), true)

  retry:reset()
  eq(retry:attempts_used(), 0)
  eq(retry:exhausted(), false)
  eq(retry:schedule(function() end), 1000)
  eq(retry:attempts_used(), 1)
end

T["a stale timer does not clear a newer pending timer"] = function()
  local _, schedule, cancel = fake_clock()
  local retry = Retry.new({ schedule = schedule, cancel = cancel })
  retry:schedule(function() end)
  local stale = retry.timer
  retry:reset()
  retry:schedule(function() end)
  local current = retry.timer
  assert(stale ~= nil and current ~= nil and stale ~= current)
  stale.fn()
  eq(retry:pending(), true)
  eq(retry.timer, current)
  current.fn()
  eq(retry:pending(), false)
end

T["custom interval and attempt budget are honored"] = function()
  local clock, schedule, cancel = fake_clock()
  local retry = Retry.new({ schedule = schedule, cancel = cancel, interval = 250, max_attempts = 2 })
  eq(retry:schedule(function() end), 250)
  eq(retry.timer.delay, 250)
  retry.timer.fn()
  eq(retry:schedule(function() end), 250)
  retry.timer.fn()
  eq(retry:attempts_used(), 2)
  eq(retry:exhausted(), false)
  eq(retry:schedule(function() end), nil)
  eq(retry:exhausted(), true)
  eq(#clock.timers, 2)
end

T["reset cancels the pending timer and starts a fresh budget"] = function()
  local clock, schedule, cancel = fake_clock()
  local retry = Retry.new({ schedule = schedule, cancel = cancel })
  local fired = false
  retry:schedule(function()
    fired = true
  end)
  eq(retry:pending(), true)
  retry:reset()
  eq(retry:pending(), false)
  eq(#clock.canceled, 1)
  eq(clock.canceled[1].canceled, true)
  eq(retry:attempts_used(), 0)
  eq(retry:exhausted(), false)
  eq(fired, false)
end

return T
