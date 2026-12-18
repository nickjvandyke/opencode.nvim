---Minimal WebSocket server (RFC 6455) over `vim.uv` TCP, pure Lua.
local M = {}

local uv = vim.uv or vim.loop

local GUID = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"
local OPCODE = {
  CONTINUATION = 0x0,
  TEXT = 0x1,
  BINARY = 0x2,
  CLOSE = 0x8,
  PING = 0x9,
  PONG = 0xA,
}
M.OPCODE = OPCODE

local function random_mask_key()
  local bytes = {}
  for i = 1, 4 do
    bytes[i] = math.random(0, 255)
  end
  return string.char(unpack(bytes))
end

---Encode a WebSocket frame.
---@param opcode integer
---@param payload? string
---@param opts? { fin?: boolean, mask?: boolean, mask_key?: string }
---@return string
function M.encode_frame(opcode, payload, opts)
  local bit = require("bit")
  local band, bxor, rshift = bit.band, bit.bxor, bit.rshift
  opts = opts or {}
  payload = payload or ""
  local fin = opts.fin ~= false
  local masked = opts.mask == true
  local len = #payload

  local first = (fin and 0x80 or 0) + opcode
  local second = masked and 0x80 or 0
  local header = { string.char(first) }
  if len <= 125 then
    table.insert(header, string.char(second + len))
  elseif len <= 0xffff then
    table.insert(header, string.char(second + 126, band(rshift(len, 8), 0xff), band(len, 0xff)))
  else
    -- 64-bit big-endian length. Payloads are far below 2^32 bytes here.
    table.insert(
      header,
      string.char(
        second + 127,
        0,
        0,
        0,
        0,
        band(rshift(len, 24), 0xff),
        band(rshift(len, 16), 0xff),
        band(rshift(len, 8), 0xff),
        band(len, 0xff)
      )
    )
  end

  if masked then
    local key = opts.mask_key
    if type(key) ~= "string" or #key ~= 4 then
      key = random_mask_key()
    end
    table.insert(header, key)
    local out = {}
    for i = 1, len do
      local b = payload:byte(i)
      local k = key:byte(((i - 1) % 4) + 1)
      out[i] = string.char(bxor(b, k))
    end
    payload = table.concat(out)
  end

  return table.concat(header) .. payload
end

---Decode one frame from the start of `data`.
---@param data string
---@return { fin: boolean, opcode: integer, masked: boolean, payload: string, length: integer, consumed: integer }? frame
---@return string? err
function M.decode_frame(data)
  local bit = require("bit")
  local band, bxor = bit.band, bit.bxor
  if #data < 2 then
    return nil, "incomplete"
  end
  local b1, b2 = data:byte(1, 2)
  local fin = band(b1, 0x80) ~= 0
  local opcode = band(b1, 0x0f)
  local masked = band(b2, 0x80) ~= 0
  local len = band(b2, 0x7f)
  local pos = 3

  if len == 126 then
    if #data < 4 then
      return nil, "incomplete"
    end
    local hi, lo = data:byte(3, 4)
    len = hi * 256 + lo
    pos = 5
  elseif len == 127 then
    if #data < 10 then
      return nil, "incomplete"
    end
    len = 0
    for i = 3, 10 do
      len = len * 256 + data:byte(i)
    end
    pos = 11
  end

  local mask_key
  if masked then
    if #data < pos + 3 then
      return nil, "incomplete"
    end
    mask_key = data:sub(pos, pos + 3)
    pos = pos + 4
  end

  local last = pos + len - 1
  if #data < last then
    return nil, "incomplete"
  end
  local payload = data:sub(pos, last)
  if masked and #payload > 0 then
    local out = {}
    for i = 1, #payload do
      local b = payload:byte(i)
      local k = mask_key:byte(((i - 1) % 4) + 1)
      out[i] = string.char(bxor(b, k))
    end
    payload = table.concat(out)
  end

  return {
    fin = fin,
    opcode = opcode,
    masked = masked,
    payload = payload,
    length = len,
    consumed = last,
  }
end

---@class opencode.editor.websocket.Client
---@field socket uv.uv_tcp_t
---@field buffer string
---@field handshaked boolean
---@field closed boolean
---@field disconnect_notified boolean
---@field fragments? string
---@field fragments_opcode? integer

---@class opencode.editor.websocket.Opts
---@field auth_token? string
---@field on_connect? fun(client: opencode.editor.websocket.Client)
---@field on_disconnect? fun(client: opencode.editor.websocket.Client)
---@field on_message? fun(client: opencode.editor.websocket.Client, data: string)

