---Create a fresh hunk-level quickfix list for each finished turn.
---Each jumpable hunk in the turn diff becomes one quickfix item. Older turn
---lists remain on Neovim's quickfix stack until evicted by `'chistory'`.
local M = {}

local TITLE_PREFIX = "OpenCode (turn "

---Whether the quickfix window has been opened or seen open this session for `open = "first"`.
local opened = false
local request_id = 0

---@return string
local function turn_title()
  return TITLE_PREFIX .. os.date("%H:%M:%S") .. ")"
end

---@param patch string
---@return boolean
local function is_binary(patch)
  return patch:find("^Binary files ") ~= nil
    or patch:find("\nBinary files ", 1, true) ~= nil
    or patch:find("^GIT binary patch") ~= nil
    or patch:find("\nGIT binary patch", 1, true) ~= nil
end

---Resolve project paths from the worktree root, since OpenCode diff paths are relative to it.
---@param directory string
---@return string
local function project_root(directory)
  return vim.fs.root(directory, ".git") or directory
end

---@class opencode.quickfix.HunkItem
---@field filename string
---@field lnum integer
---@field col integer
---@field text string

---@class opencode.quickfix.Hunk
---@field item opencode.quickfix.HunkItem
---@field lnum integer
---@field old_left integer
---@field new_left integer
---@field changed boolean
---@field added integer
---@field deleted integer
---@field preview string?
---@field heading string

---Set the item text from per-hunk counts and the line at the jump position.
---Falls back to the hunk section heading when no line exists at that position.
---@param hunk opencode.quickfix.Hunk
local function finalize_hunk(hunk)
  local preview = hunk.preview
  if not preview or preview == "" then
    preview = hunk.heading
  end
  hunk.item.text = vim.trim(("[+%d -%d] %s"):format(hunk.added, hunk.deleted, preview or ""))
end

---@class opencode.quickfix.Block
---@field row integer 0-based new-file row where the block starts
---@field old string[] deleted lines
---@field new string[] added lines

---@class opencode.quickfix.Entry
---@field item opencode.quickfix.HunkItem
---@field path string
---@field blocks opencode.quickfix.Block[]
---@field close? boolean

