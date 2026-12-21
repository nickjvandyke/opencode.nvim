local MiniTest = require("mini.test")
local eq = MiniTest.expect.equality

local child = MiniTest.new_child_neovim()

local BUSY = "󱜙"
local DISCONNECTED = "󱚧"

local T = MiniTest.new_set({
  hooks = {
    pre_case = function()
      child.restart({ "--noplugin", "-u", "scripts/minimal_init.lua" })
      child.lua([[
        local Promise = require("opencode.promise")
        local conn = {}
        _G.conn = conn

        function conn.wait_until(condition, message, timeout)
          if not vim.wait(timeout or 1000, condition, 10, false) then
            error(message or "timed out waiting for condition", 2)
          end
        end

        function conn.new_fake_server()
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

        function conn.with_fake_server()
          local server = conn.new_fake_server()
          package.loaded["opencode.server.discovery"] = {
            find = function()
              return Promise.resolve(server)
            end,
          }
          local connection = require("opencode.server.connection")
          connection.disconnect()
          return connection, server
        end

        function conn.connect(connection, server)
          connection.attach()
          conn.wait_until(function()
            return server.last_stream ~= nil
          end, "expected SSE stream to start")
          server.last_stream.on_success({ id = "1", type = "server.connected", data = {} })
          conn.wait_until(function()
            return connection.info().connected
          end, "expected connection to become connected")
        end

        function conn.install_fake_timers()
          local uv = vim.uv
          local timers = {}
          uv.new_timer = function()
            local timer = { closed = false, running = false, delay = nil, callback = nil, starts = 0 }
            function timer:start(delay, _, callback)
              self.delay = delay
              self.callback = callback
              self.running = true
              self.starts = self.starts + 1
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
          return timers
        end

        function conn.with_scope(folders)
          package.loaded["opencode.editor"] = {
            owns_directory = function(directory)
              return require("opencode.editor.lockfile").contains(folders, directory)
            end,
          }
        end

        function conn.capture_events()
          local events = {}
          vim.api.nvim_create_autocmd("User", {
            pattern = "OpencodeEvent:*",
            callback = function(args)
              table.insert(events, args.data.event)
            end,
          })
          return events
        end
      ]])
    end,
    post_once = child.stop,
  },
})

local function assert_retry_scheduled(result)
  eq(result.state, "disconnected")
  eq(result.retry_attempts, 1)
  eq(result.server_url, nil)
  eq(result.current_nil, true)
end

T["stream loss while connected clears current and resets status"] = function()
  local result = child.lua_get([=[(function()
    local connection, server = conn.with_fake_server()
    local status = require("opencode.status")
    conn.connect(connection, server)
    local current_before = connection.current() == server
    status.update({ id = "1", type = "session.execution.started", data = { sessionID = "s1" } })
    local status_before = status.statusline()
    server.last_stream.on_error("connection lost")
    conn.wait_until(function()
      local info = connection.info()
      return not info.connected and info.retry_pending
    end, "expected retry after stream loss")
    local info = connection.info()
    return {
      current_before = current_before,
      state = info.state,
      server_url = info.server_url,
      retry_attempts = info.retry_attempts,
      last_error = info.last_error,
      current_nil = connection.current() == nil,
      status_before = status_before,
      status_after = status.statusline(),
    }
  end)()]=])
  eq(result.current_before, true)
  assert_retry_scheduled(result)
  eq(result.last_error, "connection lost")
  eq(result.status_before, BUSY)
  eq(result.status_after, DISCONNECTED)
end

T["handshake failure rejects and schedules a retry"] = function()
  local result = child.lua_get([=[(function()
    local connection, server = conn.with_fake_server()
    connection.attach()
    conn.wait_until(function()
      return server.last_stream ~= nil
    end, "expected SSE stream to start")
    local before = connection.info()
    local before_current_nil = connection.current() == nil
    local before_server_url = before.server_url
    local expected_url = server.url
    server.last_stream.on_error("handshake failed")
    conn.wait_until(function()
      local info = connection.info()
      return not info.attempting and info.retry_pending
    end, "expected retry after handshake failure")
    local after = connection.info()
    return {
      before_state = before.state,
      before_current_nil = before_current_nil,
      before_server_url = before_server_url,
      expected_url = expected_url,
      active = after.active,
      state = after.state,
      retry_attempts = after.retry_attempts,
      server_url = after.server_url,
      current_nil = connection.current() == nil,
    }
  end)()]=])
  eq(result.before_state, "connecting")
  eq(result.before_current_nil, true)
  eq(result.before_server_url, result.expected_url)
  eq(result.active, true)
  assert_retry_scheduled(result)
