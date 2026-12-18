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
    require("opencode.editor").stop()
  end,
  desc = "Remove OpenCode IDE lock and close editor WebSocket server",
})

vim.schedule(function()
  require("opencode.editor").start()
end)
