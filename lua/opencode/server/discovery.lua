local M = {}

---@class opencode.server.discovery.Registration
---@field url string
---@field password? string
---@field pid? number
---@field version? string

---@class opencode.server.discovery.Entry
---@field url string
---@field password? string
---@field pid? number
---@field version? string
---@field name string
---@field path string

---@class opencode.server.discovery.InvalidRegistration
---@field name string
---@field path string
---@field reason string

---@class opencode.server.discovery.Scan
---@field state_dir string
---@field registrations opencode.server.discovery.Entry[]
---@field invalid opencode.server.discovery.InvalidRegistration[]

---OpenCode's state directory for background service registrations.
---@return string
function M.state_dir()
  local state_home = vim.env.XDG_STATE_HOME
  -- Mirror OpenCode's own resolution: XDG roots based on `os.homedir()`, which on
  -- Windows is `%USERPROFILE%` (where `$HOME` is not reliably set).
  local home = vim.uv.os_homedir() or vim.env.HOME or ""
  return (state_home and state_home ~= "") and vim.fs.joinpath(state_home, "opencode")
    or vim.fs.joinpath(home, ".local", "state", "opencode")
end

---Read service registrations and invalid registration files from the state directory.
---@return opencode.server.discovery.Scan
function M.scan()
  local state_dir = M.state_dir()

  local candidates = {}
  for name in vim.fs.dir(state_dir) do
    if name == "service.json" or name:match("^service%-.+%.json$") then
      local path = vim.fs.joinpath(state_dir, name)
      -- fs_stat follows symlinks, so a linked registration file still counts
      local stat = vim.uv.fs_stat(path)
      if stat and stat.type == "file" then
        table.insert(candidates, { name = name, path = path, mtime = stat.mtime })
      end
    end
  end
  table.sort(candidates, function(a, b)
    if a.mtime.sec ~= b.mtime.sec then
      return a.mtime.sec > b.mtime.sec
    end
    if (a.mtime.nsec or 0) ~= (b.mtime.nsec or 0) then
      return (a.mtime.nsec or 0) > (b.mtime.nsec or 0)
    end
    -- same mtime: prefer the default service.json, then sort by name
    if (a.name == "service.json") ~= (b.name == "service.json") then
      return a.name == "service.json"
    end
    return a.name < b.name
  end)

  local registrations = {}
  local invalid = {}
  for _, candidate in ipairs(candidates) do
    local ok, lines = pcall(vim.fn.readfile, candidate.path)
    if not ok or not lines then
      table.insert(invalid, { name = candidate.name, path = candidate.path, reason = "unreadable" })
    elseif #lines == 0 then
      table.insert(invalid, { name = candidate.name, path = candidate.path, reason = "empty" })
    else
      local decoded_ok, decoded = pcall(vim.fn.json_decode, table.concat(lines, "\n"))
      if not decoded_ok then
        table.insert(invalid, { name = candidate.name, path = candidate.path, reason = "invalid JSON" })
      elseif type(decoded) ~= "table" or type(decoded.url) ~= "string" then
        table.insert(invalid, {
          name = candidate.name,
          path = candidate.path,
          reason = "missing string `url`",
        })
      else
        table.insert(registrations, {
          url = decoded.url,
          password = type(decoded.password) == "string" and decoded.password or nil,
          pid = type(decoded.pid) == "number" and decoded.pid or nil,
          version = type(decoded.version) == "string" and decoded.version or nil,
          name = candidate.name,
          path = candidate.path,
        })
      end
    end
  end

  return { state_dir = state_dir, registrations = registrations, invalid = invalid }
end

---Read the registered OpenCode background services (URL + password), newest first.
---
---OpenCode v2 writes `service.json` to its state directory when the service
---starts, or `service-<channel>.json` for channels other than `latest`, `dev`,
---`beta` and `next` (e.g. Nix builds use `prod`). A registration may be stale
---if its server has since exited, so callers should try each in order.
---
---@return opencode.server.discovery.Registration[]
function M.registrations()
  local registrations = {}
  for _, entry in ipairs(M.scan().registrations) do
    table.insert(registrations, {
      url = entry.url,
      password = entry.password,
      pid = entry.pid,
      version = entry.version,
    })
  end
  return registrations
end

---Attach-only discovery of OpenCode background services registered in its state directory (`service.json` or `service-<channel>.json`), newest first.
---
---@return Promise<opencode.server.Server>
---@nodiscard
function M.find()
  local Promise = require("opencode.promise")

  -- Try each registration in turn; a newer one may be left behind by an exited server
  local registrations = M.scan().registrations
  local function try(i)
    local registration = registrations[i]
    return require("opencode.server").new(registration.url, registration.password):catch(function(err)
      if registrations[i + 1] then
        return try(i + 1)
      end
      return Promise.reject("Failed to connect to OpenCode server registered at " .. registration.url .. ": " .. err)
    end)
  end
  if #registrations > 0 then
    return try(1)
  end

  return Promise.reject("No OpenCode server found")
end

return M
