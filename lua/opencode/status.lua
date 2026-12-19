local M = {}

---@type table<string, "idle" | "busy" | "error">
local statuses = {}

---@type string?
M.url = nil

---Resolve the displayed status by priority: busy > error > idle > disconnected.
---@return "idle" | "busy" | "error" | nil
local function resolve()
  local has_error = false
  for _, status in pairs(statuses) do
    if status == "busy" then
      return "busy"
    elseif status == "error" then
      has_error = true
    end
  end
  if has_error then
    return "error"
  end
  if require("opencode.server.connection").current() then
    return "idle"
  end
  return nil
end

---@param status "idle" | "busy" | "error" | nil
---@return "󰚩" | "󱜙" | "󱚡" | "󱚧"
local function icon(status)
  if status == "idle" then
    return "󰚩"
  elseif status == "busy" then
    return "󱜙"
  elseif status == "error" then
    return "󱚡"
  else
    return "󱚧"
  end
end

---@return string
function M.statusline()
  local url = (M.url and (" " .. M.url:gsub("^%w+://", "")) or "")
  return icon(resolve()) .. url
end

---@param event opencode.server.Event
---@param url string
function M.update(event, url)
  M.url = url

  if event.type == "session.execution.started" or event.type == "session.retry.scheduled" then
    local session_id = event.data and event.data.sessionID
    if type(session_id) == "string" then
      statuses[session_id] = "busy"
    end
  elseif event.type == "session.execution.succeeded" or event.type == "session.execution.interrupted" then
    local session_id = event.data and event.data.sessionID
    if type(session_id) == "string" then
      statuses[session_id] = "idle"
    end
  elseif event.type == "session.execution.failed" then
    local session_id = event.data and event.data.sessionID
    if type(session_id) == "string" then
      statuses[session_id] = "error"
    end
  elseif event.type == "session.deleted" or event.type == "session.archived" then
    local session_id = event.data and event.data.sessionID
    if type(session_id) == "string" then
      statuses[session_id] = nil
    end
  elseif event.type == "global.disposed" or event.type == "server.instance.disposed" then
    M.reset()
  end
end

function M.reset()
  statuses = {}
  M.url = nil
end

return M