end

T["silent handshake times out and schedules a retry"] = function()
  local result = child.lua_get([=[(function()
    local timers = conn.install_fake_timers()
    local connection, server = conn.with_fake_server()
    connection.attach()
    conn.wait_until(function()
      return server.last_stream ~= nil
    end, "expected SSE stream to start")
    local active = vim.tbl_filter(function(timer)
      return not timer.closed and timer.running
    end, timers)
    local handshake = active[1]
    local handshake_running = handshake ~= nil and handshake.running
    local has_callback = handshake ~= nil and handshake.callback ~= nil
    if handshake and handshake.callback then
      handshake.callback()
    end
    conn.wait_until(function()
      local info = connection.info()
      return not info.attempting and info.retry_pending
    end, "expected retry after silent handshake timeout")
    local info = connection.info()
    return {
      active_count = #active,
      handshake_running = handshake_running,
      has_callback = has_callback,
      state = info.state,
      retry_attempts = info.retry_attempts,
      server_url = info.server_url,
      current_nil = connection.current() == nil,
    }
  end)()]=])
  eq(result.active_count, 1, { fail_reason = "expected a handshake deadline timer" })
  eq(result.handshake_running, true, { fail_reason = "expected handshake deadline to be armed" })
  eq(result.has_callback, true)
  assert_retry_scheduled(result)
end

T["invalid curl job id rejects and schedules a retry"] = function()
  local result = child.lua_get([=[(function()
    local connection, server = conn.with_fake_server()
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
    conn.wait_until(function()
      local info = connection.info()
      return not info.attempting and info.retry_pending
    end, "expected retry after invalid job id")
    local info = connection.info()
    return {
      state = info.state,
      retry_attempts = info.retry_attempts,
      server_url = info.server_url,
      current_nil = connection.current() == nil,
    }
  end)()]=])
  assert_retry_scheduled(result)
end

T["attach restarts a connected stream"] = function()
  local result = child.lua_get([=[(function()
    local connection, server = conn.with_fake_server()
    local status = require("opencode.status")
    conn.connect(connection, server)
    local first = server.last_stream
    status.update({ id = "1", type = "session.execution.started", data = { sessionID = "s1" } })
    local status_before = status.statusline()
    connection.attach()
    conn.wait_until(function()
      return #server.streams == 2
    end, "expected a fresh SSE stream on attach")
    first.on_success({ id = "1", type = "server.connected", data = {} })
    first.on_error("late error")
    first.opts.on_heartbeat()
    local info = connection.info()
    local before = {
      state = info.state,
      attempting = info.attempting,
      current_nil = connection.current() == nil,
      status_after = status.statusline(),
    }
    server.last_stream.on_success({ id = "2", type = "server.connected", data = {} })
    conn.wait_until(function()
      return connection.info().connected
    end, "expected fresh stream to connect")
    return {
      state = before.state,
      attempting = before.attempting,
      current_nil = before.current_nil,
      status_before = status_before,
      status_after = before.status_after,
      current_matches_server = connection.current() == server,
    }
  end)()]=])
  eq(result.state, "connecting")
  eq(result.attempting, true)
  eq(result.current_nil, true)
  eq(result.status_before, BUSY)
  eq(result.status_after, DISCONNECTED)
  eq(result.current_matches_server, true)
end

T["retry_now restarts a connected stream"] = function()
  local result = child.lua_get([=[(function()
    local connection, server = conn.with_fake_server()
    conn.connect(connection, server)
    connection.retry_now()
    conn.wait_until(function()
      return #server.streams == 2
    end, "expected a fresh SSE stream on retry_now")
    local state = connection.info().state
    local current_nil = connection.current() == nil
    server.last_stream.on_success({ id = "2", type = "server.connected", data = {} })
    conn.wait_until(function()
      return connection.info().connected
    end, "expected fresh stream to connect")
    return {
      state = state,
      current_nil = current_nil,
      current_matches_server = connection.current() == server,
    }
  end)()]=])
  eq(result.state, "connecting")
  eq(result.current_nil, true)
  eq(result.current_matches_server, true)
