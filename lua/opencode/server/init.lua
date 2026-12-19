---@class opencode.server.Opts
---Full URL of an OpenCode server, e.g. `"http://127.0.0.1:4096"`.
---Bypasses local discovery and connects directly.
---If pointing to a headless server, you _must_ attach a TUI via `opencode --server <URL>`.
---@field url? string
---@field password? string Basic auth password.

---@class opencode.server.Credentials
---@field password? string

---An OpenCode server. OpenCode v2 runs a single background daemon that all clients (TUI, desktop, etc.) attach to.
---@class opencode.server.Server
---@field url string
---@field password? string
---@field version string
local Server = {}
Server.__index = Server

---@class opencode.server.FileDiffInfo
---@field file string
---@field patch string
---@field additions integer
---@field deletions integer
---@field status string

---@class opencode.server.PermissionRequest
---@field id string
---@field sessionID string
---@field action string
---@field resources string[]
---@field save? string[]
---@field metadata? table
---@field source? table
---@field message? string

---@alias opencode.server.PermissionReply
---| "once"
---| "always"
---| "reject"

---Events emitted by OpenCode.
---Note the v2 shape: `{ id, type, data }` (v1 used `{ type, properties }`).
---Not exhaustive.
---@alias opencode.server.Event
---| { id: string, type: "file.edited" | "filesystem.changed", data: { file: string } }
---| { id: string, type: "permission.asked", data: opencode.server.PermissionRequest }
---| { id: string, type: "permission.replied", data: { sessionID: string, requestID: string, reply: opencode.server.PermissionReply } }
---| { id: string, type: "server.connected", data: table }
---| { id: string, type: "global.disposed", data: table }
---| { id: string, type: "session.execution.started" | "session.execution.succeeded" | "session.execution.failed" | "session.execution.interrupted" | "session.retry.scheduled" | "session.deleted" | "session.archived", data: { sessionID: string }, location?: { directory: string } }
---| { id: string, type: string, data: table, location?: { directory: string } }

---Attempt to connect to an OpenCode server and fetch its details.
---Rejects if the info request fails — the last line of defense against false-positive server discovery.
---
---@param url string
---@param credentials? opencode.server.Credentials
---@return Promise<opencode.server.Server>
function Server.new(url, credentials)
  local self = setmetatable({}, Server)
  url = url:gsub("/$", "")
  self.url = url

  local config = require("opencode.config").opts.server or {}
  local creds = credentials or {}
  self.password = creds.password or config.password

  local Promise = require("opencode.promise")
  return self:get_info():next(function(info)
    self.version = info.version
    return Promise.resolve(self)
  end)
end

