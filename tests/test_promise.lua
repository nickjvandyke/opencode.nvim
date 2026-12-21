local MiniTest = require("mini.test")
local eq = MiniTest.expect.equality

local child = MiniTest.new_child_neovim()

local T = MiniTest.new_set({
  hooks = {
    pre_case = function()
      child.restart({ "--noplugin", "-u", "scripts/minimal_init.lua" })
      child.lua([[
        local pt = {}
        _G.pt = pt

        function pt.settle(promise)
          local result = { settled = false }
          promise:next(function(value)
            result.value = value
            result.settled = true
          end, function(err)
            result.error = err
            result.settled = true
          end)
          if not vim.wait(1000, function()
            return result.settled
          end, 10, false) then
            error("promise did not settle", 2)
          end
          return result
        end
      ]])
    end,
    post_once = child.stop,
  },
})

T["resolve and reject settle with the given value or reason"] = function()
  local result = child.lua_get([=[(function()
    local Promise = require("opencode.promise")
    local ok = pt.settle(Promise.resolve("value"))
    local bad = pt.settle(Promise.reject("reason"))
    return {
      value = ok.value,
      value_error = ok.error,
      error = bad.error,
      error_is_nil_value = bad.value == nil,
    }
  end)()]=])
  eq(result.value, "value")
  eq(result.value_error, nil)
  eq(result.error, "reason")
  eq(result.error_is_nil_value, true)
end

T["pending promises settle when the executor resolves or rejects later"] = function()
  local result = child.lua_get([=[(function()
    local Promise = require("opencode.promise")
    local resolve_later
    local pending = Promise.new(function(resolve)
      resolve_later = resolve
    end)
    local before = pt.settle(Promise.resolve("sync"))
    local states = {}
    local outcome = { settled = false }
    pending:next(function(value)
      outcome.value = value
      outcome.settled = true
    end)
    table.insert(states, outcome.settled)
    resolve_later("later")
    vim.wait(1000, function()
      return outcome.settled
    end, 10, false)
    table.insert(states, outcome.settled)
    return { before = before.value, states = states, value = outcome.value }
  end)()]=])
  eq(result.states, { false, true })
  eq(result.value, "later")
  eq(result.before, "sync")
end

T["chains transformed values and propagates rejections"] = function()
  local result = child.lua_get([=[(function()
    local Promise = require("opencode.promise")
    local chained = pt.settle(
      Promise.resolve(1)
        :next(function(value)
          return Promise.resolve(value + 1)
        end)
        :next(function(value)
          return Promise.resolve(value * 2)
        end)
    )
    local propagated = pt.settle(Promise.reject("boom"):next(function()
      return Promise.resolve("never")
    end))
    local failed_chain = pt.settle(Promise.resolve(1):next(function()
      return Promise.reject("chain-fail")
    end))
    return {
      chained = chained.value,
      propagated_error = propagated.error,
      propagated_is_nil = propagated.value == nil,
      failed_chain_error = failed_chain.error,
    }
  end)()]=])
  eq(result.chained, 4)
  eq(result.propagated_error, "boom")
  eq(result.propagated_is_nil, true)
  eq(result.failed_chain_error, "chain-fail")
end

T["next rejection handler and catch recover with a resolved promise"] = function()
  local result = child.lua_get([=[(function()
    local Promise = require("opencode.promise")
    local via_next = pt.settle(
      Promise.reject("boom"):next(nil, function(err)
        return Promise.resolve("recovered:" .. err)
      end)
    )
    local via_catch = pt.settle(Promise.reject("boom"):catch(function(err)
      return Promise.resolve("caught:" .. err)
    end))
    return {
      via_next = via_next.value,
      via_catch = via_catch.value,
    }
  end)()]=])
  eq(result.via_next, "recovered:boom")
  eq(result.via_catch, "caught:boom")
end

T["executor errors reject the returned promise when still pending"] = function()
  local result = child.lua_get([=[(function()
    local Promise = require("opencode.promise")
    local failed = pt.settle(Promise.new(function()
      error("executor boom")
    end))
    local fulfilled = pt.settle(Promise.new(function(resolve)
      resolve("kept")
      error("late boom")
    end))
    local rejected = pt.settle(Promise.new(function(_, reject)
      reject("kept-error")
      error("late boom")
    end))
    return {
      failed_error = failed.error,
      failed_is_nil = failed.value == nil,
      fulfilled = fulfilled.value,
      fulfilled_error = fulfilled.error,
      rejected_error = rejected.error,
      rejected_is_nil = rejected.value == nil,
    }
  end)()]=])
  eq(type(result.failed_error), "string")
  assert(result.failed_error:find("executor boom", 1, true), result.failed_error)
  eq(result.failed_is_nil, true)
  eq(result.fulfilled, "kept")
  eq(result.fulfilled_error, nil)
  eq(result.rejected_error, "kept-error")
  eq(result.rejected_is_nil, true)