end

T["disconnect during connecting ignores late callbacks and does not retry"] = function()
  local result = child.lua_get([=[(function()
    local connection, server = conn.with_fake_server()
    connection.attach()
    conn.wait_until(function()
      return server.last_stream ~= nil
    end, "expected SSE stream to start")
    local stream = server.last_stream
    connection.disconnect()
    stream.on_success({ id = "1", type = "server.connected", data = {} })
    stream.on_error("late error")
    stream.opts.on_heartbeat()
    conn.wait_until(function()
      local info = connection.info()
      return not info.attempting and not info.retry_pending
    end, "expected late callbacks to be ignored")
    local info = connection.info()
    return {
      active = info.active,
      connected = info.connected,
      state = info.state,
      retry_attempts = info.retry_attempts,
      server_url = info.server_url,
      current_nil = connection.current() == nil,
    }
  end)()]=])
  eq(result.active, false)
  eq(result.connected, false)
  eq(result.state, "disconnected")
  eq(result.retry_attempts, 0)
  eq(result.server_url, nil)
  eq(result.current_nil, true)
end

T["SSE emits only events inside the workspace"] = function()
  local result = child.lua_get([=[(function()
    local connection, server = conn.with_fake_server()
    conn.with_scope({ "/repo" })
    local events = conn.capture_events()
    conn.connect(connection, server)
    local stream = server.last_stream
    local function push(event)
      stream.on_success(event)
    end
    push({ id = "2", type = "file.edited", data = { file = "/repo/a.lua" } })
    push({ id = "3", type = "file.edited", data = { file = "/repo-wt/b.lua" } })
    push({ id = "4", type = "file.edited", data = { file = "/other/c.lua" } })
    push({
      id = "5",
      type = "session.execution.succeeded",
      data = { sessionID = "out" },
      location = { directory = "/other" },
    })
    push({
      id = "6",
      type = "session.execution.succeeded",
      data = { sessionID = "in" },
      location = { directory = "/repo/sub" },
    })
    push({
      id = "10",
      type = "session.execution.succeeded",
      data = { sessionID = "worktree" },
      location = { directory = "/repo-wt" },
    })
    push({ id = "7", type = "session.deleted", data = { sessionID = "no-dir" } })
    push({ id = "8", type = "file.edited", data = { file = "relative.lua" } })
    push({
      id = "9",
      type = "filesystem.changed",
      data = { file = "/repo/a.lua" },
      location = { directory = "/other" },
    })
    return vim.tbl_map(function(event)
      return event.id
    end, events)
  end)()]=])
  eq(result, { "1", "2", "6", "7", "8" })
end

T["SSE drops out-of-scope UNC and Windows device file paths"] = function()
  local result = child.lua_get([=[(function()
    local connection, server = conn.with_fake_server()
    conn.with_scope({ "/repo" })
    local events = conn.capture_events()
    conn.connect(connection, server)
    local stream = server.last_stream
    stream.on_success({ id = "2", type = "file.edited", data = { file = "\\\\server\\share\\other\\a.lua" } })
    stream.on_success({ id = "3", type = "file.edited", data = { file = "\\\\?\\C:\\other\\b.lua" } })
    stream.on_success({ id = "4", type = "file.edited", data = { file = "C:\\other\\c.lua" } })
    return vim.tbl_map(function(event)
      return event.id
    end, events)
  end)()]=])
  eq(result, { "1" })
end

