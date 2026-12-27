local warned_autoread = false

vim.api.nvim_create_autocmd("User", {
  group = vim.api.nvim_create_augroup("OpencodeReload", { clear = true }),
  pattern = { "OpencodeEvent:file.edited", "OpencodeEvent:filesystem.changed" },
  callback = function()
    if not require("opencode.config").opts.reload.enabled then
      return
    end

    if not vim.o.autoread and not warned_autoread then
      warned_autoread = true
      vim.notify(
        "`opencode.nvim` reload is enabled but `autoread` is off; edited buffers will not reload. Set `vim.o.autoread = true` or `vim.g.opencode_opts.reload.enabled = false`.",
        vim.log.levels.WARN,
        { title = "opencode" }
      )
    end

    -- `schedule` because blocking the event loop during rapid SSE influx can drop events
    vim.schedule(function()
      vim.cmd("checktime")
    end)
  end,
  desc = "Reload unmodified buffers edited by OpenCode",
})
