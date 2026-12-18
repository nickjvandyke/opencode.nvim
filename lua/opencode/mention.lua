---Validate mention locations and deliver `at_mentioned` notifications.
local M = {}

---@param path any
---@return string?
local function absolute_path(path)
  if type(path) ~= "string" or path == "" then
    return nil
  end
  local abs = vim.fn.fnamemodify(path, ":p")
  if #abs > 1 then
    abs = abs:gsub("/+$", "")
  end
  return abs
end

---@param value any
---@return boolean
local function positive_integer(value)
  return type(value) == "number" and value % 1 == 0 and value >= 1
end

---Count lines in the backing file on disk.
---@param path string
---@return integer?
local function disk_line_count(path)
  local stat = vim.uv.fs_stat(path)
  if not stat or stat.type ~= "file" then
    return nil
  end
  local ok, lines = pcall(vim.fn.readfile, path)
  if not ok or type(lines) ~= "table" then
    return nil
  end
  return #lines
end

---@class opencode.Mention
---@field filePath string
---@field lineStart integer
---@field lineEnd integer

---Validate a whole-file or explicit range mention.
---@param path string
---@param from? integer
---@param to? integer
---@return opencode.Mention? mention
---@return string? err
function M.validate(path, from, to)
  if type(path) ~= "string" then
    return nil, "Mention path must be a string."
  end
  if path == "" then
    return nil, "Mention path is empty."
  end
  local abs = absolute_path(path)
  if not abs then
    return nil, "Mention path is empty."
  end

  local whole_file = from == nil and to == nil
  local range_start, range_end = 1, 1
  if not whole_file then
    if from == nil or to == nil then
      return nil, "Mention range requires both start and end lines."
    end
    if not positive_integer(from) or not positive_integer(to) then
      return nil, "Line numbers must be positive integers."
    end
    if from > to then
      from, to = to, from
    end
    range_start, range_end = from, to
  end

  local line_count = disk_line_count(abs)
  if not line_count then
    return nil, "Cannot read file on disk: " .. path
  end
  if line_count < 1 then
    return nil, "File is empty: " .. path
  end

  -- Clamp, don't reject, stale bounds: quickfix items from an earlier turn must
  -- still resolve after the file shrinks.
  local line_start, line_end
  if whole_file then
    line_start, line_end = 1, line_count
  else
    line_start = math.min(range_start, line_count)
    line_end = math.min(range_end, line_count)
  end
  return {
    filePath = abs,
    lineStart = line_start,
    lineEnd = line_end,
  }
end

---Explain why a mention cannot be delivered immediately.
---@return string
local function no_tui_message()
  local server_opts = (require("opencode.config").opts or {}).server or {}
  if server_opts.url ~= nil then
    return "Attach a TUI with `opencode --server " .. tostring(server_opts.url) .. "`."
  end
  if require("opencode.server").connected then
    return "OpenCode is running but not connected. Restart it from this directory."
  end
  local registrations = require("opencode.server.discovery").registrations()
  if #registrations == 0 then
    return "OpenCode is not running. Start `opencode` in this directory."
  end
  return "OpenCode is running but not connected. Restart it from this directory."
end

---Mention a whole file or an explicit line range.
---@param path string File path with a backing file.
---@param from? integer Start line (1-based). Omit with `to` for the whole file.
---@param to? integer End line (1-based, inclusive). Omit with `from` for the whole file.
---@return opencode.Mention? mention
function M.mention(path, from, to)
  local mention, err = M.validate(path, from, to)
  if not mention then
    if err then
      vim.notify(err, vim.log.levels.ERROR, { title = "opencode" })
    end
    return nil
  end
  local editor = require("opencode.editor")
  if not editor.has_client() then
    vim.notify(no_tui_message(), vim.log.levels.ERROR, { title = "opencode" })
    return nil
  end
  if editor.send_mention(mention) == 0 then
    vim.notify(no_tui_message(), vim.log.levels.ERROR, { title = "opencode" })
    return nil
  end
  return mention
end

return M
