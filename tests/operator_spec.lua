local function abs(path)
  return vim.fn.fnamemodify(path, ":p")
end

local function clear(list)
  for i = #list, 1, -1 do
    list[i] = nil
  end
end

local function with_operator(lines, fn)
  local path = vim.fn.tempname()
  vim.fn.writefile(lines, path)
  vim.cmd("edit " .. vim.fn.fnameescape(path))
  local buffer_path = abs(vim.api.nvim_buf_get_name(0))

  local calls = {}
  local notes = {}
  local mention = require("opencode.mention")
  local original_mention = mention.mention
  local original_notify = vim.notify
  local original_operatorfunc = vim.o.operatorfunc
  local original_global = _G.opencode_mention_operator

  mention.mention = function(file_path, from, to)
    table.insert(calls, { path = file_path, from = from, to = to })
  end
  vim.notify = function(msg, level)
    table.insert(notes, { msg = msg, level = level })
  end

  vim.keymap.set({ "n", "x" }, "go", function()
    return require("opencode").operator()
  end, { expr = true })
  vim.keymap.set("n", "goo", function()
    return require("opencode").operator() .. "_"
  end, { expr = true })

  local ok, err = xpcall(function()
    fn({
      path = buffer_path,
      calls = calls,
      notes = notes,
      clear = function()
        clear(calls)
      end,
      feed = function(keys)
        vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes(keys, true, false, true), "x", false)
      end,
    })
  end, debug.traceback)

  vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes("<esc>", true, false, true), "nx", false)
  pcall(vim.keymap.del, { "n", "x" }, "go")
  pcall(vim.keymap.del, "n", "goo")
  mention.mention = original_mention
  vim.notify = original_notify
  vim.o.operatorfunc = original_operatorfunc
  _G.opencode_mention_operator = original_global
  vim.cmd("silent! %bwipeout!")

  if not ok then
    error(err, 0)
  end
end

return {
  {
    "operator mentions line under cursor",
    function()
      with_operator({ "one", "two", "three", "four", "five" }, function(ctx)
        vim.api.nvim_win_set_cursor(0, { 2, 0 })
        ctx.feed("goo")
        assert(#ctx.calls == 1, vim.inspect(ctx.calls))
        local call = ctx.calls[1]
        assert(call.path == ctx.path)
        assert(call.from == 2 and call.to == 2)
      end)
    end,
  },
  {
    "operator mentions motion range",
    function()
      with_operator({ "one", "two", "three", "four", "five" }, function(ctx)
        vim.api.nvim_win_set_cursor(0, { 1, 0 })
        ctx.feed("goj")
        assert(#ctx.calls == 1, vim.inspect(ctx.calls))
        local call = ctx.calls[1]
        assert(call.path == ctx.path)
        assert(call.from == 1 and call.to == 2)
      end)
    end,
  },
  {
    "operator mentions characterwise visual selection as whole lines",
    function()
      with_operator({ "one", "two", "three", "four", "five" }, function(ctx)
        vim.api.nvim_win_set_cursor(0, { 2, 0 })
        ctx.feed("vjgo")
        assert(#ctx.calls == 1, vim.inspect(ctx.calls))
        assert(ctx.calls[1].from == 2 and ctx.calls[1].to == 3)
      end)
    end,
  },
  {
    "operator mentions linewise visual selection as whole lines",
    function()
      with_operator({ "one", "two", "three", "four", "five" }, function(ctx)
        vim.api.nvim_win_set_cursor(0, { 2, 0 })
        ctx.feed("Vjgo")
        assert(#ctx.calls == 1, vim.inspect(ctx.calls))
        assert(ctx.calls[1].from == 2 and ctx.calls[1].to == 3)
      end)
    end,
  },
  {
    "operator mentions blockwise visual selection as whole lines",
    function()
      with_operator({ "one", "two", "three", "four", "five" }, function(ctx)
        vim.api.nvim_win_set_cursor(0, { 2, 0 })
        ctx.feed("<C-v>jgo")
        assert(#ctx.calls == 1, vim.inspect(ctx.calls))
        assert(ctx.calls[1].from == 2 and ctx.calls[1].to == 3)
      end)
    end,
  },
  {
    "operator supports dot-repeat",
    function()
      with_operator({ "one", "two", "three", "four", "five" }, function(ctx)
        vim.api.nvim_win_set_cursor(0, { 1, 0 })
        ctx.feed("goj")
        assert(#ctx.calls == 1, vim.inspect(ctx.calls))
        assert(ctx.calls[1].from == 1 and ctx.calls[1].to == 2)

        ctx.clear()
        vim.api.nvim_win_set_cursor(0, { 3, 0 })
        ctx.feed(".")
        assert(#ctx.calls == 1, vim.inspect(ctx.calls))
        assert(ctx.calls[1].from == 3 and ctx.calls[1].to == 4)
      end)
    end,
  },
  {
    "operator notifies on unnamed buffers",
    function()
      with_operator({ "one", "two", "three" }, function(ctx)
        vim.cmd("enew!")
        ctx.feed("goo")
        assert(#ctx.calls == 0, vim.inspect(ctx.calls))
        assert(#ctx.notes == 1, vim.inspect(ctx.notes))
        assert(ctx.notes[1].level == vim.log.levels.ERROR)
        assert(ctx.notes[1].msg == "Current buffer is not a file.")
      end)
    end,
  },
  {
    "operator notifies on terminal buffers",
    function()
      with_operator({ "one", "two", "three" }, function(ctx)
        vim.cmd("enew!")
        vim.fn.jobstart({ "false" }, { term = true })
        vim.wait(50)
        ctx.feed("goo")
        assert(#ctx.calls == 0, vim.inspect(ctx.calls))
        assert(#ctx.notes == 1, vim.inspect(ctx.notes))
        assert(ctx.notes[1].level == vim.log.levels.ERROR)
        assert(ctx.notes[1].msg == "Current buffer is not a file.")
      end)
    end,
  },
}
