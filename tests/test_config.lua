local MiniTest = require("mini.test")
local eq = MiniTest.expect.equality

local child = MiniTest.new_child_neovim()

local T = MiniTest.new_set({
  hooks = {
    pre_case = function()
      child.restart({ "--noplugin", "-u", "scripts/minimal_init.lua" })
    end,
    post_once = child.stop,
  },
})

T["defaults apply when vim.g.opencode_opts is unset"] = function()
  local result = child.lua_get([=[(function()
    vim.g.opencode_opts = nil
    package.loaded["opencode.config"] = nil
    local config = require("opencode.config")
    return {
      reload = config.opts.reload.enabled,
      quickfix_enabled = config.opts.quickfix.enabled,
      quickfix_open = config.opts.quickfix.open,
      quickfix_highlight = config.opts.quickfix.highlight,
      quickfix_height = config.opts.quickfix.height,
      quickfix_border = config.opts.quickfix.border,
      quickfix_close_entry = config.opts.quickfix.close_entry,
      quickfix_keymap_hint = config.opts.quickfix.keymap_hint,
    }
  end)()]=])
  eq(result.reload, true)
  eq(result.quickfix_enabled, true)
  eq(result.quickfix_open, "first")
  eq(result.quickfix_highlight, true)
  eq(result.quickfix_height, false)
  eq(result.quickfix_border, false)
  eq(result.quickfix_close_entry, false)
  eq(result.quickfix_keymap_hint, false)
end

T["deep-merges user options over defaults"] = function()
  local result = child.lua_get([=[(function()
    vim.g.opencode_opts = {
      reload = { enabled = false },
      quickfix = { open = "never" },
    }
    package.loaded["opencode.config"] = nil
    local config = require("opencode.config")
    return {
      reload = config.opts.reload.enabled,
      quickfix_enabled = config.opts.quickfix.enabled,
      quickfix_open = config.opts.quickfix.open,
      quickfix_border = config.opts.quickfix.border,
    }
  end)()]=])
  eq(result.reload, false)
  eq(result.quickfix_enabled, true)
  eq(result.quickfix_open, "never")
  eq(result.quickfix_border, false)
end

return T
