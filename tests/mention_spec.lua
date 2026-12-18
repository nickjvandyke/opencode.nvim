local Mention = require("opencode.mention")

local function temp_file(lines)
  local path = vim.fn.tempname()
  vim.fn.writefile(lines, path)
  return path
end

local function abs(path)
  return vim.fn.fnamemodify(path, ":p")
end

local function set_field(tbl, key, value)
  rawset(tbl, key, value)
end

return {
  {
    "whole file sends 1..lineCount",
    function()
      local path = temp_file({ "one", "two", "three", "four", "five" })
      local mention, err = Mention.validate(path)
      assert(mention, err)
      assert(mention.filePath == abs(path))
      assert(mention.lineStart == 1 and mention.lineEnd == 5)
    end,
  },
  {
    "single line sends N..N",
    function()
      local path = temp_file({ "one", "two", "three", "four" })
      local mention, err = Mention.validate(path, 3, 3)
      assert(mention, err)
      assert(mention.filePath == abs(path))
      assert(mention.lineStart == 3 and mention.lineEnd == 3)
    end,
  },
  {
    "range swaps reversed bounds",
    function()
      local path = temp_file({ "one", "two", "three", "four" })
      local mention, err = Mention.validate(path, 4, 2)
      assert(mention, err)
      assert(mention.lineStart == 2 and mention.lineEnd == 4)
    end,
  },
  {
    "range clamps bounds past EOF to disk line count",
    function()
      local path = temp_file({ "one", "two", "three", "four" })
      local mention, err = Mention.validate(path, 2, 999)
      assert(mention, err)
      assert(mention.lineStart == 2 and mention.lineEnd == 4)

      mention, err = Mention.validate(path, 999, 999)
      assert(mention, err)
      assert(mention.lineStart == 4 and mention.lineEnd == 4)
    end,
  },
  {
    "partial ranges fail fast",
    function()
      local path = temp_file({ "one", "two", "three" })
      local cases = {
        { 2 },
        { nil, 2 },
      }
      for _, args in ipairs(cases) do
        local mention, err = Mention.validate(path, args[1], args[2])
        assert(mention == nil and err ~= nil, vim.inspect(args))
      end
    end,
  },
  {
    "non-positive and non-integer bounds fail fast",
    function()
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
        assert(mention == nil and err ~= nil, vim.inspect(args))
      end
    end,
  },
  {
    "empty path fails fast",
    function()
      local mention, err = Mention.validate("")
      assert(mention == nil and err ~= nil)
    end,
  },
  {
    "non-string path fails fast",
    function()
      ---@diagnostic disable-next-line: param-type-mismatch
      local mention, err = Mention.validate(nil)
      assert(mention == nil and err ~= nil)

      mention, err = Mention.validate(123)
      assert(mention == nil and err ~= nil)
    end,
  },
  {
    "missing path fails fast",
    function()
      local missing = vim.fn.tempname() .. ".missing"
      local mention, err = Mention.validate(missing)
      assert(mention == nil and err ~= nil)
    end,
  },
  {
    "directory path fails fast",
    function()
      local directory = vim.fn.fnamemodify(vim.fn.tempname(), ":h")
      local mention, err = Mention.validate(directory)
      assert(mention == nil and err ~= nil)
    end,
  },
  {
    "empty file fails fast",
    function()
      local empty = vim.fn.tempname()
      local file = assert(io.open(empty, "w"))
      file:close()
      local mention, err = Mention.validate(empty)
      assert(mention == nil and err ~= nil)
    end,
  },
  {
    "line count comes from disk, not modified buffers",
    function()
      local path = temp_file({ "one", "two", "three" })
      vim.cmd("edit " .. vim.fn.fnameescape(path))
      vim.api.nvim_buf_set_lines(0, 0, -1, false, { "a", "b", "c", "d", "e" })
      local mention, err = Mention.validate(path)
      assert(mention, err)
      assert(mention.lineStart == 1 and mention.lineEnd == 3)

      mention, err = Mention.validate(path, 4, 4)
      assert(mention, err)
      assert(mention.lineStart == 3 and mention.lineEnd == 3)
      vim.cmd("silent! %bwipeout!")
    end,
  },
  {
    "errors immediately when no TUI is connected",
    function()
      local path = temp_file({ "one", "two", "three" })
      local editor = require("opencode.editor")
      local original_notify = vim.notify
      local original_has_client = editor.has_client
      local notes = {}
      set_field(vim, "notify", function(msg, level)
        table.insert(notes, { msg = msg, level = level })
      end)
      set_field(editor, "has_client", function()
        return false
      end)
      local ok, err = pcall(function()
        local result = require("opencode").mention(path, 2, 2)
        assert(result == nil)
      end)
      set_field(vim, "notify", original_notify)
      set_field(editor, "has_client", original_has_client)
      assert(ok, err)
      assert(#notes == 1)
      assert(notes[1].level == vim.log.levels.ERROR)
      assert(type(notes[1].msg) == "string" and notes[1].msg ~= "")
    end,
  },
  {
    "sends mentions immediately when a TUI is connected",
    function()
      local path = temp_file({ "one", "two", "three", "four" })
      local editor = require("opencode.editor")
      local original_notify = vim.notify
      local original_has_client = editor.has_client
      local original_send_mention = editor.send_mention
      local notes = {}
      local sent = {}
      set_field(vim, "notify", function(msg, level)
        table.insert(notes, { msg = msg, level = level })
      end)
      set_field(editor, "has_client", function()
        return true
      end)
      set_field(editor, "send_mention", function(mention)
        table.insert(sent, mention)
        return 1
      end)
      local ok, err = pcall(function()
        local whole = require("opencode").mention(path)
        local range = require("opencode").mention(path, 3, 4)
        assert(whole and range)
        assert(#sent == 2)
        assert(sent[1].lineStart == 1 and sent[1].lineEnd == 4)
        assert(sent[2].lineStart == 3 and sent[2].lineEnd == 4)
      end)
      set_field(vim, "notify", original_notify)
      set_field(editor, "has_client", original_has_client)
      set_field(editor, "send_mention", original_send_mention)
      assert(ok, err)
      assert(#notes == 0)
    end,
  },
}
