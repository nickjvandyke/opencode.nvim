---Editor WebSocket server: lock file, MCP JSON-RPC, and `at_mentioned` delivery.
local M = {}

local uv = vim.uv or vim.loop

---@type opencode.editor.websocket.Server?
M.server = nil
---@type integer?
M.port = nil
---@type string?
M.lock_path = nil
---@type string?
M.auth_token = nil

---@type table<string, function[]>
local listeners = {}
local lock_serial = 0

---Register a listener for `"connect"`, `"disconnect"`, or `"initialize"`.
---@param event "connect" | "disconnect" | "initialize"
---@param fn fun(...)
---@return fun() unsubscribe
function M.on(event, fn)
  local list = listeners[event]
  if not list then
    list = {}
    listeners[event] = list
  end
  table.insert(list, fn)
  return function()
    for i, item in ipairs(list) do
      if item == fn then
        table.remove(list, i)
        break
      end
    end
  end
end

---@param event string
---@param ... any
local function emit(event, ...)
  local list = listeners[event]
  if not list then
    return
  end
  local snapshot = {}
  for i, fn in ipairs(list) do
    snapshot[i] = fn
  end
  for _, fn in ipairs(snapshot) do
    local ok, err = pcall(fn, ...)
    if not ok then
      vim.notify("OpenCode editor listener error: " .. tostring(err), vim.log.levels.ERROR, { title = "opencode" })
    end
  end
end

---@return string
local function generate_token()
  local seed = table.concat({
    tostring(uv.hrtime()),
    tostring(vim.fn.getpid()),
    tostring(math.random()),
    tostring({}),
  }, ":")
  return vim.fn.sha256(seed)
end

---@param value? string
---@return integer?
local function parse_port(value)
  if not value or value == "" then
    return nil
  end
  local port = tonumber(value)
  if port and port % 1 == 0 and port >= 1 and port <= 65535 then
    return port
  end
  return nil
end

---Write the lock with cwd immediately, then rewrite with git worktrees.
---@param port integer
---@param token string
---@return string path
local function write_lock(port, token)
  local lockfile = require("opencode.editor.lockfile")
  lock_serial = lock_serial + 1
  local serial = lock_serial
  local cwd = vim.fn.getcwd()
  local path = lockfile.write(port, {
    workspace_folders = lockfile.base_workspace_folders(cwd),
    auth_token = token,
  })
  lockfile.discover_workspace_folders(cwd, function(folders)
    if M.port == port and M.auth_token == token and lock_serial == serial then
      M.lock_path = lockfile.write(port, {
        workspace_folders = folders,
        auth_token = token,
      })
    end
  end)
  return path
end

---Build the `at_mentioned` JSON-RPC notification for a mention payload.
---@param mention { filePath: string, lineStart: integer, lineEnd: integer }
---@return table
function M.at_mentioned(mention)
  return {
    jsonrpc = "2.0",
    method = "at_mentioned",
    params = {
      filePath = mention.filePath,
      lineStart = mention.lineStart,
      lineEnd = mention.lineEnd,
    },
  }
end

---@return boolean
function M.has_client()
  return M.server ~= nil and M.server:client_count() > 0
end

---@param mention { filePath: string, lineStart: integer, lineEnd: integer }
---@return integer sent_count
function M.send_mention(mention)
  if not M.server then
    return 0
  end
  return M.server:broadcast_json(M.at_mentioned(mention))
end

---@return { running: boolean, listening: boolean, port?: integer, lock_path?: string, clients: integer }
function M.status()
  return {
    running = M.server ~= nil and M.port ~= nil,
    listening = M.server ~= nil,
    port = M.port,
    lock_path = M.lock_path,
    clients = M.server and M.server:client_count() or 0,
  }
end

---Start the editor WebSocket server and write the lock file.
---@return boolean started
function M.start()
  if M.server then
    return true
  end
  local websocket = require("opencode.editor.websocket")

  local claude_port = parse_port(vim.env.CLAUDE_CODE_SSE_PORT)
  local editor_port = parse_port(vim.env.OPENCODE_EDITOR_SSE_PORT)
  if claude_port and editor_port then
    vim.notify(
      "Both CLAUDE_CODE_SSE_PORT and OPENCODE_EDITOR_SSE_PORT are set; using CLAUDE_CODE_SSE_PORT.",
      vim.log.levels.WARN,
      { title = "opencode" }
    )
  end

  local port = claude_port or editor_port
  local env_name = claude_port and "CLAUDE_CODE_SSE_PORT" or (editor_port and "OPENCODE_EDITOR_SSE_PORT" or nil)
  local token = generate_token()

  local ws
  ws = websocket.new_server({
    auth_token = token,
    on_connect = function(client)
      emit("connect", client)
    end,
    on_disconnect = function(client)
      emit("disconnect", client)
    end,
    on_message = function(client, text)
      local rpc = require("opencode.editor.rpc")
      local response, event = rpc.handle(text, { server_info = M.server_info })
      if response then
        ws:send_json(client, response)
      end
      if event == "initialize" then
        emit("initialize", client)
      end
    end,
  })

  M.server = ws
  M.auth_token = token
  ws:listen(port or 0, function(err, bound_port)
    if M.server ~= ws then
      ws:close()
      return
    end
    if err or not bound_port then
      M.server = nil
      M.auth_token = nil
      ws:close()
      if port then
        vim.notify(
          "Editor WebSocket port "
            .. port
            .. " is in use; another editor plugin owns it. Unset "
            .. tostring(env_name)
            .. " so OpenCode falls back to lock scanning.",
          vim.log.levels.ERROR,
          { title = "opencode" }
        )
      else
        vim.notify(
          "Failed to start editor WebSocket server: " .. tostring(err),
          vim.log.levels.ERROR,
          { title = "opencode" }
        )
      end
      return
    end
    M.port = bound_port
    M.lock_path = write_lock(bound_port, token)
  end)
  return M.server ~= nil
end

---Rewrite the lock file for the current working directory and worktrees.
---@return string?
function M.update_lock()
  if not M.port or not M.auth_token then
    return nil
  end
  M.lock_path = write_lock(M.port, M.auth_token)
  return M.lock_path
end

function M.stop()
  local server = M.server
  M.server = nil
  if M.port then
    require("opencode.editor.lockfile").remove(M.port)
  end
  M.port = nil
  M.lock_path = nil
  M.auth_token = nil
  if server then
    server:close()
  end
end

return M
