local MiniTest = require("mini.test")
local expect, eq = MiniTest.expect, MiniTest.expect.equality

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

local function is_turn_title(title)
  return type(title) == "string" and title:match("^OpenCode %(turn %d%d:%d%d:%d%d%)$") ~= nil
end

local function assert_turn_title(title)
  eq(type(title), "string", { fail_reason = "expected a turn title, got " .. vim.inspect(title) })
  eq(is_turn_title(title), true, { fail_reason = "unexpected title: " .. tostring(title) })
end

local function build_items(diffs, root_dir)
  return child.lua_get('require("opencode.quickfix").build_items(...)', { diffs, root_dir })
end

local function populate(diffs, root_dir)
  return child.lua_get('require("opencode.quickfix").populate(...)', { diffs, root_dir })
end

local function set_open_mode(mode)
  child.lua('require("opencode.config").opts.quickfix.open = ...', { mode })
end

local function current_id()
  return child.lua_get("vim.fn.getqflist({ id = 0 }).id")
end

local function get_list(id)
  return child.lua_get(
    [=[(function(id)
      local list = vim.fn.getqflist({ id = id, title = 1, items = 1 })
      for _, item in ipairs(list.items) do
        item.filename = vim.api.nvim_buf_get_name(item.bufnr)
      end
      return list
    end)(...)]=],
    { id }
  )
end

local function current_list()
  return get_list(current_id())
end

local function current_title()
  return child.lua_get("vim.fn.getqflist({ id = 0, title = 1 }).title")
end

local function quickfix_winid()
  return child.lua_get("vim.fn.getqflist({ winid = 1 }).winid")
end

local function quickfix_window_count()
  return child.lua_get([=[(function()
    local count = 0
    for _, win in ipairs(vim.api.nvim_list_wins()) do
      local info = vim.fn.getwininfo(win)[1]
      if info and info.quickfix == 1 then
        count = count + 1
      end
    end
    return count
  end)()]=])
end

local function event(kind, session_id)
  return { id = "1", type = kind, data = session_id and { sessionID = session_id } or {} }
end

local function install_recording_server(diffs)
  child.lua(
    [=[
    local diffs = ...
    _G.calls = {}
    _G.server = {
      get_diff = function(_, session_id, opts)
        table.insert(_G.calls, { session_id = session_id, opts = opts })
        return require("opencode.promise").resolve(diffs)
      end,
    }
  ]=],
    { diffs }
  )
end

local function fire_event(event_obj)
  child.lua(
    [=[
    local event = ...
    require("opencode.quickfix").on_event(event, _G.server)
  ]=],
    { event_obj }
  )
end

local function wait_until(condition, message, timeout)
  if not vim.wait(timeout or 1000, condition, 10, false) then
    error(message or "timed out waiting for condition", 2)
  end
end

local function wait_for_calls(count)
  wait_until(function()
    return #child.lua_get("_G.calls") >= count
  end, "timed out waiting for quickfix update")
end

local function wait_until_turn_title()
  wait_until(function()
    return is_turn_title(current_title())
  end, "timed out waiting for quickfix update")
end