end

T["callback errors reject the returned promise"] = function()
  local result = child.lua_get([=[(function()
    local Promise = require("opencode.promise")
    local on_fulfilled = pt.settle(Promise.resolve(1):next(function()
      error("explode")
    end))
    local on_rejected = pt.settle(Promise.reject("boom"):catch(function()
      error("caught explode")
    end))
    return {
      fulfilled_error = on_fulfilled.error,
      rejected_error = on_rejected.error,
    }
  end)()]=])
  eq(type(result.fulfilled_error), "string")
  assert(result.fulfilled_error:find("explode", 1, true), result.fulfilled_error)
  eq(type(result.rejected_error), "string")
  assert(result.rejected_error:find("caught explode", 1, true), result.rejected_error)
end

T["resolving with a promise assimilates its state"] = function()
  local result = child.lua_get([=[(function()
    local Promise = require("opencode.promise")
    local resolved = pt.settle(Promise.new(function(resolve)
      resolve(Promise.resolve("inner"))
    end))
    local rejected = pt.settle(Promise.new(function(resolve)
      resolve(Promise.reject("inner-fail"))
    end))
    return {
      resolved = resolved.value,
      rejected_error = rejected.error,
      rejected_is_nil = rejected.value == nil,
    }
  end)()]=])
  eq(result.resolved, "inner")
  eq(result.rejected_error, "inner-fail")
  eq(result.rejected_is_nil, true)
end

T["finally runs on fulfillment and rejection and preserves the outcome"] = function()
  local result = child.lua_get([=[(function()
    local Promise = require("opencode.promise")
    local calls = {}
    local fulfilled = pt.settle(Promise.resolve("ok"):finally(function()
      table.insert(calls, "fulfilled")
    end))
    local rejected = pt.settle(Promise.reject("bad"):finally(function()
      table.insert(calls, "rejected")
    end))
    return {
      calls = calls,
      fulfilled = fulfilled.value,
      rejected_error = rejected.error,
    }
  end)()]=])
  eq(result.calls, { "fulfilled", "rejected" })
  eq(result.fulfilled, "ok")
  eq(result.rejected_error, "bad")
end

T["finally runs once when its callback throws and rejects with the error"] = function()
  local result = child.lua_get([=[(function()
    local Promise = require("opencode.promise")
    local fulfilled_calls = 0
    local fulfilled = pt.settle(Promise.resolve("ok"):finally(function()
      fulfilled_calls = fulfilled_calls + 1
      error("finally boom")
    end))
    local rejected_calls = 0
    local rejected = pt.settle(Promise.reject("bad"):finally(function()
      rejected_calls = rejected_calls + 1
      error("finally boom on reject")
    end))
    return {
      fulfilled_calls = fulfilled_calls,
      fulfilled_error = fulfilled.error,
      rejected_calls = rejected_calls,
      rejected_error = rejected.error,
    }
  end)()]=])
  eq(result.fulfilled_calls, 1)
  eq(type(result.fulfilled_error), "string")
  assert(result.fulfilled_error:find("finally boom", 1, true), result.fulfilled_error)
  eq(result.rejected_calls, 1)
  eq(type(result.rejected_error), "string")
  assert(result.rejected_error:find("finally boom on reject", 1, true), result.rejected_error)
end

T["settled promises ignore later settlement"] = function()
  local result = child.lua_get([=[(function()
    local Promise = require("opencode.promise")
    local fulfilled = pt.settle(Promise.new(function(resolve, reject)
      resolve("first")
      reject("late")
    end))
    local rejected = pt.settle(Promise.new(function(resolve, reject)
      reject("first-error")
      resolve("late")
    end))
    return {
      fulfilled = fulfilled.value,
      fulfilled_error = fulfilled.error,
      rejected_error = rejected.error,
      rejected_is_nil = rejected.value == nil,
    }
  end)()]=])
  eq(result.fulfilled, "first")
  eq(result.fulfilled_error, nil)
  eq(result.rejected_error, "first-error")
  eq(result.rejected_is_nil, true)
end

T["repeated same-state settlement is ignored"] = function()
  local result = child.lua_get([=[(function()
    local Promise = require("opencode.promise")
    local fulfilled = pt.settle(Promise.new(function(resolve)
      resolve("first")
      resolve("second")
    end))
    local rejected = pt.settle(Promise.new(function(_, reject)
      reject("first-error")
      reject("second-error")
    end))
    return {
      fulfilled = fulfilled.value,
      fulfilled_error = fulfilled.error,
      rejected_error = rejected.error,
      rejected_is_nil = rejected.value == nil,
    }
  end)()]=])
  eq(result.fulfilled, "first")
  eq(result.fulfilled_error, nil)
  eq(result.rejected_error, "first-error")
  eq(result.rejected_is_nil, true)
end

return T
