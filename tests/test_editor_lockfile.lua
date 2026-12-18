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

T["contains matches listed folders and subdirectories only"] = function()
  local result = child.lua_get([=[(function()
    local root = vim.fn.tempname()
    local repo = vim.fs.joinpath(root, "repo")
    local worktree = vim.fs.joinpath(root, "repo-wt")
    local sibling = vim.fs.joinpath(root, "repo-other")
    local sub = vim.fs.joinpath(repo, "src", "nested")
    vim.fn.mkdir(sub, "p")
    vim.fn.mkdir(worktree, "p")
    vim.fn.mkdir(sibling, "p")
    local lockfile = require("opencode.editor.lockfile")
    local folders = { repo, worktree }
    return {
      exact = lockfile.contains(folders, repo),
      trailing_slash = lockfile.contains(folders, repo .. "/"),
      subdirectory = lockfile.contains(folders, sub),
      worktree = lockfile.contains(folders, vim.fs.joinpath(worktree, "file.lua")),
      sibling = lockfile.contains(folders, sibling),
      sibling_file = lockfile.contains(folders, vim.fs.joinpath(sibling, "file.lua")),
      dotdot_inside = lockfile.contains(folders, repo .. "/src/../src/nested"),
      dotdot_outside = lockfile.contains(folders, repo .. "/missing/../../repo-other/file.lua"),
      unrelated = lockfile.contains(folders, vim.fs.joinpath(root, "elsewhere")),
      empty = lockfile.contains({}, repo),
    }
  end)()]=])
  eq(result, {
    exact = true,
    trailing_slash = true,
    subdirectory = true,
    worktree = true,
    sibling = false,
    sibling_file = false,
    dotdot_inside = true,
    dotdot_outside = false,
    unrelated = false,
    empty = false,
  })
end

T["contains resolves symlinks and rejects escapes"] = function()
  local result = child.lua_get([=[(function()
    local root = vim.fn.tempname()
    local repo = vim.fs.joinpath(root, "repo")
    local sibling = vim.fs.joinpath(root, "repo-other")
    vim.fn.mkdir(repo, "p")
    vim.fn.mkdir(sibling, "p")
    local link = vim.fs.joinpath(root, "repo-link")
    local escape = vim.fs.joinpath(repo, "escape")
    assert(vim.uv.fs_symlink(repo, link, { dir = true }))
    assert(vim.uv.fs_symlink(sibling, escape, { dir = true }))
    local lockfile = require("opencode.editor.lockfile")
    local folders = { repo }
    return {
      inside = lockfile.contains(folders, vim.fs.joinpath(link, "file.lua")),
      escape = lockfile.contains(folders, vim.fs.joinpath(escape, "file.lua")),
      target = lockfile.contains(folders, vim.fs.joinpath(sibling, "file.lua")),
    }
  end)()]=])
  eq(result, {
    inside = true,
    escape = false,
    target = false,
  })
end

T["contains rejects invalid paths and supports the filesystem root"] = function()
  local result = child.lua_get([=[(function()
    local root = vim.fn.tempname()
    local repo = vim.fs.joinpath(root, "repo")
    vim.fn.mkdir(repo, "p")
    local lockfile = require("opencode.editor.lockfile")
    return {
      empty_path = lockfile.contains({ repo }, ""),
      nil_path = lockfile.contains({ repo }, nil),
      nil_folders = lockfile.contains(nil, repo),
      root_folder = lockfile.contains({ "/" }, "/some/where"),
      backslash_child = lockfile.contains({ repo }, repo .. "\\file.lua"),
    }
  end)()]=])
  eq(result, {
    empty_path = false,
    nil_path = false,
    nil_folders = false,
    root_folder = true,
    backslash_child = true,
  })
end

T["write creates the lock directory with private permissions and JSON payload"] = function()
  local result = child.lua_get([=[(function()
    local home = vim.fn.tempname()
    vim.uv.os_homedir = function()
      return home
    end
    local lockfile = require("opencode.editor.lockfile")
    local path = lockfile.write(4242, {
      workspace_folders = { "/repo", "/worktree" },
      auth_token = "secret-token",
    })
    local bit = require("bit")
    local file_stat = vim.uv.fs_stat(path)
    local dir_stat = vim.uv.fs_stat(lockfile.ide_dir())
    local lines = vim.fn.readfile(path)
    return {
      path = path,
      expected_path = lockfile.path(4242),
      ide_dir = lockfile.ide_dir(),
      expected_ide_dir = vim.fs.joinpath(home, ".claude", "ide"),
      file_mode = bit.band(file_stat.mode, 0x1ff),
      dir_mode = bit.band(dir_stat.mode, 0x1ff),
      lock = vim.json.decode(table.concat(lines, "\n")),
      pid = vim.fn.getpid(),
    }
  end)()]=])
  eq(result.path, result.expected_path)
  eq(result.ide_dir, result.expected_ide_dir)
  eq(result.file_mode, 384)
  eq(result.dir_mode, 448)
  eq(result.lock.pid, result.pid)
  eq(result.lock.workspaceFolders, { "/repo", "/worktree" })
  eq(result.lock.ideName, "neovim")
  eq(result.lock.transport, "ws")
  eq(result.lock.authToken, "secret-token")
