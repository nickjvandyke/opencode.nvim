---opencode.nvim public API.
local M = {}

---Mention a whole file or an explicit line range.
---@param path string File path with a backing file.
---@param from? integer Start line (1-based). Omit with `to` for the whole file.
---@param to? integer End line (1-based, inclusive). Omit with `from` for the whole file.
function M.mention(path, from, to)
  return require("opencode.mention").mention(path, from, to)
end

---Mention the lines covered by an operator motion or visual range.
---Supports dot-repeat.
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

M.statusline = require("opencode.status").statusline

return M
