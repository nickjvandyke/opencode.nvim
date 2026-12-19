local Promise = require("opencode.promise")

local root = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h")

local function fresh()
  package.loaded["opencode.quickfix"] = nil
  pcall(vim.fn.setqflist, {}, "f")
  return require("opencode.quickfix")
end

local function with_notify(fn)
  local original_notify = vim.notify
  local notes = {}
  vim.notify = function(msg, level, opts)
    table.insert(notes, { msg = msg, level = level, opts = opts })
  end
  local ok, err = xpcall(function()
    fn(notes)
  end, debug.traceback)
  vim.notify = original_notify
  assert(ok, err)
end

local function wait_until(condition)
  assert(vim.wait(1000, condition, 10, false), "timed out waiting for quickfix update")
end

local function item_filename(item)
  return vim.api.nvim_buf_get_name(item.bufnr)
end

local function current_list()
  local id = vim.fn.getqflist({ id = 0 }).id
  return vim.fn.getqflist({ id = id, title = 1, items = 1 })
end

local function event(kind, session_id)
  return { id = "1", type = kind, data = session_id and { sessionID = session_id } or {} }
end

return {
  {
    "builds one quickfix item per hunk with summary text and new line number",
    function()
      local Q = fresh()
      local diffs = {
        {
          file = "a.lua",
          patch = "diff --git a/a.lua b/a.lua\n--- a/a.lua\n+++ b/a.lua\n@@ -1,3 +1,4 @@ local function foo()\n x\n@@ -10 +11,2 @@\n y\n",
          additions = 5,
          deletions = 2,
          status = "modified",
        },
        {
          file = "dir/b.lua",
          patch = "@@ -0,0 +1,3 @@\n+x\n",
          additions = 3,
          deletions = 0,
          status = "added",
        },
      }

      local items, file_count = Q.build_items(diffs, "/repo")
      assert(#items == 3, vim.inspect(items))
      assert(file_count == 2, tostring(file_count))

      assert(items[1].filename == vim.fs.joinpath("/repo", "a.lua"))
      assert(items[1].lnum == 1 and items[1].col == 1)
      assert(items[1].text:find("[+5 -2]", 1, true), items[1].text)
      assert(items[1].text:find("@@ -1,3 +1,4 @@ local function foo()", 1, true), items[1].text)

      assert(items[2].filename == vim.fs.joinpath("/repo", "a.lua"))
      assert(items[2].lnum == 11 and items[2].col == 1)

      assert(items[3].filename == vim.fs.joinpath("/repo", "dir/b.lua"))
      assert(items[3].lnum == 1 and items[3].col == 1)
      assert(items[3].text:find("[+3 -0]", 1, true), items[3].text)
    end,
  },
  {
    "skips binary patches and deleted hunks without jumpable lines",
    function()
      local Q = fresh()
      local items, file_count = Q.build_items({
        {
          file = "bin.dat",
          patch = "diff --git a/bin.dat b/bin.dat\nindex 1..2\nBinary files a/bin.dat and b/bin.dat differ\n@@ -1 +1 @@\n",
          additions = 0,
          deletions = 0,
          status = "modified",
        },
        {
          file = "generated.bin",
          patch = "diff --git a/generated.bin b/generated.bin\nGIT binary patch\nliteral 1\n@@ -1 +1 @@\n",
          additions = 0,
          deletions = 0,
          status = "modified",
        },
        {
          file = "gone.lua",
          patch = "@@ -1,5 +0,0 @@\n-x\n",
          additions = 0,
          deletions = 5,
          status = "deleted",
        },
        {
          file = "keep.lua",
          patch = "@@ -5 +5 @@\n",
          additions = 1,
          deletions = 1,
          status = "modified",
        },
      }, "/repo")
      assert(#items == 1, vim.inspect(items))
      assert(file_count == 1)
      assert(items[1].filename == vim.fs.joinpath("/repo", "keep.lua"))
      assert(items[1].lnum == 5)
    end,
  },
  {
    "populate creates the titled list and updates it in place",
    function()
      with_notify(function()
        local Q = fresh()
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
        assert(Q.populate(diffs, "/repo") == 3)

        local id = vim.fn.getqflist({ id = 0 }).id
        local created = current_list()
        assert(created.title == "OpenCode (turn)")
        assert(#created.items == 3)

        assert(Q.populate({
          { file = "c.lua", patch = "@@ -5 +5 @@\n", additions = 1, deletions = 1, status = "modified" },
        }, "/other") == 1)
        assert(vim.fn.getqflist({ id = 0 }).id == id, "expected the same quickfix list id")
        local updated = vim.fn.getqflist({ id = id, title = 1, items = 1 })
        assert(updated.title == "OpenCode (turn)")
        assert(#updated.items == 1)
        assert(item_filename(updated.items[1]) == vim.fs.joinpath("/other", "c.lua"))
        assert(updated.items[1].lnum == 5)
      end)
    end,
  },
  {
    "populate notifies unique file and hunk counts",
    function()
      with_notify(function(notes)
        local Q = fresh()
        assert(Q.populate({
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
        }, "/repo") == 3)
        assert(#notes == 1)
        assert(notes[1].level == vim.log.levels.INFO)
        assert(notes[1].opts and notes[1].opts.title == "opencode")
        assert(notes[1].msg:find("2 file", 1, true), notes[1].msg)
        assert(notes[1].msg:find("3 hunk", 1, true), notes[1].msg)
      end)
    end,
  },
  {
    "zero hunks does not create or overwrite the list",
    function()
      with_notify(function(notes)
        local Q = fresh()
        local before_id = vim.fn.getqflist({ id = 0 }).id
        assert(Q.populate({}, "/repo") == 0)
        assert(vim.fn.getqflist({ id = 0 }).id == before_id)
        assert(#notes == 0)

        assert(Q.populate({
          { file = "a.lua", patch = "@@ -1 +1 @@\n", additions = 1, deletions = 1, status = "modified" },
        }, "/repo") == 1)
        local id = vim.fn.getqflist({ id = 0 }).id
        local item_count = #vim.fn.getqflist({ id = id, items = 1 }).items

        assert(
          Q.populate({ { file = "bin", patch = "", additions = 0, deletions = 0, status = "modified" } }, "/repo") == 0
        )
        local after = vim.fn.getqflist({ id = id, items = 1 })
        assert(#after.items == item_count)
        assert(vim.fn.getqflist({ id = 0 }).id == id)
        assert(#notes == 1)
      end)
    end,
  },
  {
    "evicted list is recreated with the same title without clobbering user lists",
    function()
      with_notify(function()
        local Q = fresh()
        assert(Q.populate({
          { file = "a.lua", patch = "@@ -1 +1 @@\n", additions = 1, deletions = 1, status = "modified" },
        }, "/repo") == 1)
        local old_id = vim.fn.getqflist({ id = 0 }).id
        for i = 1, 12 do
          vim.fn.setqflist({}, " ", { title = "user-" .. i, items = {} })
        end
        local user_id = vim.fn.getqflist({ id = 0 }).id
        assert(vim.fn.getqflist({ id = old_id }).id == 0, "expected old list to be evicted")

        assert(Q.populate({
          { file = "b.lua", patch = "@@ -2 +2 @@\n", additions = 1, deletions = 1, status = "modified" },
        }, "/repo") == 1)
        local new_id = vim.fn.getqflist({ id = 0 }).id
        assert(new_id ~= old_id)
        local list = vim.fn.getqflist({ id = new_id, title = 1, items = 1 })
        assert(list.title == "OpenCode (turn)")
        assert(#list.items == 1)
        assert(item_filename(list.items[1]) == vim.fs.joinpath("/repo", "b.lua"))
        assert(vim.fn.getqflist({ id = user_id, title = 1 }).title == "user-12")
      end)
    end,
  },
  {
    "successful execution event fetches diff with event directory and populates",
    function()
      with_notify(function(notes)
        local Q = fresh()
        local calls = {}
        local server = {
          get_diff = function(_, session_id, opts)
            table.insert(calls, { session_id = session_id, opts = opts })
            return Promise.resolve({
              { file = "foo.lua", patch = "@@ -3 +3,2 @@\n", additions = 2, deletions = 0, status = "modified" },
            })
          end,
        }
        Q.on_event({
          id = "1",
          type = "session.execution.succeeded",
          data = { sessionID = "ses_1" },
          location = { directory = "/worktree" },
        }, server)
        wait_until(function()
          return #notes == 1
        end)
        assert(#calls == 1)
        assert(calls[1].session_id == "ses_1")
        assert(calls[1].opts.directory == "/worktree")
        local list = current_list()
        assert(list.title == "OpenCode (turn)")
        assert(#list.items == 1)
        assert(item_filename(list.items[1]) == vim.fs.joinpath("/worktree", "foo.lua"))
        assert(list.items[1].lnum == 3)
      end)
    end,
  },
  {
    "terminal execution events fetch the diff and resolve paths from the worktree root",
    function()
      with_notify(function(notes)
        local Q = fresh()
        local temp = vim.fn.tempname()
        vim.fn.mkdir(temp .. "/sub", "p")
        vim.fn.mkdir(temp .. "/.git", "p")
        local ok, err = xpcall(function()
          local calls = {}
          local server = {
            get_diff = function(_, session_id, opts)
              table.insert(calls, { session_id = session_id, opts = opts })
              return Promise.resolve({
                { file = "lua/foo.lua", patch = "@@ -2 +2 @@\n", additions = 1, deletions = 1, status = "modified" },
              })
            end,
          }
          Q.on_event({
            id = "1",
            type = "session.execution.succeeded",
            data = { sessionID = "ses_2" },
            location = { directory = temp .. "/sub" },
          }, server)
          wait_until(function()
            return #notes == 1
          end)
          assert(#calls == 1)
          assert(calls[1].session_id == "ses_2")
          assert(calls[1].opts.directory == temp .. "/sub")
          local list = current_list()
          assert(item_filename(list.items[1]) == vim.fs.joinpath(temp, "lua/foo.lua"))
        end, debug.traceback)
        vim.fn.delete(temp, "rf")
        assert(ok, err)
      end)
    end,
  },
  {
    "failed and interrupted execution events fetch the turn diff",
    function()
      with_notify(function(notes)
        local Q = fresh()
        for _, kind in ipairs({ "session.execution.failed", "session.execution.interrupted" }) do
          local calls = {}
          local server = {
            get_diff = function(_, session_id, opts)
              table.insert(calls, { session_id = session_id, opts = opts })
              return Promise.resolve({})
            end,
          }
          Q.on_event(event(kind, "ses_" .. kind), server)
          wait_until(function()
            return #calls == 1
          end)
          assert(calls[1].session_id == "ses_" .. kind)
        end
        assert(#notes == 0)
      end)
    end,
  },
  {
    "ignores non-terminal events and events without a session ID",
    function()
      with_notify(function(notes)
        local Q = fresh()
        local calls = {}
        local server = {
          get_diff = function(_, session_id, opts)
            table.insert(calls, { session_id = session_id, opts = opts })
            return Promise.resolve({})
          end,
        }
        Q.on_event(
          { id = "1", type = "session.status", data = { sessionID = "s1", status = { type = "idle" } } },
          server
        )
        Q.on_event({ id = "2", type = "file.edited", data = { file = "a" } }, server)
        Q.on_event(event("session.execution.started", "s1"), server)
        Q.on_event(event("session.execution.succeeded"), server)
        Q.on_event(event("session.execution.succeeded", ""), server)
        assert(#calls == 0)
        assert(#notes == 0)
      end)
    end,
  },
  {
    "falls back to cwd when event location is missing",
    function()
      with_notify(function(notes)
        local Q = fresh()
        local calls = {}
        local server = {
          get_diff = function(_, session_id, opts)
            table.insert(calls, { session_id = session_id, opts = opts })
            return Promise.resolve({})
          end,
        }
        Q.on_event(event("session.execution.succeeded", "s2"), server)
        wait_until(function()
          return #calls == 1
        end)
        assert(calls[1].session_id == "s2")
        assert(calls[1].opts.directory == vim.fn.getcwd())
        assert(#notes == 0)
      end)
    end,
  },
  {
    "uses the connected server when none is injected",
    function()
      with_notify(function(notes)
        local Q = fresh()
        local connection = require("opencode.server.connection")
        local original_current = connection.current
        local calls = {}
        local server = {
          get_diff = function(_, session_id, opts)
            table.insert(calls, { session_id = session_id, opts = opts })
            return Promise.resolve({})
          end,
        }
        connection.current = function()
          return server
        end
        local ok, err = xpcall(function()
          Q.on_event(event("session.execution.succeeded", "ses_live"))
          wait_until(function()
            return #calls == 1
          end)
          assert(calls[1].session_id == "ses_live")
        end, debug.traceback)
        connection.current = original_current
        assert(ok, err)
        assert(#notes == 0)
      end)
    end,
  },
  {
    "newer turn response wins over a stale response",
    function()
      with_notify(function(notes)
        local Q = fresh()
        local pending = {}
        local server = {
          get_diff = function(_, session_id)
            return Promise.new(function(resolve)
              pending[session_id] = resolve
            end)
          end,
        }
        Q.on_event({
          id = "1",
          type = "session.execution.succeeded",
          data = { sessionID = "ses_old" },
          location = { directory = "/repo" },
        }, server)
        Q.on_event({
          id = "2",
          type = "session.execution.succeeded",
          data = { sessionID = "ses_new" },
          location = { directory = "/repo" },
        }, server)
        assert(type(pending.ses_old) == "function")
        assert(type(pending.ses_new) == "function")

        pending.ses_new({
          { file = "new.lua", patch = "@@ -2 +2 @@\n", additions = 1, deletions = 1, status = "modified" },
        })
        wait_until(function()
          return #notes == 1
        end)
        assert(item_filename(current_list().items[1]) == vim.fs.joinpath("/repo", "new.lua"))

        pending.ses_old({
          { file = "old.lua", patch = "@@ -1 +1 @@\n", additions = 1, deletions = 1, status = "modified" },
        })
        vim.wait(20, function()
          return false
        end, 5)
        assert(#notes == 1, "stale response must not repopulate the list")
        assert(item_filename(current_list().items[1]) == vim.fs.joinpath("/repo", "new.lua"))
      end)
    end,
  },
  {
    "plugin respects quickfix.enabled and listens only for terminal events",
    function()
      local real_quickfix = package.loaded["opencode.quickfix"]
      local calls = {}
      package.loaded["opencode.quickfix"] = {
        on_event = function(value)
          table.insert(calls, value.type)
        end,
      }
      local config = require("opencode.config")
      local original_enabled = config.opts.quickfix.enabled
      local ok, err = xpcall(function()
        dofile(root .. "/plugin/quickfix.lua")
        local function fire(kind)
          vim.api.nvim_exec_autocmds("User", {
            pattern = "OpencodeEvent:" .. kind,
            data = { event = event(kind, "ses_1") },
          })
        end

        config.opts.quickfix.enabled = false
        fire("session.execution.succeeded")
        assert(#calls == 0)

        config.opts.quickfix.enabled = true
        fire("session.execution.succeeded")
        fire("session.execution.failed")
        fire("session.execution.interrupted")
        fire("session.status")
        fire("session.execution.started")
        assert(#calls == 3, vim.inspect(calls))
      end, debug.traceback)
      pcall(vim.api.nvim_del_augroup_by_name, "OpencodeQuickfix")
      config.opts.quickfix.enabled = original_enabled
      package.loaded["opencode.quickfix"] = real_quickfix
      assert(ok, err)
    end,
  },
}