---@param diff opencode.server.FileDiffInfo
---@param directory string
---@return opencode.quickfix.Entry[]
local function diff_entries(diff, directory)
  ---@type opencode.quickfix.Entry[]
  local entries = {}
  if type(diff) ~= "table" or type(diff.file) ~= "string" or diff.file == "" then
    return entries
  end
  if diff.status == "binary" then
    return entries
  end
  local patch = type(diff.patch) == "string" and diff.patch or ""
  if patch == "" or is_binary(patch) then
    return entries
  end

  local filename = vim.fs.joinpath(directory, diff.file)
  local current = nil
  local block = nil

  local function flush_block()
    if current and block and (#block.old > 0 or #block.new > 0) then
      table.insert(current.entry.blocks, block)
    end
    block = nil
  end

  for line in patch:gmatch("[^\r\n]+") do
    local old_count, new_start, new_count, heading = line:match("^@@ %-%d+,?(%d*) %+(%d+),?(%d*) @@(.*)")
    if new_start then
      if current then
        flush_block()
        finalize_hunk(current)
      end
      local lnum = tonumber(new_start)
      if diff.status == "added" and (not lnum or lnum < 1) then
        lnum = 1
      end
      if lnum and lnum >= 1 then
        ---@type opencode.quickfix.HunkItem
        local item = {
          filename = filename,
          lnum = lnum,
          col = 1,
          text = "",
        }
        ---@type opencode.quickfix.Entry
        local entry = { item = item, path = filename, blocks = {} }
        table.insert(entries, entry)
        current = {
          item = item,
          entry = entry,
          lnum = lnum,
          old_left = old_count == "" and 1 or tonumber(old_count),
          new_left = new_count == "" and 1 or tonumber(new_count),
          changed = false,
          added = 0,
          deleted = 0,
          preview = nil,
          heading = vim.trim(heading or ""),
        }
      else
        current = nil
      end
    elseif current and (current.old_left > 0 or current.new_left > 0) then
      local marker = line:sub(1, 1)
      if marker == " " then
        flush_block()
        if current.changed and current.preview == nil then
          current.preview = line:sub(2)
        end
        current.lnum = current.lnum + 1
        current.old_left = current.old_left - 1
        current.new_left = current.new_left - 1
      elseif marker == "-" then
        if not block then
          block = { row = current.lnum - 1, old = {}, new = {} }
        end
        if not current.changed then
          current.changed = true
          current.item.lnum = current.lnum
        end
        table.insert(block.old, line:sub(2))
        current.deleted = current.deleted + 1
        current.old_left = current.old_left - 1
      elseif marker == "+" then
        if not block then
          block = { row = current.lnum - 1, old = {}, new = {} }
        end
        if not current.changed then
          current.changed = true
          current.item.lnum = current.lnum
        end
        table.insert(block.new, line:sub(2))
        if current.preview == nil then
          current.preview = line:sub(2)
        end
        current.added = current.added + 1
        current.lnum = current.lnum + 1
        current.new_left = current.new_left - 1
      end
    end
  end
  if current then
    flush_block()
    finalize_hunk(current)
  end
  return entries
end

---@param diffs opencode.server.FileDiffInfo[]?
---@param directory string
---@return opencode.quickfix.Entry[]
local function build_entries(diffs, directory)
  ---@type opencode.quickfix.Entry[]
  local entries = {}
  for _, diff in ipairs(diffs or {}) do
    for _, entry in ipairs(diff_entries(diff, directory)) do
      table.insert(entries, entry)
    end
  end
  return entries
end

---Build quickfix items from latest-turn `FileDiffInfo` entries.
---@param diffs opencode.server.FileDiffInfo[]?
---@param directory string
---@return vim.quickfix.entry[] items
function M.build_items(diffs, directory)
  local items = {}
  for _, entry in ipairs(build_entries(diffs, directory)) do
    table.insert(items, entry.item)
  end
  return items
end

---Whether a quickfix window is open in any tabpage.
---@return boolean
local function quickfix_window_open()
  for _, win in ipairs(vim.api.nvim_list_wins()) do
    local info = vim.fn.getwininfo(win)[1]
    if info and info.quickfix == 1 then
      return true
    end
  end
  return false
end

---Open the quickfix window according to `quickfix.open`, preserving focus.
local function open_quickfix_window()
  local mode = require("opencode.config").opts.quickfix.open
  if mode == "never" then
    return
  end
  if mode == "first" and opened then
    return
  end
  opened = true
  if quickfix_window_open() then
    return
  end
  local origin_win = vim.api.nvim_get_current_win()
  local origin_mode = vim.api.nvim_get_mode().mode
  vim.cmd("copen")
  if vim.api.nvim_win_is_valid(origin_win) then
    vim.api.nvim_set_current_win(origin_win)
    if origin_mode == "t" then
      vim.cmd("startinsert")
    end
  end
end

---Create a new `OpenCode (turn HH:MM:SS)` quickfix list and open it per config.
---@param diffs opencode.server.FileDiffInfo[]?
---@param directory string
---@return integer hunk_count
function M.populate(diffs, directory)
  local entries = build_entries(diffs, directory)
  if #entries == 0 then
    return 0
  end
  local hunk_count = #entries
  local qf_opts = require("opencode.config").opts.quickfix or {}
  if qf_opts.close_entry then
    table.insert(entries, {
      close = true,
      path = "",
      blocks = {},
      item = { filename = "", lnum = 0, col = 0, text = "Close quickfix" },
    })
  end
  local items = {}
  for _, entry in ipairs(entries) do
    table.insert(items, entry.item)
  end
  local highlight = require("opencode.quickfix_highlight")
  highlight.setup()
  vim.fn.setqflist({}, " ", { nr = "$", title = turn_title(), items = items })
  local id = vim.fn.getqflist({ id = 0 }).id or 0
  highlight.on_populate(id, entries)
  open_quickfix_window()
  highlight.on_open()
  return hunk_count
end

local TERMINAL_EVENTS = {
  ["session.execution.succeeded"] = true,
  ["session.execution.failed"] = true,
  ["session.execution.interrupted"] = true,
}

---@param event opencode.server.Event
---@return string?
local function finished_session(event)
  if type(event) ~= "table" then
    return nil
  end
  local data = event.data
  if type(data) ~= "table" then
    return nil
  end
  if TERMINAL_EVENTS[event.type] then
    local session_id = data.sessionID
    if type(session_id) == "string" and session_id ~= "" then
      return session_id
    end
  end
  return nil
end

---Fetch and populate the turn list when a session finishes.
---@param event opencode.server.Event
---@param server? opencode.server.Server
function M.on_event(event, server)
  local session_id = finished_session(event)
  if not session_id then
    return
  end
  local directory = type(event.location) == "table" and event.location.directory or nil
  if type(directory) ~= "string" or directory == "" then
    directory = vim.fn.getcwd()
  end
  server = server or require("opencode.server.connection").current()
  if not server then
    return
  end

  request_id = request_id + 1
  local id = request_id
  server
    :get_diff(session_id, { directory = directory })
    :next(function(diffs)
      if id ~= request_id then
        return
      end
      M.populate(type(diffs) == "table" and diffs or {}, project_root(directory))
    end)
    :catch(function(err)
      if id == request_id and vim.g.opencode_debug then
        vim.notify("OpenCode turn diff failed: " .. tostring(err), vim.log.levels.DEBUG, { title = "opencode" })
      end
    end)
end

return M
