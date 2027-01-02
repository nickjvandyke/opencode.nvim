local M = {}

local MINIMUM_NEOVIM = { major = 0, minor = 12 }
local MINIMUM_OPENCODE = "2.0"
local QUICKFIX_OPEN = { first = true, always = true, never = true }

---@param version vim.Version
---@return boolean
local function supports_neovim(version)
  return version.major > MINIMUM_NEOVIM.major
    or (version.major == MINIMUM_NEOVIM.major and version.minor >= MINIMUM_NEOVIM.minor)
end

---@param output string
---@return string?
local function parse_opencode_version(output)
  local token = output:match("v?%d+%.%d+[%w%.%+%-]*")
  if token and vim.version.parse(token) then
    return token
  end
  return nil
end

---@param pid? number
---@return boolean?
local function process_alive(pid)
  if type(pid) ~= "number" then
    return nil
  end
  local ok, result, err = pcall(vim.uv.kill, pid, 0)
  if not ok then
    return nil
  end
  if result == 0 then
    return true
  end
  if type(err) == "string" and err:find("ESRCH", 1, true) then
    return false
  end
  return nil
end

---@param connection opencode.server.connection.Info
---@return string?
local function connection_error(connection)
  local err = connection.last_error
  if type(err) ~= "string" or err == "" then
    return nil
  end
  return (err:gsub("%s+", " "):gsub("%.$", ""))
end

---@param connection opencode.server.connection.Info
---@return string
local function connection_error_suffix(connection)
  local err = connection_error(connection)
  return err and (" Last error: " .. err .. ".") or ""
end

---@param opts opencode.Opts
---@param reload table
---@param quickfix table
local function validate_options(opts, reload, quickfix)
  if type(opts.reload) ~= "table" then
    vim.health.warn("`vim.g.opencode_opts.reload` must be a table.", {
      "Set `vim.g.opencode_opts.reload = { enabled = true }` or `{ enabled = false }`.",
    })
  elseif type(reload.enabled) ~= "boolean" then
    vim.health.warn(
      "`vim.g.opencode_opts.reload.enabled` must be a boolean, got `" .. type(reload.enabled) .. "`.",
      { "Set it to `true` or `false`." }
    )
  end

  if type(opts.quickfix) ~= "table" then
    vim.health.warn("`vim.g.opencode_opts.quickfix` must be a table.", {
      'Set `vim.g.opencode_opts.quickfix = { enabled = true, open = "first" }`.',
    })
  else
    if type(quickfix.enabled) ~= "boolean" then
      vim.health.warn(
        "`vim.g.opencode_opts.quickfix.enabled` must be a boolean, got `" .. type(quickfix.enabled) .. "`.",
        { "Set it to `true` or `false`." }
      )
    end
    if not QUICKFIX_OPEN[quickfix.open] then
      vim.health.warn(
        '`vim.g.opencode_opts.quickfix.open` must be `"first"`, `"always"`, or `"never"`, got `'
          .. tostring(quickfix.open)
          .. "`.",
        { 'Set it to one of `"first"`, `"always"`, or `"never"`.' }
      )
    end
    for _, key in ipairs({ "highlight", "border", "close_entry", "keymap_hint" }) do
      if quickfix[key] ~= nil and type(quickfix[key]) ~= "boolean" then
        vim.health.warn(
          "`vim.g.opencode_opts.quickfix." .. key .. "` must be a boolean, got `" .. type(quickfix[key]) .. "`.",
          { "Set it to `true` or `false`." }
        )
      end
    end
    if quickfix.height ~= nil and quickfix.height ~= "fit" and quickfix.height ~= false then
      local height = quickfix.height
      if type(height) ~= "number" or height < 1 or height ~= math.floor(height) then
        vim.health.warn(
          '`vim.g.opencode_opts.quickfix.height` must be `"fit"` or a positive integer, got `'
            .. tostring(height)
            .. "`.",
          { 'Set it to `"fit"` or a positive integer.' }
        )
      end
    end
  end
end

