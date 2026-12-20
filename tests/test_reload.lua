local MiniTest = require("mini.test")
local eq = MiniTest.expect.equality

local root = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h")
local child = MiniTest.new_child_neovim()

local T = MiniTest.new_set({
  hooks = {
    pre_case = function()
      child.restart({ "--noplugin", "-u", "scripts/minimal_init.lua" })
    end,
    post_once = child.stop,
  },
})

local function load_plugin()
  child.lua(
    [=[
    local root = ...
    _G.reload_commands = {}
    local original_cmd = vim.cmd
    vim.cmd = function(arg)
      table.insert(_G.reload_commands, type(arg) == "table" and table.concat(arg, " ") or arg)
      return original_cmd(arg)
    end
    dofile(root .. "/plugin/reload.lua")
  ]=],
    { root }
  )
end

local function fire(kind)
  return child.lua_get(
    [=[(function(kind)
    vim.api.nvim_exec_autocmds("User", {
      pattern = "OpencodeEvent:" .. kind,
      data = { event = { id = "1", type = kind, data = {} } },
    })
    return #_G.reload_commands
  end)(...)]=],
    { kind }
  )
end

local function settle()
  child.lua("vim.wait(100, function() return false end, 10, false)")
end

T["reload runs checktime asynchronously for file edited and filesystem changed events"] = function()
  load_plugin()
  eq(fire("file.edited"), 0, { fail_reason = "checktime must be scheduled" })
  local ok = vim.wait(1000, function()
    return #child.lua_get("_G.reload_commands") == 1
  end, 10, false)
  assert(ok, "checktime did not run for file.edited")
  fire("filesystem.changed")
  ok = vim.wait(1000, function()
    return #child.lua_get("_G.reload_commands") == 2
  end, 10, false)
  assert(ok, "checktime did not run for filesystem.changed")
  eq(child.lua_get("_G.reload_commands"), { "checktime", "checktime" })
end

T["reload ignores unrelated events"] = function()
  load_plugin()
  fire("session.execution.succeeded")
  fire("session.status")
  settle()
  eq(child.lua_get("_G.reload_commands"), {})
end

T["reload does not run checktime when disabled"] = function()
  load_plugin()
  child.lua('require("opencode.config").opts.reload.enabled = false')
  fire("file.edited")
  fire("filesystem.changed")
  settle()
  eq(child.lua_get("_G.reload_commands"), {})
end

T["reload warns once when autoread is off"] = function()
  load_plugin()
  local notes = child.lua_get([=[(function()
    vim.o.autoread = false
    local notes = {}
    vim.notify = function(msg, level)
      table.insert(notes, { msg = msg, level = level })
    end
    vim.api.nvim_exec_autocmds("User", {
      pattern = "OpencodeEvent:file.edited",
      data = { event = { id = "1", type = "file.edited", data = {} } },
    })
    vim.api.nvim_exec_autocmds("User", {
      pattern = "OpencodeEvent:filesystem.changed",
      data = { event = { id = "2", type = "filesystem.changed", data = {} } },
    })
    return notes
  end)()]=])
  eq(#notes, 1)
  eq(notes[1].level, vim.log.levels.WARN)
  assert(notes[1].msg:find("autoread", 1, true))
end

return T
