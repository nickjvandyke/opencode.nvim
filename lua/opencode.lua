---opencode.nvim public API.
local M = {}

---@param err? string
local function on_error(err)
  if err then
    vim.notify(err, vim.log.levels.ERROR, { title = "opencode" })
  end
end

---Input a prompt for OpenCode.
---
--- - Passes the text to `prompt()`.
--- - Press `<Up>` to browse recent asks.
--- - Highlights and completes contexts.
---   - Press `<Tab>` to trigger built-in completion.
---   - Provided by in-process LSP when using [snacks.input](https://github.com/folke/snacks.nvim/blob/main/docs/input.md).
---
---@param default? string Text to pre-fill the input with.
function M.ask(default)
  local context = require("opencode.context").new()
  require("opencode.server.discovery")
    .get()
    :next(function(server)
      context.server = server
      return require("opencode.ui.ask").ask(default, context):next(function(input)
        return require("opencode.api.prompt").prompt(input, context)
      end)
    end)
    :catch(function(err)
      context:resume()
      on_error(err)
    end)
end

---Select from all opencode.nvim functionality.
---
---Highlights and previews items when using [snacks.picker](https://github.com/folke/snacks.nvim/blob/main/docs/picker.md).
---
---@param opts? opencode.select.Opts Override configured options for this call.
function M.select(opts)
  local context = require("opencode.context").new()
  require("opencode.server.discovery")
    .get()
    :next(function(server)
      context.server = server
      return require("opencode.ui.select").select(context, opts)
    end)
    :catch(function(err)
      context:resume()
      on_error(err)
    end)
end

M.statusline = require("opencode.events.status").statusline

---Mention a whole file or an explicit line range.
---
---```lua
---require("opencode").mention("lua/opencode.lua")
---require("opencode").mention("lua/opencode.lua", 10, 20)
---```
---
---@param path string File path with a backing file.
---@param from? integer Start line (1-based). Omit with `to` for the whole file.
---@param to? integer End line (1-based, inclusive). Omit with `from` for the whole file.
---@return opencode.Mention? mention Mention payload, or nil on failure; notifies.
function M.mention(path, from, to)
  return require("opencode.mention").mention(path, from, to)
end

---Prompt OpenCode.
---
---Targets the most recently updated session for Neovim's directory.
---Injects configured contexts.
---Trailing "..." opens in `ask()`.
---
---@param prompt string
function M.prompt(prompt)
  local context = require("opencode.context").new()
  require("opencode.server.discovery")
    .get()
    :next(function(server)
      context.server = server
      return require("opencode.api.prompt").prompt(prompt, context)
    end)
    :catch(function(err)
      context:resume()
      on_error(err)
    end)
end

---Run a registered OpenCode [command](https://opencode.ai/v2/docs/commands/).
---Targets the most recently updated session for Neovim's directory.
---
---@param command string
---@param text? string Arguments for the command.
function M.command(command, text)
  require("opencode.server.discovery")
    .get()
    :next(function(server)
      return require("opencode.api.command").command(command, text or "", server)
    end)
    :catch(on_error)
end

---Mention the lines covered by an operator motion or visual range.
---
---```lua
---vim.keymap.set({ "n", "x" }, "go", require("opencode").operator, { expr = true })
---vim.keymap.set("n", "goo", function()
---  return require("opencode").operator() .. "_"
---end, { expr = true })
---```
---
---Returns `"g@"` for an expression mapping; supports dot-repeat.
---@return string
function M.operator()
  _G.opencode_mention_operator = function(_kind) ---@param _kind "char" | "line" | "block"
    local buf = vim.api.nvim_get_current_buf()
    local path = vim.api.nvim_buf_get_name(buf)
    if path == "" or vim.bo[buf].buftype ~= "" then
      vim.notify("Current buffer is not a file.", vim.log.levels.ERROR, { title = "opencode" })
      return
    end
    local from = vim.api.nvim_buf_get_mark(buf, "[")[1]
    local to = vim.api.nvim_buf_get_mark(buf, "]")[1]
    require("opencode.mention").mention(path, from, to)
  end

  vim.o.operatorfunc = "v:lua.opencode_mention_operator"
  return "g@"
end

M.format = require("opencode.context").format

return M
