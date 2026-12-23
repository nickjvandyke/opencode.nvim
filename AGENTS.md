# opencode.nvim — agent guide

## What it is

A Neovim Lua plugin that bridges Neovim and the `opencode` CLI (external binary). It pushes file/range mentions into the connected OpenCode TUI prompt through the IDE WebSocket protocol and subscribes to OpenCode's SSE stream for buffer reloads, status, and events. It never starts OpenCode.

## Entrypoints

- **Public API**: `lua/opencode.lua` — exports `mention()`, `operator()`, `statusline`
- **Config**: `vim.g.opencode_opts` global (not a `setup()` call); merged with defaults from `lua/opencode/config.lua`
- **Plugin files**: `plugin/editor.lua` starts the editor WebSocket server, updates the lock on `DirChanged`, attaches SSE on TUI `initialize`, disconnects SSE when the last TUI client disconnects, retries on `VimResume`, and cleans up on `VimLeavePre`; `plugin/reload.lua`, `plugin/status.lua`, and `plugin/quickfix.lua` register the `OpencodeReload`, `OpencodeStatus`, and `OpencodeQuickfix` autocmd groups

## Config

- Config is passed via `vim.g.opencode_opts` for simpler UX and faster startup (see `lua/opencode/config.lua:15`)
- Reload relies on `vim.o.autoread`, which defaults to `true` in Neovim 0.13; the plugin warns when `autoread` is off (older Neovim defaults it to `false`)
- `quickfix.enabled = true` (the default) creates a fresh `OpenCode (turn HH:MM:SS)` list per turn; `quickfix.open = "first"` (default; `"always"` or `"never"`) controls auto-opening the quickfix window, and `"first"` counts an already-open window as opened; auto-open restores focus and terminal mode

## Dependencies

- **Required**: `opencode` CLI, `curl`
- **Auto-discovery**: reads OpenCode's background service registration (`service.json`, or `service-<channel>.json` for other channels) from its state directory
- No optional Lua dependencies beyond Neovim itself

## Verification commands

```bash
# Type-check
scripts/check.sh

# Format check
stylua --check .

# Format in place
stylua .

# Tests
nvim --headless --noplugin -u ./scripts/minimal_init.lua -c "luafile scripts/run_tests.lua"
```

## CI

- **`.github/workflows/ci.yml`**: three jobs on PRs to main and via `workflow_call` — `stylua` runs `stylua --check .`, `lua-ls` runs LuaLS diagnostics, `tests` runs the headless `mini.test` suite
- **`.github/workflows/release.yml`**: automated releases via release-please (non-fork, main branch only)

## Testing

- Tests use `mini.test` from `deps/mini.test` (gitignored; `scripts/minimal_init.lua` clones it on first run). Test files live in `tests/test_*.lua`. Run tests from the repository root with `nvim --headless --noplugin -u ./scripts/minimal_init.lua -c "luafile scripts/run_tests.lua"`.
- Pure-logic tests run in-process; any spec that stubs modules or touches editor state uses `MiniTest.new_child_neovim()`. Live TUI/daemon behavior is manual via `:checkhealth opencode`

## Code style

- Do not use top-level `require()` calls in runtime/plugin modules; inline requires inside the functions that use them so loading a module does not eagerly load unused dependencies.
- `plugin/editor.lua` must not perform eager requires at plugin load; schedule startup work and require modules inside callbacks.

## Formatting (StyLua)

- `column_width = 120`, `indent_width = 2`, spaces, double quotes, no call parentheses
- File: `.stylua.toml`

## Type-checking (LuaLS)

- Config: `.luarc.json`
- Runtime: `LuaJIT`

## Architecture notes

