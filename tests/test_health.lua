local MiniTest = require("mini.test")
local eq = MiniTest.expect.equality

local child = MiniTest.new_child_neovim()

local function by_kind(entries, kind)
  local matches = {}
  for _, entry in ipairs(entries) do
    if entry.kind == kind then
      table.insert(matches, entry)
    end
  end
  return matches
end

local T = MiniTest.new_set({
  hooks = {
    pre_case = function()
      child.restart({ "--noplugin", "-u", "scripts/minimal_init.lua" })
      child.lua([[
        local health_test = {}
        _G.health_test = health_test
        health_test.real_system = vim.fn.system

        function health_test.setup()
          health_test.entries = {}
          health_test.executables = { git = 1, opencode = 1, curl = 1 }
          health_test.opencode_output = "opencode v2.6.4\n"
          health_test.git_output = "abc123\n"
          health_test.shell_error = 0
          health_test.opts = {
            reload = { enabled = true },
            quickfix = { enabled = true, open = "first" },
          }
          health_test.editor_status = {
            running = true,
            listening = true,
            attempted = true,
            port = 1234,
            port_source = "random",
            lock_path = "/tmp/opencode-test.lock",
            clients = 0,
            error = nil,
          }
          health_test.connection = { connected = false, active = false }
          health_test.scan = {
            state_dir = "/tmp/opencode-state",
            registrations = {},
            invalid = {},
          }
          vim.g.opencode_opts = nil
          vim.o.autoread = true
          vim.env.CLAUDE_CODE_SSE_PORT = nil
          vim.env.OPENCODE_EDITOR_SSE_PORT = nil
          vim.health = {
            start = function(name)
              table.insert(health_test.entries, { kind = "start", msg = name })
            end,
            info = function(msg)
              table.insert(health_test.entries, { kind = "info", msg = msg })
            end,
            ok = function(msg)
              table.insert(health_test.entries, { kind = "ok", msg = msg })
            end,
            warn = function(msg, advice)
              table.insert(health_test.entries, { kind = "warn", msg = msg, advice = advice })
            end,
            error = function(msg, advice)
              table.insert(health_test.entries, { kind = "error", msg = msg, advice = advice })
            end,
          }
          package.loaded["opencode.config"] = { opts = health_test.opts }
          package.loaded["opencode.editor"] = {
            status = function()
              return health_test.editor_status
            end,
          }
          package.loaded["opencode.server.discovery"] = {
            scan = function()
              return health_test.scan
            end,
            registrations = function()
              return health_test.scan.registrations
            end,
          }
          package.loaded["opencode.server.connection"] = {
            info = function()
              return health_test.connection
            end,
          }
        end

        function health_test.run()
          health_test.entries = {}
          package.loaded["opencode.config"].opts = health_test.opts
          health_test.real_system({ health_test.shell_error == 0 and "true" or "false" })
          vim.fn.executable = function(name)
            return health_test.executables[name] or 0
          end
          vim.fn.system = function(cmd)
            local name = type(cmd) == "table" and cmd[1] or cmd
            if name == "git" then
              return health_test.git_output
            elseif name == "opencode" then
              return health_test.opencode_output
            end
            return ""
          end
          require("opencode.health").check()
          return health_test.entries
        end
      ]])
    end,
    post_once = child.stop,
  },
})

