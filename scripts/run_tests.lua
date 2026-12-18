local ok, err = xpcall(MiniTest.run, debug.traceback)
if ok then
  return
end
io.stderr:write("Test run failed:\n" .. tostring(err) .. "\n")
vim.cmd("cquit 1")
