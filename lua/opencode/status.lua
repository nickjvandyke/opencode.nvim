local M = {}

---@alias opencode.Status "idle" | "busy" | "error"

---@type table<string, opencode.Status>
local statuses = {}

---@type string?
M.url = nil

---Resolve the displayed status by priority: busy > error > idle > disconnected.
---@return opencode.Status|nil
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

---@param status opencode.Status|nil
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

---Per-session status transitions by event type; `false` clears the session.
---@type table<string, opencode.Status | false>
local SESSION_STATUS = {
  ["session.execution.started"] = "busy",
  ["session.retry.scheduled"] = "busy",
  ["session.execution.succeeded"] = "idle",
  ["session.execution.interrupted"] = "idle",
  ["session.execution.failed"] = "error",
  ["session.deleted"] = false,
  ["session.archived"] = false,
}

---@param event opencode.server.Event
---@param url string
function M.update(event, url)
  M.url = url

  local status = SESSION_STATUS[event.type]
  if status ~= nil then
    local session_id = type(event.data) == "table" and event.data.sessionID or nil
    if type(session_id) == "string" then
      statuses[session_id] = status or nil
    end
  elseif event.type == "global.disposed" or event.type == "server.instance.disposed" then
    M.reset()
  end
end

---Clear all known session statuses.
function M.reset()
  statuses = {}
  M.url = nil
end

return M