T["builds one quickfix item per hunk with per-hunk counts and jump-line text"] = function()
  local diffs = {
    {
      file = "a.lua",
      patch = table.concat({
        "diff --git a/a.lua b/a.lua",
        "--- a/a.lua",
        "+++ b/a.lua",
        "@@ -1,3 +1,4 @@ local function foo()",
        " context",
        "-old line",
        "+new line",
        "+added 2",
        " context 2",
        "@@ -10 +11,2 @@",
        "+z",
        " y",
      }, "\n"),
      additions = 5,
      deletions = 2,
      status = "modified",
    },
    {
      file = "dir/b.lua",
      patch = "@@ -0,0 +1,3 @@\n+x\n+y\n+z\n",
      additions = 3,
      deletions = 0,
      status = "added",
    },
  }

  local items = build_items(diffs, "/repo")
  eq(#items, 3, { fail_reason = vim.inspect(items) })

  eq(items[1].filename, vim.fs.joinpath("/repo", "a.lua"))
  eq(items[1].lnum, 2)
  eq(items[1].col, 1)
  eq(items[1].text, "[+2 -1] new line")

  eq(items[2].filename, vim.fs.joinpath("/repo", "a.lua"))
  eq(items[2].lnum, 11)
  eq(items[2].col, 1)
  eq(items[2].text, "[+1 -0] z")

  eq(items[3].filename, vim.fs.joinpath("/repo", "dir/b.lua"))
  eq(items[3].lnum, 1)
  eq(items[3].col, 1)
  eq(items[3].text, "[+3 -0] x")
end

T["jumps to the first changed line after leading hunk context"] = function()
  local patch = table.concat({
    "diff --git a/a.lua b/a.lua",
    "--- a/a.lua",
    "+++ b/a.lua",
    "@@ -10,4 +10,5 @@",
    " context 1",
    " context 2",
    " context 3",
    "+added 1",
    " context 4",
    "@@ -30,4 +31,3 @@",
    " context 1",
    " context 2",
    "-removed",
    " context 3",
  }, "\n")
  local items = build_items({
    {
      file = "a.lua",
      patch = patch,
      additions = 1,
      deletions = 1,
      status = "modified",
    },
  }, "/repo")
  eq(#items, 2, { fail_reason = vim.inspect(items) })
  eq(items[1].lnum, 13)
  eq(items[1].text, "[+1 -0] added 1")
  eq(items[2].lnum, 33)
  eq(items[2].text, "[+0 -1] context 3")
end

T["falls back to the hunk heading or counts only when no preview line exists"] = function()
  local cases = {
    {
      label = "heading fallback",
      diff = {
        file = "a.lua",
        patch = "@@ -1,2 +1,1 @@ function tail()\n keep\n-removed\n",
        additions = 0,
        deletions = 1,
        status = "modified",
      },
      expected = "[+0 -1] function tail()",
    },
    {
      label = "heading fallback with zero counts",
      diff = {
        file = "b.lua",
        patch = "@@ -5 +5 @@ my_section\n",
        additions = 0,
        deletions = 0,
        status = "modified",
      },
      expected = "[+0 -0] my_section",
    },
    {
      label = "counts fallback without heading",
      diff = {
        file = "c.lua",
        patch = "@@ -5 +5 @@\n",
        additions = 0,
        deletions = 0,
        status = "modified",
      },
      expected = "[+0 -0]",
    },
    {
      label = "empty preview falls back to counts",
      diff = {
        file = "d.lua",
        patch = "@@ -1 +1 @@\n+\n",
        additions = 1,
        deletions = 0,
        status = "modified",
      },
      expected = "[+1 -0]",
    },
  }
  for _, case in ipairs(cases) do
    local items = build_items({ case.diff }, "/repo")
    eq(#items, 1, { fail_reason = case.label .. ": " .. vim.inspect(items) })
    eq(items[1].text, case.expected, { fail_reason = case.label })
  end
end

T["skips binary, deleted, and malformed diffs while keeping jumpable hunks"] = function()
  local cases = {
    {
      label = "binary marker",
      diff = {
        file = "bin.dat",
        patch = "diff --git a/bin.dat b/bin.dat\nindex 1..2\nBinary files a/bin.dat and b/bin.dat differ\n@@ -1 +1 @@\n",
        additions = 0,
        deletions = 0,
        status = "modified",
      },
    },
    {
      label = "git binary patch",
      diff = {
        file = "generated.bin",
        patch = "diff --git a/generated.bin b/generated.bin\nGIT binary patch\nliteral 1\n@@ -1 +1 @@\n",
        additions = 0,
        deletions = 0,
        status = "modified",
      },
    },
    {
      label = "binary status",
      diff = {
        file = "status.bin",
        patch = "@@ -1 +1 @@\n+x\n",
        additions = 1,
        deletions = 0,
        status = "binary",
      },
    },
    {
      label = "deleted hunk without jumpable lines",
      diff = {
        file = "gone.lua",
        patch = "@@ -1,5 +0,0 @@\n-x\n",
        additions = 0,
        deletions = 5,
        status = "deleted",
      },
    },
    {
      label = "missing file",
      diff = { patch = "@@ -1 +1 @@\n+x\n", additions = 1, deletions = 0, status = "modified" },
    },
    {
      label = "empty file",
      diff = { file = "", patch = "@@ -1 +1 @@\n+x\n", additions = 1, deletions = 0, status = "modified" },
    },
    {
      label = "non-table diff",
      diff = "not-a-table",
    },
    {
      label = "non-string patch",
      diff = { file = "patch.lua", patch = 123, additions = 1, deletions = 0, status = "modified" },
    },
  }
  for _, case in ipairs(cases) do
    local items = build_items({ case.diff }, "/repo")
    eq(#items, 0, { fail_reason = case.label .. ": " .. vim.inspect(items) })
  end

  local control = build_items({
    { file = "keep.lua", patch = "@@ -5 +5 @@\n", additions = 1, deletions = 1, status = "modified" },
  }, "/repo")
  eq(#control, 1, { fail_reason = vim.inspect(control) })
  eq(control[1].filename, vim.fs.joinpath("/repo", "keep.lua"))
  eq(control[1].lnum, 5)
end

T["added files clamp non-positive hunk starts to line 1"] = function()
  local items = build_items({
    {
      file = "new.lua",
      patch = "@@ -0,0 +0,0 @@\n+x\n",
      additions = 1,
      deletions = 0,
      status = "added",
    },
  }, "/repo")
  eq(#items, 1, { fail_reason = vim.inspect(items) })
  eq(items[1].filename, vim.fs.joinpath("/repo", "new.lua"))
  eq(items[1].lnum, 1)
end

T["each turn creates a new titled list, newest first on the stack"] = function()
  local diffs = {
    {
      file = "a.lua",
      patch = "@@ -1 +1,2 @@\n@@ -10 +11 @@\n",
      additions = 2,
      deletions = 1,
      status = "modified",
    },
    {
      file = "b.lua",
      patch = "@@ -1 +1 @@\n",
      additions = 1,
      deletions = 1,
      status = "modified",
    },
  }
  eq(populate(diffs, "/repo"), 3)
  local first_id = current_id()
  local created = current_list()
  assert_turn_title(created.title)
  eq(#created.items, 3)

  eq(
    populate({
      { file = "c.lua", patch = "@@ -5 +5 @@\n", additions = 1, deletions = 1, status = "modified" },
    }, "/other"),
    1
  )
  local second_id = current_id()
  expect.no_equality(second_id, first_id, { fail_reason = "expected a new quickfix list id per turn" })
  local latest = get_list(second_id)
  assert_turn_title(latest.title)
  eq(#latest.items, 1)
  eq(latest.items[1].filename, vim.fs.joinpath("/other", "c.lua"))
  eq(latest.items[1].lnum, 5)

  local older = get_list(first_id)
  assert_turn_title(older.title)
  eq(#older.items, 3)
  eq(child.lua_get('vim.fn.getqflist({ nr = "$" }).nr'), 2)
end

T["a new turn appends at the end even when an older list is selected"] = function()
  set_open_mode("never")
  child.lua([[
    vim.fn.setqflist({}, " ", { title = "older-1", items = {} })
    vim.fn.setqflist({}, " ", { title = "older-2", items = {} })
    vim.cmd("silent colder 1")
  ]])
  eq(current_title(), "older-1")

  populate({
    { file = "a.lua", patch = "@@ -1 +1 @@\n", additions = 1, deletions = 1, status = "modified" },
  }, "/repo")

  local count = child.lua_get('vim.fn.getqflist({ nr = "$" }).nr')
  eq(count, 3)
  local titles = child.lua_get([=[(function()
    local titles = {}
    for nr = 1, vim.fn.getqflist({ nr = "$" }).nr do
      titles[nr] = vim.fn.getqflist({ nr = nr, title = 1 }).title
    end
    return titles
  end)()]=])
  eq(titles[1], "older-1")
  eq(titles[2], "older-2")
  assert_turn_title(titles[3])
  eq(child.lua_get("vim.fn.getqflist({ id = 0, title = 1 }).title"), titles[3])
end

T['quickfix.open="first" opens once and preserves focus'] = function()
  set_open_mode("first")
  local origin_win = child.lua_get("vim.api.nvim_get_current_win()")
  eq(quickfix_winid(), 0)

  populate({
    { file = "a.lua", patch = "@@ -1 +1 @@\n", additions = 1, deletions = 1, status = "modified" },
  }, "/repo")
  assert(quickfix_winid() ~= 0, "expected quickfix window to open on first turn")
  eq(child.lua_get("vim.api.nvim_get_current_win()"), origin_win, {
    fail_reason = "expected focus to stay in original window",
  })

  child.cmd("cclose")
  eq(quickfix_winid(), 0)

  populate({
    { file = "b.lua", patch = "@@ -2 +2 @@\n", additions = 1, deletions = 1, status = "modified" },
  }, "/repo")
  eq(quickfix_winid(), 0, { fail_reason = "expected no re-open after the user closes the window" })
end

T['quickfix.open="always" opens on every turn and keeps it open without stealing focus'] = function()
  set_open_mode("always")
  local origin_win = child.lua_get("vim.api.nvim_get_current_win()")
  populate({
    { file = "a.lua", patch = "@@ -1 +1 @@\n", additions = 1, deletions = 1, status = "modified" },
  }, "/repo")
  assert(quickfix_winid() ~= 0)
  eq(child.lua_get("vim.api.nvim_get_current_win()"), origin_win)

  child.cmd("cclose")
  populate({
    { file = "b.lua", patch = "@@ -2 +2 @@\n", additions = 1, deletions = 1, status = "modified" },
  }, "/repo")
  assert(quickfix_winid() ~= 0)
  eq(child.lua_get("vim.api.nvim_get_current_win()"), origin_win)

  local open_win = quickfix_winid()
  populate({
    { file = "c.lua", patch = "@@ -3 +3 @@\n", additions = 1, deletions = 1, status = "modified" },
  }, "/repo")
  eq(quickfix_winid(), open_win, { fail_reason = "expected the existing quickfix window to stay open" })
  eq(child.lua_get("vim.api.nvim_get_current_win()"), origin_win)
end

T['quickfix.open="never" creates the list without opening the window'] = function()
  set_open_mode("never")
  populate({
    { file = "a.lua", patch = "@@ -1 +1 @@\n", additions = 1, deletions = 1, status = "modified" },
  }, "/repo")
  eq(quickfix_winid(), 0)
  eq(#current_list().items, 1)
end

T['quickfix.open="first" counts an already-open quickfix window as opened without stealing focus'] = function()
  set_open_mode("first")
  child.lua([[
    vim.fn.setqflist({}, " ", {
      title = "user",
      items = { { filename = "user.lua", lnum = 1, col = 1, text = "user" } },
    })
    vim.cmd("copen")
  ]])
  local qf_win = quickfix_winid()
  assert(qf_win ~= 0)

  populate({
    { file = "a.lua", patch = "@@ -1 +1 @@\n", additions = 1, deletions = 1, status = "modified" },
  }, "/repo")
  eq(quickfix_winid(), qf_win)
  eq(child.lua_get("vim.api.nvim_get_current_win()"), qf_win, {
    fail_reason = "expected focus to remain in the open quickfix window",
  })

  child.cmd("cclose")
  populate({
    { file = "b.lua", patch = "@@ -2 +2 @@\n", additions = 1, deletions = 1, status = "modified" },
  }, "/repo")
  eq(quickfix_winid(), 0, { fail_reason = "expected the already-open window to count as opened" })
end

T['quickfix.open="first" detects a quickfix window in another tabpage'] = function()
  set_open_mode("first")
  child.lua([[
    vim.fn.setqflist({}, " ", {
      title = "user",
      items = { { filename = "user.lua", lnum = 1, col = 1, text = "user" } },
    })
    vim.cmd("copen")
  ]])
  assert(quickfix_winid() ~= 0)

  child.cmd("tabnew")
  local tab2_win = child.lua_get("vim.api.nvim_get_current_win()")
  eq(quickfix_winid(), 0, { fail_reason = "expected no quickfix window in the new tabpage" })

  populate({
    { file = "a.lua", patch = "@@ -1 +1 @@\n", additions = 1, deletions = 1, status = "modified" },
  }, "/repo")

  eq(quickfix_winid(), 0, { fail_reason = "expected no new quickfix window in the other tabpage" })
  eq(child.lua_get("vim.api.nvim_get_current_win()"), tab2_win)
  eq(quickfix_window_count(), 1)
end

T["zero hunks does not create or overwrite the list"] = function()
  local before_id = current_id()
  eq(populate({}, "/repo"), 0)
  eq(current_id(), before_id)

  eq(
    populate({
      { file = "a.lua", patch = "@@ -1 +1 @@\n", additions = 1, deletions = 1, status = "modified" },
    }, "/repo"),
    1
  )
  local id = current_id()
  local item_count = #get_list(id).items

  eq(populate({ { file = "bin", patch = "", additions = 0, deletions = 0, status = "modified" } }, "/repo"), 0)
  local after = get_list(id)
  eq(#after.items, item_count)
  eq(current_id(), id)
end

T["evicted list does not break later turns and user lists are kept"] = function()
  eq(
    populate({
      { file = "a.lua", patch = "@@ -1 +1 @@\n", additions = 1, deletions = 1, status = "modified" },
    }, "/repo"),
    1
  )
  local old_id = current_id()
  child.lua([[
    for i = 1, 12 do
      vim.fn.setqflist({}, " ", { title = "user-" .. i, items = {} })
    end
  ]])
  local user_id = current_id()
  eq(child.lua_get("vim.fn.getqflist({ id = ... }).id", { old_id }), 0, {
    fail_reason = "expected old list to be evicted",
  })

  eq(
    populate({
      { file = "b.lua", patch = "@@ -2 +2 @@\n", additions = 1, deletions = 1, status = "modified" },
    }, "/repo"),
    1
  )
  local new_id = current_id()
  expect.no_equality(new_id, old_id)
  local list = get_list(new_id)
  assert_turn_title(list.title)
  eq(#list.items, 1)
  eq(list.items[1].filename, vim.fs.joinpath("/repo", "b.lua"))
  eq(child.lua_get("vim.fn.getqflist({ id = ..., title = 1 }).title", { user_id }), "user-12")
end

T["successful execution event fetches diff with event directory and populates"] = function()
  install_recording_server({
    { file = "foo.lua", patch = "@@ -3 +3,2 @@\n", additions = 2, deletions = 0, status = "modified" },
  })
  fire_event({
    id = "1",
    type = "session.execution.succeeded",
    data = { sessionID = "ses_1" },
    location = { directory = "/worktree" },
  })
  wait_until_turn_title()
  local calls = child.lua_get("_G.calls")
  eq(#calls, 1)
  eq(calls[1].session_id, "ses_1")
  eq(calls[1].opts.directory, "/worktree")
  local list = current_list()
  assert_turn_title(list.title)
  eq(#list.items, 1)
  eq(list.items[1].filename, vim.fs.joinpath("/worktree", "foo.lua"))
  eq(list.items[1].lnum, 3)
end

T["terminal execution events fetch the diff and resolve paths from the worktree root"] = function()
  local temp = vim.fn.tempname()
  vim.fn.mkdir(temp .. "/sub", "p")
  vim.fn.mkdir(temp .. "/.git", "p")
  MiniTest.finally(function()
    pcall(vim.fn.delete, temp, "rf")
  end)
  install_recording_server({
    { file = "lua/foo.lua", patch = "@@ -2 +2 @@\n", additions = 1, deletions = 1, status = "modified" },
  })
  fire_event({
    id = "1",
    type = "session.execution.succeeded",
    data = { sessionID = "ses_2" },
    location = { directory = temp .. "/sub" },
  })
  wait_until_turn_title()
  local calls = child.lua_get("_G.calls")
  eq(#calls, 1)
  eq(calls[1].session_id, "ses_2")
  eq(calls[1].opts.directory, temp .. "/sub")
  local list = current_list()
  eq(list.items[1].filename, vim.fs.joinpath(temp, "lua/foo.lua"))
end

T["failed and interrupted execution events fetch the turn diff"] = function()
  for _, kind in ipairs({ "session.execution.failed", "session.execution.interrupted" }) do
    install_recording_server({})
    fire_event(event(kind, "ses_" .. kind))
    wait_for_calls(1)
    local calls = child.lua_get("_G.calls")
    eq(calls[1].session_id, "ses_" .. kind)
  end
end

T["ignores non-terminal events and events without a session ID"] = function()
  install_recording_server({})
  fire_event({ id = "1", type = "session.status", data = { sessionID = "s1", status = { type = "idle" } } })
  fire_event({ id = "2", type = "file.edited", data = { file = "a" } })
  fire_event(event("session.execution.started", "s1"))
  fire_event(event("session.execution.succeeded"))
  fire_event(event("session.execution.succeeded", ""))
  eq(#child.lua_get("_G.calls"), 0)
end

T["falls back to cwd when event location is missing or empty"] = function()
  local cases = {
    { label = "missing location", location = nil },
    { label = "empty directory", location = { directory = "" } },
  }
  for index, case in ipairs(cases) do
    install_recording_server({})
    local event_obj = event("session.execution.succeeded", "s" .. index)
    event_obj.location = case.location
    fire_event(event_obj)
    wait_for_calls(1)
    local calls = child.lua_get("_G.calls")
    eq(calls[1].session_id, "s" .. index, { fail_reason = case.label })
    eq(calls[1].opts.directory, child.lua_get("vim.fn.getcwd()"), { fail_reason = case.label })
  end
end

T["uses the connected server when none is injected"] = function()
  install_recording_server({})
  child.lua(
    [=[
    require("opencode.server.connection").current = function()
      return _G.server
    end
    local event = ...
    require("opencode.quickfix").on_event(event)
  ]=],
    { event("session.execution.succeeded", "ses_live") }
  )
  wait_for_calls(1)
  local calls = child.lua_get("_G.calls")
  eq(calls[1].session_id, "ses_live")
end

T["newer turn response wins over a stale response"] = function()
  child.lua([[
    _G.pending = {}
    _G.server = {
      get_diff = function(_, session_id)
        return require("opencode.promise").new(function(resolve)
          _G.pending[session_id] = resolve
        end)
      end,
    }
  ]])
  fire_event({
    id = "1",
    type = "session.execution.succeeded",
    data = { sessionID = "ses_old" },
    location = { directory = "/repo" },
  })
  fire_event({
    id = "2",
    type = "session.execution.succeeded",
    data = { sessionID = "ses_new" },
    location = { directory = "/repo" },
  })
  eq(child.lua_get("type(_G.pending.ses_old)"), "function")
  eq(child.lua_get("type(_G.pending.ses_new)"), "function")

  child.lua("_G.pending.ses_new(...)", {
    {
      { file = "new.lua", patch = "@@ -2 +2 @@\n", additions = 1, deletions = 1, status = "modified" },
    },
  })
  wait_until(function()
    local list = current_list()
    return #list.items == 1 and list.items[1].filename == vim.fs.joinpath("/repo", "new.lua")
  end, "timed out waiting for quickfix update")
  local list_id = current_id()

  child.lua("_G.pending.ses_old(...)", {
    {
      { file = "old.lua", patch = "@@ -1 +1 @@\n", additions = 1, deletions = 1, status = "modified" },
    },
  })
  child.lua("vim.wait(20, function() return false end, 5)")
  eq(current_id(), list_id, { fail_reason = "stale response must not repopulate the list" })
  eq(current_list().items[1].filename, vim.fs.joinpath("/repo", "new.lua"))
end

T["ignores events when no server is connected"] = function()
  local result = child.lua_get([=[(function()
    package.loaded["opencode.server.connection"] = {
      current = function()
        return nil
      end,
    }
    local before = vim.fn.getqflist({ id = 0 }).id
    require("opencode.quickfix").on_event({
      id = "1",
      type = "session.execution.succeeded",
      data = { sessionID = "ses_1" },
    })
    vim.wait(50, function()
      return false
    end, 5, false)
    return { before = before, after = vim.fn.getqflist({ id = 0 }).id }
  end)()]=])
  eq(result.after, result.before)
end

T["diff fetch failure notifies only when debug is enabled"] = function()
  local result = child.lua_get([=[(function()
    local notes = {}
    vim.notify = function(msg, level)
      table.insert(notes, { msg = msg, level = level })
    end
    _G.server = {
      get_diff = function()
        return require("opencode.promise").reject("boom")
      end,
    }
    local quickfix = require("opencode.quickfix")
    vim.g.opencode_debug = nil
    quickfix.on_event({ id = "1", type = "session.execution.succeeded", data = { sessionID = "ses_1" } }, _G.server)
    vim.wait(100, function()
      return false
    end, 10, false)
    local quiet = #notes
    vim.g.opencode_debug = true
    quickfix.on_event({ id = "2", type = "session.execution.succeeded", data = { sessionID = "ses_2" } }, _G.server)
    local notified = vim.wait(1000, function()
      return #notes > 0
    end, 10, false)
    return { quiet = quiet, notified = notified, notes = notes }
  end)()]=])
  eq(result.quiet, 0)
  eq(result.notified, true)
  eq(#result.notes, 1)
  eq(result.notes[1].level, child.lua_get("vim.log.levels.DEBUG"))
  eq(result.notes[1].msg, "OpenCode turn diff failed: boom")
end

T["auto-open restores insert mode when the origin was in terminal mode"] = function()
  local result = child.lua_get([=[(function()
    require("opencode.config").opts.quickfix.open = "first"
    local commands = {}
    local original_cmd = vim.cmd
    vim.cmd = function(arg)
      table.insert(commands, type(arg) == "table" and table.concat(arg, " ") or arg)
      return original_cmd(arg)
    end
    local original_get_mode = vim.api.nvim_get_mode
    vim.api.nvim_get_mode = function()
      return { mode = "t", blocking = false }
    end
    require("opencode.quickfix").populate({
      { file = "a.lua", patch = "@@ -1 +1 @@\n", additions = 1, deletions = 1, status = "modified" },
    }, "/repo")
    vim.api.nvim_get_mode = original_get_mode
    vim.cmd = original_cmd
    return {
      commands = commands,
      qf_open = vim.fn.getqflist({ winid = 1 }).winid ~= 0,
    }
  end)()]=])
  eq(result.commands, { "copen", "startinsert" })
  eq(result.qf_open, true)
end

local function load_plugin_stub()
  child.lua(
    [[
    local root = ...
    _G.calls = {}
    package.loaded["opencode.quickfix"] = {
      on_event = function(value)
        table.insert(_G.calls, value.type)
      end,
    }
    dofile(root .. "/plugin/quickfix.lua")
  ]],
    { root }
  )
end

local function fire_plugin_event(kind)
  child.lua(
    [[
    local kind = ...
    vim.api.nvim_exec_autocmds("User", {
      pattern = "OpencodeEvent:" .. kind,
      data = { event = { id = "1", type = kind, data = { sessionID = "ses_1" } } },
    })
  ]],
    { kind }
  )
end

T["plugin respects quickfix.enabled"] = function()
  load_plugin_stub()
  child.lua('require("opencode.config").opts.quickfix.enabled = false')
  fire_plugin_event("session.execution.succeeded")
  eq(#child.lua_get("_G.calls"), 0)

  child.lua('require("opencode.config").opts.quickfix.enabled = true')
  fire_plugin_event("session.execution.succeeded")
  eq(child.lua_get("_G.calls"), { "session.execution.succeeded" })
end

T["plugin listens only for terminal execution events"] = function()
  load_plugin_stub()
  fire_plugin_event("session.execution.succeeded")
  fire_plugin_event("session.execution.failed")
  fire_plugin_event("session.execution.interrupted")
  fire_plugin_event("session.status")
  fire_plugin_event("session.execution.started")
  eq(child.lua_get("_G.calls"), {
    "session.execution.succeeded",
    "session.execution.failed",
    "session.execution.interrupted",
  })
end

T["previews and highlights hunks under the quickfix cursor with a fitted bordered window"] = function()
  local dir = vim.fn.tempname()
  vim.fn.mkdir(dir, "p")
  MiniTest.finally(function()
    pcall(vim.fn.delete, dir, "rf")
  end)
  local path = vim.fs.joinpath(dir, "sample.txt")
  local lines = {}
  for i = 1, 60 do
    if i == 1 then
      lines[i] = "line1new"
    elseif i == 45 then
      lines[i] = "line45new token"
    else
      lines[i] = "line" .. i
    end
  end
  vim.fn.writefile(lines, path)
  child.lua(
    [=[
    local path = ...
    local qf = require("opencode.config").opts.quickfix
    qf.highlight = true
    qf.height = "fit"
    qf.border = true
    qf.close_entry = true
    qf.keymap_hint = true
    vim.g.mapleader = " "
    vim.keymap.set("n", "<leader>oq", function() end, { desc = "Toggle OpenCode quickfix window" })
    vim.cmd("edit " .. path)
    _G.hl_buf = vim.api.nvim_get_current_buf()
    _G.hl_file_win = vim.api.nvim_get_current_win()
  ]=],
    { path }
  )
  local patch = table.concat({
    "@@ -1,1 +1,1 @@",
    "-line1old",
    "+line1new",
    "@@ -45,1 +45,1 @@",
    "-line45old",
    "+line45new token",
  }, "\n") .. "\n"
  eq(populate({ { file = "sample.txt", patch = patch, status = "modified" } }, dir), 2)
  local info = child.lua_get([=[(function()
    local qf_win = vim.fn.getqflist({ winid = 1 }).winid
    local function marks(ns)
      return #vim.api.nvim_buf_get_extmarks(_G.hl_buf, vim.api.nvim_get_namespaces()[ns], 0, -1, { details = true })
    end
    local out = {
      count = #vim.fn.getqflist({ items = 1 }).items,
      height = vim.fn.getwininfo(qf_win)[1].height,
      wrap = vim.wo[qf_win].wrap,
      winbar = vim.wo[qf_win].winbar,
      preview_before = marks("opencode_diff_preview"),
    }
    vim.api.nvim_set_current_win(qf_win)
    vim.api.nvim_win_set_cursor(qf_win, { 2, 0 })
    vim.cmd("doautocmd CursorMoved")
    out.cursor = vim.api.nvim_win_get_cursor(_G.hl_file_win)
    out.topline = vim.fn.line("w0", _G.hl_file_win)
    out.botline = vim.fn.line("w$", _G.hl_file_win)
    out.preview_after = marks("opencode_diff_preview")
    out.inline = false
    for _, mark in ipairs(
      vim.api.nvim_buf_get_extmarks(
        _G.hl_buf,
        vim.api.nvim_get_namespaces().opencode_diff_preview,
        0,
        -1,
        { details = true }
      )
    ) do
      if mark[4].hl_group == "OpencodeDiffAddedInline" then
        out.inline = true
      end
    end
    vim.api.nvim_win_set_cursor(qf_win, { 3, 0 })
    vim.cmd("doautocmd CursorMoved")
    out.preview_sentinel = marks("opencode_diff_preview")
    vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes("<CR>", true, false, true), "x", false)
    out.qf_closed = vim.fn.getqflist({ winid = 1 }).winid == 0
    return out
  end)()]=])
  eq(info.count, 3)
  eq(info.height, 3)
  eq(info.wrap, false)
  assert(info.winbar:find("OpenCode (turn ", 1, true), info.winbar)
  assert(info.winbar:find("<leader>oq toggle", 1, true), info.winbar)
  assert(info.preview_before > 0)
  eq(info.cursor[1], 45)
  assert(info.topline <= 45 and info.botline >= 45)
  assert(info.preview_after > 0 and info.inline)
  eq(info.preview_sentinel, 0)
  eq(info.qf_closed, true)
end

T["quickfix presentation options disable border, keymap hint, close entry, and highlighting"] = function()
  local dir = vim.fn.tempname()
  vim.fn.mkdir(dir, "p")
  MiniTest.finally(function()
    pcall(vim.fn.delete, dir, "rf")
  end)
  local path = vim.fs.joinpath(dir, "a.lua")
  vim.fn.writefile({ "line1", "line2", "line3" }, path)
  child.lua(
    [=[
    local path = ...
    local qf = require("opencode.config").opts.quickfix
    qf.highlight = false
    qf.height = 5
    qf.border = false
    qf.close_entry = false
    qf.keymap_hint = false
    vim.cmd("edit " .. path)
    _G.hl_buf = vim.api.nvim_get_current_buf()
    _G.hl_file_win = vim.api.nvim_get_current_win()
  ]=],
    { path }
  )
  eq(
    populate({ { file = "a.lua", patch = "@@ -2 +2 @@\n", additions = 1, deletions = 1, status = "modified" } }, dir),
    1
  )
  local info = child.lua_get([=[(function()
    local qf_win = vim.fn.getqflist({ winid = 1 }).winid
    local function marks(ns)
      return #vim.api.nvim_buf_get_extmarks(_G.hl_buf, vim.api.nvim_get_namespaces()[ns], 0, -1, {})
    end
    local out = {
      count = #vim.fn.getqflist({ items = 1 }).items,
      height = vim.api.nvim_win_get_height(qf_win),
      winbar = vim.wo[qf_win].winbar,
      winhighlight = vim.wo[qf_win].winhighlight,
      preview = marks("opencode_diff_preview"),
    }
    vim.api.nvim_set_current_win(qf_win)
    vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes("<CR>", true, false, true), "x", false)
    out.cursor = vim.api.nvim_win_get_cursor(_G.hl_file_win)[1]
    out.selected = marks("opencode_diff")
    return out
  end)()]=])
  eq(info.count, 1)
  eq(info.height, 5)
  eq(info.winbar, "")
  eq(info.winhighlight, "")
  eq(info.preview, 0)
  eq(info.cursor, 2)
  eq(info.selected, 0)
end

T["default height leaves quickfix window size and wrapping alone"] = function()
  local dir = vim.fn.tempname()
  vim.fn.mkdir(dir, "p")
  MiniTest.finally(function()
    pcall(vim.fn.delete, dir, "rf")
  end)
  local path = vim.fs.joinpath(dir, "a.lua")
  vim.fn.writefile({ "line1", "line2" }, path)
  child.lua(
    [=[
    local path = ...
    local qf = require("opencode.config").opts.quickfix
    qf.highlight = true
    qf.height = false
    qf.border = false
    qf.close_entry = false
    qf.keymap_hint = false
    vim.cmd("edit " .. path)
  ]=],
    { path }
  )
  eq(
    populate({ { file = "a.lua", patch = "@@ -1 +1 @@\n", additions = 1, deletions = 1, status = "modified" } }, dir),
    1
  )
  local info = child.lua_get([=[(function()
    local qf_win = vim.fn.getqflist({ winid = 1 }).winid
    return {
      height = vim.api.nvim_win_get_height(qf_win),
      wrap = vim.wo[qf_win].wrap,
      winbar = vim.wo[qf_win].winbar,
    }
  end)()]=])
  eq(info.height, 10)
  eq(info.wrap, true)
  eq(info.winbar, "")
end

T["empty turn preserves highlights from a committed hunk"] = function()
  local dir = vim.fn.tempname()
  vim.fn.mkdir(dir, "p")
  MiniTest.finally(function()
    pcall(vim.fn.delete, dir, "rf")
  end)
  local path = vim.fs.joinpath(dir, "a.lua")
  vim.fn.writefile({ "line1", "line2", "line3" }, path)
  child.lua(
    [=[
    local path = ...
    local qf = require("opencode.config").opts.quickfix
    qf.highlight = true
    qf.height = "fit"
    qf.border = true
    qf.close_entry = false
    vim.cmd("edit " .. path)
    _G.hl_buf = vim.api.nvim_get_current_buf()
    _G.hl_file_win = vim.api.nvim_get_current_win()
  ]=],
    { path }
  )
  local diffs = {
    { file = "a.lua", patch = "@@ -2 +2 @@\n-old\n+new\n", additions = 1, deletions = 1, status = "modified" },
  }
  eq(populate(diffs, dir), 1)
  eq(populate({}, dir), 0)
  local count = child.lua_get([=[(function()
    local qf_win = vim.fn.getqflist({ winid = 1 }).winid
    vim.api.nvim_set_current_win(qf_win)
    vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes("<CR>", true, false, true), "x", false)
    local ns = vim.api.nvim_get_namespaces().opencode_diff
    return #vim.api.nvim_buf_get_extmarks(_G.hl_buf, ns, 0, -1, {})
  end)()]=])
  assert(count > 0)
  eq(populate({}, dir), 0)
  local after = child.lua_get([=[(function()
    local ns = vim.api.nvim_get_namespaces().opencode_diff
    return #vim.api.nvim_buf_get_extmarks(_G.hl_buf, ns, 0, -1, {})
  end)()]=])
  eq(after, count)
end

return T
