local MiniTest = require("mini.test")
local eq = MiniTest.expect.equality

local ICON = {
  idle = "󰚩",
  busy = "󱜙",
  error = "󱚡",
  disconnected = "󱚧",
}

local root = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h")
local child = MiniTest.new_child_neovim()

local T = MiniTest.new_set({
  hooks = {
    pre_case = function()
      child.restart({ "--noplugin", "-u", "scripts/minimal_init.lua" })
      child.lua([[
        local status_test = {}
        _G.status_test = status_test
        status_test.url = "http://127.0.0.1:4096"

        function status_test.event(kind, session_id)
          return { id = "1", type = kind, data = { sessionID = session_id } }
        end

        function status_test.new()
          local server = { url = status_test.url }
          local connected = true
          package.loaded["opencode.server.connection"] = {
            current = function()
              return connected and server or nil
            end,
          }
          local status = require("opencode.status")
          status.reset()
          return status, function(value)
            connected = value
          end
        end
      ]])
    end,
    post_once = child.stop,
  },
})

T["statusline shows idle when connected with no session errors or busy work"] = function()
  local result = child.lua_get([=[(function()
    local status = status_test.new()
    local initial = status.statusline()
    status.update(status_test.event("session.execution.succeeded", "s1"), status_test.url)
    return { initial = initial, after = status.statusline() }
  end)()]=])
  eq(result.initial, ICON.idle)
  eq(result.after, ICON.idle .. " 127.0.0.1:4096")
end

