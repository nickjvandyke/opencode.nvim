local Promise = require("opencode.promise")

local function wait_until(condition, timeout)
  return vim.wait(timeout or 1000, condition, 10, false)
end

local function new_fake_server()
  local server = { url = "http://127.0.0.1:4096", streams = {}, next_job = 0 }

  function server:curl(_, _, _, on_success, on_error, opts)
    self.next_job = self.next_job + 1
    local stream = {
      job_id = self.next_job,
      on_success = on_success,
      on_error = on_error,
      opts = opts,
    }
    self.last_stream = stream
    table.insert(self.streams, stream)
    return stream.job_id
  end

  return server
end

local function with_fake_timers(fn)
  local uv = vim.uv
  local real_new_timer = uv.new_timer
  local timers = {}
  uv.new_timer = function()
    local timer = { closed = false, running = false, delay = nil, callback = nil }
    function timer:start(delay, _, callback)
      self.delay = delay
      self.callback = callback
      self.running = true
    end
    function timer:stop()
      self.running = false
    end
    function timer:is_closing()
      return self.closed
    end
    function timer:close()
      self.closed = true
      self.running = false
    end
    table.insert(timers, timer)
    return timer
  end
  local ok, err = xpcall(fn, debug.traceback, timers)
  uv.new_timer = real_new_timer
  assert(ok, err)
end

local function with_fake_server(fn)
  local real_discovery = package.loaded["opencode.server.discovery"]
  local server = new_fake_server()
  package.loaded["opencode.server.discovery"] = {
    find = function()
      return Promise.resolve(server)
    end,
  }

  local connection = require("opencode.server.connection")
  connection.disconnect()

  local ok, err = pcall(fn, connection, server)
  connection.disconnect()
  package.loaded["opencode.server.discovery"] = real_discovery
  assert(ok, err)
end

local function connect(connection, server)
  connection.attach()
  assert(
    wait_until(function()
      return server.last_stream ~= nil
    end),
    "expected SSE stream to start"
  )
  server.last_stream.on_success({ id = "1", type = "server.connected", data = {} })
  assert(
    wait_until(function()
      return connection.info().connected
    end),
    "expected connection to become connected"
  )
end

return {
  {
    "stream loss while connected clears current and resets status",
    function()
      with_fake_server(function(connection, server)
        local status = require("opencode.events.status")
        connect(connection, server)
        assert(connection.current() == server)
        status.url = server.url

        server.last_stream.on_error("connection lost")

        assert(
          wait_until(function()
            local info = connection.info()
            return not info.connected and info.retry_pending
          end),
          "expected retry after stream loss"
        )
        local info = connection.info()
        assert(info.state == "disconnected")
        assert(info.server_url == nil)
        assert(info.retry_attempts == 1)
        assert(connection.current() == nil)
        assert(status.url == nil)
      end)
    end,
  },
  {
    "handshake failure rejects and schedules a retry",
    function()
      with_fake_server(function(connection, server)
        connection.attach()
        assert(
          wait_until(function()
            return server.last_stream ~= nil
          end),
          "expected SSE stream to start"
        )
        assert(connection.info().state == "connecting")
        assert(connection.current() == nil)
        assert(connection.info().server_url == server.url)

        server.last_stream.on_error("handshake failed")

        assert(
          wait_until(function()
            local info = connection.info()
            return not info.attempting and info.retry_pending
          end),
          "expected retry after handshake failure"
        )
        local info = connection.info()
        assert(info.active == true)
        assert(info.state == "disconnected")
        assert(info.retry_attempts == 1)
        assert(info.server_url == nil)
        assert(connection.current() == nil)
      end)
    end,
  },
  {
    "silent handshake times out and schedules a retry",
    function()
      with_fake_timers(function(timers)
        with_fake_server(function(connection, server)
          connection.attach()
          assert(
            wait_until(function()
              return server.last_stream ~= nil
            end),
            "expected SSE stream to start"
          )
          assert(#timers == 1, "expected a handshake deadline timer")
          local handshake = timers[1]
          assert(handshake.running, "expected handshake deadline to be armed")
          assert(handshake.callback ~= nil)

          handshake.callback()

          assert(
            wait_until(function()
              local info = connection.info()
              return not info.attempting and info.retry_pending
            end),
            "expected retry after silent handshake timeout"
          )
          local info = connection.info()
          assert(info.state == "disconnected")
          assert(info.retry_attempts == 1)
          assert(info.server_url == nil)
          assert(connection.current() == nil)
        end)
      end)
    end,
  },
  {
    "invalid curl job id rejects and schedules a retry",
    function()
      with_fake_server(function(connection, server)
        function server:curl(_, _, _, on_success, on_error, opts)
          self.last_stream = {
            job_id = -1,
            on_success = on_success,
            on_error = on_error,
            opts = opts,
          }
          return -1
        end

        connection.attach()

        assert(
          wait_until(function()
            local info = connection.info()
            return not info.attempting and info.retry_pending
          end),
          "expected retry after invalid job id"
        )
        local info = connection.info()
        assert(info.state == "disconnected")
        assert(info.retry_attempts == 1)
        assert(info.server_url == nil)
        assert(connection.current() == nil)
      end)
    end,
  },
  {
    "attach restarts a connected stream",
    function()
      with_fake_server(function(connection, server)
        local status = require("opencode.events.status")
        connect(connection, server)
        local first = server.last_stream
        status.url = server.url

        connection.attach()

        assert(
          wait_until(function()
            return #server.streams == 2
          end),
          "expected a fresh SSE stream on attach"
        )
        first.on_success({ id = "1", type = "server.connected", data = {} })
        first.on_error("late error")
        first.opts.on_heartbeat()

        local info = connection.info()
        assert(info.state == "connecting")
        assert(info.attempting == true)
        assert(connection.current() == nil)
        assert(status.url == nil)

        server.last_stream.on_success({ id = "2", type = "server.connected", data = {} })
        assert(
          wait_until(function()
            return connection.info().connected
          end),
          "expected fresh stream to connect"
        )
        assert(connection.current() == server)
      end)
    end,
  },
  {
    "retry_now restarts a connected stream",
    function()
      with_fake_server(function(connection, server)
        connect(connection, server)

        connection.retry_now()

        assert(
          wait_until(function()
            return #server.streams == 2
          end),
          "expected a fresh SSE stream on retry_now"
        )
        assert(connection.info().state == "connecting")
        assert(connection.current() == nil)

        server.last_stream.on_success({ id = "2", type = "server.connected", data = {} })
        assert(
          wait_until(function()
            return connection.info().connected
          end),
          "expected fresh stream to connect"
        )
        assert(connection.current() == server)
      end)
    end,
  },
  {
    "disconnect during connecting ignores late callbacks and does not retry",
    function()
      with_fake_server(function(connection, server)
        connection.attach()
        assert(
          wait_until(function()
            return server.last_stream ~= nil
          end),
          "expected SSE stream to start"
        )
        local stream = server.last_stream

        connection.disconnect()
        stream.on_success({ id = "1", type = "server.connected", data = {} })
        stream.on_error("late error")
        stream.opts.on_heartbeat()

        assert(
          wait_until(function()
            local info = connection.info()
            return not info.attempting and not info.retry_pending
          end),
          "expected late callbacks to be ignored"
        )
        local info = connection.info()
        assert(info.active == false)
        assert(info.connected == false)
        assert(info.state == "disconnected")
        assert(info.retry_attempts == 0)
        assert(info.server_url == nil)
        assert(connection.current() == nil)
      end)
    end,
  },
}
