---@class opencode.ReloadOpts
---@field enabled? boolean Reload unmodified buffers when OpenCode edits their files. Defaults to `true`.

---@class opencode.QuickfixOpts
---@field enabled? boolean Populate an `"OpenCode (turn HH:MM:SS)"` quickfix list with one item per edited hunk when a turn finishes. Defaults to `true`.
---@field open? "first" | "always" | "never" Open the quickfix window on finished turns. `"first"` (default) opens it once per Neovim session; `"always"` opens it on every turn; `"never"` leaves it closed.

---@class opencode.Opts
---@field reload? opencode.ReloadOpts Reload unmodified buffers when OpenCode edits their files.
---@field quickfix? opencode.QuickfixOpts Populate an `"OpenCode (turn HH:MM:SS)"` quickfix list with one item per edited hunk when a turn finishes.

---Your opencode.nvim configuration.
---Passed via global variable for [simpler UX and faster startup](https://mrcjkb.dev/posts/2023-08-22-setup.html).
---@type opencode.Opts?
vim.g.opencode_opts = vim.g.opencode_opts

---Print debug diagnostics for OpenCode operations.
---@type boolean?
vim.g.opencode_debug = vim.g.opencode_debug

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
