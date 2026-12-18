---@class opencode.events.Opts
---Reload buffers edited by OpenCode in real-time.
---Sets `vim.o.autoread = true` automatically to enable this unless you've explicitly configured it.
---@field reload? { enabled?: boolean }
---@field permissions? opencode.events.permissions.Opts

local M = {}

---@param response opencode.server.Event
---@param server opencode.server.Server
function M.emit(response, server)
  vim.api.nvim_exec_autocmds("User", {
    pattern = "OpencodeEvent:" .. response.type,
    data = {
      event = response,
      -- Can't pass metatable through here, so listeners need to reconstruct the server object if they want to use its methods
      url = server.url,
    },
  })
end

return M
