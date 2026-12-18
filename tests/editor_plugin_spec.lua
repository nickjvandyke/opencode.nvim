local root = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h")

return {
  {
    "SSE attaches on initialize and disconnects only after the last editor client disconnects",
    function()
      local real_editor = require("opencode.editor")
      local real_connection = package.loaded["opencode.server.connection"]

      local calls = { attach = 0, disconnect = 0 }
      local clients = 0
      local listeners = {}
      local started = false
      package.loaded["opencode.editor"] = {
        on = function(event, fn)
          listeners[event] = fn
        end,
        has_client = function()
          return clients > 0
        end,
        start = function()
          started = true
          return true
        end,
        update_lock = function() end,
        stop = function() end,
      }
      package.loaded["opencode.server.connection"] = {
        attach = function()
          calls.attach = calls.attach + 1
        end,
        disconnect = function()
          calls.disconnect = calls.disconnect + 1
        end,
        retry_now = function() end,
      }

      local ok, err = xpcall(function()
        dofile(root .. "/plugin/editor.lua")
        assert(
          vim.wait(1000, function()
            return started
          end),
          "plugin startup did not run"
        )
        assert(type(listeners.initialize) == "function", "missing initialize listener")
        assert(type(listeners.disconnect) == "function", "missing disconnect listener")

        listeners.initialize()
        assert(calls.attach == 1, "initialize must attach SSE")

        clients = 2
        listeners.disconnect()
        assert(calls.disconnect == 0, "disconnect must keep SSE while another client remains")
        clients = 1
        listeners.disconnect()
        assert(calls.disconnect == 0, "disconnect must keep SSE for the last remaining client")

        clients = 0
        listeners.disconnect()
        assert(calls.disconnect == 1, "last client disconnect must disconnect SSE")
      end, debug.traceback)

      package.loaded["opencode.editor"] = real_editor
      package.loaded["opencode.server.connection"] = real_connection
      pcall(vim.api.nvim_del_augroup_by_name, "OpencodeEditor")
      assert(ok, err)
    end,
  },
}
