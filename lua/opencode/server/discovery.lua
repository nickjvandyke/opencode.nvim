local M = {}

---@class opencode.server.discovery.Registration
---@field url string
---@field password? string
---@field pid? number
---@field version? string

---Read the registered OpenCode background services (URL + password), newest first.
---
---OpenCode v2 writes `service.json` to its state directory when the service
---starts, or `service-<channel>.json` for channels other than `latest`, `dev`,
---`beta` and `next` (e.g. Nix builds use `prod`). A registration may be stale
---if its server has since exited, so callers should try each in order.
---
---@return opencode.server.discovery.Registration[]
function M.registrations()
  local state_home = vim.env.XDG_STATE_HOME
  -- Mirror OpenCode's own resolution: XDG roots based on `os.homedir()`, which on
  -- Windows is `%USERPROFILE%` (where `$HOME` is not reliably set).
  local home = vim.uv.os_homedir() or vim.env.HOME or ""
  local state_dir = (state_home and state_home ~= "") and vim.fs.joinpath(state_home, "opencode")
    or vim.fs.joinpath(home, ".local", "state", "opencode")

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
  for _, candidate in ipairs(candidates) do
    local ok, lines = pcall(vim.fn.readfile, candidate.path)
    if ok and lines and #lines > 0 then
      local decoded_ok, decoded = pcall(vim.fn.json_decode, table.concat(lines, "\n"))
      if decoded_ok and type(decoded) == "table" and type(decoded.url) == "string" then
        table.insert(registrations, {
          url = decoded.url,
          password = decoded.password,
          pid = decoded.pid,
          version = decoded.version,
        })
      end
    end
  end

  return registrations
end

---Attempt to connect to the OpenCode server at `vim.g.opencode_opts.server.url`.
---The URL is authoritative and string-only; a failed attempt does not fall back.
---
---@return Promise<opencode.server.Server>?
function M.configured()
  local server_opts = require("opencode.config").opts.server
  local url = server_opts and server_opts.url
  if url == nil then
    return nil
  end
  if type(url) ~= "string" then
    return require("opencode.promise").reject("Configured OpenCode server URL must be a string")
  end

  return require("opencode.server").new(url, { password = server_opts.password }):catch(function(err)
    return require("opencode.promise").reject(
      "Failed to connect to configured OpenCode server URL: " .. url .. ": " .. tostring(err)
    )
  end)
end

---Attach-only discovery. Tries, in order:
---
---1. The configured URL in `require("opencode.config").opts.server.url` (authoritative).
---2. The background services registered in OpenCode's state directory (`service.json` or `service-<channel>.json`), newest first.
---
---@return Promise<opencode.server.Server>
function M.find()
  local Promise = require("opencode.promise")
  local configured = M.configured()
  if configured then
    return configured
  end

  -- Try each registration in turn; a newer one may be left behind by an exited server
  local registrations = M.registrations()
  local function try(i)
    local registration = registrations[i]
    return require("opencode.server").new(registration.url, { password = registration.password }):catch(function(err)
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

---Legacy alias for attach-only discovery. Prefer `find()`.
function M.get()
  return M.find()
end

return M
