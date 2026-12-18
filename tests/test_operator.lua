local MiniTest = require("mini.test")
local eq = MiniTest.expect.equality

local child = MiniTest.new_child_neovim()

local T = MiniTest.new_set({
  hooks = {
    pre_case = function()
      child.restart({ "--noplugin", "-u", "scripts/minimal_init.lua" })
      child.lua([[
        _G.operator_calls = {}
        _G.operator_notes = {}
        local mention = require("opencode.mention")
        mention.mention = function(file_path, from, to)
          table.insert(_G.operator_calls, { path = file_path, from = from, to = to })
        end
        vim.notify = function(msg, level)
          table.insert(_G.operator_notes, { msg = msg, level = level })
        end
        vim.keymap.set({ "n", "x" }, "go", function()
          return require("opencode").operator()
        end, { expr = true })
        vim.keymap.set("n", "goo", function()
          return require("opencode").operator() .. "_"
        end, { expr = true })
      ]])
    end,
    post_once = child.stop,
  },
})

local function open_lines(lines)
  local path = vim.fn.tempname()
  vim.fn.writefile(lines, path)
  child.lua('vim.cmd("edit " .. vim.fn.fnameescape(...))', { path })
  return child.lua_get("vim.fn.fnamemodify(vim.api.nvim_buf_get_name(0), ':p')")
end

local function calls()
  return child.lua_get("_G.operator_calls")
end

local function notes()
  return child.lua_get("_G.operator_notes")
end

T["operator mentions line under cursor"] = function()
  local path = open_lines({ "one", "two", "three", "four", "five" })
  child.api.nvim_win_set_cursor(0, { 2, 0 })
  child.type_keys("goo")
  eq(calls(), { { path = path, from = 2, to = 2 } })
end

T["operator mentions motion range"] = function()
  local path = open_lines({ "one", "two", "three", "four", "five" })
  child.api.nvim_win_set_cursor(0, { 1, 0 })
  child.type_keys("goj")
  eq(calls(), { { path = path, from = 1, to = 2 } })
end

T["operator mentions characterwise visual selection as whole lines"] = function()
  open_lines({ "one", "two", "three", "four", "five" })
  child.api.nvim_win_set_cursor(0, { 2, 0 })
  child.type_keys("vjgo")
  local recorded = calls()
  eq(#recorded, 1, { fail_reason = vim.inspect(recorded) })
  eq(recorded[1].from, 2)
  eq(recorded[1].to, 3)
end

T["operator mentions linewise visual selection as whole lines"] = function()
  open_lines({ "one", "two", "three", "four", "five" })
  child.api.nvim_win_set_cursor(0, { 2, 0 })
  child.type_keys("Vjgo")
  local recorded = calls()
  eq(#recorded, 1, { fail_reason = vim.inspect(recorded) })
  eq(recorded[1].from, 2)
  eq(recorded[1].to, 3)
end

T["operator mentions blockwise visual selection as whole lines"] = function()
  open_lines({ "one", "two", "three", "four", "five" })
  child.api.nvim_win_set_cursor(0, { 2, 0 })
  child.type_keys("<C-v>jgo")
  local recorded = calls()
  eq(#recorded, 1, { fail_reason = vim.inspect(recorded) })
  eq(recorded[1].from, 2)
  eq(recorded[1].to, 3)
end

T["operator mentions upward visual selection as whole lines"] = function()
  open_lines({ "one", "two", "three", "four", "five" })
  child.api.nvim_win_set_cursor(0, { 3, 0 })
  child.type_keys("vkgo")
  local recorded = calls()
  eq(#recorded, 1, { fail_reason = vim.inspect(recorded) })
  eq(recorded[1].from, 2)
  eq(recorded[1].to, 3)
end

T["operator mentions a text object range"] = function()
  local path = open_lines({ "alpha", "beta", "gamma", "", "delta" })
  child.api.nvim_win_set_cursor(0, { 2, 0 })
  child.type_keys("goip")
  eq(calls(), { { path = path, from = 1, to = 3 } })
end

T["operator applies a count to the motion"] = function()
  local path = open_lines({ "one", "two", "three", "four", "five" })
  child.api.nvim_win_set_cursor(0, { 1, 0 })
  child.type_keys("3goo")
  eq(calls(), { { path = path, from = 1, to = 3 } })
end

T["operator supports dot-repeat"] = function()
  open_lines({ "one", "two", "three", "four", "five" })
  child.api.nvim_win_set_cursor(0, { 1, 0 })
  child.type_keys("goj")
  local first = calls()
  eq(#first, 1, { fail_reason = vim.inspect(first) })
  eq(first[1].from, 1)
  eq(first[1].to, 2)

  child.lua("_G.operator_calls = {}")
  child.api.nvim_win_set_cursor(0, { 3, 0 })
  child.type_keys(".")
  local repeated = calls()
  eq(#repeated, 1, { fail_reason = vim.inspect(repeated) })
  eq(repeated[1].from, 3)
  eq(repeated[1].to, 4)
end

T["operator notifies on unnamed buffers"] = function()
  open_lines({ "one", "two", "three" })
  child.cmd("enew!")
  child.type_keys("goo")
  eq(calls(), {})
  local recorded = notes()
  eq(#recorded, 1, { fail_reason = vim.inspect(recorded) })
  eq(recorded[1].level, child.lua_get("vim.log.levels.ERROR"))
  eq(recorded[1].msg, "Current buffer is not a file.")
end

T["operator notifies on named non-file buffers"] = function()
  open_lines({ "one", "two", "three" })
  child.cmd("enew!")
  child.lua("vim.api.nvim_buf_set_name(0, vim.fn.tempname())")
  child.lua('vim.bo.buftype = "nofile"')
  child.type_keys("goo")
  eq(calls(), {})
  local recorded = notes()
  eq(#recorded, 1, { fail_reason = vim.inspect(recorded) })
  eq(recorded[1].level, child.lua_get("vim.log.levels.ERROR"))
  eq(recorded[1].msg, "Current buffer is not a file.")
end

T["operator notifies on terminal buffers"] = function()
  open_lines({ "one", "two", "three" })
  child.cmd("enew!")
  local job = child.lua_get('vim.fn.jobstart({ "false" }, { term = true })')
  assert(
    vim.wait(1000, function()
      return child.lua_get("vim.bo.buftype") == "terminal"
    end, 10, false),
    "expected terminal buffer"
  )
  child.lua("vim.fn.jobwait({ ... }, 1000)", { job })
  child.type_keys("goo")
  eq(calls(), {})
  local recorded = notes()
  eq(#recorded, 1, { fail_reason = vim.inspect(recorded) })
  eq(recorded[1].level, child.lua_get("vim.log.levels.ERROR"))
  eq(recorded[1].msg, "Current buffer is not a file.")
end

return T