T["statusline prioritizes busy over error and idle"] = function()
  local result = child.lua_get([=[(function()
    local status = status_test.new()
    status.update(status_test.event("session.execution.succeeded", "s1"), status_test.url)
    status.update({ id = "2", type = "session.execution.failed", data = { sessionID = "s2", error = "boom" } }, status_test.url)
    local error_1 = status.statusline()
    status.update(status_test.event("session.execution.started", "s3"), status_test.url)
    local busy = status.statusline()
    status.update(status_test.event("session.execution.succeeded", "s3"), status_test.url)
    local error_2 = status.statusline()
    return { error_1 = error_1, busy = busy, error_2 = error_2 }
  end)()]=])
  eq(result.error_1:sub(1, #ICON.error), ICON.error)
  eq(result.busy:sub(1, #ICON.busy), ICON.busy)
  eq(result.error_2:sub(1, #ICON.error), ICON.error)
end

T["statusline treats retry as busy"] = function()
  local result = child.lua_get([=[(function()
    local status = status_test.new()
    status.update(status_test.event("session.retry.scheduled", "s1"), status_test.url)
    return { busy = status.statusline() }
  end)()]=])
  eq(result.busy:sub(1, #ICON.busy), ICON.busy)
end

T["statusline follows the v2 execution lifecycle"] = function()
  local result = child.lua_get([=[(function()
    local status = status_test.new()
    local lines = {}
    local function snap()
      table.insert(lines, status.statusline())
    end
    status.update(status_test.event("session.execution.started", "s1"), status_test.url)
    snap()
    status.update(status_test.event("session.execution.succeeded", "s1"), status_test.url)
    snap()
    status.update({ id = "3", type = "session.execution.failed", data = { sessionID = "s1", error = "boom" } }, status_test.url)
    snap()
    status.update(status_test.event("session.execution.started", "s1"), status_test.url)
    snap()
    status.update(status_test.event("session.execution.succeeded", "s1"), status_test.url)
    snap()
    status.update(status_test.event("session.execution.started", "s1"), status_test.url)
    snap()
    status.update(status_test.event("session.execution.interrupted", "s1"), status_test.url)
    snap()
    return { lines = lines }
  end)()]=])
  local expected = { ICON.busy, ICON.idle, ICON.error, ICON.busy, ICON.idle, ICON.busy, ICON.idle }
  eq(#result.lines, #expected)
  for i, icon in ipairs(expected) do
    eq(result.lines[i]:sub(1, #icon), icon)
  end
end

T["session.deleted and session.archived clear that session's status"] = function()
  local result = child.lua_get([=[(function()
    local status = status_test.new()
    status.update(status_test.event("session.execution.started", "s1"), status_test.url)
    status.update(status_test.event("session.deleted", "s1"), status_test.url)
    local after_delete = status.statusline()
    status.update({ id = "2", type = "session.execution.failed", data = { sessionID = "s2", error = "boom" } }, status_test.url)
    status.update(status_test.event("session.archived", "s2"), status_test.url)
    return { after_delete = after_delete, after_archive = status.statusline() }
  end)()]=])
  eq(result.after_delete, ICON.idle .. " 127.0.0.1:4096")
  eq(result.after_archive, ICON.idle .. " 127.0.0.1:4096")
end

T["statusline shows disconnected when SSE has no current server"] = function()
  local result = child.lua_get([=[(function()
    local status, set_connected = status_test.new()
    status.update(status_test.event("session.execution.succeeded", "s1"), status_test.url)
    set_connected(false)
    return { line = status.statusline() }
  end)()]=])
  eq(result.line, ICON.disconnected .. " 127.0.0.1:4096")
end

T["reset clears all session statuses and the server url"] = function()
  local result = child.lua_get([=[(function()
    local status = status_test.new()
    status.update(status_test.event("session.execution.started", "s1"), status_test.url)
    status.reset()
    return { line = status.statusline() }
  end)()]=])
  eq(result.line, ICON.idle)
end

T["disposed events reset all session statuses and the server url"] = function()
  local result = child.lua_get([=[(function()
    local results = {}
    for _, kind in ipairs({ "global.disposed", "server.instance.disposed" }) do
      local status = status_test.new()
      status.update(status_test.event("session.execution.started", "s1"), status_test.url)
      local before = status.statusline()
      status.update({ id = "2", type = kind, data = {} }, status_test.url)
      table.insert(results, { kind = kind, before = before, after = status.statusline() })
    end
    return results
  end)()]=])
  for _, item in ipairs(result) do
    eq(item.before:sub(1, #ICON.busy), ICON.busy, { fail_reason = item.kind })
    eq(item.after, ICON.idle, { fail_reason = item.kind })
  end
end

T["events without a string session ID are ignored"] = function()
  local result = child.lua_get([=[(function()
    local results = {}
    local cases = {
      { label = "number", data = { sessionID = 123 } },
      { label = "missing", data = {} },
      { label = "nil data", data = nil },
    }
    for _, case in ipairs(cases) do
      local status = status_test.new()
      status.update({ id = "1", type = "session.execution.started", data = case.data }, status_test.url)
      table.insert(results, { label = case.label, line = status.statusline() })
    end
    return results
  end)()]=])
  for _, item in ipairs(result) do
    eq(item.line, ICON.idle .. " 127.0.0.1:4096", { fail_reason = item.label })
  end
end

T["unknown event types do not change session status"] = function()
  local result = child.lua_get([=[(function()
    local status = status_test.new()
    status.update(status_test.event("session.execution.started", "s1"), status_test.url)
    status.update(
      { id = "2", type = "session.status", data = { sessionID = "s1", status = { type = "idle" } } },
      status_test.url
    )
    return { line = status.statusline() }
  end)()]=])
  eq(result.line:sub(1, #ICON.busy), ICON.busy)
end

T["plugin forwards status events with the event and url"] = function()
  local result = child.lua_get(
    [=[(function(root)
    local updates = {}
    package.loaded["opencode.status"] = {
      update = function(event, url)
        table.insert(updates, {
          type = event.type,
          session = event.data and event.data.sessionID,
          url = url,
        })
      end,
      reset = function() end,
    }
    dofile(root .. "/plugin/status.lua")
    local kinds = {
      "server.connected",
      "session.execution.started",
      "session.execution.succeeded",
      "session.execution.interrupted",
      "session.execution.failed",
      "session.retry.scheduled",
      "session.deleted",
      "session.archived",
      "global.disposed",
      "server.instance.disposed",
    }
    for _, kind in ipairs(kinds) do
      vim.api.nvim_exec_autocmds("User", {
        pattern = "OpencodeEvent:" .. kind,
        data = {
          event = { id = "1", type = kind, data = { sessionID = "s1" } },
          url = "http://127.0.0.1:4096",
        },
      })
    end
    return updates
  end)(...)]=],
    { root }
  )
  local expected = {
    "server.connected",
    "session.execution.started",
    "session.execution.succeeded",
    "session.execution.interrupted",
    "session.execution.failed",
    "session.retry.scheduled",
    "session.deleted",
    "session.archived",
    "global.disposed",
    "server.instance.disposed",
  }
  eq(#result, #expected)
  for index, kind in ipairs(expected) do
    eq(result[index].type, kind)
    eq(result[index].session, "s1")
    eq(result[index].url, "http://127.0.0.1:4096")
  end
end

T["plugin ignores unrelated events"] = function()
  local result = child.lua_get(
    [=[(function(root)
    local updates = {}
    package.loaded["opencode.status"] = {
      update = function(event, url)
        table.insert(updates, { event = event, url = url })
      end,
      reset = function() end,
    }
    dofile(root .. "/plugin/status.lua")
    for _, kind in ipairs({ "file.edited", "session.status" }) do
      vim.api.nvim_exec_autocmds("User", {
        pattern = "OpencodeEvent:" .. kind,
        data = {
          event = { id = "1", type = kind, data = {} },
          url = "http://127.0.0.1:4096",
        },
      })
    end
    return updates
  end)(...)]=],
    { root }
  )
  eq(result, {})
end

return T
