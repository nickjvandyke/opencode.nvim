---Global SSE connection lifecycle with bounded one-second reconnect retries.
local M = {}

---How often OpenCode sends heartbeat events.
local OPENCODE_HEARTBEAT_INTERVAL_MS = 15000

---Silence before we treat the subscription as dead.
---Must exceed the heartbeat interval with room for jitter.
local HEARTBEAT_DEADLINE_MS = OPENCODE_HEARTBEAT_INTERVAL_MS + 5000

local retry = require("opencode.server.retry").new()

local active = false
local attempting = false
local immediate = false
local current = nil
local active_stream = nil
local attempt_id = 0
---@type "disconnected" | "connecting" | "connected"
local state = "disconnected"
---@type string?
local last_error = nil

local attempt

---@param delay? integer
local function log_retry(delay)
  if vim.g.opencode_debug then
    vim.notify("OpenCode SSE retry in " .. tostring(delay) .. "ms", vim.log.levels.DEBUG, { title = "opencode" })
  end
end

local function schedule_retry()
  if not active then
    return
  end
  if immediate then
    if attempting then
      return
    end
    immediate = false
    retry:reset()
    attempt()
    return
  end
  state = "disconnected"
  local delay = retry:schedule(function()
    if not active then
      return
    end
    if attempting then
      immediate = true
      return
    end
    attempt()
  end)
  if delay then
    log_retry(delay)
  end
end

---@class opencode.server.connection.Stream
---@field server opencode.server.Server
---@field timer uv.uv_timer_t
---@field job_id? integer
---@field settled boolean
---@field closed boolean
---@field reject fun(reason: any)

---Close an SSE stream and reject its pending handshake promise.
---@param stream opencode.server.connection.Stream
---@param reason? any
local function close_stream(stream, reason)
  if stream.closed then
    return
  end
  stream.closed = true
  if active_stream == stream then
    active_stream = nil
  end
  local job_id = stream.job_id
  stream.job_id = nil
  if job_id and job_id > 0 then
    vim.fn.jobstop(job_id)
  end
  stream.timer:stop()
  if not stream.timer:is_closing() then
    stream.timer:close()
  end
  if not stream.settled then
    stream.settled = true
    stream.reject(reason or "OpenCode SSE stream closed")
  end
end

---Handle an unexpected SSE stream loss and schedule a retry.
---@param stream opencode.server.connection.Stream
---@param reason string
local function handle_stream_loss(stream, reason)
  if stream.closed then
    return
  end
  local was_connected = state == "connected" and current == stream.server
  close_stream(stream, reason)
  if current ~= stream.server then
    return
  end
  last_error = reason
  current = nil
  if state == "connected" or state == "connecting" then
    state = "disconnected"
  end
  if was_connected then
    require("opencode.status").reset()
  end
  if active then
    schedule_retry()
  end
end

---Arm the deadline that detects a silent stream, including a missing handshake.
---@param stream opencode.server.connection.Stream
local function arm_heartbeat(stream)
  if stream.closed or active_stream ~= stream then
    return
  end
  stream.timer:start(
    HEARTBEAT_DEADLINE_MS,
    0,
    vim.schedule_wrap(function()
      if stream.closed or active_stream ~= stream then
        return
      end
      handle_stream_loss(stream, "heartbeat timeout")
    end)
  )
end

---@param stream opencode.server.connection.Stream
local function reset_heartbeat(stream)
  if stream.closed or active_stream ~= stream then
    return
  end
  arm_heartbeat(stream)
  retry:reset()
end

---@param path string
---@return boolean
local function is_absolute(path)
  return path:match("^[/\\]") ~= nil or path:match("^%a:[/\\]") ~= nil
end

---Whether an event belongs to this editor's workspace.
---Events with no directory information pass through.
---@param response opencode.server.Event
---@return boolean
local function in_scope(response)
  local directory = type(response.location) == "table" and response.location.directory or nil
  if type(directory) ~= "string" or directory == "" then
    local data = type(response.data) == "table" and response.data or nil
    local file = data and data.file
    if type(file) == "string" and is_absolute(file) then
      directory = file
    else
      return true
    end
  end
  return require("opencode.editor").owns_directory(directory)
end

---Dispatch an SSE payload as an `OpencodeEvent:<type>` User autocmd.
---@param response opencode.server.Event
---@param srv opencode.server.Server
local function emit(response, srv)
  ---@type opencode.server.EventPayload
  local payload = {
    event = response,
    -- Can't pass metatable through here, so listeners need to reconstruct the server object if they want to use its methods
    url = srv.url,
  }
  vim.api.nvim_exec_autocmds("User", {
    pattern = "OpencodeEvent:" .. response.type,
    data = payload,
  })
end

