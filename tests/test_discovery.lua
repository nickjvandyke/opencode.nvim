local MiniTest = require("mini.test")
local eq = MiniTest.expect.equality

local child = MiniTest.new_child_neovim()

local T = MiniTest.new_set({
  hooks = {
    pre_case = function()
      child.restart({ "--noplugin", "-u", "scripts/minimal_init.lua" })
      child.lua([[
        local disc = {}
        _G.disc = disc

        function disc.state_root()
          local root = vim.fn.tempname()
          vim.fn.mkdir(root, "p")
          vim.env.XDG_STATE_HOME = root
          _G.disc_root = root
          return root
        end

        function disc.state_dir()
          local root = disc.state_root()
          local dir = vim.fs.joinpath(root, "opencode")
          vim.fn.mkdir(dir, "p")
          return dir
        end

        function disc.home_dir()
          local home = vim.fn.tempname()
          local dir = vim.fs.joinpath(home, ".local", "state", "opencode")
          vim.fn.mkdir(dir, "p")
          _G.disc_root = home
          vim.uv.os_homedir = function()
            return home
          end
          return dir
        end

        function disc.write(dir, name, value, mtime)
          local path = vim.fs.joinpath(dir, name)
          if value == "" then
            vim.fn.writefile({}, path)
          else
            local content = type(value) == "string" and value or vim.json.encode(value)
            vim.fn.writefile({ content }, path)
          end
          if mtime then
            assert(vim.uv.fs_utime(path, mtime, mtime))
          end
          return path
        end

        function disc.settle(promise)
          local result = { settled = false }
          promise:next(function(value)
            result.value = value
            result.settled = true
          end, function(err)
            result.error = err
            result.settled = true
          end)
          if not vim.wait(1000, function()
            return result.settled
          end, 10, false) then
            error("promise did not settle", 2)
          end
          return result
        end
      ]])
    end,
    post_case = function()
      if child.is_running() then
        child.lua("if _G.disc_root then vim.fn.delete(_G.disc_root, 'rf') end")
      end
    end,
    post_once = child.stop,
  },
})

