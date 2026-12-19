local script = debug.getinfo(1, "S").source:sub(2)
local root = vim.fn.fnamemodify(script, ":p:h:h")
vim.opt.runtimepath:prepend(root)
package.path = root .. "/lua/?.lua;" .. root .. "/lua/?/init.lua;" .. root .. "/?.lua;" .. package.path

local specs = {
  "tests.mention_spec",
  "tests.operator_spec",
  "tests.websocket_spec",
  "tests.retry_spec",
  "tests.connection_spec",
  "tests.editor_plugin_spec",
  "tests.status_spec",
  "tests.quickfix_spec",
  "tests.server_spec",
}

local passed, failed = 0, 0
for _, name in ipairs(specs) do
  local ok, spec = pcall(require, name)
  if not ok then
    failed = failed + 1
    print("not ok - load " .. name .. "\n" .. tostring(spec))
  else
    for _, case in ipairs(spec) do
      local case_ok, err = xpcall(case[2], debug.traceback)
      if case_ok then
        passed = passed + 1
        print("ok - " .. name .. " - " .. case[1])
      else
        failed = failed + 1
        print("not ok - " .. name .. " - " .. case[1] .. "\n" .. tostring(err))
      end
    end
  end
end

print(string.format("%d passed, %d failed", passed, failed))
if failed > 0 then
  os.exit(1)
end
