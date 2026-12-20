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

T["curl adds basic auth only when a password is set"] = function()
  local result = child.lua_get([=[(function()
    local Server = require("opencode.server")
    local cmds = {}
    vim.fn.jobstart = function(cmd)
      table.insert(cmds, cmd)
      return 1
    end
    local function user_arg(password)
      local server = setmetatable({ url = "http://127.0.0.1:4096", password = password }, { __index = Server })
      server:curl("/api/info", "GET", nil, function() end, function() end)
      local cmd = cmds[#cmds]
      for index, arg in ipairs(cmd) do
        if arg == "--user" then
          return cmd[index + 1]
        end
      end
    end
    return {
      with_password = user_arg("secret"),
      without_password = user_arg(nil),
      empty_password = user_arg(""),
    }
  end)()]=])
  eq(result.with_password, "opencode:secret")
  eq(result.without_password, nil)
  eq(result.empty_password, nil)
end

T["curl applies max-time unless the request is persistent"] = function()
  local result = child.lua_get([=[(function()
    local Server = require("opencode.server")
    local cmds = {}
    vim.fn.jobstart = function(cmd)
      table.insert(cmds, cmd)
      return 1
    end
    local server = setmetatable({ url = "http://127.0.0.1:4096" }, { __index = Server })
    local function max_time(opts)
      server:curl("/api/info", "GET", nil, function() end, function() end, opts)
      local cmd = cmds[#cmds]
      for index, arg in ipairs(cmd) do
        if arg == "--max-time" then
          return cmd[index + 1]
        end
      end
      return nil
    end
    return {
      default = max_time(nil),
      custom = max_time({ max_time = 5 }),
      persistent = max_time({ persistent = true }),
    }
  end)()]=])
  eq(result.default, 2)
  eq(result.custom, 5)
  eq(result.persistent, nil)
end

T["curl encodes request bodies and sends an empty table as an object"] = function()
  local result = child.lua_get([=[(function()
    local Server = require("opencode.server")
    local cmds = {}
    vim.fn.jobstart = function(cmd)
      table.insert(cmds, cmd)
      return 1
    end
    local server = setmetatable({ url = "http://127.0.0.1:4096" }, { __index = Server })
    local function body_arg(body)
      server:curl("/api/info", "POST", body, function() end, function() end)
      local cmd = cmds[#cmds]
      for index, arg in ipairs(cmd) do
        if arg == "-d" then
          return cmd[index + 1]
        end
      end
      return nil
    end
    local encoded = vim.fn.json_encode({ foo = "bar" })
    return {
      empty = body_arg({}),
      object = body_arg({ foo = "bar" }),
      expected_object = encoded,
      nil_body = body_arg(nil),
    }
  end)()]=])
  eq(result.empty, "{}")
  eq(result.object, result.expected_object)
  eq(result.nil_body, nil)
end

T["curl defaults x-opencode-directory to cwd unless cwd is empty"] = function()
  local result = child.lua_get([=[(function()
    local Server = require("opencode.server")
    local cmds = {}
    vim.fn.jobstart = function(cmd)
      table.insert(cmds, cmd)
      return 1
    end
    local server = setmetatable({ url = "http://127.0.0.1:4096" }, { __index = Server })
    local function directory_header()
      server:curl("/api/info", "GET", nil, function() end, function() end)
      local cmd = cmds[#cmds]
      for _, arg in ipairs(cmd) do
        if type(arg) == "string" and arg:match("^x%-opencode%-directory:") then
          return arg
        end
      end
      return nil
    end
    local default_header = directory_header()
    local original_getcwd = vim.fn.getcwd
    vim.fn.getcwd = function()
      return ""
    end
    local empty_header = directory_header()
    vim.fn.getcwd = original_getcwd
    return {
      default_header = default_header,
      expected_header = "x-opencode-directory: " .. vim.uri_encode(vim.fn.getcwd()),
      empty_header = empty_header,
    }
  end)()]=])
  eq(result.default_header, result.expected_header)
  eq(result.empty_header, nil)
end

T["curl parses SSE frames and reports heartbeat comments"] = function()
  local result = child.lua_get([=[(function()
    local Server = require("opencode.server")
    local job
    vim.fn.jobstart = function(_, opts)
      job = opts
      return 1
    end
    local server = setmetatable({ url = "http://127.0.0.1:4096" }, { __index = Server })
    local successes, errors, heartbeats = {}, {}, 0
    server:curl(
      "/api/event",
      "GET",
      nil,
      function(response)
        table.insert(successes, response)
      end,
      function(msg, code, status)
        table.insert(errors, { msg = msg, code = code, status = status })
      end,
      {
        persistent = true,
        on_heartbeat = function()
          heartbeats = heartbeats + 1
        end,
      }
    )
    job.on_stdout(nil, {
      ": heartbeat",
      'data: {"id":"1","type":"a","data":{}}',
      "",
      'data: {"id":"2","type":"b","data":{}}',
      "",
    })
    local ok = vim.wait(1000, function()
      return #successes == 2 and heartbeats == 1
    end, 10, false)
    return { ok = ok, successes = successes, errors = errors, heartbeats = heartbeats }
  end)()]=])
  eq(result.ok, true)
  eq(result.heartbeats, 1)
  eq(#result.errors, 0)
  eq(result.successes, {
    { id = "1", type = "a", data = vim.empty_dict() },
    { id = "2", type = "b", data = vim.empty_dict() },
  })
end

T["curl reports JSON decode failures to on_error"] = function()
  local result = child.lua_get([=[(function()
    local Server = require("opencode.server")
    local job
    vim.fn.jobstart = function(_, opts)
      job = opts
      return 1
    end
    local server = setmetatable({ url = "http://127.0.0.1:4096" }, { __index = Server })
    local errors = {}
    server:curl("/api/event", "GET", nil, function() end, function(msg, code, status)
      table.insert(errors, { msg = msg, code = code, status = status })
    end, { persistent = true })
    job.on_stdout(nil, { "data: not-json", "" })
    local ok = vim.wait(1000, function()
      return #errors == 1
    end, 10, false)
    return { ok = ok, error = errors[1] }
  end)()]=])
  eq(result.ok, true)
  eq(result.error.code, -1)
  eq(result.error.status, nil)
  assert(result.error.msg:find("Failed to decode response from http://127.0.0.1:4096/api/event", 1, true))
  assert(result.error.msg:find("Response: not-json", 1, true), result.error.msg)
end

T["curl decodes the response buffer when the process exits successfully"] = function()
  local result = child.lua_get([=[(function()
    local Server = require("opencode.server")
    local job
    vim.fn.jobstart = function(_, opts)
      job = opts
      return 1
    end
    local server = setmetatable({ url = "http://127.0.0.1:4096" }, { __index = Server })
    local successes, errors = {}, {}
    server:curl("/api/info", "GET", nil, function(response)
      table.insert(successes, response)
    end, function(msg)
      table.insert(errors, msg)
    end)
    job.on_stdout(nil, { '{"version":"2.1"}', "" })
    job.on_exit(nil, 0)
    local ok = vim.wait(1000, function()
      return #successes == 1
    end, 10, false)
    return { ok = ok, successes = successes, errors = errors }
  end)()]=])
  eq(result.ok, true)
  eq(#result.errors, 0)
  eq(result.successes, { { version = "2.1" } })
end

T["curl reports nil for empty successful responses"] = function()
  local result = child.lua_get([=[(function()
    local Server = require("opencode.server")
    local job
    vim.fn.jobstart = function(_, opts)
      job = opts
      return 1
    end
    local server = setmetatable({ url = "http://127.0.0.1:4096" }, { __index = Server })
    local calls = 0
    local value = "unset"
    server:curl("/api/info", "GET", nil, function(response)
      calls = calls + 1
      value = response
    end, function() end)
    job.on_exit(nil, 0)
    local ok = vim.wait(1000, function()
      return calls == 1
    end, 10, false)
    return { ok = ok, calls = calls, value_is_nil = value == nil }
  end)()]=])
  eq(result.ok, true)
  eq(result.calls, 1)
  eq(result.value_is_nil, true)
end

T["curl reports failure details, exit code, and HTTP status"] = function()
  local result = child.lua_get([=[(function()
    local Server = require("opencode.server")
    local job
    vim.fn.jobstart = function(_, opts)
      job = opts
      return 1
    end
    local server = setmetatable({ url = "http://127.0.0.1:4096" }, { __index = Server })
    local errors = {}
    server:curl("/api/info", "GET", nil, function() end, function(msg, code, status)
      table.insert(errors, { msg = msg, code = code, status = status })
    end)
    job.on_stdout(nil, { 'data: {"error":"nope"}' })
    job.on_stderr(nil, { "curl: (22) The requested URL returned error: 401", "" })
    job.on_exit(nil, 22)
    local ok = vim.wait(1000, function()
      return #errors == 1
    end, 10, false)
    return { ok = ok, error = errors[1] }
  end)()]=])
  eq(result.ok, true)
  eq(result.error.code, 22)
  eq(result.error.status, 401)
  assert(
    result.error.msg:find("Request to http://127.0.0.1:4096/api/info failed with exit code: 22", 1, true),
    result.error.msg
  )
  assert(result.error.msg:find('Response:\n{"error":"nope"}', 1, true), result.error.msg)
  assert(result.error.msg:find("Stderr:\ncurl: (22) The requested URL returned error: 401", 1, true), result.error.msg)
end

T["Server.new strips a trailing slash and stores the version from info"] = function()
  local result = child.lua_get([=[(function()
    local Server = require("opencode.server")
    local requests = {}
    local original_curl = Server.curl
    Server.curl = function(self, path, method, body, on_success)
      table.insert(requests, {
        path = path,
        method = method,
        url = self.url,
        password = self.password,
      })
      on_success({ version = "2.1.0" })
      return 1
    end
    local value
    Server.new("http://127.0.0.1:4096/", "pw"):next(function(server)
      value = server
    end)
    local waited = vim.wait(1000, function()
      return value ~= nil
    end, 10, false)
    Server.curl = original_curl
    return {
      waited = waited,
      requests = requests,
      url = value and value.url,
      password = value and value.password,
      version = value and value.version,
    }
  end)()]=])
  eq(result.waited, true)
  eq(result.requests, {
    { path = "/api/info", method = "GET", url = "http://127.0.0.1:4096", password = "pw" },
  })
  eq(result.url, "http://127.0.0.1:4096")
  eq(result.password, "pw")
  eq(result.version, "2.1.0")
end

T["Server.new rejects when the info request fails"] = function()
  local result = child.lua_get([=[(function()
    local Server = require("opencode.server")
    local original_curl = Server.curl
    Server.curl = function(_, _, _, _, _, on_error)
      on_error("connection refused", 7)
      return 1
    end
    local settled = { done = false }
    Server.new("http://127.0.0.1:4096/", "pw"):next(function(value)
      settled.value = value
      settled.done = true
    end, function(err)
      settled.error = err
      settled.done = true
    end)
    local waited = vim.wait(1000, function()
      return settled.done
    end, 10, false)
    Server.curl = original_curl
    return {
      waited = waited,
      error = settled.error,
      has_value = settled.value ~= nil,
    }
  end)()]=])
  eq(result.waited, true)
  eq(result.error, "connection refused")
  eq(result.has_value, false)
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