function M.check()
  vim.health.start("opencode.nvim")

  local uname = vim.uv.os_uname() or { sysname = "?", release = "?", machine = "?" }
  vim.health.info(string.format("OS: %s %s (%s)", uname.sysname, uname.release, uname.machine))

  local nvim_version = vim.version()
  vim.health.info("Neovim version: `" .. tostring(nvim_version) .. "`")
  if not supports_neovim(nvim_version) then
    vim.health.error("Neovim 0.12 or newer is required.", { "Update Neovim." })
  end

  local plugin_dir = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":h")
  local git_root = vim.fs.root(plugin_dir, ".git")
  local git_hash
  if git_root and vim.fn.executable("git") == 1 then
    local hash = vim.trim(vim.fn.system({ "git", "-C", git_root, "rev-parse", "HEAD" }))
    if vim.v.shell_error == 0 and hash ~= "" then
      git_hash = hash
    end
  end
  if git_hash then
    vim.health.info("opencode.nvim git commit: `" .. git_hash .. "`")
  else
    vim.health.info("opencode.nvim git commit: unavailable")
  end

  local opts = require("opencode.config").opts
  local reload = type(opts.reload) == "table" and opts.reload or {}
  local quickfix = type(opts.quickfix) == "table" and opts.quickfix or {}
  local opts_label = vim.g.opencode_opts == nil and "Effective options (defaults): " or "Effective options: "
  vim.health.info(opts_label .. vim.inspect(opts, { newline = " ", indent = "" }))
  validate_options(opts, reload, quickfix)

  if reload.enabled == true and not vim.o.autoread then
    vim.health.warn(
      "`vim.g.opencode_opts.reload.enabled = true` but `vim.o.autoread = false`: files edited by `opencode` can't be automatically reloaded in buffers.",
      "Set `vim.o.autoread = true`."
    )
  end

  vim.health.start("opencode.nvim [executables]")

  if vim.fn.executable("opencode") == 1 then
    local output = vim.trim(vim.fn.system({ "opencode", "--version" }))
    if vim.v.shell_error ~= 0 or output == "" then
      local message = vim.v.shell_error ~= 0 and "`opencode --version` failed."
        or "`opencode --version` returned no version."
      vim.health.error(message, {
        output ~= "" and ("Output: " .. output) or "Run `opencode --version` in a terminal to check the installation.",
      })
    else
      local version_token = parse_opencode_version(output)
      if not version_token then
        vim.health.warn("Could not parse `opencode` version from `" .. output .. "`.", {
          "Ensure `opencode --version` prints a version like `v2.0.0`.",
        })
      else
        local display = version_token:sub(1, 1) == "v" and version_token or ("v" .. version_token)
        vim.health.ok("`opencode` " .. display .. " available.")
        local found_version_parsed = vim.version.parse(version_token)
        local minimum_version_parsed = vim.version.parse(MINIMUM_OPENCODE)
        if
          found_version_parsed
          and minimum_version_parsed
          and vim.version.cmp(found_version_parsed, minimum_version_parsed) < 0
        then
          vim.health.warn(
            "`opencode` "
              .. display
              .. " is older than the minimum supported version `"
              .. MINIMUM_OPENCODE
              .. "`: may cause compatibility issues.",
            { "Update `opencode`." }
          )
        end
      end
    end
  else
    vim.health.error("`opencode` executable not found in `$PATH`.", {
      "Install `opencode` and ensure it's in your `$PATH`.",
    })
  end

  if vim.fn.executable("curl") == 1 then
    vim.health.ok("`curl` available.")
  else
    vim.health.error("`curl` executable not found in `$PATH`.", {
      "Install `curl` and ensure it's in your `$PATH`.",
    })
  end

  vim.health.start("opencode.nvim [editor]")

  local editor_status = require("opencode.editor").status()
  if editor_status.running then
    local clients = editor_status.clients or 0
    vim.health.ok(
      "Editor WebSocket server listening at `ws://127.0.0.1:"
        .. tostring(editor_status.port)
        .. "` with "
        .. tostring(clients)
        .. " TUI client"
        .. (clients == 1 and "" or "s")
        .. " connected."
    )
    if editor_status.lock_path then
      vim.health.info("IDE lock file: `" .. editor_status.lock_path .. "`.")
    else
      vim.health.error("IDE lock file is missing; OpenCode cannot discover this editor.", {
        "Check `:messages` for lock file errors.",
      })
    end
    if clients == 0 then
      vim.health.info("No TUI client connected yet; OpenCode checks the IDE lock file about every 10 seconds.")
    end
  elseif editor_status.listening then
    vim.health.info("Editor WebSocket server is starting.")
  elseif not editor_status.attempted then
    vim.health.info("Editor WebSocket server has not started yet.")
  elseif editor_status.error then
    vim.health.error("Editor WebSocket server failed to start: " .. editor_status.error, {
      "Resolve the startup error and restart Neovim.",
    })
  else
    vim.health.warn("Editor WebSocket server is not running.", { "Check `:messages` for startup errors." })
  end

  if editor_status.port_source and editor_status.port_source ~= "random" then
    vim.health.info("Editor port source: `" .. editor_status.port_source .. "`.")
  end
  local editor_env = {}
  if vim.env.CLAUDE_CODE_SSE_PORT and vim.env.CLAUDE_CODE_SSE_PORT ~= "" then
    table.insert(editor_env, "CLAUDE_CODE_SSE_PORT=" .. vim.env.CLAUDE_CODE_SSE_PORT)
  end
  if vim.env.OPENCODE_EDITOR_SSE_PORT and vim.env.OPENCODE_EDITOR_SSE_PORT ~= "" then
    table.insert(editor_env, "OPENCODE_EDITOR_SSE_PORT=" .. vim.env.OPENCODE_EDITOR_SSE_PORT)
  end
  if #editor_env > 0 then
    vim.health.info("Editor port environment: `" .. table.concat(editor_env, "`, `") .. "`.")
  end

  vim.health.start("opencode.nvim [server]")

  local scan = require("opencode.server.discovery").scan()
  if #scan.registrations > 0 then
    for _, registration in ipairs(scan.registrations) do
      local version = type(registration.version) == "string" and (" (v" .. registration.version .. ")") or ""
      local pid = type(registration.pid) == "number" and (" pid " .. tostring(registration.pid)) or ""
      vim.health.info(
        "OpenCode background service"
          .. version
          .. " registered at `"
          .. registration.url
          .. "` (`"
          .. registration.name
          .. "`"
          .. pid
          .. ")."
      )
      if process_alive(registration.pid) == false then
        vim.health.warn(
          "OpenCode service registration `"
            .. registration.name
            .. "` points to dead pid "
            .. tostring(registration.pid)
            .. ".",
          { "Run `opencode` to refresh the service registration, or remove the stale file." }
        )
      end
    end
  else
    vim.health.info(
      "No OpenCode background service registered in `" .. scan.state_dir .. "`. Run `opencode` to start it."
    )
  end
  for _, invalid in ipairs(scan.invalid or {}) do
    vim.health.warn(
      "Ignored invalid OpenCode service registration `" .. invalid.path .. "`: " .. invalid.reason .. ".",
      { "Fix or remove the registration file, then restart OpenCode." }
    )
  end

  local connection = require("opencode.server.connection").info()
  if connection.connected then
    vim.health.ok("Connected to OpenCode SSE at `" .. tostring(connection.server_url) .. "`.")
  elseif connection.active then
    if connection.retry_pending then
      vim.health.info(
        "OpenCode SSE disconnected; retry "
          .. tostring(connection.retry_attempts)
          .. "/"
          .. tostring(connection.retry_max)
          .. " pending (every "
          .. tostring(connection.retry_interval)
          .. "ms)."
          .. connection_error_suffix(connection)
      )
    elseif connection.attempting then
      vim.health.info("Connecting to OpenCode SSE...")
    elseif connection.retry_exhausted then
      vim.health.warn(
        "OpenCode SSE disconnected; retries exhausted after "
          .. tostring(connection.retry_max)
          .. " attempts."
          .. connection_error_suffix(connection),
        { "Reconnect the TUI or resume Neovim to retry." }
      )
    else
      vim.health.info("OpenCode SSE disconnected." .. connection_error_suffix(connection))
    end
  elseif not editor_status.running and not editor_status.listening then
    vim.health.info("No active OpenCode SSE connection; the editor WebSocket server is not running.")
  elseif (editor_status.clients or 0) > 0 then
    vim.health.info("No active OpenCode SSE connection; a TUI client is connected but has not initialized.")
  else
    vim.health.info("No active OpenCode SSE connection; waiting for a TUI to connect to the editor WebSocket server.")
  end
end

return M
