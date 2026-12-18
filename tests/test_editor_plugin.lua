local MiniTest = require("mini.test")
local eq = MiniTest.expect.equality

local root = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h")
local child = MiniTest.new_child_neovim()

local T = MiniTest.new_set({
  hooks = {
    pre_case = function()
      child.restart({ "--noplugin", "-u", "scripts/minimal_init.lua" })
      child.lua(
        [[
        local root = ...
        _G.editor_calls = {
          attach = 0,
          disconnect = 0,
          retry_now = 0,
          update_lock = 0,
          stop = 0,
        }
        _G.editor_clients = 0
        _G.editor_started = false
        _G.editor_listeners = {}
        package.loaded["opencode.editor"] = {
          on = function(event, fn)
            _G.editor_listeners[event] = fn
          end,
          has_client = function()
            return _G.editor_clients > 0
          end,
          start = function()
            _G.editor_started = true
            return true
          end,
          update_lock = function()
            _G.editor_calls.update_lock = _G.editor_calls.update_lock + 1
          end,
          stop = function()
            _G.editor_calls.stop = _G.editor_calls.stop + 1
          end,
        }
        package.loaded["opencode.server.connection"] = {
          attach = function()
            _G.editor_calls.attach = _G.editor_calls.attach + 1
          end,
          disconnect = function()
            _G.editor_calls.disconnect = _G.editor_calls.disconnect + 1
          end,
          retry_now = function()
            _G.editor_calls.retry_now = _G.editor_calls.retry_now + 1
          end,
        }
        dofile(root .. "/plugin/editor.lua")
      ]],
        { root }
      )
      assert(
        vim.wait(1000, function()
          return child.lua_get("_G.editor_started")
        end, 10, false),
        "plugin startup did not run"
      )
    end,
    post_once = child.stop,
  },
})

T["plugin starts the editor and registers SSE listeners"] = function()
  eq(child.lua_get("_G.editor_started"), true)
  eq(child.lua_get("type(_G.editor_listeners.initialize)"), "function", { fail_reason = "missing initialize listener" })
  eq(child.lua_get("type(_G.editor_listeners.disconnect)"), "function", { fail_reason = "missing disconnect listener" })
end

T["SSE attaches on initialize"] = function()
  child.lua("_G.editor_listeners.initialize()")
  eq(child.lua_get("_G.editor_calls.attach"), 1, { fail_reason = "initialize must attach SSE" })
end

T["SSE disconnects only after the last editor client disconnects"] = function()
  child.lua("_G.editor_clients = 2")
  child.lua("_G.editor_listeners.disconnect()")
  eq(child.lua_get("_G.editor_calls.disconnect"), 0, {
    fail_reason = "disconnect must keep SSE while another client remains",
  })

  child.lua("_G.editor_clients = 1")
  child.lua("_G.editor_listeners.disconnect()")
  eq(child.lua_get("_G.editor_calls.disconnect"), 0, {
    fail_reason = "disconnect must keep SSE for the last remaining client",
  })

  child.lua("_G.editor_clients = 0")
  child.lua("_G.editor_listeners.disconnect()")
  eq(child.lua_get("_G.editor_calls.disconnect"), 1, {
    fail_reason = "last client disconnect must disconnect SSE",
  })
end

T["DirChanged updates the lock file"] = function()
  child.lua('vim.api.nvim_exec_autocmds("DirChanged", {})')
  eq(child.lua_get("_G.editor_calls.update_lock"), 1)
end

T["VimLeavePre disconnects SSE and stops the editor"] = function()
  child.lua('vim.api.nvim_exec_autocmds("VimLeavePre", {})')
  eq(child.lua_get("_G.editor_calls.disconnect"), 1)
  eq(child.lua_get("_G.editor_calls.stop"), 1)
end

T["VimResume retries SSE immediately"] = function()
  child.lua('vim.api.nvim_exec_autocmds("VimResume", {})')
  eq(child.lua_get("_G.editor_calls.retry_now"), 1)
end

return T
