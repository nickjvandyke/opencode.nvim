local MiniTest = require("mini.test")
local eq = MiniTest.expect.equality
local Mention = require("opencode.mention")

local function temp_file(lines)
  local path = vim.fn.tempname()
  vim.fn.writefile(lines, path)
  return path
end

local function abs(path)
  return vim.fn.fnamemodify(path, ":p")
end

local T = MiniTest.new_set()
local child = MiniTest.new_child_neovim()

T["whole file sends 1..lineCount"] = function()
  local path = temp_file({ "one", "two", "three", "four", "five" })
  local mention, err = Mention.validate(path)
  assert(mention, err)
  eq(mention.filePath, abs(path))
  eq(mention.lineStart, 1)
  eq(mention.lineEnd, 5)
end

T["single line sends N..N"] = function()
  local path = temp_file({ "one", "two", "three", "four" })
  local mention, err = Mention.validate(path, 3, 3)
  assert(mention, err)
  eq(mention.filePath, abs(path))
  eq(mention.lineStart, 3)
  eq(mention.lineEnd, 3)
end

T["trailing slash is stripped from the path"] = function()
  local path = temp_file({ "one", "two" })
  local mention, err = Mention.validate(path .. "/")
  assert(mention, err)
  eq(mention.filePath, abs(path))
  eq(mention.lineStart, 1)
  eq(mention.lineEnd, 2)
end

T["range swaps reversed bounds"] = function()
  local path = temp_file({ "one", "two", "three", "four" })
  local mention, err = Mention.validate(path, 4, 2)
  assert(mention, err)
  eq(mention.lineStart, 2)
  eq(mention.lineEnd, 4)
end

T["range clamps bounds past EOF to disk line count"] = function()
  local path = temp_file({ "one", "two", "three", "four" })
  local mention, err = Mention.validate(path, 2, 999)
  assert(mention, err)
  eq(mention.lineStart, 2)
  eq(mention.lineEnd, 4)

  mention, err = Mention.validate(path, 999, 999)
  assert(mention, err)
  eq(mention.lineStart, 4)
  eq(mention.lineEnd, 4)
end

T["partial ranges fail fast"] = function()
  local path = temp_file({ "one", "two", "three" })
  local cases = {
    { 2 },
    { nil, 2 },
  }
  for _, args in ipairs(cases) do
    local mention, err = Mention.validate(path, args[1], args[2])
    eq(mention, nil, { fail_reason = vim.inspect(args) })
    assert(err ~= nil, vim.inspect(args))
  end
end

T["non-positive and non-integer bounds fail fast"] = function()
  local path = temp_file({ "one", "two", "three" })
  local cases = {
    { 0, 2 },
    { -1, 2 },
    { 1, 0 },
    { 1.5, 2 },
    { 1, 2.5 },
    { "1", 2 },
    { math.huge, 2 },
  }
  for _, args in ipairs(cases) do
    local mention, err = Mention.validate(path, args[1], args[2])
    eq(mention, nil, { fail_reason = vim.inspect(args) })
    assert(err ~= nil, vim.inspect(args))
  end
end

T["empty path fails fast"] = function()
  local mention, err = Mention.validate("")
  eq(mention, nil)
  assert(err ~= nil)
end

T["non-string path fails fast"] = function()
  ---@diagnostic disable-next-line: param-type-mismatch
  local mention, err = Mention.validate(nil)
  eq(mention, nil)
  assert(err ~= nil)

  ---@diagnostic disable-next-line: param-type-mismatch
  mention, err = Mention.validate(123)
  eq(mention, nil)
  assert(err ~= nil)
end

T["missing path fails fast"] = function()
  local missing = vim.fn.tempname() .. ".missing"
  local mention, err = Mention.validate(missing)
  eq(mention, nil)
  assert(err ~= nil)
end

T["directory path fails fast"] = function()
  local directory = vim.fn.fnamemodify(vim.fn.tempname(), ":h")
  local mention, err = Mention.validate(directory)
  eq(mention, nil)
  assert(err ~= nil)
end

T["empty file fails fast"] = function()
  local empty = vim.fn.tempname()
  local file = assert(io.open(empty, "w"))
  file:close()
  local mention, err = Mention.validate(empty)
  eq(mention, nil)
  assert(err ~= nil)
end

T["editor state"] = MiniTest.new_set({
  hooks = {
    pre_case = function()
      child.restart({ "--noplugin", "-u", "scripts/minimal_init.lua" })
    end,
    post_once = child.stop,
  },
})

T["editor state"]["line count comes from disk, not modified buffers"] = function()
  local path = temp_file({ "one", "two", "three" })
  local result = child.lua_get(
    [=[(function(path)
    vim.cmd("edit " .. vim.fn.fnameescape(path))
    vim.api.nvim_buf_set_lines(0, 0, -1, false, { "a", "b", "c", "d", "e" })
    local mention = require("opencode.mention").validate(path)
    local range = require("opencode.mention").validate(path, 4, 4)
    return { mention = mention, range = range }
  end)(...)]=],
    { path }
  )
  assert(result.mention, "expected whole-file mention")
  eq(result.mention.lineStart, 1)
  eq(result.mention.lineEnd, 3)

  assert(result.range, "expected range mention")
  eq(result.range.lineStart, 3)
  eq(result.range.lineEnd, 3)
end