T["heartbeat timeout after connect schedules a retry"] = function()
  local result = child.lua_get([=[(function()
    local timers = conn.install_fake_timers()
    local connection, server = conn.with_fake_server()
    conn.connect(connection, server)
    local active = vim.tbl_filter(function(timer)
      return not timer.closed and timer.running and timer.delay == 20000
    end, timers)
    local deadline = active[1]
    local deadline_armed = deadline ~= nil and deadline.callback ~= nil
    if deadline and deadline.callback then
      deadline.callback()
    end
    conn.wait_until(function()
      local info = connection.info()
      return not info.connected and info.retry_pending
    end, "expected retry after heartbeat timeout")
    local info = connection.info()
    return {
      armed = deadline_armed,
      delay = deadline and deadline.delay,
      state = info.state,
      retry_attempts = info.retry_attempts,
      server_url = info.server_url,
      current_nil = connection.current() == nil,
    }
  end)()]=])
  eq(result.armed, true, { fail_reason = "expected a stream heartbeat deadline" })
  eq(result.delay, 20000)
  assert_retry_scheduled(result)
end

T["heartbeat event re-arms the stream deadline and keeps the connection"] = function()
  local result = child.lua_get([=[(function()
    local timers = conn.install_fake_timers()
    local connection, server = conn.with_fake_server()
    conn.connect(connection, server)
    local deadline
    for _, timer in ipairs(timers) do
      if not timer.closed and timer.running and timer.delay == 20000 then
        deadline = timer
      end
    end
    local starts_before = deadline and deadline.starts or 0
    server.last_stream.opts.on_heartbeat()
    conn.wait_until(function()
      return deadline and deadline.starts > starts_before
    end, "expected heartbeat to re-arm the deadline")
    local info = connection.info()
    return {
      starts_before = starts_before,
      starts_after = deadline and deadline.starts,
      state = info.state,
      connected = info.connected,
      retry_attempts = info.retry_attempts,
    }
  end)()]=])
  eq(result.starts_before, 2)
  eq(result.starts_after, 3)
  eq(result.state, "connected")
  eq(result.connected, true)
  eq(result.retry_attempts, 0)
end

T["disposed events close the stream and schedule a retry"] = function()
  local result = child.lua_get([=[(function()
    local results = {}
    for _, kind in ipairs({ "global.disposed", "server.instance.disposed" }) do
      local connection, server = conn.with_fake_server()
      conn.connect(connection, server)
      server.last_stream.on_success({ id = "2", type = kind, data = {} })
      conn.wait_until(function()
        local info = connection.info()
        return not info.connected and info.retry_pending
      end, "expected retry after " .. kind)
      local info = connection.info()
      table.insert(results, {
        kind = kind,
        state = info.state,
        retry_attempts = info.retry_attempts,
        server_url = info.server_url,
        current_nil = connection.current() == nil,
      })
      connection.disconnect()
    end
    return results
  end)()]=])
  for _, item in ipairs(result) do
    assert_retry_scheduled(item)
  end
end

T["non-table SSE response closes the stream and schedules a retry"] = function()
  local result = child.lua_get([=[(function()
    local connection, server = conn.with_fake_server()
    conn.connect(connection, server)
    server.last_stream.on_success("not a table")
    conn.wait_until(function()
      local info = connection.info()
      return not info.connected and info.retry_pending
    end, "expected retry after non-table response")
    local info = connection.info()
    return {
      state = info.state,
      retry_attempts = info.retry_attempts,
      server_url = info.server_url,
      current_nil = connection.current() == nil,
    }
  end)()]=])
  assert_retry_scheduled(result)
end

T["discovery failure schedules a retry"] = function()
  local result = child.lua_get([=[(function()
    local Promise = require("opencode.promise")
    local connection, server = conn.with_fake_server()
    package.loaded["opencode.server.discovery"] = {
      find = function()
        return Promise.reject("no server")
      end,
    }
    connection.attach()
    conn.wait_until(function()
      local info = connection.info()
      return not info.attempting and info.retry_pending
    end, "expected retry after discovery failure")
    local info = connection.info()
    return {
      active = info.active,
      state = info.state,
      retry_attempts = info.retry_attempts,
      last_error = info.last_error,
      server_url = info.server_url,
      current_nil = connection.current() == nil,
      streams = #server.streams,
    }
  end)()]=])
  eq(result.active, true)
  eq(result.last_error, "no server")
  eq(result.streams, 0)
  assert_retry_scheduled(result)
end

