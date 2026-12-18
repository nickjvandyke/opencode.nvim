---JSON-RPC handling for the OpenCode IDE WebSocket MCP endpoint.
local M = {}

M.PROTOCOL_VERSION = "2025-11-25"
M.DEFAULT_SERVER_INFO = {
  name = "opencode.nvim",
  version = "2.0.0",
}

---@class opencode.editor.rpc.Opts
---@field server_info? { name: string, version: string }

---Handle one JSON-RPC message.
---@param text string
---@param opts? opencode.editor.rpc.Opts
---@return table? response JSON-RPC response, if the message is a request.
---@return string? event Event name: `"initialize"` on an initialize request.
function M.handle(text, opts)
  opts = opts or {}
  local ok, message = pcall(vim.json.decode, text)
  if not ok or type(message) ~= "table" then
    return nil, nil
  end

  local id = message.id
  local method = message.method
  if type(method) ~= "string" then
    return nil, nil
  end

  if method == "initialize" then
    if id == nil then
      return nil, "initialize"
    end
    return {
      jsonrpc = "2.0",
      id = id,
      result = {
        protocolVersion = M.PROTOCOL_VERSION,
        capabilities = vim.empty_dict(),
        serverInfo = opts.server_info or M.DEFAULT_SERVER_INFO,
      },
    },
      "initialize"
  elseif method == "notifications/initialized" then
    return nil, nil
  elseif method == "tools/list" then
    if id == nil then
      return nil, nil
    end
    return {
      jsonrpc = "2.0",
      id = id,
      result = {
        tools = {},
      },
    }, nil
  elseif method == "ping" then
    if id == nil then
      return nil, nil
    end
    return { jsonrpc = "2.0", id = id, result = vim.empty_dict() }, nil
  end

  if id ~= nil then
    return {
      jsonrpc = "2.0",
      id = id,
      error = {
        code = -32601,
        message = "Method not found",
      },
    },
      nil
  end
  return nil, nil
end

return M
