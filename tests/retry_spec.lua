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

return {
  {
    "retries once per second for up to 10 attempts",
    function()
      local clock, schedule, cancel = fake_clock()
      local retry = Retry.new({ schedule = schedule, cancel = cancel })
      local delays = {}
      for _ = 1, 10 do
        local delay = retry:schedule(function() end)
        table.insert(delays, delay)
        local timer = retry.timer
        assert(timer, "expected pending timer")
        assert(timer.delay == 1000)
        timer.fn()
        assert(not retry:pending())
      end
      assert(vim.deep_equal(delays, { 1000, 1000, 1000, 1000, 1000, 1000, 1000, 1000, 1000, 1000 }))
      assert(retry:attempts_used() == 10)
      assert(not retry:exhausted())

      local final_delay = retry:schedule(function() end)
      assert(final_delay == nil)
      assert(retry:exhausted())
      assert(not retry:pending())
      assert(#clock.timers == 10)
    end,
  },
  {
    "single-flight ignores extra retry requests",
    function()
      local _, schedule, cancel = fake_clock()
      local retry = Retry.new({ schedule = schedule, cancel = cancel })
      local first = retry:schedule(function() end)
      assert(first == 1000)
      local second = retry:schedule(function() end)
      assert(second == nil, "expected only one pending retry")
      assert(retry:attempts_used() == 1)
    end,
  },
  {
    "reset starts a fresh 10-attempt budget",
    function()
      local _, schedule, cancel = fake_clock()
      local retry = Retry.new({ schedule = schedule, cancel = cancel })
      for _ = 1, 10 do
        retry:schedule(function() end)
        retry.timer.fn()
      end
      assert(retry:schedule(function() end) == nil)
      assert(retry:exhausted())

      retry:reset()
      assert(retry:attempts_used() == 0)
      assert(not retry:exhausted())
      assert(retry:schedule(function() end) == 1000)
      assert(retry:attempts_used() == 1)
    end,
  },
  {
    "cancel clears pending timer and resets budget",
    function()
      local clock, schedule, cancel = fake_clock()
      local retry = Retry.new({ schedule = schedule, cancel = cancel })
      local fired = false
      retry:schedule(function()
        fired = true
      end)
      assert(retry:pending())
      retry:cancel()
      assert(not retry:pending())
      assert(#clock.canceled == 1)
      assert(clock.canceled[1].canceled == true)
      assert(retry:attempts_used() == 0)
      assert(not retry:exhausted())
      assert(fired == false)
    end,
  },
}