T["retries stop after exhaustion and attach starts a fresh budget"] = function()
  local result = child.lua_get([=[(function()
    local Promise = require("opencode.promise")
    local timers = conn.install_fake_timers()
    local connection, server = conn.with_fake_server()
    package.loaded["opencode.server.discovery"] = {
      find = function()
        return Promise.reject("down")
      end,
    }
    local function retry_timer_count()
      local count = 0
      for _, timer in ipairs(timers) do
        if timer.delay == 1000 then
          count = count + 1
        end
      end
      return count
    end

    local function active_retry_timer()
      for i = #timers, 1, -1 do
        local timer = timers[i]
        if timer.delay == 1000 and not timer.closed then
          return timer
        end
      end
    end

    connection.attach()
    conn.wait_until(function()
      local info = connection.info()
      return not info.attempting and info.retry_pending
    end, "expected the first pending retry")
    for _ = 1, 9 do
      local timer = active_retry_timer()
      local count_before = retry_timer_count()
      assert(timer and timer.callback, "expected an active retry timer")
      timer.callback()
      conn.wait_until(function()
        local info = connection.info()
        return retry_timer_count() == count_before + 1 and not info.attempting and info.retry_pending
      end, "expected the next pending retry")
    end
    local last = active_retry_timer()
    assert(last and last.callback, "expected the final retry timer")
    last.callback()
    conn.wait_until(function()
      local info = connection.info()
      return not info.attempting and not info.retry_pending and info.retry_exhausted
    end, "expected retries to be exhausted")
    local exhausted = connection.info()

    package.loaded["opencode.server.discovery"] = {
      find = function()
        return Promise.resolve(server)
      end,
    }
    connection.attach()
    conn.wait_until(function()
      return server.last_stream ~= nil
    end, "expected a fresh stream after attach")
    server.last_stream.on_success({ id = "1", type = "server.connected", data = {} })
    conn.wait_until(function()
      return connection.info().connected
    end, "expected fresh connection")
    local after = connection.info()
    return {
      exhausted = exhausted.retry_exhausted,
      retry_attempts = exhausted.retry_attempts,
      state = exhausted.state,
      last_error = exhausted.last_error,
      after_exhausted = after.retry_exhausted,
      after_attempts = after.retry_attempts,
      after_connected = after.connected,
      after_error = after.last_error,
    }
  end)()]=])
  eq(result.exhausted, true)
  eq(result.retry_attempts, 10)
  eq(result.state, "disconnected")
  eq(result.last_error, "down")
  eq(result.after_exhausted, false)
  eq(result.after_attempts, 0)
  eq(result.after_connected, true)
  eq(result.after_error, nil)
end

T["disconnect while connected clears current and resets status"] = function()
  local result = child.lua_get([=[(function()
    local connection, server = conn.with_fake_server()
    local status = require("opencode.status")
    conn.connect(connection, server)
    status.update({ id = "1", type = "session.execution.started", data = { sessionID = "s1" } })
    local status_before = status.statusline()
    connection.disconnect()
    local info = connection.info()
    return {
      active = info.active,
      connected = info.connected,
      state = info.state,
      server_url = info.server_url,
      current_nil = connection.current() == nil,
      status_before = status_before,
      status_after = status.statusline(),
    }
  end)()]=])
  eq(result.active, false)
  eq(result.connected, false)
  eq(result.state, "disconnected")
  eq(result.server_url, nil)
  eq(result.current_nil, true)
  eq(result.status_before, BUSY)
  eq(result.status_after, DISCONNECTED)
end

T["disconnect cancels a pending retry"] = function()
  local result = child.lua_get([=[(function()
    local timers = conn.install_fake_timers()
    local connection, server = conn.with_fake_server()
    conn.connect(connection, server)
    server.last_stream.on_error("connection lost")
    conn.wait_until(function()
      local info = connection.info()
      return not info.connected and info.retry_pending
    end, "expected a pending retry")
    local retry_timer
    for _, timer in ipairs(timers) do
      if timer.delay == 1000 and not timer.closed then
        retry_timer = timer
      end
    end
    local before = connection.info()
    connection.disconnect()
    local after = connection.info()
    if retry_timer and retry_timer.callback then
      retry_timer.callback()
    end
    vim.wait(50, function()
      return false
    end, 10, false)
    local final = connection.info()
    return {
      before_pending = before.retry_pending,
      before_attempts = before.retry_attempts,
      before_error = before.last_error,
      after_attempts = after.retry_attempts,
      after_pending = after.retry_pending,
      after_active = after.active,
      after_error = after.last_error,
      final_attempts = final.retry_attempts,
      final_pending = final.retry_pending,
      streams = #server.streams,
    }
  end)()]=])
  eq(result.before_pending, true)
  eq(result.before_attempts, 1)
  eq(result.before_error, "connection lost")
  eq(result.after_attempts, 0)
  eq(result.after_pending, false)
  eq(result.after_active, false)
  eq(result.after_error, nil)
  eq(result.final_attempts, 0)
  eq(result.final_pending, false)
  eq(result.streams, 1)
