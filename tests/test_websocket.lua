local MiniTest = require("mini.test")
local eq = MiniTest.expect.equality

local child = MiniTest.new_child_neovim()

local T = MiniTest.new_set({
  hooks = {
    pre_case = function()
      child.restart({ "--noplugin", "-u", "scripts/minimal_init.lua" })
      child.lua([[
        local uv = vim.uv or vim.loop
        local websocket = require("opencode.editor.websocket")
        local rpc = require("opencode.editor.rpc")

        local ws = {}
        _G.ws = ws

        function ws.wait(condition, message, timeout)
          if not vim.wait(timeout or 2000, condition, 10, false) then
            error(message or "timed out waiting for condition", 2)
          end
        end

        function ws.new_client()
          local client = {
            socket = uv.new_tcp(),
            recv = "",
            http_response = nil,
            handshaked = false,
            closed = false,
            frames = {},
            messages = {},
            connect_error = nil,
          }

          function client:_parse_frames()
            while true do
              local frame = websocket.decode_frame(self.recv)
              if not frame then
                break
              end
              self.recv = self.recv:sub(frame.consumed + 1)
              table.insert(self.frames, frame)
              if frame.opcode == websocket.OPCODE.TEXT then
                table.insert(self.messages, frame.payload)
              end
            end
          end

          function client:_on_chunk(chunk)
            self.recv = self.recv .. chunk
            if not self.http_response then
              local idx = self.recv:find("\r\n\r\n", 1, true)
              if idx then
                self.http_response = self.recv:sub(1, idx - 1)
                self.recv = self.recv:sub(idx + 4)
                self.handshaked = self.http_response:match("101") ~= nil
                self:_parse_frames()
              end
            else
              self:_parse_frames()
            end
          end

          function client:connect(port, token, opts)
            opts = opts or {}
            local key = "dGhlIHNhbXBsZSBub25jZQ=="
            local lines = {
              "GET / HTTP/1.1",
              "Host: 127.0.0.1:" .. tostring(port),
            }
            if not opts.omit_upgrade then
              table.insert(lines, "Upgrade: websocket")
              table.insert(lines, "Connection: Upgrade")
            end
            if not opts.omit_key then
              table.insert(lines, "Sec-WebSocket-Key: " .. key)
            end
            table.insert(lines, "Sec-WebSocket-Version: 13")
            if token ~= nil then
              table.insert(lines, "x-claude-code-ide-authorization: " .. token)
            end
            table.insert(lines, "")
            table.insert(lines, "")
            local request = table.concat(lines, "\r\n")
            self.socket:connect("127.0.0.1", port, function(err)
              if err then
                self.connect_error = err
                return
              end
              self.socket:write(request)
            end)
            self.socket:read_start(function(err, chunk)
              if err or not chunk then
                self.closed = true
                return
              end
              if #chunk > 0 then
                self:_on_chunk(chunk)
              end
            end)
          end

          function client:send_frame(opcode, payload, opts)
            opts = opts or {}
            opts.mask = true
            opts.mask_key = opts.mask_key or "\1\2\3\4"
            self.socket:write(websocket.encode_frame(opcode, payload, opts))
          end

          function client:send_json(value, opcode)
            self:send_frame(opcode or websocket.OPCODE.TEXT, vim.json.encode(value))
          end

          function client:close()
            if self.socket and not self.socket:is_closing() then
              pcall(self.socket.read_stop, self.socket)
              self.socket:close()
            end
          end

          return client
        end

        function ws.start_server()
          local server
          server = websocket.new_server({
            auth_token = "secret",
            on_message = function(client, text)
              local response = rpc.handle(text)
              if response then
                server:send_json(client, response)
              end
            end,
          })
          local port, listen_error
          server:listen(0, function(err, bound_port)
            listen_error = err
            port = bound_port
          end)
          ws.wait(function()
            return port ~= nil or listen_error ~= nil
          end, "server did not start listening")
          assert(not listen_error, tostring(listen_error))
          ws.server = server
          return port
        end

        function ws.connect_client(port, token, opts)
          local client = ws.new_client()
          client:connect(port, token, opts)
          ws.wait(function()
            return client.handshaked or client.http_response ~= nil or client.connect_error ~= nil
          end, "handshake timed out")
          return client
        end
      ]])
    end,
    post_once = child.stop,
  },
})

