local MiniTest = require("mini.test")
local eq = MiniTest.expect.equality

local child = MiniTest.new_child_neovim()

local T = MiniTest.new_set({
  hooks = {
    pre_case = function()
      child.restart({ "--noplugin", "-u", "scripts/minimal_init.lua" })
    end,
    post_once = child.stop,
  },
})

T["get_diff requests the latest turn diff with bounded context and unwraps data"] = function()
  local result = child.lua_get([=[(function()
    local Server = require("opencode.server")
    local Promise = require("opencode.promise")
    local server = setmetatable({ url = "http://127.0.0.1:4096" }, { __index = Server })
    local calls = {}
    server.request = function(_, path, method, _, opts)
      table.insert(calls, { path = path, method = method, opts = opts })
      return Promise.resolve({
        data = {
          { file = "a.lua", patch = "@@ -1 +1 @@", additions = 1, deletions = 1, status = "modified" },
        },
      })
    end
    local value
    server:get_diff("ses_1", { directory = "/worktree" }):next(function(diff)
      value = diff
    end)
    local waited = vim.wait(1000, function()
      return value ~= nil
    end, 10, false)
    return { waited = waited, calls = calls, value = value }
  end)()]=])
  assert(result.waited, "expected diff result")
  eq(#result.calls, 1)
  eq(result.calls[1].path, "/api/session/ses_1/diff?context=3")
  eq(result.calls[1].method, "GET")
  eq(result.calls[1].opts.directory, "/worktree")
  eq(#result.value, 1)
  eq(result.value[1].file, "a.lua")
end

T["get_diff encodes session ids and defaults missing data to an empty list"] = function()
  local result = child.lua_get([=[(function()
    local Server = require("opencode.server")
    local Promise = require("opencode.promise")
    local server = setmetatable({ url = "http://127.0.0.1:4096" }, { __index = Server })
    local paths = {}
    local results = {}
    local cases = {
      { response_present = false },
      { response_present = true, response = {} },
      { response_present = true, response = { data = {} } },
    }
    for _, case in ipairs(cases) do
      local response = case.response_present and case.response or nil
      server.request = function(_, path)
        table.insert(paths, path)
        return Promise.resolve(response)
      end
      local value
      server:get_diff("ses/a b", {}):next(function(diff)
        value = diff
      end)
      local waited = vim.wait(1000, function()
        return value ~= nil
      end, 10, false)
      table.insert(results, { waited = waited, value = value })
    end
    return { paths = paths, results = results, expected_path = "/api/session/" .. vim.uri_encode("ses/a b") .. "/diff?context=3" }
  end)()]=])
  for index, item in ipairs(result.results) do
    eq(item.waited, true, { fail_reason = "case " .. index })
    eq(#item.value, 0, { fail_reason = "case " .. index })
  end
  for _, path in ipairs(result.paths) do
    eq(path, result.expected_path)
  end
end

T["curl uses opts.directory for x-opencode-directory"] = function()
  local result = child.lua_get([=[(function()
    local Server = require("opencode.server")
    local server = setmetatable({ url = "http://127.0.0.1:4096" }, { __index = Server })
    local captured
    vim.fn.jobstart = function(cmd)
      captured = cmd
      return 1
    end
    server:curl("/api/info", "GET", nil, function() end, function() end, { directory = "/worktree", max_time = 5 })
    local expected = "x-opencode-directory: " .. vim.uri_encode("/worktree")
    local found = false
    for _, arg in ipairs(captured or {}) do
      if arg == expected then
        found = true
      end
    end
    return { captured = captured, found = found }
  end)()]=])
  assert(result.captured, "expected curl command")
  eq(result.found, true, { fail_reason = vim.inspect(result.captured) })
end

return T
