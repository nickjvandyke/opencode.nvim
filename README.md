# opencode.nvim

Neovim plugin that bridges Neovim and [OpenCode](https://opencode.ai/) with standard editor primitives. Push exact locations to OpenCode using Neovim motions, and pull OpenCode's edits back into Neovim's quickfix list for non-blocking review. It composes with the navigation and diff tools you already use, so you keep your environment, your config, and your flow.

Hand-crafted, artisanal code stays first-class, whether for the result or for the love of the game.

## 📦 Setup

Requires Neovim 0.12+, [`opencode`](https://opencode.ai/) v2+, and `curl`.

[vim.pack](https://neovim.io/doc/user/pack/#vim.pack) (recommended)

```lua
vim.pack.add({
  { src = "https://github.com/nickjvandyke/opencode.nvim" },
})

---Default configuration; override only what you change.
---@type opencode.Opts
vim.g.opencode_opts = {
  reload = {
    enabled = true,
  },
  quickfix = {
    enabled = true,
    open = "first",
    highlight = true,
    height = false,
    border = false,
    close_entry = false,
    keymap_hint = false,
  },
}

-- Recommended keymaps.
-- See Features section for additional recipes.
vim.keymap.set({ "n" },      "goo", function() return require("opencode").operator() .. "_" end, { desc = "Mention line to OpenCode",  expr = true })
vim.keymap.set({ "n", "x" }, "go",  function() return require("opencode").operator() end,        { desc = "Mention range to OpenCode", expr = true })
```

<details>
<summary><a href="https://github.com/folke/lazy.nvim">lazy.nvim</a></summary>

```lua
{
  "nickjvandyke/opencode.nvim",
  config = function()
    ---Default configuration; override only what you change.
    ---@type opencode.Opts
    vim.g.opencode_opts = {
      reload = {
        enabled = true,
      },
      quickfix = {
        enabled = true,
        open = "first",
      },
    }

    -- Recommended keymaps.
    -- See Features section for additional recipes.
    vim.keymap.set({ "n" },      "goo", function() return require("opencode").operator() .. "_" end, { desc = "Mention line to OpenCode",  expr = true })
    vim.keymap.set({ "n", "x" }, "go",  function() return require("opencode").operator() end,        { desc = "Mention range to OpenCode", expr = true })
  end,
}
```

</details>

> [!TIP]
> Run `:checkhealth opencode` for troubleshooting.

## ✨ Features

First, start Neovim and `opencode` in the same project; they automatically connect within ten seconds.

Then, try the core loop:

1. Mention a line with `goo`, a visual selection with `go`, or a motion with `go{motion}` (when using the recommended keymaps).
2. Prompt OpenCode in its TUI.
3. Review the turn: unmodified buffers reload, and `]q`/`[q` jumps between hunks in quickfix.

### Mention

The recommended keymaps use `require("opencode").operator()` to mention the lines of a motion or visual selection. To mention a file or optional line range programmatically, call `require("opencode").mention(path, from, to)`.

OpenCode reads mentioned files from disk, so save new or modified buffers first. Each mention goes to every OpenCode TUI connected to the same project.

<details>
<summary>Mention the current file with a keymap</summary>

```lua
vim.keymap.set("n", "<leader>go", function()
  local path = vim.api.nvim_buf_get_name(0)
  if path ~= "" then
    require("opencode").mention(path)
  end
end, { desc = "Mention current file to OpenCode" })
```

</details>

<details>
<summary><a href="https://github.com/folke/snacks.nvim/blob/main/docs/picker.md">snacks.picker</a> (mention selected items)</summary>

```lua
require("snacks").setup({
  picker = {
    win = {
      input = {
        keys = {
          ["<a-o>"] = { "opencode_mention", mode = { "n", "i" } },
        },
      },
    },
    actions = {
      opencode_mention = function(picker) ---@param picker snacks.Picker
        for _, item in ipairs(picker:selected({ fallback = true })) do
          if item.file then
            local from = item.pos and item.pos[1]
            if from then
              require("opencode").mention(item.file, from, (item.end_pos and item.end_pos[1]) or from)
            else
              require("opencode").mention(item.file)
            end
          end
        end
      end,
    },
  },
})
```

</details>

### Reload

Unmodified buffers reload when OpenCode edits their files. This depends on `vim.o.autoread` (enabled by default in Neovim 0.13+; set `vim.o.autoread = true` on 0.12). Disable with `vim.g.opencode_opts.reload.enabled = false`.

### Quickfix

After a turn with reviewable edits, `opencode.nvim` creates a new `OpenCode (turn HH:MM:SS)` quickfix list with one entry per edited hunk. Navigate hunks with `]q`/`[q` and `:copen`, and browse older turns with `:colder`, `:cnewer`, and `:chistory`. The lists are standard quickfix, so tools like [quicker.nvim](https://github.com/stevearc/quicker.nvim) work with them. Inspect changes with your preferred diff plugin, such as [mini.diff](https://github.com/echasnovski/mini.diff).

Disable the lists with `vim.g.opencode_opts.quickfix.enabled = false`. Control the quickfix window with `vim.g.opencode_opts.quickfix.open`: `"first"` (default) opens it on the first turn, `"always"` opens it every turn, and `"never"` leaves it closed.

Jumping to a hunk previews and highlights it in the buffer (added lines green, deleted lines red virtual lines, changed characters emphasized) and reveals off-screen hunks. Select with `<CR>` in the quickfix window to keep the highlight while reviewing. This and the window presentation can be tuned:

```lua
vim.g.opencode_opts = {
  quickfix = {
    highlight = true, -- preview and highlight hunks
    height = false, -- false = Neovim default, "fit" = fit list up to 10 entries, or fixed integer
    border = false, -- bordered title bar with the turn time
    keymap_hint = false, -- show the detected quickfix toggle mapping in the border
    close_entry = false, -- append a final entry that closes the quickfix window
  },
}
```

### Statusline

`require("opencode").statusline()` returns the connection and session status.

<details>
<summary><a href="https://github.com/nvim-lualine/lualine.nvim">lualine.nvim</a> (statusline)</summary>

```lua
require("lualine").setup({
  sections = {
    lualine_z = {
      {
        require("opencode").statusline,
      },
    },
  },
})
```

</details>

### Events

OpenCode's Server-Sent-Events are forwarded as `OpencodeEvent` autocmds:

```lua
-- Handle OpenCode events
vim.api.nvim_create_autocmd("User", {
  pattern = "OpencodeEvent:*", -- Optionally filter event types
  callback = function(args)
    ---@type opencode.server.EventPayload
    local payload = args.data
    local event = payload.event

    -- See the available event types and their data
    vim.notify(vim.inspect(event))
    -- Do something useful
    if event.type == "session.execution.succeeded" then
      -- Narrow only inside a known-event guard
      ---@cast event opencode.server.KnownEvent
      vim.notify("OpenCode finished: " .. event.data.sessionID)
    end
  end,
})
```

> [!NOTE]
> Events are scoped to Neovim's current project. Payloads follow OpenCode's schema and may change between its releases.

<details>
<summary><a href="https://github.com/folke/snacks.nvim/blob/main/docs/terminal.md">snacks.terminal</a> (show an embedded TUI when a turn starts)</summary>

```lua
local opencode_cmd = "opencode"
---@type snacks.terminal.Opts
local snacks_terminal_opts = {
  win = {
    position = "right",
    enter = false,
  },
}

-- If you use <leader> here, remove "t" — otherwise Neovim will add input delay to your <leader> when typing in the terminal to watch for the mapping.
vim.keymap.set({ "n", "t" }, "<C-.>", function()
  require("snacks.terminal").toggle(opencode_cmd, snacks_terminal_opts)
end, { desc = "Toggle OpenCode" })

vim.api.nvim_create_autocmd("User", {
  pattern = { "OpencodeEvent:session.execution.started" },
  callback = function()
    local win = require("snacks.terminal").get(opencode_cmd, { create = false })
    if win then
      win:show()
    end
  end,
})
```

</details>