T["missing git commit is informational"] = function()
  local entries = child.lua_get([=[(function()
    health_test.setup()
    health_test.git_output = "fatal: not a git repository\n"
    health_test.shell_error = 1
    return health_test.run()
  end)()]=])
  eq(#by_kind(entries, "warn"), 0)
  local found = false
  for _, entry in ipairs(by_kind(entries, "info")) do
    if entry.msg == "opencode.nvim git commit: unavailable" then
      found = true
    end
  end
  assert(found, "expected an informational unavailable commit line")
end

T["reports effective options and validates invalid values"] = function()
  local entries = child.lua_get([=[(function()
    health_test.setup()
    return health_test.run()
  end)()]=])
  eq(#by_kind(entries, "warn"), 0)
  local found = false
  for _, entry in ipairs(by_kind(entries, "info")) do
    if entry.msg:find("Effective options (defaults):", 1, true) and entry.msg:find("quickfix", 1, true) then
      found = true
    end
  end
  assert(found, "expected compact effective options in health output")
end

T["warns on invalid option values"] = function()
  local entries = child.lua_get([=[(function()
    health_test.setup()
    vim.g.opencode_opts = { reload = false, quickfix = { enabled = "yes", open = "frist" } }
    health_test.opts = { reload = false, quickfix = { enabled = "yes", open = "frist" } }
    return health_test.run()
  end)()]=])
  local warns = by_kind(entries, "warn")
  eq(#warns, 3)
  assert(warns[1].msg:find("reload` must be a table", 1, true), warns[1].msg)
  assert(warns[2].msg:find("quickfix.enabled` must be a boolean", 1, true), warns[2].msg)
  assert(warns[3].msg:find("quickfix.open` must be", 1, true), warns[3].msg)
end

T["warns on invalid quickfix presentation options"] = function()
  local entries = child.lua_get([=[(function()
    health_test.setup()
    vim.g.opencode_opts = {
      reload = { enabled = true },
      quickfix = {
        enabled = true,
        open = "first",
        highlight = "yes",
        height = 0,
        border = "yes",
        close_entry = 1,
        keymap_hint = "no",
      },
    }
    health_test.opts = vim.deepcopy(vim.g.opencode_opts)
    return health_test.run()
  end)()]=])
  local warns = by_kind(entries, "warn")
  eq(#warns, 5)
end

T["accepts Neovim prerelease builds at the minimum minor version"] = function()
  local entries = child.lua_get([=[(function()
    health_test.setup()
    getmetatable(vim.version).__call = function()
      return vim.version.parse("0.12.0-dev")
    end
    return health_test.run()
  end)()]=])
  eq(#by_kind(entries, "error"), 0)
end

T["rejects Neovim versions older than 0.12"] = function()
  local entries = child.lua_get([=[(function()
    health_test.setup()
    getmetatable(vim.version).__call = function()
      return vim.version.parse("0.11.9")
    end
    return health_test.run()
  end)()]=])
  local errors = by_kind(entries, "error")
  eq(#errors, 1)
  assert(errors[1].msg:find("Neovim 0.12", 1, true), errors[1].msg)
end

T["reports the opencode version with the executable name"] = function()
  local entries = child.lua_get([=[(function()
    health_test.setup()
    health_test.opencode_output = "opencode v2.6.4\n"
    return health_test.run()
  end)()]=])
  eq(#by_kind(entries, "warn"), 0)
  local found = false
  for _, entry in ipairs(by_kind(entries, "ok")) do
    if entry.msg == "`opencode` v2.6.4 available." then
      found = true
    end
  end
  assert(found, "expected opencode version with executable name")
end

T["warns on an opencode version older than the minimum"] = function()
  local entries = child.lua_get([=[(function()
    health_test.setup()
    health_test.opencode_output = "opencode v1.9.0\n"
    return health_test.run()
  end)()]=])
  local warns = by_kind(entries, "warn")
  eq(#warns, 1)
  assert(warns[1].msg:find("`opencode` v1.9.0 is older than the minimum supported version `2.0`", 1, true))
end

T["warns when opencode version output cannot be parsed"] = function()
  local entries = child.lua_get([=[(function()
    health_test.setup()
    health_test.opencode_output = "unknown build\n"
    return health_test.run()
  end)()]=])
  local warns = by_kind(entries, "warn")
  eq(#warns, 1)
  assert(warns[1].msg:find("Could not parse `opencode` version", 1, true), warns[1].msg)
end

T["errors when opencode version command fails"] = function()
  local entries = child.lua_get([=[(function()
    health_test.setup()
    health_test.opencode_output = "boom\n"
    health_test.shell_error = 1
    return health_test.run()
  end)()]=])
  local errors = by_kind(entries, "error")
  eq(#errors, 1)
  eq(errors[1].msg, "`opencode --version` failed.")
  eq(errors[1].advice, { "Output: boom" })
end

T["reports exhausted retries as a warning with the last error"] = function()
  local entries = child.lua_get([=[(function()
    health_test.setup()
    health_test.connection = {
      connected = false,
      active = true,
      retry_pending = false,
      attempting = false,
      retry_exhausted = true,
      retry_max = 10,
      retry_attempts = 10,
      retry_interval = 1000,
      last_error = "no server",
    }
    return health_test.run()
  end)()]=])
  local warns = by_kind(entries, "warn")
  eq(#warns, 1)
  assert(warns[1].msg:find("retries exhausted after 10 attempts", 1, true), warns[1].msg)
  assert(warns[1].msg:find("Last error: no server.", 1, true), warns[1].msg)
  eq(warns[1].advice, { "Reconnect the TUI or resume Neovim to retry." })
end

T["reports the IDE lock file poll interval while no TUI is connected"] = function()
  local entries = child.lua_get([=[(function()
    health_test.setup()
    return health_test.run()
  end)()]=])
  local found = false
  for _, entry in ipairs(by_kind(entries, "info")) do
    if entry.msg == "No TUI client connected yet; OpenCode checks the IDE lock file about every 10 seconds." then
      found = true
    end
  end
  assert(found, "expected the lock file poll interval message")
end

T["reports an editor server that has not started yet"] = function()
  local entries = child.lua_get([=[(function()
    health_test.setup()
    health_test.editor_status = { running = false, listening = false, attempted = false, clients = 0 }
    return health_test.run()
  end)()]=])
  eq(#by_kind(entries, "warn"), 0)
  eq(#by_kind(entries, "error"), 0)
  local found = false
  for _, entry in ipairs(by_kind(entries, "info")) do
    if entry.msg == "Editor WebSocket server has not started yet." then
      found = true
    end
  end
  assert(found, "expected an informational not-started message")
end

T["reports editor startup failure as an error"] = function()
  local entries = child.lua_get([=[(function()
    health_test.setup()
    health_test.editor_status = {
      running = false,
      listening = false,
      attempted = true,
      clients = 0,
      error = "Failed to start editor WebSocket server: boom",
    }
    return health_test.run()
  end)()]=])
  local errors = by_kind(entries, "error")
  eq(#errors, 1)
  assert(errors[1].msg:find("boom", 1, true), errors[1].msg)
end

T["errors when a running editor has no lock file"] = function()
  local entries = child.lua_get([=[(function()
    health_test.setup()
    health_test.editor_status.lock_path = nil
    return health_test.run()
  end)()]=])
  local errors = by_kind(entries, "error")
  eq(#errors, 1)
  assert(errors[1].msg:find("IDE lock file is missing", 1, true), errors[1].msg)
end

T["shows editor port overrides and client count wording"] = function()
  local entries = child.lua_get([=[(function()
    health_test.setup()
    vim.env.CLAUDE_CODE_SSE_PORT = "1111"
    vim.env.OPENCODE_EDITOR_SSE_PORT = "2222"
    health_test.editor_status.port_source = "CLAUDE_CODE_SSE_PORT"
    health_test.editor_status.clients = 1
    return health_test.run()
  end)()]=])
  local oks = by_kind(entries, "ok")
  local found_singular = false
  for _, entry in ipairs(oks) do
    if entry.msg:find("with 1 TUI client connected.", 1, true) then
      found_singular = true
    end
  end
  assert(found_singular, "expected singular TUI client wording")
  local found_source = false
  local found_env = false
  for _, entry in ipairs(by_kind(entries, "info")) do
    if entry.msg == "Editor port source: `CLAUDE_CODE_SSE_PORT`." then
      found_source = true
    elseif entry.msg == "Editor port environment: `CLAUDE_CODE_SSE_PORT=1111`, `OPENCODE_EDITOR_SSE_PORT=2222`." then
      found_env = true
    end
  end
  assert(found_source, "expected port source info")
  assert(found_env, "expected port environment info")
end

T["explains why SSE is inactive"] = function()
  local result = child.lua_get([=[(function()
    local out = {}
    local function inactive_message(status)
      health_test.setup()
      health_test.editor_status = status
      local entries = health_test.run()
      for _, entry in ipairs(entries) do
        if entry.kind == "info" and entry.msg:find("No active OpenCode SSE connection", 1, true) then
          return entry.msg
        end
      end
    end
    out.stopped = inactive_message({ running = false, listening = false, attempted = true, clients = 0 })
    out.connected_client = inactive_message({
      running = true,
      listening = true,
      attempted = true,
      port = 1234,
      lock_path = "/tmp/x",
      clients = 1,
    })
    out.waiting = inactive_message({
      running = true,
      listening = true,
      attempted = true,
      port = 1234,
      lock_path = "/tmp/x",
      clients = 0,
    })
    return out
  end)()]=])
  assert(result.stopped:find("editor WebSocket server is not running", 1, true), result.stopped)
  assert(
    result.connected_client:find("TUI client is connected but has not initialized", 1, true),
    result.connected_client
  )
  assert(result.waiting:find("waiting for a TUI to connect", 1, true), result.waiting)
end

T["lists all service registrations, invalid files, and dead pids"] = function()
  local result = child.lua_get([=[(function()
    health_test.setup()
    vim.uv.kill = function(pid)
      if pid == 424242 then
        return nil, "ESRCH: no such process", "ESRCH"
      end
      return 0
    end
    health_test.scan = {
      state_dir = "/tmp/opencode-state",
      registrations = {
        {
          url = "http://127.0.0.1:4096",
          name = "service.json",
          path = "/tmp/opencode-state/service.json",
          version = "2.6.4",
          pid = 111,
        },
        {
          url = "http://127.0.0.1:4097",
          name = "service-prod.json",
          path = "/tmp/opencode-state/service-prod.json",
          pid = 424242,
        },
      },
      invalid = {
        { name = "service-bad.json", path = "/tmp/opencode-state/service-bad.json", reason = "invalid JSON" },
      },
    }
    return { entries = health_test.run() }
  end)()]=])
  local registration_messages = {}
  for _, entry in ipairs(by_kind(result.entries, "info")) do
    if entry.msg:find("OpenCode background service", 1, true) then
      table.insert(registration_messages, entry.msg)
    end
  end
  eq(#registration_messages, 2)
  assert(registration_messages[1]:find("service.json", 1, true), registration_messages[1])
  assert(registration_messages[1]:find("http://127.0.0.1:4096", 1, true), registration_messages[1])
  assert(registration_messages[1]:find("v2.6.4", 1, true), registration_messages[1])
  assert(registration_messages[2]:find("service-prod.json", 1, true), registration_messages[2])
  local warns = by_kind(result.entries, "warn")
  eq(#warns, 2)
  assert(warns[1].msg:find("dead pid 424242", 1, true), warns[1].msg)
  assert(warns[2].msg:find("service-bad.json", 1, true), warns[2].msg)
  assert(warns[2].msg:find("invalid JSON", 1, true), warns[2].msg)
end

T["handles registrations without optional metadata"] = function()
  local result = child.lua_get([=[(function()
    health_test.setup()
    health_test.scan = {
      state_dir = "/tmp/opencode-state",
      registrations = {
        {
          url = "http://127.0.0.1:4096",
          name = "service.json",
          path = "/tmp/opencode-state/service.json",
          version = "2.6.4",
          pid = 111,
        },
        {
          url = "http://127.0.0.1:4097",
          name = "service-prod.json",
          path = "/tmp/opencode-state/service-prod.json",
        },
      },
      invalid = {},
    }
    return { entries = health_test.run() }
  end)()]=])
  local messages = {}
  for _, entry in ipairs(by_kind(result.entries, "info")) do
    if entry.msg:find("OpenCode background service", 1, true) then
      table.insert(messages, entry.msg)
    end
  end
  eq(#messages, 2)
  assert(messages[2]:find("service-prod.json", 1, true), messages[2])
  assert(not messages[2]:find("vim.NIL", 1, true), messages[2])
end

T["reports the searched state directory when no service is registered"] = function()
  local entries = child.lua_get([=[(function()
    health_test.setup()
    health_test.scan = { state_dir = "/custom/state/opencode", registrations = {}, invalid = {} }
    return health_test.run()
  end)()]=])
  local found = false
  for _, entry in ipairs(by_kind(entries, "info")) do
    if entry.msg:find("No OpenCode background service registered in `/custom/state/opencode`", 1, true) then
      found = true
    end
  end
  assert(found, "expected the searched state directory in the health output")
end

T["shows the last connection error while retrying"] = function()
  local entries = child.lua_get([=[(function()
    health_test.setup()
    health_test.connection = {
      connected = false,
      active = true,
      retry_pending = true,
      attempting = false,
      retry_exhausted = false,
      retry_attempts = 2,
      retry_max = 10,
      retry_interval = 1000,
      last_error = "connection lost\n  retry later.",
    }
    return health_test.run()
  end)()]=])
  local found = false
  for _, entry in ipairs(by_kind(entries, "info")) do
    if entry.msg:find("Last error: connection lost retry later.", 1, true) then
      found = true
    end
  end
  assert(found, "expected the last connection error in retry output")
end

return T