end

T["remove deletes the lock file and is idempotent"] = function()
  local result = child.lua_get([=[(function()
    local home = vim.fn.tempname()
    vim.uv.os_homedir = function()
      return home
    end
    local lockfile = require("opencode.editor.lockfile")
    local path = lockfile.write(1234, { workspace_folders = {}, auth_token = "token" })
    local before = vim.uv.fs_stat(path) ~= nil
    lockfile.remove(1234)
    local after = vim.uv.fs_stat(path) ~= nil
    local ok = pcall(lockfile.remove, 1234)
    return { before = before, after = after, second_remove_ok = ok }
  end)()]=])
  eq(result.before, true)
  eq(result.after, false)
  eq(result.second_remove_ok, true)
end

T["workspace_folders returns cwd and its worktree root without linked worktrees"] = function()
  local result = child.lua_get([=[(function()
    local root = vim.fn.tempname()
    local repo = vim.fs.joinpath(root, "repo")
    local sub = vim.fs.joinpath(repo, "src", "nested")
    local worktree = vim.fs.joinpath(root, "repo-wt")
    local nested_worktree = vim.fs.joinpath(repo, ".worktrees", "feature")
    local plain = vim.fs.joinpath(root, "plain")
    vim.fn.mkdir(sub, "p")
    vim.fn.mkdir(vim.fs.joinpath(repo, ".git"), "p")
    vim.fn.mkdir(worktree, "p")
    vim.fn.writefile({ "gitdir: " .. vim.fs.joinpath(repo, ".git", "worktrees", "repo-wt") }, vim.fs.joinpath(worktree, ".git"))
    vim.fn.mkdir(nested_worktree, "p")
    vim.fn.writefile(
      { "gitdir: " .. vim.fs.joinpath(repo, ".git", "worktrees", "feature") },
      vim.fs.joinpath(nested_worktree, ".git")
    )
    vim.fn.mkdir(plain, "p")
    local lockfile = require("opencode.editor.lockfile")
    return {
      repo = lockfile.workspace_folders(repo),
      repo_slash = lockfile.workspace_folders(repo .. "/"),
      subdirectory = lockfile.workspace_folders(sub),
      linked_worktree = lockfile.workspace_folders(worktree),
      nested_worktree = lockfile.workspace_folders(nested_worktree),
      plain = lockfile.workspace_folders(plain),
      default_cwd = lockfile.workspace_folders(),
      expected_cwd = lockfile.workspace_folders(vim.fn.getcwd()),
      expected_repo = { vim.fs.normalize(repo) },
      expected_sub = { vim.fs.normalize(sub), vim.fs.normalize(repo) },
      expected_worktree = { vim.fs.normalize(worktree) },
      expected_nested_worktree = { vim.fs.normalize(nested_worktree) },
      expected_plain = { vim.fs.normalize(plain) },
      empty = lockfile.workspace_folders(""),
    }
  end)()]=])
  eq(result.repo, result.expected_repo)
  eq(result.repo_slash, result.expected_repo)
  eq(result.subdirectory, result.expected_sub)
  eq(result.linked_worktree, result.expected_worktree)
  eq(result.nested_worktree, result.expected_nested_worktree)
  eq(result.plain, result.expected_plain)
  eq(result.default_cwd, result.expected_cwd)
  eq(result.empty, {})
end

T["contains excludes nested linked worktrees inside the checkout"] = function()
  local result = child.lua_get([=[(function()
    local root = vim.fn.tempname()
    local repo = vim.fs.joinpath(root, "repo")
    local nested = vim.fs.joinpath(repo, ".worktrees", "feature")
    local sub = vim.fs.joinpath(nested, "src")
    vim.fn.mkdir(vim.fs.joinpath(repo, ".git"), "p")
    vim.fn.mkdir(sub, "p")
    vim.fn.writefile(
      { "gitdir: " .. vim.fs.joinpath(repo, ".git", "worktrees", "feature") },
      vim.fs.joinpath(nested, ".git")
    )
    local lockfile = require("opencode.editor.lockfile")
    local repo_folders = lockfile.workspace_folders(repo)
    local nested_folders = lockfile.workspace_folders(nested)
    return {
      checkout = lockfile.contains(repo_folders, vim.fs.joinpath(repo, "file.lua")),
      nested_root = lockfile.contains(repo_folders, nested),
      nested_file = lockfile.contains(repo_folders, vim.fs.joinpath(sub, "file.lua")),
      own_nested = lockfile.contains(nested_folders, vim.fs.joinpath(sub, "file.lua")),
    }
  end)()]=])
  eq(result, {
    checkout = true,
    nested_root = false,
    nested_file = false,
    own_nested = true,
  })
end

return T
