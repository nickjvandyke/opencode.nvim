vim.api.nvim_create_autocmd({ "DirChanged" }, {
  group = vim.api.nvim_create_augroup("OpencodeEditor", { clear = true }),
  callback = function()
    require("opencode.editor").update_lock()
  end,
  desc = "Update OpenCode IDE lock workspace folders",
})

vim.api.nvim_create_autocmd("VimLeavePre", {
  group = "OpencodeEditor",
  callback = function()
    require("opencode.server.connection").disconnect()
    require("opencode.editor").stop()
  end,
  desc = "Remove OpenCode IDE lock and close editor WebSocket server",
})

vim.api.nvim_create_autocmd("VimResume", {
  group = "OpencodeEditor",
  callback = function()
    require("opencode.server.connection").retry_now()
  end,
  desc = "Retry OpenCode SSE immediately after resume",
})

vim.schedule(function()
  local editor = require("opencode.editor")
  -- Attach on the initialize request, not notifications/initialized: the TUI
  -- validates serverInfo before sending that notification, so don't depend on it.
  editor.on("initialize", function()
    require("opencode.server.connection").attach()
  end)
  editor.on("disconnect", function()
    if not editor.has_client() then
      require("opencode.server.connection").disconnect()
    end
  end)
  editor.start()
end)
