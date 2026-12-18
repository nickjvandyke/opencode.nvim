local MiniTest = require("mini.test")
local eq = MiniTest.expect.equality

local child = MiniTest.new_child_neovim()

local T = MiniTest.new_set({
  hooks = {
    pre_case = function()
      child.restart({ "--noplugin", "-u", "scripts/minimal_init.lua" })
    end,
    post_once = child.stop,
  },
})

local function handle(message)
  return child.lua_get(
    [=[(function(message)
      local text = type(message) == "string" and message or vim.json.encode(message)
      local response, event = require("opencode.editor.rpc").handle(text)
      return { response = response, event = event }
    end)(...)]=],
    { message }
  )
end

T["initialize request returns protocol version, server info, and capabilities"] = function()
  local result = handle({
    jsonrpc = "2.0",
    id = 1,
    method = "initialize",
    params = {
      protocolVersion = "2025-11-25",
      capabilities = vim.empty_dict(),
      clientInfo = { name = "opencode", version = "0.0.0" },
    },
  })
  eq(result.event, "initialize")
  local response = result.response
  eq(response.jsonrpc, "2.0")
  eq(response.id, 1)
  eq(response.result.protocolVersion, "2025-11-25")
  eq(type(response.result.capabilities), "table")
  eq(type(response.result.serverInfo), "table")
  eq(type(response.result.serverInfo.name), "string")
  eq(type(response.result.serverInfo.version), "string")
end

T["initialize notification returns no response but emits the initialize event"] = function()
  local result = handle({
    jsonrpc = "2.0",
    method = "initialize",
    params = { protocolVersion = "2025-11-25" },
  })
  eq(result.response, nil)
  eq(result.event, "initialize")
end

T["notifications/initialized returns no response or event"] = function()
  local result = handle({ jsonrpc = "2.0", method = "notifications/initialized" })
  eq(result.response, nil)
  eq(result.event, nil)
end

T["tools/list request returns an empty tools list and notification returns nothing"] = function()
  local request = handle({ jsonrpc = "2.0", id = 2, method = "tools/list" })
  eq(request.event, nil)
  eq(request.response.jsonrpc, "2.0")
  eq(request.response.id, 2)
  eq(type(request.response.result.tools), "table")
  eq(next(request.response.result.tools), nil)

  local notification = handle({ jsonrpc = "2.0", method = "tools/list" })
  eq(notification.response, nil)
  eq(notification.event, nil)
end

T["ping request returns an empty result and notification returns nothing"] = function()
  local request = handle({ jsonrpc = "2.0", id = 3, method = "ping" })
  eq(request.event, nil)
  eq(request.response.jsonrpc, "2.0")
  eq(request.response.id, 3)
  eq(type(request.response.result), "table")

  local notification = handle({ jsonrpc = "2.0", method = "ping" })
  eq(notification.response, nil)
  eq(notification.event, nil)
end

T["unknown method request returns method not found"] = function()
  local result = handle({ jsonrpc = "2.0", id = 4, method = "does/not/exist" })
  eq(result.event, nil)
  eq(result.response.jsonrpc, "2.0")
  eq(result.response.id, 4)
  eq(result.response.error.code, -32601)
  eq(result.response.error.message, "Method not found")
end

T["unknown notification is ignored"] = function()
  local result = handle({ jsonrpc = "2.0", method = "does/not/exist" })
  eq(result.response, nil)
  eq(result.event, nil)
end

T["malformed and non-object messages are ignored"] = function()
  for _, message in ipairs({ "{ not json", "1", '"text"', "[]", "{}", '{"id":1}', '{"id":1,"method":2}' }) do
    local result = handle(message)
    eq(result.response, nil, { fail_reason = message })
    eq(result.event, nil, { fail_reason = message })
  end
end

return T