- **Async**: custom Promise implementation in `lua/opencode/promise.lua` (fork of `promise.nvim`)
- **Editor WebSocket server** (`lua/opencode/editor/`): pure Lua WebSocket + `vim.uv` TCP on localhost, SHA-1 handshake, auth via `x-claude-code-ide-authorization`; writes `~/.claude/ide/<port>.lock` (mode `0600`, directory `0700`) with cwd and its worktree root in `workspaceFolders` (never linked worktrees). Binds `CLAUDE_CODE_SSE_PORT`, then `OPENCODE_EDITOR_SSE_PORT`, else a random port. MCP JSON-RPC replies to `initialize` with `protocolVersion = "2025-11-25"` and `serverInfo`; broadcasts `at_mentioned` notifications.
- **Mentions** (`lua/opencode/mention.lua`): `mention(path)` sends `1..line_count` from the file on disk; `mention(path, from, to)` validates a readable file and positive integer bounds, swaps reversed bounds, and clamps bounds past EOF to the disk line count. Malformed paths and ranges fail fast. No current-buffer or loaded-buffer resolution; sends directly when a TUI client is connected and fails immediately with the cause when none is connected. No send queue or delay. Broadcasts to all connected TUI clients; the protocol has no per-client target or directory metadata.
- **Operator**: `operator()` reads the current buffer path and `[`/`]` marks, skips non-file buffers, calls `mention(path, from, to)`, sets `operatorfunc`, and uses `g@` for range + dot-repeat support (`go{motion}`, `goo`).
- **Server discovery flow** (`lua/opencode/server/discovery.lua`): OpenCode background service registrations (`service.json` or `service-<channel>.json`, URL + password; newest first). Attach-only; no process launching or polling.
- **SSE connection** (`lua/opencode/server/connection.lua`, `retry.lua`): one subscription to `/api/event`, attached on TUI `initialize` and detached when the last TUI editor WebSocket client disconnects; owns the active server, stream job, heartbeat deadline, and reconnect state; retries once per second for up to 10 attempts with re-discovery, fresh budget on handshake/`VimResume`/success, cancelled on explicit disconnect/last client disconnect/`VimLeavePre`.
- **OpenCode v2 API** (`lua/opencode/server/init.lua`): HTTP API under `/api/*`, basic auth user `opencode`, password from the service registration. Requests carry `x-opencode-directory: <nvim cwd>` unless `opts.directory` overrides it. `get_diff(session_id, opts)` fetches the latest turn diff from `/api/session/<sessionID>/diff?context=3`. Prompts and session targeting stay in the TUI.
- **Events**: SSE payloads dispatched as `OpencodeEvent:<type>` User autocmds by `connection.lua`. Events are scoped to the editor's current checkout (cwd and its worktree root, never linked worktrees): events carrying `location.directory`, or an absolute `data.file` without a location, pass only when inside a workspace folder; events without directory information always pass. OpenCode v2 events are shaped `{ id, type, data }`.
- **Turn quickfix** (`lua/opencode/quickfix.lua`): on `session.execution.succeeded`, `session.execution.failed`, or `session.execution.interrupted`, fetches the latest turn diff using `event.location.directory` (fallback `getcwd()`) for the request header, resolves diff paths from the git worktree root when present, parses hunk headers into one item per hunk with per-hunk `[+a -d]` counts and the line at the jump position as text (heading or counts fallback, no raw `@@` header), skips binary files and non-jumpable deleted hunks, and creates a new `OpenCode (turn HH:MM:SS)` list per turn. Older turn lists stay on Neovim's quickfix stack until native `'chistory'` eviction (no per-list delete API). Zero-hunk turns leave the stack untouched. Auto-open honors `quickfix.open` (`"first" | "always" | "never"`): skips when a quickfix window is already open in any tabpage, restores the origin window, and resumes terminal mode when the origin was in terminal mode.
- **Statusline** (`lua/opencode/status.lua`): tracks per-session status in a `statuses[sessionID]` map (`"busy" | "error" | "idle"`) from the `session.execution.*` lifecycle, `session.retry.scheduled`, `session.deleted`, and `session.archived`; clears on server dispose/disconnect. Resolves `busy` > `error` > `idle` (when `connection.current()` exists) > disconnected. Always active while linked.
- **Integration policy**: code that bridges another tool _to_ opencode.nvim (e.g. terminal toggle, statusline integration) belongs in README recipes. Named contexts, pickers, and attachments are not core.

## Project vision

See [CONTRIBUTING.md](./CONTRIBUTING.md) for project guidelines, priorities, and maintenance philosophy. When in doubt, follow the patterns already in the codebase.
