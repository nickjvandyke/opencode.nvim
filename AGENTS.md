# opencode.nvim — agent guide

## What it is

A Neovim Lua plugin that bridges Neovim and the `opencode` CLI (external binary). It discovers or starts an `opencode` server, communicates via REST + SSE, and provides UI for prompting, context injection, session management, and edit review.

## Entrypoints

- **Public API**: `lua/opencode.lua` — exports `ask()`, `select()`, `prompt()`, `command()`, `operator()`, `format()`, `statusline`
- **Config**: `vim.g.opencode_opts` global (not a `setup()` call); merged with defaults from `lua/opencode/config.lua`
- **Plugin files**: `plugin/editor.lua` starts the editor WebSocket server, updates the lock on `DirChanged`, attaches SSE on TUI `initialize`, disconnects SSE when the last TUI client disconnects, retries on `VimResume`, and cleans up on `VimLeavePre`; `plugin/events/` registers `OpencodeReload` and `OpencodeStatus` autocmd groups

## Config quirks

- Config is passed via `vim.g.opencode_opts` for simpler UX and faster startup (see `lua/opencode/config.lua:6`)
- `snacks.nvim` nested opts go under `ask.snacks` / `select.snacks`, then get merged into the passed options at usage time (`lua/opencode/ui/ask/init.lua`, `lua/opencode/ui/select.lua`)
- `vim.o.autoread` is automatically set to `true` when `events.reload.enabled = true` (the default) unless the user has explicitly configured it
- Neovim doesn't support mixed integer/string keys in `vim.g`, which affects some `snacks.input` options; workaround: modify `require("opencode.config").opts` directly

## Dependencies

- **Required**: `opencode` CLI, `curl`
- **Auto-discovery**: reads OpenCode's background service registration (`service.json`, or `service-<channel>.json` for other channels) from its state directory (unless `server.url` is set)
- **Optional**: `snacks.nvim` (enhances `ask()` with `snacks.input`, `select()` with `snacks.picker`), `blink.cmp` (completion plugin with LSP source)
- No hard Lua dependencies beyond Neovim itself

## Verification commands

```bash
# Type-check (requires neovim + lua-language-server + cloned snacks/blink)
lua-language-server --configpath .luarc.ci.json --check=.

# Format check
stylua --check .

# Format in place
stylua .

# Tests
nvim --headless --noplugin -u ./scripts/minimal_init.lua -c "luafile scripts/run_tests.lua"
```

## CI

- **`.github/workflows/ci.yml`**: three jobs on push/PR to main — `stylua` runs `stylua --check .`, `lua-ls` runs LuaLS diagnostics, `tests` runs the headless `mini.test` suite
- **`.github/workflows/release-please.yml`**: automated releases via release-please (non-fork, main branch only)

## Testing

- Tests use `mini.test` from `deps/mini.test` (gitignored; `scripts/minimal_init.lua` clones it on first run). Test files live in `tests/test_*.lua`. Run tests from the repository root with `nvim --headless --noplugin -u ./scripts/minimal_init.lua -c "luafile scripts/run_tests.lua"`.
- Pure-logic tests run in-process; any spec that stubs modules or touches editor state uses `MiniTest.new_child_neovim()`. Live TUI/daemon behavior is manual via `:checkhealth opencode`

## Formatting (StyLua)

- `column_width = 120`, `indent_width = 2`, spaces, double quotes, no call parentheses
- File: `.stylua.toml`

## Type-checking (LuaLS)

- Config: `.luarc.ci.json`
- Runtime: `LuaJIT`
- Library paths: `/opt/nvim/share/nvim/runtime/lua`, cloned `snacks.nvim` and `blink.cmp`

## Architecture notes

