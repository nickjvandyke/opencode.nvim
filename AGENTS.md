# opencode.nvim — agent guide

## What it is

A Neovim Lua plugin that bridges Neovim and the `opencode` CLI (external binary). It pushes file/range mentions into the connected OpenCode TUI prompt through the IDE WebSocket protocol and subscribes to OpenCode's SSE stream for buffer reloads, status, and events. It never starts OpenCode.

## Entrypoints

- **Public API**: `lua/opencode.lua` — exports `mention()`, `operator()`, `statusline`
- **Config**: `vim.g.opencode_opts` global (not a `setup()` call); merged with defaults from `lua/opencode/config.lua`
- **Plugin files**: `plugin/editor.lua` starts the editor WebSocket server, updates the lock on `DirChanged`, attaches SSE on TUI `initialize`, disconnects SSE when the last TUI client disconnects, retries on `VimResume`, and cleans up on `VimLeavePre`; `plugin/reload.lua`, `plugin/status.lua`, and `plugin/quickfix.lua` register the `OpencodeReload`, `OpencodeStatus`, and `OpencodeQuickfix` autocmd groups

## Config

- Config is passed via `vim.g.opencode_opts` for simpler UX and faster startup (see `lua/opencode/config.lua:9`)
- `vim.o.autoread` is automatically set to `true` when `reload.enabled = true` (the default) unless the user has explicitly configured it
- `quickfix.enabled = true` (the default) populates the latest-turn hunk list

## Dependencies

- **Required**: `opencode` CLI, `curl`
- **Auto-discovery**: reads OpenCode's background service registration (`service.json`, or `service-<channel>.json` for other channels) from its state directory (unless `server.url` is set)
- No optional Lua dependencies beyond Neovim itself

## Verification commands

```bash
# Type-check
lua-language-server --configpath .luarc.ci.json --check=.

# Format check
stylua --check .

# Format in place
stylua .

# Tests
nvim --headless -l tests/run.lua
```

## CI

- **`.github/workflows/ci.yml`**: three jobs on push/PR to main — `stylua` runs `stylua --check .`, `lua-ls` runs LuaLS diagnostics, `tests` runs the headless Lua test suite
- **`.github/workflows/release-please.yml`**: automated releases via release-please (non-fork, main branch only)

## Testing

- Plain Lua test files under `tests/`, run by `tests/run.lua` with `nvim --headless -l tests/run.lua`
- Pure-logic tests only; live TUI/daemon behavior is manual via `:checkhealth opencode`

## Code style

- Do not use top-level `require()` calls in runtime/plugin modules; inline requires inside the functions that use them so loading a module does not eagerly load unused dependencies.
- `plugin/editor.lua` must not perform eager requires at plugin load; schedule startup work and require modules inside callbacks.

## Formatting (StyLua)

- `column_width = 120`, `indent_width = 2`, spaces, double quotes, no call parentheses
- File: `.stylua.toml`

## Type-checking (LuaLS)

- Config: `.luarc.ci.json`
- Runtime: `LuaJIT`

## Architecture notes

- **Async**: custom Promise implementation in `lua/opencode/promise/init.lua` (fork of `promise.nvim`)
- **Editor WebSocket server** (`lua/opencode/editor/`): pure Lua WebSocket + `vim.uv` TCP on localhost, SHA-1 handshake, auth via `x-claude-code-ide-authorization`; writes `~/.claude/ide/<port>.lock` (mode `0600`, directory `0700`) with cwd, git root, and linked worktrees in `workspaceFolders`. Binds `CLAUDE_CODE_SSE_PORT`, then `OPENCODE_EDITOR_SSE_PORT`, else a random port. MCP JSON-RPC replies to `initialize` with `protocolVersion = "2025-11-25"` and `serverInfo`; broadcasts `at_mentioned` notifications.
- **Mentions** (`lua/opencode/mention.lua`): `mention(path)` sends `1..line_count` from the file on disk; `mention(path, from, to)` validates a readable file and positive integer bounds, swaps reversed bounds, and clamps bounds past EOF to the disk line count. Malformed paths and ranges fail fast. No current-buffer or loaded-buffer resolution; sends directly when a TUI client is connected and fails immediately with the cause when none is connected. No send queue or delay.
- **Operator**: `operator()` reads the current buffer path and `[`/`]` marks, skips non-file buffers, calls `mention(path, from, to)`, sets `operatorfunc`, and uses `g@` for range + dot-repeat support (`go{motion}`, `goo`).
- **Server discovery flow** (`lua/opencode/server/discovery.lua`): configured string URL (authoritative, no fallback) → OpenCode background service registrations (`service.json` or `service-<channel>.json`, URL + password; newest first). Attach-only; no process launching or polling.
- **SSE connection** (`lua/opencode/server/connection.lua`, `retry.lua`): one subscription to `/api/event`, attached on TUI `initialize` and detached when the last TUI editor WebSocket client disconnects; owns the active server, stream job, heartbeat deadline, and reconnect state; retries once per second for up to 10 attempts with re-discovery, fresh budget on handshake/`VimResume`/success, cancelled on explicit disconnect/last client disconnect/`VimLeavePre`.
- **OpenCode v2 API** (`lua/opencode/server/init.lua`): HTTP API under `/api/*`, basic auth user `opencode`, password from service registration or `opts.server.password`. Requests carry `x-opencode-directory: <nvim cwd>` unless `opts.directory` overrides it. `get_diff(session_id, opts)` fetches the latest turn diff from `/api/session/<sessionID>/diff?context=3`. Prompts and session targeting stay in the TUI.
- **Events**: SSE payloads dispatched as `OpencodeEvent:<type>` User autocmds by `connection.lua`, always emitted while connected. OpenCode v2 events are shaped `{ id, type, data }`.
- **Turn quickfix** (`lua/opencode/quickfix.lua`): on `session.execution.succeeded`, `session.execution.failed`, or `session.execution.interrupted`, fetches the latest turn diff using `event.location.directory` (fallback `getcwd()`) for the request header, resolves diff paths from the git worktree root when present, parses hunk headers into one item per hunk with a file-level `[+a -d]` summary plus the `@@ ... @@` header, skips binary files and non-jumpable deleted hunks, and replaces or recreates one `OpenCode (turn)` quickfix list by id. Zero-hunk turns leave the list untouched.
- **Statusline** (`lua/opencode/status.lua`): tracks per-session status in a `statuses[sessionID]` map (`"busy" | "error" | "idle"`) from the `session.execution.*` lifecycle, `session.retry.scheduled`, `session.deleted`, and `session.archived`; clears on server dispose/disconnect. Resolves `busy` > `error` > `idle` (when `connection.current()` exists) > disconnected. Always active while linked.
- **Integration policy**: code that bridges another tool _to_ opencode.nvim (e.g. picker send, terminal toggle) belongs in README recipes. Named contexts, pickers, and attachments are not core.

## Project vision

See [CONTRIBUTING.md](./CONTRIBUTING.md) for project guidelines, priorities, and maintenance philosophy. When in doubt, follow the patterns already in the codebase.
