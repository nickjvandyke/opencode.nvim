local Server = require("opencode.server")
local Promise = require("opencode.promise")

local function new_server()
  return setmetatable({ url = "http://127.0.0.1:4096" }, { __index = Server })
end

return {
  {
    "get_diff requests the latest turn diff with bounded context and unwraps data",
    function()
      local server = new_server()
      local calls = {}
      server.request = function(_, path, method, _, opts)
        table.insert(calls, { path = path, method = method, opts = opts })
        return Promise.resolve({
          data = {
            { file = "a.lua", patch = "@@ -1 +1 @@", additions = 1, deletions = 1, status = "modified" },
          },
        })
      end

      local result
      server:get_diff("ses_1", { directory = "/worktree" }):next(function(value)
        result = value
      end)
      assert(vim.wait(1000, function()
        return result ~= nil
      end, 10, false))

      assert(#calls == 1)
      assert(calls[1].path == "/api/session/ses_1/diff?context=3")
      assert(calls[1].method == "GET")
      assert(calls[1].opts.directory == "/worktree")
      assert(#result == 1 and result[1].file == "a.lua")
    end,
  },
  {
    "curl uses opts.directory for x-opencode-directory",
    function()
      local server = new_server()
      local original_jobstart = vim.fn.jobstart
      local captured
      vim.fn.jobstart = function(cmd)
        captured = cmd
        return 1
      end
      local ok, err = pcall(function()
        server:curl("/api/info", "GET", nil, function() end, function() end, { directory = "/worktree", max_time = 5 })
      end)
      vim.fn.jobstart = original_jobstart
      assert(ok, err)
      assert(captured, "expected curl command")
      local expected = "x-opencode-directory: " .. vim.uri_encode("/worktree")
      local found = false
      for _, arg in ipairs(captured) do
        if arg == expected then
          found = true
        end
      end
      assert(found, vim.inspect(captured))
    end,
  },
}
