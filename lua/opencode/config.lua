---@class opencode.Opts
---@field server? opencode.server.Opts OpenCode server connection options.
---@field reload? { enabled?: boolean } Reload buffers edited by OpenCode in real-time. Sets `vim.o.autoread = true` automatically to enable this unless you've explicitly configured it.
---@field quickfix? { enabled?: boolean } Populate an `"OpenCode (turn)"` quickfix list with one item per edited hunk when a turn finishes.

---Your opencode.nvim configuration.
---Passed via global variable for [simpler UX and faster startup](https://mrcjkb.dev/posts/2023-08-22-setup.html).
---@type opencode.Opts?
vim.g.opencode_opts = vim.g.opencode_opts

local M = {}

---@type opencode.Opts
local defaults = {
  server = {
    url = nil,
    password = vim.env.OPENCODE_SERVER_PASSWORD,
  },
  reload = {
    enabled = true,
  },
  quickfix = {
    enabled = true,
  },
}

---Plugin options, lazily merged from `defaults` and `vim.g.opencode_opts`.
---@type opencode.Opts
M.opts = vim.tbl_deep_extend("force", vim.deepcopy(defaults), vim.g.opencode_opts or {})

if M.opts.reload.enabled then
  local info = vim.api.nvim_get_option_info2("autoread", { scope = "global" })
  if not info.was_set then
    vim.o.autoread = true
  end
end

return M
