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

---Workspace folders for the current checkout: cwd and its worktree root, without linked worktrees.
---@param cwd? string
---@return string[]
function M.workspace_folders(cwd)
  local abs = normalize(cwd or vim.fn.getcwd())
  if not abs then
    return {}
  end
  local folders = { abs }
  local root = vim.fs.root(abs, ".git")
  if root then
    local normalized = normalize(root)
    if normalized and normalized ~= abs then
      table.insert(folders, normalized)
    end
  end
  return folders
end

---@class opencode.editor.lockfile.Opts
---@field workspace_folders string[]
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
    workspaceFolders = opts.workspace_folders,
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
