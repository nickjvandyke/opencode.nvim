---opencode.nvim public API.
local M = {}

---Mention a whole file or an explicit line range.
---
---```lua
---require("opencode").mention("lua/opencode.lua")
---require("opencode").mention("lua/opencode.lua", 10, 20)
---```
---
---@param path string File path with a backing file.
---@param from? integer Start line (1-based). Omit with `to` for the whole file.
---@param to? integer End line (1-based, inclusive). Omit with `from` for the whole file.
---@return opencode.Mention? mention Mention payload, or nil on failure; notifies.
function M.mention(path, from, to)
  return require("opencode.mention").mention(path, from, to)
end

---Mention the lines covered by an operator motion or visual range.
---
---```lua
---vim.keymap.set({ "n" },      "goo", function() return require("opencode").operator() .. "_" end, { desc = "Mention line to OpenCode",   expr = true })
---vim.keymap.set({ "n", "x" }, "go",  function() return require("opencode").operator() end,        { desc = "Mention motion to OpenCode", expr = true })
---```
---
---@return string `"g@"` for an expression mapping; supports dot-repeat.
function M.operator()
  _G.opencode_mention_operator = function(_kind) ---@param _kind "char" | "line" | "block"
    local buf = vim.api.nvim_get_current_buf()
    local path = vim.api.nvim_buf_get_name(buf)
    if path == "" or vim.bo[buf].buftype ~= "" then
      vim.notify("Current buffer is not a file.", vim.log.levels.ERROR, { title = "opencode" })
      return
    end
    local from = vim.api.nvim_buf_get_mark(buf, "[")[1]
    local to = vim.api.nvim_buf_get_mark(buf, "]")[1]
    require("opencode.mention").mention(path, from, to)
  end

  vim.o.operatorfunc = "v:lua.opencode_mention_operator"
  return "g@"
end

---Statusline component showing OpenCode connection and session status.
---
---```lua
---require("lualine").setup({
---  sections = {
---    lualine_z = {
---      {
---        -- Show the OpenCode connection and session status
---        require("opencode").statusline,
---      },
---    },
---  },
---})
---```
---
---@return string
function M.statusline()
  return require("opencode.status").statusline()
end

return M