end

T["retry_now does nothing when inactive"] = function()
  local result = child.lua_get([=[(function()
    local connection, server = conn.with_fake_server()
    connection.disconnect()
    connection.retry_now()
    local info = connection.info()
    return {
      active = info.active,
      state = info.state,
      retry_attempts = info.retry_attempts,
      retry_pending = info.retry_pending,
      streams = #server.streams,
    }
  end)()]=])
  eq(result.active, false)
  eq(result.state, "disconnected")
  eq(result.retry_attempts, 0)
  eq(result.retry_pending, false)
  eq(result.streams, 0)
end

T["attach with a pending retry restarts immediately with a fresh budget"] = function()
  local result = child.lua_get([=[(function()
    local connection, server = conn.with_fake_server()
    connection.attach()
    conn.wait_until(function()
      return server.last_stream ~= nil
    end, "expected SSE stream to start")
    server.last_stream.on_error("handshake failed")
    conn.wait_until(function()
      local info = connection.info()
      return not info.attempting and info.retry_pending
    end, "expected retry after handshake failure")
    connection.attach()
    conn.wait_until(function()
      return #server.streams == 2
    end, "expected an immediate fresh stream on attach")
    local mid = connection.info()
    server.last_stream.on_success({ id = "2", type = "server.connected", data = {} })
    conn.wait_until(function()
      return connection.info().connected
    end, "expected fresh stream to connect")
    local final = connection.info()
    return {
      mid_state = mid.state,
      mid_attempts = mid.retry_attempts,
      mid_pending = mid.retry_pending,
      final_connected = final.connected,
      final_attempts = final.retry_attempts,
    }
  end)()]=])
  eq(result.mid_state, "connecting")
  eq(result.mid_attempts, 0)
  eq(result.mid_pending, false)
  eq(result.final_connected, true)
  eq(result.final_attempts, 0)
end

T["reconnect clears the last error"] = function()
  local result = child.lua_get([=[(function()
    local connection, server = conn.with_fake_server()
    conn.connect(connection, server)
    server.last_stream.on_error("connection lost")
    conn.wait_until(function()
      local info = connection.info()
      return not info.connected and info.retry_pending
    end, "expected retry after stream loss")
    local before = connection.info().last_error
    connection.attach()
    conn.wait_until(function()
      return #server.streams == 2
    end, "expected a fresh stream on attach")
    server.last_stream.on_success({ id = "2", type = "server.connected", data = {} })
    conn.wait_until(function()
      return connection.info().connected
    end, "expected fresh connection")
    return { before = before, after = connection.info().last_error }
  end)()]=])
  eq(result.before, "connection lost")
  eq(result.after, nil)
end

T["emitted events include the server url"] = function()
  local result = child.lua_get([=[(function()
    local connection, server = conn.with_fake_server()
    conn.with_scope({ "/repo" })
    local emitted = {}
    vim.api.nvim_create_autocmd("User", {
      pattern = "OpencodeEvent:*",
      callback = function(args)
        table.insert(emitted, {
          kind = args.data.event.type,
          id = args.data.event.id,
          url = args.data.url,
        })
      end,
    })
    conn.connect(connection, server)
    server.last_stream.on_success({ id = "2", type = "file.edited", data = { file = "/repo/a.lua" } })
    return { emitted = emitted, expected_url = server.url }
  end)()]=])
  eq(result.emitted, {
    { kind = "server.connected", id = "1", url = result.expected_url },
    { kind = "file.edited", id = "2", url = result.expected_url },
  })
end

return T