T["frame encode and decode with masking"] = function()
  local result = child.lua_get([[(function()
    local websocket = require("opencode.editor.websocket")
    local payload = "hello websocket"
    local masked = websocket.encode_frame(websocket.OPCODE.TEXT, payload, {
      mask = true,
      mask_key = "\1\2\3\4",
    })
    local unmasked = websocket.encode_frame(websocket.OPCODE.TEXT, payload, { mask = false })
    local long_payload = string.rep("x", 300)
    local partial, err = websocket.decode_frame(masked:sub(1, 3))
    return {
      masked_size = #masked,
      text_opcode = websocket.OPCODE.TEXT,
      decoded = websocket.decode_frame(masked),
      decoded_unmasked = websocket.decode_frame(unmasked),
      decoded_long = websocket.decode_frame(websocket.encode_frame(1, long_payload, { mask = true })),
      partial = partial,
      partial_err = err,
    }
  end)()]])

  local decoded = result.decoded
  eq(decoded.fin, true)
  eq(decoded.opcode, result.text_opcode)
  eq(decoded.masked, true)
  eq(decoded.payload, "hello websocket")
  eq(decoded.consumed, result.masked_size)

  eq(result.decoded_unmasked.masked, false)
  eq(result.decoded_unmasked.payload, "hello websocket")
  eq(result.decoded_long.payload, string.rep("x", 300))
  eq(result.partial, nil)
  eq(result.partial_err, "incomplete")
end

T["frame codec handles extended payload lengths"] = function()
  local result = child.lua_get([[(function()
    local websocket = require("opencode.editor.websocket")
    local out = {}
    for _, len in ipairs({ 0, 125, 126, 65535, 65536 }) do
      local payload = string.rep("x", len)
      local frame = websocket.encode_frame(websocket.OPCODE.TEXT, payload, {
        mask = true,
        mask_key = "\1\2\3\4",
      })
      local decoded, err = websocket.decode_frame(frame)
      table.insert(out, {
        len = len,
        err = err,
        decoded_len = decoded and #decoded.payload or nil,
        matches = decoded ~= nil and decoded.payload == payload,
      })
    end
    return out
  end)()]])
  for _, item in ipairs(result) do
    eq(item.err, nil, { fail_reason = "length " .. tostring(item.len) })
    eq(item.decoded_len, item.len, { fail_reason = "length " .. tostring(item.len) })
    eq(item.matches, true, { fail_reason = "length " .. tostring(item.len) })
  end
end