T["returns no registrations when the state directory is missing"] = function()
  local result = child.lua_get([=[(function()
    disc.state_root()
    local registrations = require("opencode.server.discovery").registrations()
    return { count = #registrations }
  end)()]=])
  eq(result.count, 0)
end

T["falls back to the home state directory when XDG_STATE_HOME is unset"] = function()
  local result = child.lua_get([=[(function()
    local dir = disc.home_dir()
    vim.env.XDG_STATE_HOME = nil
    disc.write(dir, "service.json", { url = "http://home" }, 1000)
    return { registrations = require("opencode.server.discovery").registrations() }
  end)()]=])
  eq(result.registrations, { { url = "http://home" } })
end

T["falls back to the home state directory when XDG_STATE_HOME is empty"] = function()
  local result = child.lua_get([=[(function()
    local dir = disc.home_dir()
    vim.env.XDG_STATE_HOME = ""
    disc.write(dir, "service-prod.json", { url = "http://home-empty" }, 1000)
    return { registrations = require("opencode.server.discovery").registrations() }
  end)()]=])
  eq(result.registrations, { { url = "http://home-empty" } })
end

T["reads service registrations newest first"] = function()
  local result = child.lua_get([=[(function()
    local dir = disc.state_dir()
    disc.write(dir, "service.json", { url = "http://old", password = "old-pass", pid = 111, version = "1.0" }, 1000)
    disc.write(dir, "service-prod.json", { url = "http://newest", password = "new-pass" }, 3000)
    disc.write(dir, "service-beta.json", { url = "http://middle" }, 2000)
    return { registrations = require("opencode.server.discovery").registrations() }
  end)()]=])
  eq(result.registrations, {
    { url = "http://newest", password = "new-pass" },
    { url = "http://middle" },
    { url = "http://old", password = "old-pass", pid = 111, version = "1.0" },
  })
end

T["equal mtimes prefer service.json then name order"] = function()
  local result = child.lua_get([=[(function()
    local dir = disc.state_dir()
    disc.write(dir, "service-beta.json", { url = "http://beta" }, 5000)
    disc.write(dir, "service-alpha.json", { url = "http://alpha" }, 5000)
    disc.write(dir, "service.json", { url = "http://default" }, 5000)
    return { registrations = require("opencode.server.discovery").registrations() }
  end)()]=])
  eq(result.registrations, {
    { url = "http://default" },
    { url = "http://alpha" },
    { url = "http://beta" },
  })
end

T["ignores invalid, empty, and non-file registrations"] = function()
  local result = child.lua_get([=[(function()
    local dir = disc.state_dir()
    disc.write(dir, "service-bad.json", "{ not json", 1000)
    disc.write(dir, "service-empty.json", "", 1000)
    disc.write(dir, "service-missing-url.json", { password = "x" }, 1000)
    disc.write(dir, "service-number-url.json", { url = 123 }, 1000)
    disc.write(dir, "other.json", { url = "http://ignored" }, 4000)
    disc.write(dir, "service.json.bak", { url = "http://ignored" }, 4000)
    vim.fn.mkdir(vim.fs.joinpath(dir, "service-dir.json"), "p")
    disc.write(dir, "service-good.json", { url = "http://ok", password = "p" }, 1000)
    return { registrations = require("opencode.server.discovery").registrations() }
  end)()]=])
  eq(result.registrations, { { url = "http://ok", password = "p" } })
end

T["follows symlinked registration files"] = function()
  local result = child.lua_get([=[(function()
    local dir = disc.state_dir()
    local target = vim.fs.joinpath(_G.disc_root, "linked.json")
    vim.fn.writefile({ vim.json.encode({ url = "http://linked", password = "p" }) }, target)
    local link = vim.fs.joinpath(dir, "service-linked.json")
    assert(vim.uv.fs_symlink(target, link))
    return { registrations = require("opencode.server.discovery").registrations() }
  end)()]=])
  eq(result.registrations, { { url = "http://linked", password = "p" } })
end

T["reads registration JSON split across multiple lines"] = function()
  local result = child.lua_get([=[(function()
    local dir = disc.state_dir()
    local path = vim.fs.joinpath(dir, "service-multiline.json")
    vim.fn.writefile({
      "{",
      '  "url": "http://multi",',
      '  "password": "pass"',
      "}",
    }, path)
    assert(vim.uv.fs_utime(path, 1000, 1000))
    return { registrations = require("opencode.server.discovery").registrations() }
  end)()]=])
  eq(result.registrations, { { url = "http://multi", password = "pass" } })
end

T["equal seconds sort by nanosecond mtime"] = function()
  local result = child.lua_get([=[(function()
    local dir = disc.state_dir()
    disc.write(dir, "service-a.json", { url = "http://nsec-lower" }, 5000)
    disc.write(dir, "service-b.json", { url = "http://nsec-higher" }, 5000)
    local original_stat = vim.uv.fs_stat
    vim.uv.fs_stat = function(path)
      local stat = original_stat(path)
      if stat and type(path) == "string" then
        if path:find("service%-a%.json$") then
          stat.mtime = { sec = 5000, nsec = 100 }
        elseif path:find("service%-b%.json$") then
          stat.mtime = { sec = 5000, nsec = 200 }
        end
      end
      return stat
    end
    local registrations = require("opencode.server.discovery").registrations()
    vim.uv.fs_stat = original_stat
    return { registrations = registrations }
  end)()]=])
  eq(result.registrations, {
    { url = "http://nsec-higher" },
    { url = "http://nsec-lower" },
  })
end

T["find rejects when no registrations exist"] = function()
  local result = child.lua_get([=[(function()
    local Promise = require("opencode.promise")
    disc.state_dir()
    local calls = {}
    package.loaded["opencode.server"] = {
      new = function(url)
        table.insert(calls, url)
        return Promise.reject("unexpected")
      end,
    }
    local settled = disc.settle(require("opencode.server.discovery").find())
    return { has_value = settled.value ~= nil, error = settled.error, call_count = #calls }
  end)()]=])
  eq(result.has_value, false)
  eq(result.error, "No OpenCode server found")
  eq(result.call_count, 0)
end

T["find tries registrations newest first and falls back on failure"] = function()
  local result = child.lua_get([=[(function()
    local Promise = require("opencode.promise")
    local dir = disc.state_dir()
    disc.write(dir, "service-old.json", { url = "http://older", password = "old-pass" }, 1000)
    disc.write(dir, "service-new.json", { url = "http://newest", password = "new-pass" }, 2000)
    local attempts = {}
    local chosen = { url = "http://older" }
    package.loaded["opencode.server"] = {
      new = function(url, password)
        table.insert(attempts, { url = url, password = password })
        if url == "http://newest" then
          return Promise.reject("stale")
        end
        return Promise.resolve(chosen)
      end,
    }
    local settled = disc.settle(require("opencode.server.discovery").find())
    return {
      has_error = settled.error ~= nil,
      error = settled.error,
      identity = settled.value == chosen,
      attempts = attempts,
    }
  end)()]=])
  eq(result.has_error, false)
  eq(result.error, nil)
  eq(result.identity, true)
  eq(result.attempts, {
    { url = "http://newest", password = "new-pass" },
    { url = "http://older", password = "old-pass" },
  })
end

T["find uses the first registration when it connects"] = function()
  local result = child.lua_get([=[(function()
    local Promise = require("opencode.promise")
    local dir = disc.state_dir()
    disc.write(dir, "service-old.json", { url = "http://older", password = "old-pass" }, 1000)
    disc.write(dir, "service-new.json", { url = "http://newest", password = "new-pass" }, 2000)
    local attempts = {}
    local chosen = { url = "http://newest" }
    package.loaded["opencode.server"] = {
      new = function(url, password)
        table.insert(attempts, { url = url, password = password })
        return Promise.resolve(chosen)
      end,
    }
    local settled = disc.settle(require("opencode.server.discovery").find())
    return {
      has_error = settled.error ~= nil,
      error = settled.error,
      identity = settled.value == chosen,
      attempts = attempts,
    }
  end)()]=])
  eq(result.has_error, false)
  eq(result.error, nil)
  eq(result.identity, true)
  eq(result.attempts, { { url = "http://newest", password = "new-pass" } })
end

T["find reports the last registration error when all attempts fail"] = function()
  local result = child.lua_get([=[(function()
    local Promise = require("opencode.promise")
    local dir = disc.state_dir()
    disc.write(dir, "service-old.json", { url = "http://older" }, 1000)
    disc.write(dir, "service-new.json", { url = "http://newest" }, 2000)
    local attempts = {}
    package.loaded["opencode.server"] = {
      new = function(url)
        table.insert(attempts, url)
        return Promise.reject("down " .. url)
      end,
    }
    local settled = disc.settle(require("opencode.server.discovery").find())
    return { has_value = settled.value ~= nil, error = settled.error, attempts = attempts }
  end)()]=])
  eq(result.has_value, false)
  eq(result.error, "Failed to connect to OpenCode server registered at http://older: down http://older")
  eq(result.attempts, { "http://newest", "http://older" })
end

T["scan reports the state directory and registration metadata"] = function()
  local result = child.lua_get([=[(function()
    local dir = disc.state_dir()
    disc.write(dir, "service.json", { url = "http://default", password = "p", pid = 123, version = "2.6.4" }, 1000)
    disc.write(dir, "service-prod.json", { url = "http://prod" }, 2000)
    local scan = require("opencode.server.discovery").scan()
    return {
      state_dir = scan.state_dir,
      registrations = scan.registrations,
      invalid = scan.invalid,
      expected_dir = dir,
    }
  end)()]=])
  eq(result.state_dir, result.expected_dir)
  eq(result.invalid, {})
  eq(#result.registrations, 2)
  eq(result.registrations[1].name, "service-prod.json")
  eq(result.registrations[1].url, "http://prod")
  eq(result.registrations[1].path, vim.fs.joinpath(result.expected_dir, "service-prod.json"))
  eq(result.registrations[2].name, "service.json")
  eq(result.registrations[2].version, "2.6.4")
  eq(result.registrations[2].pid, 123)
end

T["scan reports invalid registration files with reasons"] = function()
  local result = child.lua_get([=[(function()
    local dir = disc.state_dir()
    disc.write(dir, "service-bad.json", "{ not json", 1000)
    disc.write(dir, "service-empty.json", "", 1000)
    disc.write(dir, "service-missing-url.json", { password = "x" }, 1000)
    disc.write(dir, "service-good.json", { url = "http://ok" }, 1000)
    local scan = require("opencode.server.discovery").scan()
    local invalid = {}
    for _, item in ipairs(scan.invalid) do
      table.insert(invalid, { name = item.name, reason = item.reason })
    end
    return { registrations = scan.registrations, invalid = invalid }
  end)()]=])
  eq(#result.registrations, 1)
  eq(result.registrations[1].name, "service-good.json")
  eq(result.invalid, {
    { name = "service-bad.json", reason = "invalid JSON" },
    { name = "service-empty.json", reason = "empty" },
    { name = "service-missing-url.json", reason = "missing string `url`" },
  })
end

T["scan drops null and wrong-type optional metadata"] = function()
  local result = child.lua_get([=[(function()
    local dir = disc.state_dir()
    disc.write(dir, "service-null.json", '{"url":"http://null","password":null,"pid":null,"version":null}', 2000)
    disc.write(dir, "service-wrong.json", '{"url":"http://wrong","password":123,"pid":"123","version":2}', 1000)
    local scan = require("opencode.server.discovery").scan()
    return { registrations = scan.registrations }
  end)()]=])
  eq(#result.registrations, 2)
  eq(result.registrations[1].url, "http://null")
  eq(result.registrations[1].password, nil)
  eq(result.registrations[1].pid, nil)
  eq(result.registrations[1].version, nil)
  eq(result.registrations[2].url, "http://wrong")
  eq(result.registrations[2].password, nil)
  eq(result.registrations[2].pid, nil)
  eq(result.registrations[2].version, nil)
end

return T
