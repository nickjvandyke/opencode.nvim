local ICON = {
  idle = "󰚩",
  busy = "󱜙",
  error = "󱚡",
  disconnected = "󱚧",
}

local URL = "http://127.0.0.1:4096"

local function with_fake_connection(fn)
  local real_connection = package.loaded["opencode.server.connection"]
  local server = { url = URL }
  local connected = true
  package.loaded["opencode.server.connection"] = {
    current = function()
      return connected and server or nil
    end,
  }

  local status = require("opencode.status")
  status.reset()

  local ok, err = xpcall(function()
    fn(status, function(value)
      connected = value
    end)
  end, debug.traceback)

  status.reset()
  package.loaded["opencode.server.connection"] = real_connection
  assert(ok, err)
end

local function event(kind, session_id)
  return { id = "1", type = kind, data = { sessionID = session_id } }
end

return {
  {
    "statusline shows idle when connected with no session errors or busy work",
    function()
      with_fake_connection(function(status)
        assert(status.statusline() == ICON.idle)
        status.update(event("session.execution.succeeded", "s1"), URL)
        assert(status.statusline() == ICON.idle .. " 127.0.0.1:4096")
      end)
    end,
  },
  {
    "statusline prioritizes busy over error and idle",
    function()
      with_fake_connection(function(status)
        status.update(event("session.execution.succeeded", "s1"), URL)
        status.update({ id = "2", type = "session.execution.failed", data = { sessionID = "s2", error = "boom" } }, URL)
        assert(status.statusline():sub(1, #ICON.error) == ICON.error)

        status.update(event("session.execution.started", "s3"), URL)
        assert(status.statusline():sub(1, #ICON.busy) == ICON.busy)

        status.update(event("session.execution.succeeded", "s3"), URL)
        assert(status.statusline():sub(1, #ICON.error) == ICON.error)
      end)
    end,
  },
  {
    "statusline treats retry as busy and execution failure as error",
    function()
      with_fake_connection(function(status)
        status.update(event("session.retry.scheduled", "s1"), URL)
        assert(status.statusline():sub(1, #ICON.busy) == ICON.busy)

        status.update(event("session.execution.succeeded", "s1"), URL)
        status.update({ id = "2", type = "session.execution.failed", data = { sessionID = "s1", error = "boom" } }, URL)
        assert(status.statusline():sub(1, #ICON.error) == ICON.error)
      end)
    end,
  },
  {
    "statusline follows the v2 execution lifecycle",
    function()
      with_fake_connection(function(status)
        status.update(event("session.execution.started", "s1"), URL)
        assert(status.statusline():sub(1, #ICON.busy) == ICON.busy)

        status.update(event("session.execution.succeeded", "s1"), URL)
        assert(status.statusline():sub(1, #ICON.idle) == ICON.idle)

        status.update({ id = "3", type = "session.execution.failed", data = { sessionID = "s1", error = "boom" } }, URL)
        assert(status.statusline():sub(1, #ICON.error) == ICON.error)

        status.update(event("session.execution.started", "s1"), URL)
        assert(status.statusline():sub(1, #ICON.busy) == ICON.busy)
        status.update(event("session.execution.succeeded", "s1"), URL)
        assert(status.statusline():sub(1, #ICON.idle) == ICON.idle)

        status.update(event("session.execution.started", "s1"), URL)
        status.update(event("session.execution.interrupted", "s1"), URL)
        assert(status.statusline():sub(1, #ICON.idle) == ICON.idle)
      end)
    end,
  },
  {
    "session.deleted and session.archived clear that session's status",
    function()
      with_fake_connection(function(status)
        status.update(event("session.execution.started", "s1"), URL)
        status.update(event("session.deleted", "s1"), URL)
        assert(status.statusline() == ICON.idle .. " 127.0.0.1:4096")

        status.update({ id = "2", type = "session.execution.failed", data = { sessionID = "s2", error = "boom" } }, URL)
        status.update(event("session.archived", "s2"), URL)
        assert(status.statusline() == ICON.idle .. " 127.0.0.1:4096")
      end)
    end,
  },
  {
    "statusline shows disconnected when SSE has no current server",
    function()
      with_fake_connection(function(status, set_connected)
        status.update(event("session.execution.succeeded", "s1"), URL)
        set_connected(false)
        assert(status.statusline() == ICON.disconnected .. " 127.0.0.1:4096")
      end)
    end,
  },
  {
    "reset clears all session statuses and the server url",
    function()
      with_fake_connection(function(status)
        status.update(event("session.execution.started", "s1"), URL)
        status.reset()
        assert(status.statusline() == ICON.idle)
      end)
    end,
  },
}
