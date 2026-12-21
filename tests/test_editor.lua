local MiniTest = require("mini.test")
local eq = MiniTest.expect.equality

local child = MiniTest.new_child_neovim()

local T = MiniTest.new_set({
  hooks = {
    pre_case = function()
      child.restart({ "--noplugin", "-u", "scripts/minimal_init.lua" })
      child.lua([[
        local editor_test = {}
        _G.editor_test = editor_test

        function editor_test.setup()
          local home = vim.fn.tempname()
          vim.fn.mkdir(home, "p")
          editor_test.home = home
          vim.uv.os_homedir = function()
            return home
          end
        end

        function editor_test.capture_notes()
          editor_test.notes = {}
          vim.notify = function(msg, level)
            table.insert(editor_test.notes, { msg = msg, level = level })
          end
        end

        function editor_test.free_port()
          local uv = vim.uv or vim.loop
          local tcp = uv.new_tcp()
          assert(tcp:bind("127.0.0.1", 0))
          local port = tcp:getsockname().port
          tcp:close()
          return port
        end

        function editor_test.wait(condition, message)
          if not vim.wait(2000, condition, 10, false) then
            error(message or "timed out waiting for condition", 2)
          end
        end
      ]])
    end,
    post_case = function()
      if child.is_running() then
        child.lua("if _G.editor_test and _G.editor_test.home then vim.fn.delete(_G.editor_test.home, 'rf') end")
      end
    end,
    post_once = child.stop,
  },
})

T["start listens and writes the IDE lock file and stop removes it"] = function()
  local result = child.lua_get([=[(function()
    editor_test.setup()
    editor_test.capture_notes()
    vim.env.CLAUDE_CODE_SSE_PORT = nil
    vim.env.OPENCODE_EDITOR_SSE_PORT = nil
    local editor = require("opencode.editor")
    local lockfile = require("opencode.editor.lockfile")
    local started = editor.start()
    editor_test.wait(function()
      return editor.port ~= nil
    end, "editor did not start listening")
    local status = editor.status()
    local lock_path = editor.lock_path
    local lines = vim.fn.readfile(lock_path)
    local lock = vim.json.decode(table.concat(lines, "\n"))
    local snapshot = {
      started = started,
      running = status.running,
      listening = status.listening,
      attempted = status.attempted,
      port = status.port,
      port_source = status.port_source,
      error = status.error,
      clients = status.clients,
      lock_path = lock_path,
      expected_lock = lockfile.path(editor.port),
      auth_token = editor.auth_token,
      lock = lock,
      cwd = vim.fs.normalize(vim.fn.getcwd()),
    }
    editor.stop()
    local after_status = editor.status()
    snapshot.after_stop = {
      running = after_status.running,
      attempted = after_status.attempted,
      port = editor.port,
      port_source = after_status.port_source,
      error = after_status.error,
      lock_path = editor.lock_path,
      lock_exists = vim.uv.fs_stat(lock_path) ~= nil,
    }
    return snapshot
  end)()]=])
  eq(result.started, true)
  eq(result.running, true)
  eq(result.listening, true)
  eq(result.attempted, true)
  eq(result.port_source, "random")
  eq(result.error, nil)
  eq(result.clients, 0)
  eq(type(result.port), "number")
  eq(result.lock_path, result.expected_lock)
  eq(type(result.auth_token), "string")
  eq(result.lock.pid, child.lua_get("vim.fn.getpid()"))
  eq(result.lock.ideName, "neovim")
  eq(result.lock.transport, "ws")
  eq(result.lock.authToken, result.auth_token)
  eq(result.lock.workspaceFolders, { result.cwd })
  eq(result.after_stop.running, false)
  eq(result.after_stop.attempted, false)
  eq(result.after_stop.port, nil)
  eq(result.after_stop.port_source, nil)
  eq(result.after_stop.error, nil)
  eq(result.after_stop.lock_path, nil)
  eq(result.after_stop.lock_exists, false)
end