- **Async**: custom Promise implementation in `lua/opencode/promise/init.lua` (fork of `promise.nvim`)
- **Mentions** (`lua/opencode/mention.lua`): `mention(path)` sends `1..line_count` from the file on disk; `mention(path, from, to)` validates a readable file and positive integer bounds, swaps reversed bounds, and clamps bounds past EOF to the disk line count. Malformed paths and ranges fail fast. No current-buffer or loaded-buffer resolution; sends directly when a TUI client is connected and fails immediately with the cause when none is connected. No send queue or delay.
- **Server discovery flow** (`lua/opencode/server/discovery.lua`): connected server → configured URL → OpenCode background service registrations (`service.json` or `service-<channel>.json`, URL + password; each tried newest first) → auto-start + poll (5s timeout)
- **OpenCode v2 API** (`lua/opencode/server/init.lua`): the HTTP API lives under `/api/*` and requires HTTP basic auth. The password comes from the service registration or `opts.server.password`. Requests carry `x-opencode-directory: <nvim cwd>`; the daemon is shared across projects, so `/api/session` is scoped with a `directory` query. Prompts and commands target the most recently updated root session for Neovim's directory (`Server:resolve_session()`), resolved per call and never cached. OpenCode v2 has no TUI-driving or prompt-append API.
- **Discovery vs connection**: server.connect (default true) controls whether the discovered server is automatically subscribed to via SSE. When false, the server is found but not connected.
- **Context system** (`lua/opencode/context/init.lua`): captures buffer/win/cursor/selection before UI opens, renders placeholders (`@this`, `@buffer`, etc.) in prompts
- **Events**: SSE subscribed on `connect()` (`/api/event`), dispatched as `OpencodeEvent:<type>` User autocmds. OpenCode v2 events are shaped `{ id, type, data }`.
- **Edit review**: opens diff in new tab via `:diffpatch`, keymaps `da`/`dr` to accept/reject, `dp`/`do` for per-hunk
- **Ask completion**: in-process LSP server (`lua/opencode/ui/ask/cmp.lua`) providing context placeholder + agent completions
- **Integration policy**: code that bridges another tool _to_ opencode.nvim (e.g. picker send, terminal toggle) belongs in README examples. Code that enhances opencode.nvim's own UI (ask/select with snacks input/picker) stays in the plugin.
- **Operator**: `operator()` reads the current buffer path and `[`/`]` marks, skips non-file buffers, calls `mention(path, from, to)`, sets `operatorfunc`, and uses `g@` for range + dot-repeat support (`go{motion}`, `goo`).
- **Server discovery flow** (`lua/opencode/server/discovery.lua`): configured string URL (authoritative, no fallback) → OpenCode background service registrations (`service.json` or `service-<channel>.json`, URL + password; newest first). Attach-only; no process launching or polling.
- **SSE connection** (`lua/opencode/server/connection.lua`, `retry.lua`): one subscription to `/api/event`, attached on TUI `initialize` and detached when the last TUI editor WebSocket client disconnects; owns the active server, stream job, heartbeat deadline, and reconnect state; retries once per second for up to 10 attempts with re-discovery, fresh budget on handshake/`VimResume`/success, cancelled on explicit disconnect/last client disconnect/`VimLeavePre`.
- **OpenCode v2 API** (`lua/opencode/server/init.lua`): HTTP API under `/api/*`, basic auth user `opencode`, password from service registration or `opts.server.password`. Requests carry `x-opencode-directory: <nvim cwd>`. Prompts and session targeting stay in the TUI.
- **Events**: SSE payloads dispatched as `OpencodeEvent:<type>` User autocmds by `connection.lua`. Events are scoped to the editor's current checkout (cwd and its worktree root, never linked worktrees): events carrying `location.directory`, or an absolute `data.file` without a location, pass only when inside a workspace folder; events without directory information always pass. OpenCode v2 events are shaped `{ id, type, data }`.
- **Integration policy**: code that bridges another tool _to_ opencode.nvim (e.g. picker send, terminal toggle) belongs in README recipes. Named contexts, pickers, and attachments are not core.

## Project vision

See [CONTRIBUTING.md](./CONTRIBUTING.md) for project guidelines, priorities, and maintenance philosophy. When in doubt, follow the patterns already in the codebase.
