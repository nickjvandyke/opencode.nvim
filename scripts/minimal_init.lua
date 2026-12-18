local root = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h")
local dep = root .. "/deps/mini.test"

if vim.fn.isdirectory(dep) == 0 then
  vim.fn.mkdir(root .. "/deps", "p")
  local result = vim.fn.system({
    "git",
    "clone",
    "--depth",
    "1",
    "https://github.com/nvim-mini/mini.test",
    dep,
  })
  if vim.v.shell_error ~= 0 then
    error("failed to install deps/mini.test:\n" .. result)
  end
end

vim.opt.runtimepath:prepend(root)
vim.opt.runtimepath:append(dep)

if #vim.api.nvim_list_uis() == 0 then
  require("mini.test").setup()
end
