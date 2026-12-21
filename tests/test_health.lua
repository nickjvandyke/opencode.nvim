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
            port = 1234,
            lock_path = "/tmp/opencode-test.lock",
            clients = 0,
          }
          health_test.connection = { connected = false, active = false }
          health_test.registrations = {}
          vim.g.opencode_opts = nil
          vim.o.autoread = true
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
            registrations = function()
              return health_test.registrations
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

T["reports exhausted retries as a warning"] = function()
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
    }
    return health_test.run()
  end)()]=])
  local warns = by_kind(entries, "warn")
  eq(#warns, 1)
  assert(warns[1].msg:find("retries exhausted after 10 attempts", 1, true), warns[1].msg)
  eq(warns[1].advice, { "Reconnect the TUI or resume Neovim to retry." })
end

return T
