local M = {}

function M.check()
  vim.health.start("opencode.nvim")

  local uname = vim.uv.os_uname()
  vim.health.info(string.format("OS: %s %s (%s)", uname.sysname, uname.release, uname.machine))

  vim.health.info("Neovim version: `" .. tostring(vim.version()) .. "`")

  local plugin_dir = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":h")
  local git_hash =
    vim.trim(vim.fn.system("cd " .. vim.fn.shellescape(plugin_dir) .. " && git rev-parse HEAD")):gsub("\n", "\\n")
  if vim.v.shell_error == 0 then
    vim.health.info("opencode.nvim git commit: `" .. git_hash .. "`")
  else
    vim.health.warn("opencode.nvim git commit: `" .. git_hash .. "`")
  end

  vim.health.info("`vim.g.opencode_opts`: " .. vim.inspect(vim.g.opencode_opts))
  local opts = require("opencode.config").opts

  if opts.events.reload.enabled and not vim.o.autoread then
    vim.health.warn(
      "`vim.g.opencode_opts.events.reload.enabled = true` but `vim.o.autoread = false`: files edited by `opencode` can't be automatically reloaded in buffers.",
      "Set `vim.o.autoread = true`."
    )
  end

  vim.health.start("opencode.nvim [executables]")

  if vim.fn.executable("opencode") == 1 then
    local found_version = vim.trim(vim.fn.system("opencode --version"))
    vim.health.ok("`" .. found_version .. "`" .. " available.")

    local found_version_parsed = vim.version.parse(found_version)
    local minimum_version = "2.0"
    local minimum_version_parsed = vim.version.parse(minimum_version)
    if
      found_version_parsed
      and minimum_version_parsed
      and vim.version.cmp(found_version_parsed, minimum_version_parsed) < 0
    then
      vim.health.warn(
        "`opencode` version is older than the minimum supported version `"
          .. minimum_version
          .. "`: may cause compatibility issues.",
        {
          "Update `opencode`.",
        }
      )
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
    vim.health.ok(
      "Editor WebSocket server listening at `ws://127.0.0.1:"
        .. tostring(editor_status.port)
        .. "` with "
        .. tostring(editor_status.clients)
        .. " TUI client(s) connected."
    )
    if editor_status.lock_path then
      vim.health.info("IDE lock file: `" .. editor_status.lock_path .. "`.")
    end
  elseif editor_status.listening then
    vim.health.info("Editor WebSocket server is starting.")
  else
    vim.health.warn("Editor WebSocket server is not running.", { "Check `:messages` for startup errors." })
  end

  vim.health.start("opencode.nvim [server]")

  if opts and opts.server and opts.server.url ~= nil then
    vim.health.info("Configured OpenCode server URL: `" .. tostring(opts.server.url) .. "`.")
  else
    local registration = require("opencode.server.discovery").registrations()[1]
    if registration then
      vim.health.ok(
        "OpenCode background service "
          .. (registration.version and ("(v" .. registration.version .. ") ") or "")
          .. "registered at `"
          .. registration.url
          .. "`."
      )
    else
      vim.health.info(
        "No OpenCode background service registered yet. Run `opencode` to start it, or set `vim.g.opencode_opts.server.url`."
      )
    end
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
      )
    elseif connection.attempting then
      vim.health.info("Connecting to OpenCode SSE...")
    elseif connection.retry_exhausted then
      vim.health.info(
        "OpenCode SSE disconnected; retries exhausted after "
          .. tostring(connection.retry_max)
          .. " attempts. Connect a TUI or resume Neovim to retry."
      )
    else
      vim.health.info("OpenCode SSE disconnected.")
    end
  else
    vim.health.info("No active OpenCode SSE connection; waiting for a TUI to connect.")
  end
end

return M