---@param path string
---@param method "GET" | "POST" | "PATCH" | "DELETE"
---@param body table?
---@param on_success fun(response: table?)
---@param on_error fun(msg: string, code: number, status: number?)
---@param opts? { persistent?: boolean, max_time?: number, on_heartbeat?: fun(), directory?: string }
---@return number job_id
function Server:curl(path, method, body, on_success, on_error, opts)
  local url = self.url .. path
  opts = opts or {}

  local cmd = {
    "curl",
    "-s", -- Silent
    "-S", -- Except for errors/stderr
    "--fail-with-body",
    "-X",
    method,
    "-H",
    "Content-Type: application/json",
    "-H",
    "Accept: application/json",
    "-H",
    "Accept: text/event-stream",
    "-N",
  }

  if self.password and self.password ~= "" then
    -- We can always send credentials; servers with no auth set just ignore them
    table.insert(cmd, "--user")
    table.insert(cmd, "opencode:" .. self.password)
  end

  -- OpenCode v2 routes instance requests by directory. Without it, a shared
  -- service answers for its own ambient cwd instead of Neovim's project.
  -- Note OpenCode will resolve closest matches, like walking up parent directories.
  local directory = opts.directory or vim.fn.getcwd()
  if directory and directory ~= "" then
    table.insert(cmd, "-H")
    table.insert(cmd, "x-opencode-directory: " .. vim.uri_encode(directory))
  end

  if not opts.persistent then
    table.insert(cmd, "--max-time")
    table.insert(cmd, opts.max_time or 2)
  end

  if body ~= nil then
    -- `vim.fn.json_encode({})` encodes an empty table as `[]`, but the API expects `{}`.
    table.insert(cmd, "-d")
    table.insert(cmd, next(body) == nil and "{}" or vim.fn.json_encode(body))
  end

  table.insert(cmd, url)

  local response_buffer = {}
  local function process_response_buffer()
    if #response_buffer > 0 then
      local full_event = table.concat(response_buffer)
      response_buffer = {}
      vim.schedule(function()
        local ok, result = pcall(vim.fn.json_decode, full_event)
        if ok then
          if on_success then
            on_success(result)
          end
        else
          local error_message = "Failed to decode response from "
            .. url
            .. "\nResponse: "
            .. full_event
            .. "\nError: "
            .. result
          on_error(error_message, -1)
        end
      end)
    end
  end

  local stderr_lines = {}
  return vim.fn.jobstart(cmd, {
    on_stdout = function(_, data)
      if not data then
        return
      end
      for _, line in ipairs(data) do
        if line == "" then
          -- SSE frame terminator for streaming responses, else a line-split artifact to ignore.
          if opts.persistent then
            process_response_buffer()
          end
        elseif line:sub(1, 1) == ":" then
          -- SSE comment, e.g. OpenCode's `: heartbeat`. Proves liveness without a payload.
          if opts.on_heartbeat then
            vim.schedule(opts.on_heartbeat)
          end
        else
          local clean_line = (line:gsub("^data: ?", ""))
          table.insert(response_buffer, clean_line)
        end
      end
    end,
    on_stderr = function(_, data)
      if data then
        for _, line in ipairs(data) do
          if line ~= "" then
            table.insert(stderr_lines, line)
          end
        end
      end
    end,
    on_exit = function(_, code)
      if code == 0 then
        if #response_buffer > 0 then
          process_response_buffer()
        elseif on_success then
          -- Empty success body, e.g. a `204 No Content` response.
          vim.schedule(function()
            on_success(nil)
          end)
        end
      else
        local response_message = #response_buffer > 0 and table.concat(response_buffer, "\n") or nil
        local stderr_message = #stderr_lines > 0 and table.concat(stderr_lines, "") or nil
        local status

        local detail_lines = { "Request to " .. url .. " failed with exit code: " .. code }
        if response_message and response_message ~= "" then
          table.insert(detail_lines, "Response:\n" .. response_message)
        end
        if stderr_message and stderr_message ~= "" then
          table.insert(detail_lines, "Stderr:\n" .. stderr_message)
          -- Afaict `curl` requires manual parsing of the response code one way or another regardless of flags :/
          status = stderr_message:match("The requested URL returned error: (%d+)$")
          status = tonumber(status)
        end

        local error_message = table.concat(detail_lines, "\n")
        on_error(error_message, code, status)
      end
    end,
  })
end

---Issue a request and resolve with the decoded response body.
---
---@param path string
---@param method "GET" | "POST" | "PATCH" | "DELETE"
---@param body table?
---@param opts? { max_time?: number, directory?: string }
---@return Promise<table?>
function Server:request(path, method, body, opts)
  return require("opencode.promise").new(function(resolve, reject)
    self:curl(path, method, body, resolve, reject, opts)
  end)
end

---@return Promise<{ version: string }>
function Server:get_info()
  return self:request("/api/info", "GET")
end

---Fetch the latest turn diff for a session.
---@param session_id string
---@param opts? { max_time?: number, directory?: string }
---@return Promise<opencode.server.FileDiffInfo[]>
function Server:get_diff(session_id, opts)
  local Promise = require("opencode.promise")
  local path = "/api/session/" .. vim.uri_encode(session_id) .. "/diff?context=3"
  return self:request(path, "GET", nil, opts):next(function(response)
    return Promise.resolve(response and response.data or {})
  end)
end

return Server