T["decode reports incomplete for truncated headers and payloads"] = function()
  local result = child.lua_get([[(function()
    local websocket = require("opencode.editor.websocket")
    local short = websocket.encode_frame(websocket.OPCODE.TEXT, "hi", {
      mask = true,
      mask_key = "\1\2\3\4",
    })
    local extended = websocket.encode_frame(websocket.OPCODE.TEXT, string.rep("x", 300))
    local huge = websocket.encode_frame(websocket.OPCODE.TEXT, string.rep("x", 70000))
    local cases = {
      short:sub(1, 1),
      short:sub(1, 5),
      short:sub(1, #short - 1),
      extended:sub(1, 3),
      extended:sub(1, #extended - 1),
      huge:sub(1, 9),
    }
    local out = {}
    for _, data in ipairs(cases) do
      local frame, err = websocket.decode_frame(data)
      table.insert(out, { frame = frame, err = err })
    end
    return out
  end)()]])
  for index, item in ipairs(result) do
    eq(item.frame, nil, { fail_reason = "case " .. index })
    eq(item.err, "incomplete", { fail_reason = "case " .. index })
  end
end

T["loopback handshake accepts the auth token"] = function()
  child.lua([[
    local port = ws.start_server()
    local client = ws.connect_client(port, "secret")
    _G.handshake_result = {
      http_response = client.http_response,
      handshaked = client.handshaked,
      connect_error = client.connect_error,
    }
    client:close()
    ws.server:close()
  ]])

  local result = child.lua_get("_G.handshake_result")
  eq(result.connect_error, nil)
  assert(result.handshaked, tostring(result.http_response))
  local accept = result.http_response:match("Sec%-WebSocket%-Accept: ([^\r\n]+)")
  eq(accept, "s3pPLMBiTxaQ9kYGzzhZRbK+xOo=")
end

T["initialize request replies with protocol version and server info"] = function()
  child.lua([[
    local port = ws.start_server()
    local client = ws.connect_client(port, "secret")
    client:send_json({
      jsonrpc = "2.0",
      id = 1,
      method = "initialize",
      params = {
        protocolVersion = "2025-11-25",
        capabilities = vim.empty_dict(),
        clientInfo = { name = "opencode", version = "0.0.0" },
      },
    })
    ws.wait(function()
      return #client.messages >= 1
    end, "initialize reply timed out")
    _G.initialize_reply = vim.json.decode(client.messages[1])
    client:close()
    ws.server:close()
  ]])

  local reply = child.lua_get("_G.initialize_reply")
  eq(reply.jsonrpc, "2.0")
  eq(reply.id, 1)
  eq(reply.result.protocolVersion, "2025-11-25")
  eq(type(reply.result.serverInfo), "table")
  eq(type(reply.result.serverInfo.name), "string")
  eq(type(reply.result.serverInfo.version), "string")
  eq(type(reply.result.capabilities), "table")
end

T["broadcast delivers at_mentioned payloads to clients"] = function()
  child.lua([[
    local port = ws.start_server()
    local client = ws.connect_client(port, "secret")
    ws.server:broadcast_json(require("opencode.editor").at_mentioned({
      filePath = "/tmp/example.lua",
      lineStart = 10,
      lineEnd = 15,
    }))
    ws.wait(function()
      return #client.messages >= 1
    end, "at_mentioned timed out")
    _G.mentioned = vim.json.decode(client.messages[1])
    client:close()
    ws.server:close()
  ]])

  local mentioned = child.lua_get("_G.mentioned")
  eq(mentioned.method, "at_mentioned")
  eq(mentioned.params.filePath, "/tmp/example.lua")
  eq(mentioned.params.lineStart, 10)
  eq(mentioned.params.lineEnd, 15)
end

T["bad auth token is rejected"] = function()
  child.lua([[
    local port = ws.start_server()
    local client = ws.connect_client(port, "wrong-token")
    _G.auth_result = {
      http_response = client.http_response,
      handshaked = client.handshaked,
      connect_error = client.connect_error,
    }
    client:close()
    ws.server:close()
  ]])

  local result = child.lua_get("_G.auth_result")
  eq(result.connect_error, nil)
  assert(result.http_response, "expected an HTTP response")
  assert(result.http_response:find("401 Unauthorized", 1, true), result.http_response)
  eq(result.handshaked, false)
end

T["ping receives a pong with the same payload"] = function()
  local result = child.lua_get([=[(function()
    local websocket = require("opencode.editor.websocket")
    local port = ws.start_server()
    local client = ws.connect_client(port, "secret")
    client:send_frame(websocket.OPCODE.PING, "ping-payload")
    ws.wait(function()
      for _, frame in ipairs(client.frames) do
        if frame.opcode == websocket.OPCODE.PONG then
          return true
        end
      end
      return false
    end, "pong timed out")
    local pong
    for _, frame in ipairs(client.frames) do
      if frame.opcode == websocket.OPCODE.PONG then
        pong = frame
      end
    end
    local out = { opcode = pong and pong.opcode, payload = pong and pong.payload }
    client:close()
    ws.server:close()
    return out
  end)()]=])
  eq(result.opcode, child.lua_get("require('opencode.editor.websocket').OPCODE.PONG"))
  eq(result.payload, "ping-payload")
end

T["close frame gets a close reply and fires disconnect"] = function()
  local result = child.lua_get([=[(function()
    local websocket = require("opencode.editor.websocket")
    local port = ws.start_server()
    local disconnected = 0
    ws.server.opts.on_disconnect = function()
      disconnected = disconnected + 1
    end
    local client = ws.connect_client(port, "secret")
    client:send_frame(websocket.OPCODE.CLOSE, string.char(0x03, 0xe8))
    ws.wait(function()
      if disconnected ~= 1 then
        return false
      end
      for _, frame in ipairs(client.frames) do
        if frame.opcode == websocket.OPCODE.CLOSE then
          return frame.payload == string.char(0x03, 0xe8)
        end
      end
      return false
    end, "close reply timed out")
    local out = { disconnected = disconnected, clients = ws.server:client_count() }
    client:close()
    ws.server:close()
    return out
  end)()]=])
  eq(result.disconnected, 1)
  eq(result.clients, 0)
end

T["fragmented text messages are assembled before dispatch"] = function()
  local result = child.lua_get([=[(function()
    local websocket = require("opencode.editor.websocket")
    local port = ws.start_server()
    local client = ws.connect_client(port, "secret")
    local payload = vim.json.encode({
      jsonrpc = "2.0",
      id = 1,
      method = "initialize",
      params = { protocolVersion = "2025-11-25", capabilities = vim.empty_dict() },
    })
    local split = math.floor(#payload / 2)
    client:send_frame(websocket.OPCODE.TEXT, payload:sub(1, split), { fin = false })
    local dispatched_early = vim.wait(50, function()
      return #client.messages > 0
    end, 5, false)
    client:send_frame(websocket.OPCODE.CONTINUATION, payload:sub(split + 1), { fin = true })
    ws.wait(function()
      return #client.messages >= 1
    end, "fragmented message timed out")
    local reply = vim.json.decode(client.messages[1])
    local out = { dispatched_early = dispatched_early, id = reply.id }
    client:close()
    ws.server:close()
    return out
  end)()]=])
  eq(result.dispatched_early, false)
  eq(result.id, 1)
end

T["binary frames are dispatched as messages"] = function()
  local result = child.lua_get([=[(function()
    local websocket = require("opencode.editor.websocket")
    local port = ws.start_server()
    local received = {}
    ws.server.opts.on_message = function(_, data)
      table.insert(received, data)
    end
    local client = ws.connect_client(port, "secret")
    client:send_frame(websocket.OPCODE.BINARY, "binary-payload")
    ws.wait(function()
      return #received == 1
    end, "binary message timed out")
    local out = { received = received }
    client:close()
    ws.server:close()
    return out
  end)()]=])
  eq(result.received, { "binary-payload" })
end

T["missing key or upgrade headers return 400 Bad Request"] = function()
  local result = child.lua_get([=[(function()
    local port = ws.start_server()
    local missing_key = ws.connect_client(port, "secret", { omit_key = true })
    local key_response = missing_key.http_response
    local key_handshaked = missing_key.handshaked
    missing_key:close()
    local missing_upgrade = ws.connect_client(port, "secret", { omit_upgrade = true })
    local upgrade_response = missing_upgrade.http_response
    local upgrade_handshaked = missing_upgrade.handshaked
    missing_upgrade:close()
    ws.server:close()
    return {
      key_response = key_response,
      key_handshaked = key_handshaked,
      upgrade_response = upgrade_response,
      upgrade_handshaked = upgrade_handshaked,
    }
  end)()]=])
  assert(result.key_response and result.key_response:find("400 Bad Request", 1, true), result.key_response)
  eq(result.key_handshaked, false)
  assert(result.upgrade_response and result.upgrade_response:find("400 Bad Request", 1, true), result.upgrade_response)
  eq(result.upgrade_handshaked, false)
end

T["oversized request headers close the connection"] = function()
  local result = child.lua_get([=[(function()
    local uv = vim.uv or vim.loop
    local port = ws.start_server()
    local client = ws.new_client()
    client.socket:connect("127.0.0.1", port, function(err)
      if err then
        client.connect_error = err
        return
      end
      client.socket:write("GET / HTTP/1.1\r\nX-Pad: " .. string.rep("a", 70000))
    end)
    client.socket:read_start(function(err, chunk)
      if err or not chunk then
        client.closed = true
        return
      end
      if #chunk > 0 then
        client:_on_chunk(chunk)
      end
    end)
    ws.wait(function()
      return client.closed or client.connect_error ~= nil
    end, "connection did not close after oversized headers")
    local out = {
      closed = client.closed,
      connect_error = client.connect_error,
      http_response = client.http_response,
    }
    if not client.socket:is_closing() then
      client.socket:close()
    end
    ws.server:close()
    return out
  end)()]=])
  eq(result.connect_error, nil)
  eq(result.closed, true)
  eq(result.http_response, nil)
end

T["broadcast sends to every handshaked client and counts them"] = function()
  local result = child.lua_get([=[(function()
    local port = ws.start_server()
    local first = ws.connect_client(port, "secret")
    local second = ws.connect_client(port, "secret")
    ws.wait(function()
      return ws.server:client_count() == 2
    end, "expected two clients")
    local sent_both = ws.server:broadcast_json({ kind = "both" })
    ws.wait(function()
      return #first.messages >= 1 and #second.messages >= 1
    end, "broadcast to both timed out")
    first:close()
    ws.wait(function()
      return ws.server:client_count() == 1
    end, "expected one client after disconnect")
    local sent_one = ws.server:broadcast_json({ kind = "one" })
    ws.wait(function()
      return #second.messages >= 2
    end, "broadcast to one timed out")
    local out = { sent_both = sent_both, sent_one = sent_one }
    second:close()
    ws.server:close()
    return out
  end)()]=])
  eq(result.sent_both, 2)
  eq(result.sent_one, 1)
end

T["connect and disconnect hooks fire for handshaked clients"] = function()
  local result = child.lua_get([=[(function()
    local port = ws.start_server()
    local events = {}
    ws.server.opts.on_connect = function()
      table.insert(events, "connect")
    end
    ws.server.opts.on_disconnect = function()
      table.insert(events, "disconnect")
    end
    local client = ws.connect_client(port, "secret")
    ws.wait(function()
      return #events == 1
    end, "connect hook did not fire")
    client:close()
    ws.wait(function()
      return #events == 2
    end, "disconnect hook did not fire")
    ws.server:close()
    return events
  end)()]=])
  eq(result, { "connect", "disconnect" })
end

T["listen rejects a second call"] = function()
  local result = child.lua_get([=[(function()
    local port = ws.start_server()
    local err
    ws.server:listen(0, function(listen_err)
      err = listen_err
    end)
    ws.server:close()
    return { port = port, err = err }
  end)()]=])
  assert(result.port ~= nil)
  eq(result.err, "Server already listening")
end

T["listen reports bind errors for an occupied port"] = function()
  local result = child.lua_get([=[(function()
    local websocket = require("opencode.editor.websocket")
    local port = ws.start_server()
    local second = websocket.new_server({})
    local done = false
    local bind_err
    second:listen(port, function(err)
      bind_err = err
      done = true
    end)
    ws.wait(function()
      return done
    end, "bind callback timed out")
    second:close()
    ws.server:close()
    return { err = bind_err }
  end)()]=])
  assert(result.err ~= nil, "expected bind to fail on an occupied port")
end

T["sending to a connected client delivers a message and closed or unhandshaked clients return false"] = function()
  local result = child.lua_get([=[(function()
    local websocket = require("opencode.editor.websocket")
    local port = ws.start_server()
    local client = ws.connect_client(port, "secret")
    local server_client = ws.server:clients()[1]
    local sent_open = ws.server:send(server_client, "hello")
    ws.wait(function()
      return #client.messages >= 1
    end, "message was not delivered")
    local message = client.messages[1]
    ws.server:close()
    return {
      sent_open = sent_open,
      message = message,
      nil_client = ws.server:send(nil, "hello"),
      unhandshaked = ws.server:send_frame({ closed = false, handshaked = false }, websocket.OPCODE.TEXT, "hi"),
      closed = ws.server:send_frame({ closed = true, handshaked = true }, websocket.OPCODE.TEXT, "hi"),
    }
  end)()]=])
  eq(result.sent_open, true)
  eq(result.message, "hello")
  eq(result.nil_client, false)
  eq(result.unhandshaked, false)
  eq(result.closed, false)
end

return T