T["editor state"]["relative path resolves against cwd"] = function()
  local path = temp_file({ "one", "two", "three" })
  local dir = vim.fn.fnamemodify(path, ":h")
  local name = vim.fn.fnamemodify(path, ":t")
  local result = child.lua_get(
    [=[(function(dir, name)
    vim.cmd("cd " .. vim.fn.fnameescape(dir))
    local mention, err = require("opencode.mention").validate(name)
    return { filePath = mention and mention.filePath, error = err }
  end)(...)]=],
    { dir, name }
  )
  eq(result.error, nil)
  eq(vim.uv.fs_realpath(result.filePath), vim.uv.fs_realpath(path))
end

T["editor state"]["mention reports validation errors through notify"] = function()
  local result = child.lua_get([=[(function()
    local notes = {}
    vim.notify = function(msg, level)
      table.insert(notes, { msg = msg, level = level })
    end
    local value = require("opencode").mention("")
    return { result_is_nil = value == nil, notes = notes }
  end)()]=])
  eq(result.result_is_nil, true)
  eq(#result.notes, 1)
  eq(result.notes[1].level, vim.log.levels.ERROR)
  eq(result.notes[1].msg, "Mention path is empty.")
end

T["editor state"]["mention reports an error when send_mention delivers to zero clients"] = function()
  local path = temp_file({ "one", "two", "three" })
  local result = child.lua_get(
    [=[(function(path)
    local notes = {}
    vim.notify = function(msg, level)
      table.insert(notes, { msg = msg, level = level })
    end
    local editor = require("opencode.editor")
    editor.has_client = function()
      return true
    end
    local sent = 0
    editor.send_mention = function()
      sent = sent + 1
      return 0
    end
    package.loaded["opencode.server"] = { connected = false }
    package.loaded["opencode.server.discovery"] = {
      registrations = function()
        return {}
      end,
    }
    local value = require("opencode").mention(path)
    return { result_is_nil = value == nil, notes = notes, sent = sent }
  end)(...)]=],
    { path }
  )
  eq(result.result_is_nil, true)
  eq(result.sent, 1)
  eq(#result.notes, 1)
  eq(result.notes[1].level, vim.log.levels.ERROR)
  eq(result.notes[1].msg, "OpenCode is not running. Start `opencode` in this directory.")
end

T["editor state"]["errors immediately when no TUI is connected"] = function()
  local path = temp_file({ "one", "two", "three" })
  local result = child.lua_get(
    [=[(function(path)
    local notes = {}
    vim.notify = function(msg, level)
      table.insert(notes, { msg = msg, level = level })
    end
    local editor = require("opencode.editor")
    editor.has_client = function()
      return false
    end
    local value = require("opencode").mention(path, 2, 2)
    return { result_is_nil = value == nil, notes = notes }
  end)(...)]=],
    { path }
  )
  eq(result.result_is_nil, true)
  eq(#result.notes, 1)
  eq(result.notes[1].level, vim.log.levels.ERROR)
  eq(type(result.notes[1].msg), "string")
  assert(result.notes[1].msg ~= "")
end

T["editor state"]["mention instructs to attach a TUI when a server url is configured"] = function()
  local path = temp_file({ "one", "two", "three" })
  local result = child.lua_get(
    [=[(function(path)
    local notes = {}
    vim.notify = function(msg, level)
      table.insert(notes, { msg = msg, level = level })
    end
    require("opencode.config").opts.server.url = "http://127.0.0.1:4096"
    local editor = require("opencode.editor")
    editor.has_client = function()
      return false
    end
    local value = require("opencode").mention(path)
    return { result_is_nil = value == nil, notes = notes }
  end)(...)]=],
    { path }
  )
  eq(result.result_is_nil, true)
  eq(#result.notes, 1)
  eq(result.notes[1].level, vim.log.levels.ERROR)
  eq(result.notes[1].msg, "Attach a TUI with `opencode --server http://127.0.0.1:4096`.")
end

T["editor state"]["mention reports when a registration exists but no TUI is connected yet"] = function()
  local path = temp_file({ "one", "two", "three" })
  local result = child.lua_get(
    [=[(function(path)
    local notes = {}
    vim.notify = function(msg, level)
      table.insert(notes, { msg = msg, level = level })
    end
    require("opencode.config").opts.server.url = nil
    package.loaded["opencode.server.discovery"] = {
      registrations = function()
        return { { url = "http://127.0.0.1:4096" } }
      end,
    }
    local editor = require("opencode.editor")
    editor.has_client = function()
      return false
    end
    local value = require("opencode").mention(path)
    return { result_is_nil = value == nil, notes = notes }
  end)(...)]=],
    { path }
  )
  eq(result.result_is_nil, true)
  eq(#result.notes, 1)
  eq(result.notes[1].level, vim.log.levels.ERROR)
  eq(result.notes[1].msg, "OpenCode is not connected to this editor yet. Wait up to 10 seconds and try again.")
end

T["editor state"]["sends mentions immediately when a TUI is connected"] = function()
  local path = temp_file({ "one", "two", "three", "four" })
  local result = child.lua_get(
    [=[(function(path)
    local notes, sent = {}, {}
    vim.notify = function(msg, level)
      table.insert(notes, { msg = msg, level = level })
    end
    local editor = require("opencode.editor")
    editor.has_client = function()
      return true
    end
    editor.send_mention = function(mention)
      table.insert(sent, mention)
      return 1
    end
    local whole = require("opencode").mention(path)
    local range = require("opencode").mention(path, 3, 4)
    return { both_returned = not not (whole and range), sent = sent, notes = notes }
  end)(...)]=],
    { path }
  )
  eq(result.both_returned, true)
  eq(#result.sent, 2)
  eq(result.sent[1].lineStart, 1)
  eq(result.sent[1].lineEnd, 4)
  eq(result.sent[2].lineStart, 3)
  eq(result.sent[2].lineEnd, 4)
  eq(#result.notes, 0)
end

return T