---@class opencode.editor.websocket.Server
---@field opts opencode.editor.websocket.Opts
---@field auth_token? string
---@field tcp? uv.uv_tcp_t
---@field port? integer
---@field _clients opencode.editor.websocket.Client[]
---@field closed boolean
local Server = {}
Server.__index = Server

---@param opts? opencode.editor.websocket.Opts
---@return opencode.editor.websocket.Server
function M.new_server(opts)
  opts = opts or {}
  local self = setmetatable({
    opts = opts,
    auth_token = opts.auth_token,
    tcp = nil,
    port = nil,
    _clients = {},
    closed = false,
  }, Server)
  return self
end

---@param client opencode.editor.websocket.Client
function Server:_remove_client(client)
  for i, c in ipairs(self._clients) do
    if c == client then
      table.remove(self._clients, i)
      break
    end
  end
end

---@param client opencode.editor.websocket.Client
---@param reply_close? boolean
function Server:_close_client(client, reply_close)
  if not client or client.closed then
    return
  end
  client.closed = true
  local socket = client.socket
  if socket then
    pcall(socket.read_stop, socket)
    if not socket:is_closing() then
      if reply_close then
        local payload = string.char(0x03, 0xe8)
        socket:write(M.encode_frame(OPCODE.CLOSE, payload, { mask = false }), function()
          if not socket:is_closing() then
            socket:close()
          end
        end)
      else
        socket:close()
      end
    end
  end
  self:_remove_client(client)
  if client.handshaked and not client.disconnect_notified then
    client.disconnect_notified = true
    if self.opts.on_disconnect then
      self.opts.on_disconnect(client)
    end
  end
end

---@param client opencode.editor.websocket.Client
---@param data string
---@param callback? fun(err?: any)
function Server:_write(client, data, callback)
  if not client or client.closed or not client.socket then
    return
  end
  client.socket:write(data, function(err)
    vim.schedule(function()
      if callback then
        callback(err)
      end
      if err then
        self:_close_client(client)
      end
    end)
  end)
end

---@param client opencode.editor.websocket.Client
---@param opcode integer
---@param payload string
---@return boolean
function Server:send_frame(client, opcode, payload)
  if not client or client.closed or not client.handshaked then
    return false
  end
  self:_write(client, M.encode_frame(opcode, payload or "", { mask = false }))
  return true
end

---@param client opencode.editor.websocket.Client
---@param payload string
---@return boolean
function Server:send(client, payload)
  return self:send_frame(client, OPCODE.TEXT, payload)
end

---@param client opencode.editor.websocket.Client
---@param value table
---@return boolean
function Server:send_json(client, value)
  return self:send(client, vim.json.encode(value))
end

---@param payload string
---@return integer sent_count
function Server:broadcast(payload)
  local sent = 0
  for _, client in ipairs(self:clients()) do
    if self:send(client, payload) then
      sent = sent + 1
    end
  end
  return sent
end

---@param payload table
---@return integer sent_count
function Server:broadcast_json(payload)
  return self:broadcast(vim.json.encode(payload))
end

---@return opencode.editor.websocket.Client[]
function Server:clients()
  local out = {}
  for _, client in ipairs(self._clients) do
    if client.handshaked and not client.closed then
      table.insert(out, client)
    end
  end
  return out
end

---@return integer
function Server:client_count()
  return #self:clients()
end

---@param client opencode.editor.websocket.Client
function Server:_process_frames(client)
  while not client.closed do
    local frame = M.decode_frame(client.buffer)
    if not frame then
      break
    end
    client.buffer = client.buffer:sub(frame.consumed + 1)

    if frame.opcode == OPCODE.CLOSE then
      self:_close_client(client, true)
      return
    elseif frame.opcode == OPCODE.PING then
      self:send_frame(client, OPCODE.PONG, frame.payload)
    elseif frame.opcode == OPCODE.PONG then
      -- ignore
    elseif frame.opcode == OPCODE.TEXT or frame.opcode == OPCODE.BINARY then
      if frame.fin then
        local data = frame.payload
        if client.fragments then
          data = client.fragments .. data
          client.fragments = nil
        end
        if self.opts.on_message then
          self.opts.on_message(client, data)
        end
      else
        client.fragments = frame.payload
        client.fragments_opcode = frame.opcode
      end
    elseif frame.opcode == OPCODE.CONTINUATION then
      if client.fragments then
        client.fragments = client.fragments .. frame.payload
        if frame.fin then
          local data = client.fragments or ""
          client.fragments = nil
          if self.opts.on_message then
            self.opts.on_message(client, data)
          end
        end
      end
    end
  end
