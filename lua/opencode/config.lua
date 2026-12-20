---@class opencode.Opts
---@field reload? { enabled?: boolean } Reload buffers edited by OpenCode in real-time.
---@field quickfix? { enabled?: boolean, open?: "first" | "always" | "never" } Populate an `"OpenCode (turn HH:MM:SS)"` quickfix list with one item per edited hunk when a turn finishes. `open = "first"` (default) opens the quickfix window once per Neovim session and keeps focus; `"always"` opens it on every turn; `"never"` leaves it closed.

---Your opencode.nvim configuration.
---Passed via global variable for [simpler UX and faster startup](https://mrcjkb.dev/posts/2023-08-22-setup.html).
---@type opencode.Opts?
vim.g.opencode_opts = vim.g.opencode_opts

local M = {}

---@type opencode.Opts
local defaults = {
  reload = {
    enabled = true,
  },
  quickfix = {
    enabled = true,
    open = "first",
  },
}

---Plugin options, lazily merged from `defaults` and `vim.g.opencode_opts`.
---@type opencode.Opts
M.opts = vim.tbl_deep_extend("force", vim.deepcopy(defaults), vim.g.opencode_opts or {})

return M