---Subscribe to a server's SSE stream and dispatch autocmds for received events.
---@param srv opencode.server.Server
---@return Promise<opencode.server.Server> resolves on the `server.connected` event.
local function open_stream(srv)
  local Promise = require("opencode.promise")
  return Promise.new(function(resolve, reject)
    local timer = vim.uv.new_timer()
    if not timer then
      reject("Failed to create heartbeat timer")
      return
    end
    ---@type opencode.server.connection.Stream
    local stream = {
      server = srv,
      timer = timer,
      settled = false,
      closed = false,
      reject = reject,
      job_id = nil,
    }
    active_stream = stream
    arm_heartbeat(stream)

    stream.job_id = srv:curl(
      "/api/event",
      "GET",
      nil,
      function(response)
        if stream.closed or active_stream ~= stream then
          return
        end
        if type(response) ~= "table" then
          handle_stream_loss(stream, "OpenCode SSE stream closed")
          return
        end
        reset_heartbeat(stream)

        if response.type == "server.connected" then
          if not stream.settled then
            stream.settled = true
            resolve(srv)
          end
        elseif response.type == "global.disposed" or response.type == "server.instance.disposed" then
          handle_stream_loss(stream, response.type)
        end

        if in_scope(response) then
          emit(response, srv)
        end
      end,
      -- Server disappeared ungracefully, e.g. process killed, network error, etc.
      -- Also called on manual disconnects, like our `vim.fn.jobstop`.
      function(msg)
        if stream.closed or active_stream ~= stream then
          return
        end
        handle_stream_loss(stream, msg)
      end,
      {
        persistent = true,
        on_heartbeat = function()
          reset_heartbeat(stream)
        end,
      }
    )

    if not stream.job_id or stream.job_id <= 0 then
      handle_stream_loss(stream, "Failed to start OpenCode SSE stream")
    end
  end)
end

attempt = function()
  if not active or attempting then
    return
  end
  if state == "connected" and current then
    immediate = false
    retry:reset()
    return
  end

  attempting = true
  attempt_id = attempt_id + 1
  local id = attempt_id
  state = "connecting"
  local Promise = require("opencode.promise")

  local function is_current()
    return attempting and id == attempt_id
  end

  local function succeed()
    if not is_current() then
      return
    end
    attempting = false
  end

  local function fail(err)
    if not is_current() then
      return
    end
    attempting = false
    if err ~= nil then
      last_error = tostring(err)
    end
    if not active then
      state = "disconnected"
      return
    end
    if immediate then
      immediate = false
      retry:reset()
      attempt()
      return
    end
    state = "disconnected"
    schedule_retry()
  end

  require("opencode.server.discovery")
    .find()
    :next(function(srv)
      if not is_current() or not active then
        fail()
        return Promise.reject()
      end

      current = srv
      return open_stream(srv)
        :next(function()
          if not is_current() then
            return Promise.resolve(srv)
          end
          if active and current == srv then
            state = "connected"
            immediate = false
            retry:reset()
            last_error = nil
          end
          succeed()
          return Promise.resolve(srv)
        end)
        :catch(function(err)
          if current == srv then
            current = nil
          end
          fail(err)
          return Promise.reject(err)
        end)
    end)
    :catch(function(err)
      fail(err)
    end)
end

---Close any active stream and reset connection state.
---@param reason string
local function teardown(reason)
  local stream = active_stream
  local srv = current
  attempt_id = attempt_id + 1
  attempting = false
  immediate = false
  state = "disconnected"
  current = nil
  last_error = nil
  if stream then
    close_stream(stream, reason)
  end
  if stream or srv then
    require("opencode.status").reset()
  end
end

---Close any active stream and start a fresh attempt without a retry delay.
---@param reason string
local function restart(reason)
  teardown(reason)
  attempt()
end

---Restart an active connection, or attempt now, with a fresh retry budget.
---@param reason string
local function reattach(reason)
  retry:reset()
  if (state == "connected" and current) or attempting then
    restart(reason)
    return
  end
  immediate = false
  attempt()
end

---Attach to a running daemon and subscribe to SSE. Called on TUI `initialize`.
function M.attach()
  active = true
  reattach("OpenCode SSE reattached")
end

---Retry immediately with a fresh budget, e.g. after `VimResume`.
function M.retry_now()
  if not active then
    return
  end
  reattach("OpenCode SSE reconnected")
end

---Explicitly disconnect and stop retrying.
function M.disconnect()
  active = false
  retry:reset()
  teardown("OpenCode SSE disconnected")
end

---The currently connected server, or nil while connecting or disconnected.
---@return opencode.server.Server?
function M.current()
  if state == "connected" then
    return current
  end
  return nil
end

---@class opencode.server.connection.Info
---@field active boolean
---@field state "disconnected" | "connecting" | "connected"
---@field connected boolean
---@field attempting boolean
---@field retry_pending boolean
---@field retry_attempts integer
---@field retry_exhausted boolean
---@field retry_max integer
---@field retry_interval integer
---@field server_url? string
---@field last_error? string

---State for `:checkhealth` and status.
---@return opencode.server.connection.Info
function M.info()
  return {
    active = active,
    state = state,
    connected = state == "connected" and current ~= nil,
    attempting = attempting,
    retry_pending = retry:pending(),
    retry_attempts = retry:attempts_used(),
    retry_exhausted = retry:exhausted(),
    retry_max = retry.max_attempts,
    retry_interval = retry.interval,
    server_url = current and current.url or nil,
    last_error = last_error,
  }
end

return M
