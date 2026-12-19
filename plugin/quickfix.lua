vim.api.nvim_create_autocmd("User", {
  group = vim.api.nvim_create_augroup("OpencodeQuickfix", { clear = true }),
  pattern = {
    "OpencodeEvent:session.execution.succeeded",
    "OpencodeEvent:session.execution.failed",
    "OpencodeEvent:session.execution.interrupted",
  },
  callback = function(args)
    if not require("opencode.config").opts.quickfix.enabled then
      return
    end
    ---@type opencode.server.Event
    local event = args.data.event
    require("opencode.quickfix").on_event(event)
  end,
  desc = "Populate the OpenCode turn quickfix list",
})
