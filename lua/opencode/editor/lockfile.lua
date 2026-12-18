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
  local abs = vim.fs.normalize(vim.fn.fnamemodify(path, ":p"))
  if #abs > 1 then
    abs = abs:gsub("/+$", "")
  end
  return abs
end

---@param path string
---@return string?
local function canonical(path)
  local abs = normalize(path)
  if not abs then
    return nil
  end
  local suffix = {}
  local current = abs
  while current and current ~= "" do
    local resolved = uv.fs_realpath(current)
    if resolved then
      for i = #suffix, 1, -1 do
        resolved = vim.fs.joinpath(resolved, suffix[i])
      end
      return normalize(resolved)
    end
    table.insert(suffix, vim.fs.basename(current))
    local parent = vim.fs.dirname(current)
    if parent == current then
      break
    end
    current = parent
  end
  return abs
end

---@param root string
---@param path string
---@return boolean
local function within(root, path)
  if path == root then
    return true
  end
  if root == "/" then
    return vim.startswith(path, "/")
  end
  return vim.startswith(path, root .. "/") or vim.startswith(path, root .. "\\")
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

---Nearest ancestor containing `.git` (worktree or repository root).
---@param path string
---@return string?
local function git_root(path)
  local current = path
  while current and current ~= "" do
    if uv.fs_stat(vim.fs.joinpath(current, ".git")) then
      return normalize(current)
    end
    local parent = vim.fs.dirname(current)
    if not parent or parent == current then
      return nil
    end
    current = parent
  end
  return nil
end

---Whether `path` is equal to or inside one of `folders`, excluding nested checkouts.
---@param folders string[]
---@param path string
---@return boolean
function M.contains(folders, path)
  local target = canonical(path)
  if not target then
    return false
  end
  local target_git = git_root(target)
  for _, folder in ipairs(folders or {}) do
    local root = canonical(folder)
    if root and within(root, target) then
      -- A linked worktree nested under the checkout still passes path containment, so
      -- reject a target whose nearest .git root lies strictly inside the matched folder.
      local nested = target_git and target_git ~= root and within(root, target_git)
      if not nested then
        return true
      end
    end
  end
  return false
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