end

---@param client opencode.editor.websocket.Client
---@param chunk string
function Server:_on_data(client, chunk)
  client.buffer = client.buffer .. chunk
  if not client.handshaked then
    local header_end = client.buffer:find("\r\n\r\n", 1, true)
    if not header_end then
      if #client.buffer > 65536 then
        self:_close_client(client)
      end
      return
    end
    local head = client.buffer:sub(1, header_end - 1)
    local rest = client.buffer:sub(header_end + 4)
    client.buffer = rest

    local lines = vim.split(head, "\r\n", { plain = true })
    local headers = {}
    for i = 2, #lines do
      local name, value = lines[i]:match("^([^:]+):%s*(.*)$")
      if name then
        headers[name:lower()] = value
      end
    end

    local token = headers["x-claude-code-ide-authorization"]
    if self.auth_token ~= nil and token ~= self.auth_token then
      self:_write(client, "HTTP/1.1 401 Unauthorized\r\nContent-Length: 0\r\nConnection: close\r\n\r\n", function()
        self:_close_client(client)
      end)
      return
    end

    local key = headers["sec-websocket-key"]
    local upgrade = headers["upgrade"]
    if not key or not upgrade or upgrade:lower() ~= "websocket" then
      self:_write(client, "HTTP/1.1 400 Bad Request\r\nContent-Length: 0\r\nConnection: close\r\n\r\n", function()
        self:_close_client(client)
      end)
      return
    end

    local sha1 = require("opencode.editor.sha1")
    local accept = vim.base64.encode(sha1.sha1(key .. GUID))
    local response = table.concat({
      "HTTP/1.1 101 Switching Protocols",
      "Upgrade: websocket",
      "Connection: Upgrade",
      "Sec-WebSocket-Accept: " .. accept,
      "",
      "",
    }, "\r\n")
    self:_write(client, response)
    client.handshaked = true
    if self.opts.on_connect then
      self.opts.on_connect(client)
    end
  end

  if #client.buffer > 0 then
    self:_process_frames(client)
  end
end

---@param socket uv.uv_tcp_t
function Server:_accept(socket)
  local client = {
    socket = socket,
    buffer = "",
    handshaked = false,
    closed = false,
    disconnect_notified = false,
  }
  table.insert(self._clients, client)
  socket:read_start(function(err, chunk)
    vim.schedule(function()
      if client.closed then
        return
      end
      if err or not chunk then
        self:_close_client(client)
        return
      end
      if #chunk > 0 then
        self:_on_data(client, chunk)
      end
    end)
  end)
end

---Start listening on 127.0.0.1.
---@param port? integer 0 picks a random port.
---@param callback fun(err?: string, port?: integer)
function Server:listen(port, callback)
  if self.tcp then
    callback("Server already listening")
    return
  end
  local tcp = uv.new_tcp()
  if not tcp then
    callback("Failed to create TCP handle")
    return
  end
  self.tcp = tcp
  local host = "127.0.0.1"
  local bind_ok, bind_err = tcp:bind(host, port or 0)
  if not bind_ok then
    if not tcp:is_closing() then
      tcp:close()
    end
    if self.tcp == tcp then
      self.tcp = nil
    end
    callback(bind_err)
    return
  end

  local sockname = tcp:getsockname()
  self.port = sockname and sockname.port
  local listen_ok, listen_err = tcp:listen(128, function(accept_err)
    if accept_err then
      return
    end
    local socket = uv.new_tcp()
    if not socket then
      return
    end
    local ok = tcp:accept(socket)
    if not ok then
      socket:close()
      return
    end
    self:_accept(socket)
  end)
  if not listen_ok then
    if not tcp:is_closing() then
      tcp:close()
    end
    if self.tcp == tcp then
      self.tcp = nil
      self.port = nil
    end
    callback(listen_err)
    return
  end
  callback(nil, self.port)
end

function Server:_close()
  self.closed = true
  local clients = {}
  for i, client in ipairs(self._clients) do
    clients[i] = client
  end
  for _, client in ipairs(clients) do
    self:_close_client(client)
  end
  local tcp = self.tcp
  if tcp then
    self.tcp = nil
    if not tcp:is_closing() then
      tcp:close()
    end
  end
end

function Server:close()
  self:_close()
end

return M
