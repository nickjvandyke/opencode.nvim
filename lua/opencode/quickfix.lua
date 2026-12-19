---Populate one hunk-level quickfix list for the latest OpenCode turn.
local M = {}

local TITLE = "OpenCode (turn)"

---@type integer?
local qf_id = nil
local request_id = 0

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

---@param diff opencode.server.FileDiffInfo
---@param directory string
---@return vim.quickfix.entry[]
local function diff_items(diff, directory)
  ---@type vim.quickfix.entry[]
  local items = {}
  if type(diff) ~= "table" or type(diff.file) ~= "string" or diff.file == "" then
    return items
  end
  if diff.status == "binary" then
    return items
  end
  local patch = type(diff.patch) == "string" and diff.patch or ""
  if patch == "" or is_binary(patch) then
    return items
  end

  local filename = vim.fs.joinpath(directory, diff.file)
  local additions = tonumber(diff.additions) or 0
  local deletions = tonumber(diff.deletions) or 0

  for line in patch:gmatch("[^\r\n]+") do
    local new_start = line:match("^@@ %-%d+,?%d* %+(%d+),?%d* @@")
    if new_start then
      local lnum = tonumber(new_start)
      if diff.status == "added" and (not lnum or lnum < 1) then
        lnum = 1
      end
      if lnum and lnum >= 1 then
        table.insert(items, {
          filename = filename,
          lnum = lnum,
          col = 1,
          text = ("[+%d -%d] %s"):format(additions, deletions, vim.trim(line)),
        })
      end
    end
  end
  return items
end

---Build quickfix items from latest-turn `FileDiffInfo` entries.
---@param diffs opencode.server.FileDiffInfo[]
---@param directory string
---@return vim.quickfix.entry[] items
---@return integer file_count
function M.build_items(diffs, directory)
  ---@type vim.quickfix.entry[]
  local items = {}
  local files = {}
  for _, diff in ipairs(diffs or {}) do
    for _, item in ipairs(diff_items(diff, directory)) do
      table.insert(items, item)
      files[item.filename] = true
    end
  end
  local file_count = 0
  for _ in pairs(files) do
    file_count = file_count + 1
  end
  return items, file_count
end

---Replace or create the `OpenCode (turn)` quickfix list.
---@param diffs opencode.server.FileDiffInfo[]
---@param directory string
---@return integer hunk_count
function M.populate(diffs, directory)
  local items, file_count = M.build_items(diffs, directory)
  if #items == 0 then
    return 0
  end
  if qf_id and vim.fn.getqflist({ id = qf_id }).id == qf_id then
    vim.fn.setqflist({}, "r", { id = qf_id, title = TITLE, items = items })
  else
    vim.fn.setqflist({}, " ", { title = TITLE, items = items })
    qf_id = vim.fn.getqflist({ id = 0 }).id
  end
  vim.notify(
    ("OpenCode turn: %d file(s), %d hunk(s)"):format(file_count, #items),
    vim.log.levels.INFO,
    { title = "opencode" }
  )
  return #items
end

local TERMINAL_EVENTS = {
  ["session.execution.succeeded"] = true,
  ["session.execution.failed"] = true,
  ["session.execution.interrupted"] = true,
}

---@param event any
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
