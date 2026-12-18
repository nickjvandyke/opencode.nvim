local uv = vim.uv or vim.loop
local websocket = require("opencode.editor.websocket")
local rpc = require("opencode.editor.rpc")
local editor = require("opencode.editor")

local function wait_until(condition, timeout)
  return vim.wait(timeout or 2000, condition, 10, false)
end

local function new_client()
  local client = {
    socket = uv.new_tcp(),
    recv = "",
    http_response = nil,
    handshaked = false,
    closed = false,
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

  function client:connect(port, token)
    local key = "dGhlIHNhbXBsZSBub25jZQ=="
    local lines = {
      "GET / HTTP/1.1",
      "Host: 127.0.0.1:" .. tostring(port),
      "Upgrade: websocket",
      "Connection: Upgrade",
      "Sec-WebSocket-Key: " .. key,
      "Sec-WebSocket-Version: 13",
    }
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

  function client:send_json(value, opcode)
    local payload = vim.json.encode(value)
    self.socket:write(websocket.encode_frame(opcode or websocket.OPCODE.TEXT, payload, {
      mask = true,
      mask_key = "\1\2\3\4",
    }))
  end

  function client:close()
    if self.socket and not self.socket:is_closing() then
      pcall(self.socket.read_stop, self.socket)
      self.socket:close()
    end
  end

  return client
end

local function with_server(callback)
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
  assert(
    wait_until(function()
      return port ~= nil or listen_error ~= nil
    end),
    "server did not start listening"
  )
  assert(not listen_error, tostring(listen_error))
  local ok, err = xpcall(function()
    callback(server, port)
  end, debug.traceback)
  server:close()
  if not ok then
    error(err)
  end
end

return {
  {
    "frame encode and decode with masking",
    function()
      local payload = "hello websocket"
      local masked = websocket.encode_frame(websocket.OPCODE.TEXT, payload, {
        mask = true,
        mask_key = "\1\2\3\4",
      })
      local frame = assert(websocket.decode_frame(masked))
      assert(frame.fin == true)
      assert(frame.opcode == websocket.OPCODE.TEXT)
      assert(frame.masked == true)
      assert(frame.payload == payload)
      assert(frame.consumed == #masked)

      local unmasked = websocket.encode_frame(websocket.OPCODE.TEXT, payload, { mask = false })
      local frame2 = assert(websocket.decode_frame(unmasked))
      assert(frame2.masked == false)
      assert(frame2.payload == payload)

      local long_payload = string.rep("x", 300)
      local long_frame = assert(websocket.decode_frame(websocket.encode_frame(1, long_payload, { mask = true })))
      assert(long_frame.payload == long_payload)

      local partial, err = websocket.decode_frame(masked:sub(1, 3))
      assert(partial == nil and err == "incomplete")
    end,
  },
  {
    "loopback handshake, initialize reply, and at_mentioned payload",
    function()
      with_server(function(server, port)
        local client = new_client()
        client:connect(port, "secret")
        assert(
          wait_until(function()
            return client.handshaked or client.http_response ~= nil or client.connect_error ~= nil
          end),
          "handshake timed out"
        )
        assert(client.connect_error == nil, tostring(client.connect_error))
        assert(client.handshaked, tostring(client.http_response))
        assert(client.http_response:match("Sec%-WebSocket%-Accept: s3pPLMBiTxaQ9kYGzzhZRbK%+xOo="))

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
        assert(
          wait_until(function()
            return #client.messages >= 1
          end),
          "initialize reply timed out"
        )
        local reply = vim.json.decode(client.messages[1])
        assert(reply.jsonrpc == "2.0" and reply.id == 1)
        assert(reply.result.protocolVersion == "2025-11-25")
        assert(type(reply.result.serverInfo) == "table")
        assert(type(reply.result.serverInfo.name) == "string")
        assert(type(reply.result.serverInfo.version) == "string")
        assert(type(reply.result.capabilities) == "table")

        server:broadcast_json(editor.at_mentioned({
          filePath = "/tmp/example.lua",
          lineStart = 10,
          lineEnd = 15,
        }))
        assert(
          wait_until(function()
            return #client.messages >= 2
          end),
          "at_mentioned timed out"
        )
        local mentioned = vim.json.decode(client.messages[2])
        assert(mentioned.method == "at_mentioned")
        assert(mentioned.params.filePath == "/tmp/example.lua")
        assert(mentioned.params.lineStart == 10)
        assert(mentioned.params.lineEnd == 15)
        client:close()
      end)
    end,
  },
  {
    "bad auth token is rejected",
    function()
      with_server(function(_, port)
        local client = new_client()
        client:connect(port, "wrong-token")
        assert(
          wait_until(function()
            return client.http_response ~= nil or client.connect_error ~= nil
          end),
          "handshake timed out"
        )
        assert(client.connect_error == nil, tostring(client.connect_error))
        assert(client.http_response, "expected an HTTP response")
        assert(client.http_response:match("401 Unauthorized"), client.http_response)
        assert(client.handshaked == false)
        client:close()
      end)
    end,
  },
}
