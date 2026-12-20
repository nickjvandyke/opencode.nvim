vim.api.nvim_create_autocmd("User", {
  group = vim.api.nvim_create_augroup("OpencodeStatus", { clear = true }),
  pattern = {
    "OpencodeEvent:server.connected",
    "OpencodeEvent:session.execution.started",
    "OpencodeEvent:session.execution.succeeded",
    "OpencodeEvent:session.execution.interrupted",
    "OpencodeEvent:session.execution.failed",
    "OpencodeEvent:session.retry.scheduled",
    "OpencodeEvent:session.deleted",
    "OpencodeEvent:session.archived",
    "OpencodeEvent:global.disposed",
    "OpencodeEvent:server.instance.disposed",
  },
  callback = function(args)
    ---@type opencode.server.Event
    local event = args.data.event
    require("opencode.status").update(event)
  end,
  desc = "Update OpenCode status",
})