T["start prefers CLAUDE_CODE_SSE_PORT over OPENCODE_EDITOR_SSE_PORT and warns"] = function()
  local result = child.lua_get([=[(function()
    editor_test.setup()
    editor_test.capture_notes()
    local claude_port = editor_test.free_port()
    local editor_port = editor_test.free_port()
    while editor_port == claude_port do
      editor_port = editor_test.free_port()
    end
    vim.env.CLAUDE_CODE_SSE_PORT = tostring(claude_port)
    vim.env.OPENCODE_EDITOR_SSE_PORT = tostring(editor_port)
    local editor = require("opencode.editor")
    editor.start()
    editor_test.wait(function()
      return editor.port ~= nil
    end, "editor did not start listening")
    local out = {
      port = editor.port,
      port_source = editor.status().port_source,
      claude_port = claude_port,
      editor_port = editor_port,
      notes = editor_test.notes,
    }
    editor.stop()
    return out
  end)()]=])
  eq(result.port, result.claude_port)
  eq(result.port_source, "CLAUDE_CODE_SSE_PORT")
  assert(result.port ~= result.editor_port, "expected CLAUDE_CODE_SSE_PORT to win")
  eq(#result.notes, 1)
  eq(result.notes[1].level, child.lua_get("vim.log.levels.WARN"))
  assert(result.notes[1].msg:find("CLAUDE_CODE_SSE_PORT", 1, true), result.notes[1].msg)
end

T["invalid env ports are ignored and the valid fallback is used"] = function()
  local result = child.lua_get([=[(function()
    editor_test.setup()
    editor_test.capture_notes()
    local editor_port = editor_test.free_port()
    vim.env.CLAUDE_CODE_SSE_PORT = "not-a-port"
    vim.env.OPENCODE_EDITOR_SSE_PORT = tostring(editor_port)
    local editor = require("opencode.editor")
    editor.start()
    editor_test.wait(function()
      return editor.port ~= nil
    end, "editor did not start listening")
    local out = { port = editor.port, editor_port = editor_port, notes = editor_test.notes }
    editor.stop()
    return out
  end)()]=])
  eq(result.port, result.editor_port)
  eq(#result.notes, 0)
end

T["invalid env ports fall back to a random port"] = function()
  local result = child.lua_get([=[(function()
    editor_test.setup()
    editor_test.capture_notes()
    vim.env.CLAUDE_CODE_SSE_PORT = "0"
    vim.env.OPENCODE_EDITOR_SSE_PORT = "65536"
    local editor = require("opencode.editor")
    editor.start()
    editor_test.wait(function()
      return editor.port ~= nil
    end, "editor did not start listening")
    local out = {
      port = editor.port,
      port_source = editor.status().port_source,
      notes = editor_test.notes,
    }
    editor.stop()
    return out
  end)()]=])
  eq(type(result.port), "number")
  eq(result.port_source, "random")
  assert(result.port >= 1 and result.port <= 65535)
  eq(#result.notes, 0)
end

T["start on an occupied port notifies and leaves the server stopped"] = function()
  local result = child.lua_get([=[(function()
    local uv = vim.uv or vim.loop
    editor_test.setup()
    editor_test.capture_notes()
    vim.env.CLAUDE_CODE_SSE_PORT = nil
    local listener = uv.new_tcp()
    assert(listener:bind("127.0.0.1", 0))
    local port = listener:getsockname().port
    listener:listen(128, function() end)
    vim.env.OPENCODE_EDITOR_SSE_PORT = tostring(port)
    local editor = require("opencode.editor")
    editor.start()
    editor_test.wait(function()
      return #editor_test.notes > 0
    end, "expected a port-in-use error")
    local status = editor.status()
    local out = {
      notes = editor_test.notes,
      running = status.running,
      attempted = status.attempted,
      port = editor.port,
      port_source = status.port_source,
      error = status.error,
      server_nil = editor.server == nil,
      expected_port = port,
    }
    listener:close()
    editor.stop()
    return out
  end)()]=])
  eq(#result.notes, 1)
  eq(result.notes[1].level, child.lua_get("vim.log.levels.ERROR"))
  assert(result.notes[1].msg:find("is in use", 1, true), result.notes[1].msg)
  assert(result.notes[1].msg:find("OPENCODE_EDITOR_SSE_PORT", 1, true), result.notes[1].msg)
  assert(result.notes[1].msg:find(tostring(result.expected_port), 1, true), result.notes[1].msg)
  eq(result.running, false)
  eq(result.attempted, true)
  eq(result.port, nil)
  eq(result.port_source, "OPENCODE_EDITOR_SSE_PORT")
  eq(result.error, result.notes[1].msg)
  eq(result.server_nil, true)
end

T["a generic listen failure reports the error"] = function()
  local result = child.lua_get([=[(function()
    editor_test.capture_notes()
    vim.env.CLAUDE_CODE_SSE_PORT = nil
    vim.env.OPENCODE_EDITOR_SSE_PORT = nil
    package.loaded["opencode.editor.websocket"] = {
      new_server = function()
        return {
          listen = function(_, _, callback)
            callback("boom")
          end,
          close = function() end,
        }
      end,
    }
    local editor = require("opencode.editor")
    local started = editor.start()
    local status = editor.status()
    return {
      started = started,
      notes = editor_test.notes,
      attempted = status.attempted,
      error = status.error,
      server_nil = editor.server == nil,
      port = editor.port,
    }
  end)()]=])
  eq(result.started, false)
  eq(result.server_nil, true)
  eq(result.port, nil)
  eq(result.attempted, true)
  eq(#result.notes, 1)
  eq(result.notes[1].level, child.lua_get("vim.log.levels.ERROR"))
  assert(result.notes[1].msg:find("Failed to start editor WebSocket server: boom", 1, true), result.notes[1].msg)
  eq(result.error, result.notes[1].msg)
end

T["update_lock returns nil when the editor is not listening"] = function()
  local result = child.lua_get([=[(function()
    local editor = require("opencode.editor")
    local value = editor.update_lock()
    return { value = value, lock_path = editor.lock_path }
  end)()]=])
  eq(result.value, nil)
  eq(result.lock_path, nil)
end

T["update_lock writes the current checkout's workspace folders once"] = function()
  local result = child.lua_get([=[(function()
    local writes = {}
    package.loaded["opencode.editor.lockfile"] = {
      workspace_folders = function()
        return { "/base", "/base-root" }
      end,
      write = function(_, opts)
        table.insert(writes, { folders = opts.workspace_folders, token = opts.auth_token })
        return "/tmp/fake.lock"
      end,
      contains = require("opencode.editor.lockfile").contains,
    }
    local editor = require("opencode.editor")
    editor.port = 1234
    editor.auth_token = "token"
    local path = editor.update_lock()
    return { writes = writes, path = path, lock_path = editor.lock_path }
  end)()]=])
  eq(result.writes, {
    { folders = { "/base", "/base-root" }, token = "token" },
  })
  eq(result.path, "/tmp/fake.lock")
  eq(result.lock_path, "/tmp/fake.lock")
end

T["owns_directory follows the workspace folders written to the lock"] = function()
  local result = child.lua_get([=[(function()
    package.loaded["opencode.editor.lockfile"] = {
      workspace_folders = function()
        return { "/base", "/checkout" }
      end,
      write = function()
        return "/tmp/fake.lock"
      end,
      contains = require("opencode.editor.lockfile").contains,
    }
    local editor = require("opencode.editor")
    local before_update = editor.owns_directory("/base/file.lua")
    editor.port = 1234
    editor.auth_token = "token"
    editor.update_lock()
    return {
      before_update = before_update,
      base = editor.owns_directory("/base/file.lua"),
      subdirectory = editor.owns_directory("/checkout/sub/file.lua"),
      worktree = editor.owns_directory("/worktree/file.lua"),
      other = editor.owns_directory("/other/file.lua"),
    }
  end)()]=])
  eq(result.before_update, false)
  eq(result.base, true)
  eq(result.subdirectory, true)
  eq(result.worktree, false)
  eq(result.other, false)
end

T["start is idempotent"] = function()
  local result = child.lua_get([=[(function()
    editor_test.setup()
    editor_test.capture_notes()
    vim.env.CLAUDE_CODE_SSE_PORT = nil
    vim.env.OPENCODE_EDITOR_SSE_PORT = nil
    local editor = require("opencode.editor")
    editor.start()
    editor_test.wait(function()
      return editor.port ~= nil
    end, "editor did not start listening")
    local port = editor.port
    local server = editor.server
    local again = editor.start()
    local out = {
      again = again,
      same_server = editor.server == server,
      same_port = editor.port == port,
    }
    editor.stop()
    return out
  end)()]=])
  eq(result.again, true)
  eq(result.same_server, true)
  eq(result.same_port, true)
end

return T
