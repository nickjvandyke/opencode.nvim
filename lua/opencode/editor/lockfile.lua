---IDE lock files (`~/.claude/ide/<port>.lock`) read by OpenCode's TUI.
local M = {}

local uv = vim.uv or vim.loop

---@return string
function M.ide_dir()
  local home = uv.os_homedir() or vim.env.HOME or ""
  return vim.fs.joinpath(home, ".claude", "ide")
end

---@param port integer
---@return string
function M.path(port)
  return vim.fs.joinpath(M.ide_dir(), tostring(port) .. ".lock")
end

---@param path string
---@return string?
local function normalize(path)
  if type(path) ~= "string" or path == "" then
    return nil
  end
  local abs = vim.fn.fnamemodify(path, ":p")
  if #abs > 1 then
    abs = abs:gsub("/+$", "")
  end
  return abs
end

---Current working directory only, without spawning git.
---@param cwd? string
---@return string[]
function M.base_workspace_folders(cwd)
  local abs = normalize(cwd or vim.fn.getcwd())
  return abs and { abs } or {}
end

---Workspace folders for the current editor: cwd, git root, and linked worktrees.
---Synchronous variant; prefer `discover_workspace_folders` on startup paths.
---@param cwd? string
---@return string[]
function M.workspace_folders(cwd)
  cwd = normalize(cwd or vim.fn.getcwd())
  local seen = {}
  local folders = {}
  local function add(path)
    local abs = normalize(path)
    if abs and not seen[abs] then
      seen[abs] = true
      table.insert(folders, abs)
    end
  end

  add(cwd)
  if cwd then
    local ok, lines = pcall(vim.fn.systemlist, { "git", "-C", cwd, "worktree", "list", "--porcelain" })
    if ok and vim.v.shell_error == 0 and type(lines) == "table" then
      for _, line in ipairs(lines) do
        local worktree = line:match("^worktree (.+)$")
        if worktree then
          add(worktree)
        end
      end
    end
  end
  return folders
end

---Asynchronously discover cwd, git root, and linked worktrees.
---@param cwd string
---@param callback fun(folders: string[])
function M.discover_workspace_folders(cwd, callback)
  local abs = normalize(cwd)
  if not abs or vim.fn.executable("git") ~= 1 then
    callback(abs and { abs } or {})
    return
  end
  vim.system({ "git", "-C", abs, "worktree", "list", "--porcelain" }, { text = true }, function(result)
    vim.schedule(function()
      local seen = {}
      local folders = {}
      local function add(path)
        local normalized = normalize(path)
        if normalized and not seen[normalized] then
          seen[normalized] = true
          table.insert(folders, normalized)
        end
      end
      add(abs)
      if result.code == 0 and result.stdout then
        for line in result.stdout:gmatch("[^\r\n]+") do
          local worktree = line:match("^worktree (.+)$")
          if worktree then
            add(worktree)
          end
        end
      end
      callback(folders)
    end)
  end)
end

---@class opencode.editor.lockfile.Opts
---@field workspace_folders? string[]
---@field auth_token string

---Write the lock file for `port`.
---@param port integer
---@param opts opencode.editor.lockfile.Opts
---@return string path
function M.write(port, opts)
  local dir = M.ide_dir()
  vim.fn.mkdir(dir, "p")
  pcall(uv.fs_chmod, dir, 448) -- 0700
  local path = M.path(port)
  local lock = {
    pid = vim.fn.getpid(),
    workspaceFolders = opts.workspace_folders or M.workspace_folders(),
    ideName = "neovim",
    transport = "ws",
    authToken = opts.auth_token,
  }
  local fd, open_err = uv.fs_open(path, "w", 384) -- 0600
  if not fd then
    error("Failed to write OpenCode IDE lock file: " .. tostring(open_err))
  end
  pcall(uv.fs_fchmod, fd, 384)
  local ok, write_err = uv.fs_write(fd, vim.json.encode(lock), 0)
  uv.fs_close(fd)
  if not ok then
    error("Failed to write OpenCode IDE lock file: " .. tostring(write_err))
  end
  return path
end

---@param port integer
function M.remove(port)
  local path = M.path(port)
  pcall(uv.fs_unlink, path)
end

return M
