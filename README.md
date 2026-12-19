# opencode.nvim

Neovim plugin that bridges Neovim and [OpenCode](https://opencode.ai/) with standard editor primitives.

https://github.com/user-attachments/assets/e85e021c-fa8f-466e-830c-c667b28f611e

## ⭐ Motivation

AI works best at small, focused scopes — as a pair programmer with the human driving. You stay in control, craft the code that matters, and keep your skills sharp. opencode.nvim just provides the context and connection to make that pairing seamless.

Rather than introduce yet another interaction model, opencode.nvim leverages OpenCode's existing TUI and API via standard Neovim interfaces. You keep your environment, your config, your flow.

For me, the best tools are the ones that "just work." opencode.nvim is designed to be one of them.

## ✨ Features

- Mention exact file and line ranges in the connected OpenCode TUI prompt
- Use standard Neovim operators and visual selections (`go{motion}`, `goo`)
- Attach to OpenCode's SSE stream and reload edited buffers automatically
- Create an `OpenCode (turn HH:MM:SS)` quickfix list with each edited hunk after a turn, opening it once by default
- Forward OpenCode events as Neovim autocmds
- Show connection and session status in the statusline

## 📦 Setup

[vim.pack](https://neovim.io/doc/user/pack/#vim.pack) (recommended)

```lua
vim.pack.add({
  {
    src = "https://github.com/nickjvandyke/opencode.nvim",
    -- Defaults to "main", supporting OpenCode v2.
    -- Uncomment to pull the latest stable release, supporting OpenCode v1.
    -- version = vim.version.range("*"),
  },
})

---@type opencode.Opts
vim.g.opencode_opts = {
  -- Your configuration, if any; goto definition on the type for details
}

-- Recommended/example keymaps
vim.keymap.set({ "n", "x" }, "go",  function() return require("opencode").operator() end,         { desc = "Mention motion to OpenCode", expr = true })
vim.keymap.set("n",          "goo", function() return require("opencode").operator() .. "_" end,  { desc = "Mention line to OpenCode", expr = true })
```

<details>
<summary><a href="https://github.com/folke/lazy.nvim">lazy.nvim</a></summary>

```lua
{
  "nickjvandyke/opencode.nvim",
  -- Defaults to "main", supporting OpenCode v2.
  -- Uncomment to pull the latest stable release, supporting OpenCode v1.
  -- version = "*",
  config = function()
    ---@type opencode.Opts
    vim.g.opencode_opts = {
      -- Your configuration, if any; goto definition on the type for details
    }

    -- Recommended/example keymaps
    vim.keymap.set({ "n", "x" }, "go",  function() return require("opencode").operator() end,         { desc = "Mention motion to OpenCode", expr = true })
    vim.keymap.set("n",          "goo", function() return require("opencode").operator() .. "_" end,  { desc = "Mention line to OpenCode", expr = true })
  end,
}
```

</details>

<details>
<summary><a href="https://github.com/nix-community/nixvim">nixvim</a></summary>

```nix
programs.nixvim = {
  extraPlugins = [
    pkgs.vimPlugins.opencode-nvim
  ];
};
```

</details>

### Integrations

The below examples are specific, but generalize to other plugins.

<details>
<summary><a href="https://github.com/folke/snacks.nvim/blob/main/docs/terminal.md">snacks.terminal</a> (TUI)</summary>

```lua
local opencode_cmd = 'opencode'
---@type snacks.terminal.Opts
local snacks_terminal_opts = {
  win = {
    position = 'right',
    enter = false,
  },
}

-- If you use <leader> here, remove 't' — otherwise Neovim will add input delay to your <leader> when typing in the terminal to watch for the mapping.
vim.keymap.set({ 'n', 't' }, '<C-.>', function()
  require('snacks.terminal').toggle(opencode_cmd, snacks_terminal_opts)
end, { desc = 'Toggle OpenCode' })

-- Optionally show the terminal when OpenCode starts executing
vim.api.nvim_create_autocmd('User', {
  pattern = { 'OpencodeEvent:session.execution.started' },
  callback = function()
    local win = require('snacks.terminal').get(opencode_cmd, { create = false })
    if win then
      win:show()
    end
  end,
})
```

</details>

<details>
<summary><a href="https://github.com/nvim-lualine/lualine.nvim">lualine.nvim</a> (Statusline)</summary>

```lua
require("lualine").setup({
  sections = {
    lualine_z = {
      {
        -- Show the currently connected server and its status
        require("opencode").statusline,
      },
    },
  },
})
```

</details>

> [!TIP]
> Run `:checkhealth opencode` after setup.

## ⚙️ Configuration

opencode.nvim provides a reliable default experience — see all available options and their defaults [here](./lua/opencode/config.lua).

### Server

Run `opencode` and opencode.nvim discovers its background daemon automatically. opencode.nvim never starts OpenCode; start `opencode` yourself.

The editor WebSocket server starts on plugin load and binds `CLAUDE_CODE_SSE_PORT`, then `OPENCODE_EDITOR_SSE_PORT`, else a random localhost port. SSE attaches when a TUI sends `initialize`, disconnects when the last TUI WebSocket client disconnects, and retries once per second for up to 10 attempts after connection loss.

## 🚀 Usage

### Mention — `require("opencode").mention(...)`

```lua
require("opencode").mention(path)           -- whole file
require("opencode").mention(path, from, to) -- explicit line range
```

The file must exist on disk; line counts come from the file, not modified buffers. `mention(path)` sends `1..#lines`. Explicit ranges require positive integer bounds: reversed bounds swap, and bounds past EOF clamp to the last line. Malformed paths or ranges fail immediately with a notification. Use `operator()` for the current selection or cursor line.

The IDE protocol requires a line range, so a whole-file mention renders as `@path#1-N` in the prompt.

Sends an `at_mentioned` notification to the connected OpenCode TUI prompt. A TUI must be connected; otherwise the mention fails immediately and notifies with the cause.

### Operator — `require("opencode").operator()`

Mentions the lines covered by an operator motion or visual range, supporting dot-repeat (`go{motion}`, `goo`).

## 👀 Events

opencode.nvim forwards the connected OpenCode's Server-Sent-Events as an `OpencodeEvent` autocmd:

```lua
-- Handle OpenCode events
vim.api.nvim_create_autocmd("User", {
  pattern = "OpencodeEvent:*", -- Optionally filter event types
  callback = function(args)
    ---@type opencode.server.Event
    local event = args.data.event
    ---@type string
    local url = args.data.url

    -- See the available event types and their data
    vim.notify(vim.inspect(event))
    -- Do something useful
    if event.type == "session.execution.succeeded" then
      vim.notify("OpenCode finished: " .. event.data.sessionID)
    end
  end,
})
```

> [!NOTE]
> Events are scoped to Neovim's workspace (cwd, git root, and linked worktrees): opencode.nvim drops events whose `location.directory` (or absolute `data.file` when no location is present) is outside it. Events without directory information pass through. Event payloads are passed through from the OpenCode as-is and follow its schema. They may change with OpenCode releases, so treat them as best-effort rather than a stable API contract.

### Edits

When the connected OpenCode edits a file, opencode.nvim reloads the corresponding buffer in real-time. `vim.o.autoread = true` is set automatically to enable this unless you've explicitly configured it. Disable reloading with `reload.enabled = false`.

### Quickfix

When a turn finishes (`session.execution.succeeded`, `session.execution.failed`, or `session.execution.interrupted`), opencode.nvim fetches the latest turn diff with bounded hunk context and creates a new `OpenCode (turn HH:MM:SS)` quickfix list with one entry per hunk at its new line numbers. Navigate hunks with standard quickfix mappings (`]q`/`[q`, `:copen`) and inspect changes with your inline diff plugin. Binary files and deleted hunks without jumpable lines are skipped. Disable the lists with `quickfix.enabled = false`.

Recent turn lists stay on Neovim's quickfix stack alongside your own lists until evicted by `'chistory'` (default 10). Browse them with `:colder`, `:cnewer`, and `:chistory`. Control the quickfix window with `quickfix.open`:

- `"first"` (default): open once on the first turn of the Neovim session and keep focus where it was.
- `"always"`: open on every turn and keep focus where it was.
- `"never"`: create lists without opening the window.

When your own lists interleave, jump directly between turns by title:

```lua
local function jump_turn(step)
  local id = vim.fn.getqflist({ id = 0 }).id
  local nr = vim.fn.getqflist({ id = id, nr = 1 }).nr
  local last = vim.fn.getqflist({ nr = "$" }).nr
  local target = nr + step
  while target >= 1 and target <= last do
    local title = vim.fn.getqflist({ nr = target, title = 1 }).title
    if title and title:match("^OpenCode %(turn ") then
      vim.cmd(("c%s %d"):format(step > 0 and "newer" or "older", math.abs(target - nr)))
      return
    end
    target = target + step
  end
end
vim.keymap.set("n", "[Q", function() jump_turn(-1) end, { desc = "Older OpenCode turn" })
vim.keymap.set("n", "]Q", function() jump_turn(1) end, { desc = "Newer OpenCode turn" })
```
