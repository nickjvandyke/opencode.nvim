---Diff highlighting, preview, and window styling for OpenCode quickfix lists.
local M = {}

local api = vim.api
local uv = vim.uv or vim.loop
local ns = api.nvim_create_namespace("opencode_diff")
local group = api.nvim_create_augroup("OpencodeQuickfixHighlight", { clear = true })
local layers = {
  selected = { ns = ns },
  preview = { ns = api.nvim_create_namespace("opencode_diff_preview") },
}
local qf_meta = {} -- quickfix list id -> parsed hunk metadata
local sized_qf = {} -- qf window id -> quickfix list id it was sized for
local qf_style_saved = {} -- qf window id -> original win options
local qf_style_title = {} -- qf window id -> border title
local update_preview_from_qf
local resize_qf_window
local setup_done = false

local function qf_opts()
  return require("opencode.config").opts.quickfix or {}
end

local function highlight_enabled()
  return qf_opts().highlight ~= false
end

local function safe_cmd(cmd)
  return pcall(function()
    vim.cmd(cmd)
  end)
end

local function set_win_height(win, height)
  if api.nvim_win_resize then
    pcall(api.nvim_win_resize, win, -1, height)
  else
    ---@diagnostic disable-next-line: deprecated
    pcall(api.nvim_win_set_height, win, height)
  end
end

local function clear_layer(name)
  local layer = layers[name]
  local buf = layer.buf
  if not buf then
    return
  end
  layer.buf, layer.hunks, layer.list_id, layer.idx, layer.row = nil, nil, nil, nil, nil
  if api.nvim_buf_is_valid(buf) then
    api.nvim_buf_clear_namespace(buf, layer.ns, 0, -1)
  end
end

local palettes = {
  dark = {
    add = "#1f4d2e",
    remove = "#5a2228",
    add_inline = "#2f7d4a",
    remove_inline = "#7f3038",
  },
  light = {
    add = "#c7f0d0",
    remove = "#f7c1c1",
    add_inline = "#8bdc9f",
    remove_inline = "#e89494",
  },
}

local hl_for = {
  add = "OpencodeDiffAdded",
  delete = "OpencodeDiffRemoved",
}

local inline_hl_for = {
  add = "OpencodeDiffAddedInline",
  delete = "OpencodeDiffRemovedInline",
}

local function define_highlights()
  local p = vim.o.background == "light" and palettes.light or palettes.dark
  api.nvim_set_hl(0, "OpencodeDiffAdded", { bg = p.add, default = true })
  api.nvim_set_hl(0, "OpencodeDiffRemoved", { bg = p.remove, default = true })
  api.nvim_set_hl(0, "OpencodeDiffAddedInline", { bg = p.add_inline, bold = true, default = true })
  api.nvim_set_hl(0, "OpencodeDiffRemovedInline", { bg = p.remove_inline, bold = true, default = true })
  api.nvim_set_hl(0, "OpencodeDiffQuickfix", { link = "NormalFloat", default = true })
  api.nvim_set_hl(0, "OpencodeDiffQuickfixBorder", { link = "FloatBorder", default = true })
  api.nvim_set_hl(0, "OpencodeDiffQuickfixSelected", { link = "PmenuSel", default = true })
end

local function utf8_len(s, i, n)
  local b = s:byte(i)
  local len = b >= 0xF0 and 4 or b >= 0xE0 and 3 or b >= 0xC0 and 2 or 1
  if i + len - 1 > n then
    len = 1
  end
  return len
end

-- Split a string into UTF-8 characters. offsets[k] is the byte offset just after the
-- first k characters, so a character range [a, b) maps to bytes [offsets[a], offsets[b]).
local function split_chars(s)
  local chars, offsets = {}, { [0] = 0 }
  local i, n = 1, #s
  while i <= n do
    local len = utf8_len(s, i, n)
    chars[#chars + 1] = s:sub(i, i + len - 1)
    offsets[#offsets + 1] = offsets[#offsets] + len
    i = i + len
  end
  return chars, offsets
end

-- Character-level diff between two single lines: byte ranges { start, end }
-- (end exclusive) plus the number of changed/total characters.
local function char_diff(old_line, new_line)
  if #old_line > 4000 or #new_line > 4000 then
    return nil
  end
  local old_chars, old_off = split_chars(old_line)
  local new_chars, new_off = split_chars(new_line)
  local old_text = #old_chars > 0 and (table.concat(old_chars, "\n") .. "\n") or ""
  local new_text = #new_chars > 0 and (table.concat(new_chars, "\n") .. "\n") or ""
  local diff = vim.text.diff(old_text, new_text, { result_type = "indices" })
  ---@cast diff integer[][]
  local old_ranges, new_ranges = {}, {}
  local changed = 0
  for _, h in ipairs(diff) do
    local sa, ca, sb, cb = h[1], h[2], h[3], h[4]
    if ca > 0 then
      old_ranges[#old_ranges + 1] = { old_off[sa - 1], old_off[sa - 1 + ca] }
    end
    if cb > 0 then
      new_ranges[#new_ranges + 1] = { new_off[sb - 1], new_off[sb - 1 + cb] }
    end
    changed = changed + ca + cb
  end
  return {
    old = old_ranges,
    new = new_ranges,
    changed = changed,
    total = #old_chars + #new_chars,
  }
end

-- Fill in inline character ranges for paired old/new lines of a replacement block.
-- Identical lines are paired first (so moved/reordered lines are not highlighted as
-- changed), then remaining lines are paired greedily by similarity. Dissimilar lines
-- and lines that are mostly rewritten only get the plain red/green line background.
local function fill_inline(del_op, add_op, old_lines, new_lines)
  if not del_op or not add_op then
    return
  end
  local used_new = {}
  local pairs = {}
  for i, old_line in ipairs(old_lines) do
    for j, new_line in ipairs(new_lines) do
      if not used_new[j] and old_line == new_line then
        used_new[j] = true
        pairs[i] = j
        break
      end
    end
  end
  for i, old_line in ipairs(old_lines) do
    if not pairs[i] then
      local best_j, best_sim, best_d
      for j, new_line in ipairs(new_lines) do
        if not used_new[j] then
          local d = char_diff(old_line, new_line)
          if d and d.total > 0 then
            local sim = 1 - d.changed / d.total
            if sim >= 0.5 and (not best_sim or sim > best_sim) then
              best_j, best_sim, best_d = j, sim, d
            end
          end
        end
      end
      if best_j then
        used_new[best_j] = true
        pairs[i] = best_j
        if best_sim < 1 then
          if #best_d.old > 0 then
            del_op.inline = del_op.inline or {}
            del_op.inline[i] = best_d.old
          end
          if #best_d.new > 0 then
            add_op.inline = add_op.inline or {}
            add_op.inline[add_op.first + best_j - 1] = best_d.new
          end
        end
      end
    end
  end
end

-- Usable text width of a window showing buf (to pad deleted lines to a full row).
local function virt_width(buf)
  local win = api.nvim_get_current_win()
  if api.nvim_win_get_buf(win) ~= buf then
    local wins = vim.fn.win_findbuf(buf)
    if #wins > 0 then
      win = wins[1]
    end
  end
  local ok, info = pcall(vim.fn.getwininfo, win)
  if ok and info and info[1] and info[1].textoff and api.nvim_win_is_valid(win) then
    return math.max(api.nvim_win_get_width(win) - info[1].textoff, 1)
  end
  return math.max(vim.o.columns - 6, 1)
end

-- Expand tabs the way Neovim displays them and return a map from original byte
-- boundaries to byte boundaries in the expanded text (so inline ranges stay aligned).
local function expand_line(line, tabstop)
  local parts, map = {}, { [0] = 0 }
  local out_len, col, i = 0, 0, 1
  while i <= #line do
    local b = line:byte(i)
    if b == 9 then
      local n = tabstop - (col % tabstop)
      if n <= 0 then
        n = tabstop
      end
      parts[#parts + 1] = string.rep(" ", n)
      out_len = out_len + n
      map[i] = out_len
      col = col + n
      i = i + 1
    else
      local len = utf8_len(line, i, #line)
      local ch = line:sub(i, i + len - 1)
      parts[#parts + 1] = ch
      out_len = out_len + len
      for k = 0, len - 1 do
        map[i + k] = out_len
      end
      col = col + vim.fn.strdisplaywidth(ch)
      i = i + len
    end
  end
  return table.concat(parts), map
end

-- Build virtual-line chunks for a deleted line, with inline spans emphasized.
local function virt_chunks(line, spans, tabstop)
  local text, map = expand_line(line, tabstop)
  if not spans or #spans == 0 then
    return { { text, "OpencodeDiffRemoved" } }
  end
  local sorted = vim.deepcopy(spans)
  table.sort(sorted, function(a, b)
    return a[1] < b[1]
  end)
  local chunks, pos = {}, 0
  for _, sp in ipairs(sorted) do
    local s = map[sp[1]] or 0
    local e = map[sp[2]] or 0
    if s < pos then
      s = pos
    end
    if e > s then
      if s > pos then
        chunks[#chunks + 1] = { text:sub(pos + 1, s), "OpencodeDiffRemoved" }
      end
      chunks[#chunks + 1] = { text:sub(s + 1, e), "OpencodeDiffRemovedInline" }
      pos = e
    end
  end
  if pos < #text then
    chunks[#chunks + 1] = { text:sub(pos + 1), "OpencodeDiffRemoved" }
  end
  return chunks
end

local function render_hunks(buf, hunks, target_ns)
  target_ns = target_ns or ns
  api.nvim_buf_clear_namespace(buf, target_ns, 0, -1)
  local line_count = api.nvim_buf_line_count(buf)
  local width = virt_width(buf)
  local tabstop = vim.bo[buf].tabstop
  for _, h in ipairs(hunks) do
    if h.kind == "delete" then
      local anchor = math.min(math.max(h.anchor, 0), math.max(line_count - 1, 0))
      local vl = {}
      for i, line in ipairs(h.lines) do
        local chunks = virt_chunks(line, h.inline and h.inline[i], tabstop)
        local text = ""
        for _, c in ipairs(chunks) do
          text = text .. c[1]
        end
        local w = vim.fn.strdisplaywidth(text)
        if w < width then
          chunks[#chunks + 1] = { string.rep(" ", width - w), "OpencodeDiffRemoved" }
        end
        vl[#vl + 1] = chunks
      end
      if #vl > 0 then
        api.nvim_buf_set_extmark(buf, target_ns, anchor, 0, {
          virt_lines = vl,
          virt_lines_above = h.above or false,
          priority = 200,
        })
      end
    else
      local hl = hl_for[h.kind]
      local inline_hl = inline_hl_for[h.kind]
      for row = math.max(h.first, 0), math.min(h.last, line_count - 1) do
        api.nvim_buf_set_extmark(buf, target_ns, row, 0, {
          line_hl_group = hl,
          priority = 200,
        })
        local spans = h.inline and h.inline[row]
        if spans and #spans > 0 then
          local line = api.nvim_buf_get_lines(buf, row, row + 1, false)[1] or ""
          local len = #line
          for _, sp in ipairs(spans) do
            local s = math.min(math.max(sp[1], 0), len)
            local e = math.min(math.max(sp[2], 0), len)
            if e > s then
              api.nvim_buf_set_extmark(buf, target_ns, row, s, {
                end_col = e,
                hl_group = inline_hl,
                priority = 201,
              })
            end
          end
        end
      end
    end
  end
end

local function find_loaded_buf(path)
  local b = vim.fn.bufnr(path)
  if b ~= -1 and api.nvim_buf_is_valid(b) and api.nvim_buf_is_loaded(b) then
    return b
  end
  local rp = uv.fs_realpath(path) or path
  for _, bb in ipairs(api.nvim_list_bufs()) do
    if api.nvim_buf_is_valid(bb) and api.nvim_buf_is_loaded(bb) and vim.bo[bb].buftype == "" then
      local name = api.nvim_buf_get_name(bb)
      if name ~= "" and (uv.fs_realpath(name) or name) == rp then
        return bb
      end
    end
  end
  return nil
end

local function entry_target_row(entry)
  for _, op in ipairs(entry.ops) do
    if op.kind == "add" then
      return op.first
    end
  end
  for _, op in ipairs(entry.ops) do
    if op.kind == "delete" then
      return op.pos or op.anchor
    end
  end
  return 0
end

local function reveal_entry(buf, target)
  for _, w in ipairs(vim.fn.win_findbuf(buf)) do
    if api.nvim_win_is_valid(w) then
      local info = vim.fn.getwininfo(w)[1]
      if info and info.quickfix ~= 1 then
        pcall(api.nvim_win_set_cursor, w, { target + 1, 0 })
        api.nvim_win_call(w, function()
          safe_cmd("normal! zz")
        end)
        break
      end
    end
  end
end

local function find_quickfix_window()
  local cur_tab = vim.fn.tabpagenr()
  local fallback
  for _, w in ipairs(api.nvim_list_wins()) do
    if api.nvim_win_is_valid(w) then
      local info = vim.fn.getwininfo(w)[1]
      if info and info.quickfix == 1 then
        if info.tabnr == cur_tab then
          return w
        end
        fallback = fallback or w
      end
    end
  end
  return fallback
end

local function current_opencode_qf()
  local qf = vim.fn.getqflist({ id = 0, title = 1 })
  if qf.id and qf.id > 0 and type(qf.title) == "string" and qf.title:match("^OpenCode %(turn ") and qf_meta[qf.id] then
    return qf
  end
end

resize_qf_window = function(list_id)
  local meta = qf_meta[list_id]
  if not meta or #meta == 0 then
    return
  end
  local win = find_quickfix_window()
  if not win or sized_qf[win] == list_id then
    return
  end
  local opts = qf_opts()
  local height = opts.height
  if height == nil or height == false then
    return
  end
  local desired
  if type(height) == "number" then
    desired = math.max(1, math.floor(height))
  elseif height == "fit" then
    local extra = opts.border ~= false and 1 or 0
    desired = math.max(1, math.min(#meta, 10)) + extra
  else
    return
  end
  sized_qf[win] = list_id
  if api.nvim_win_get_height(win) ~= desired then
    set_win_height(win, desired)
  end
end

local function toggle_qf_hint()
  local leader = type(vim.g.mapleader) == "string" and vim.g.mapleader or "\\"
  for _, mode in ipairs({ "n", "x" }) do
    for _, m in ipairs(api.nvim_get_keymap(mode)) do
      local desc = type(m.desc) == "string" and m.desc:lower() or ""
      if desc:find("quickfix", 1, true) and (desc:find("toggle", 1, true) or desc:find("close", 1, true)) then
        local lhs = m.lhs or ""
        if leader ~= "" and lhs:sub(1, #leader) == leader then
          lhs = "<leader>" .. lhs:sub(#leader + 1)
        end
        if lhs ~= "" then
          return lhs .. " toggle"
        end
      end
    end
  end
end

local function qf_top_bar(win, title)
  local width = api.nvim_win_get_width(win)
  local hint = qf_opts().keymap_hint ~= false and toggle_qf_hint() or nil
  local left = "╭─ " .. title .. (hint and ("  · " .. hint) or "") .. " "
  local n = math.max(width - vim.fn.strdisplaywidth(left) - 1, 0)
  return "%#OpencodeDiffQuickfixBorder#" .. left .. string.rep("─", n) .. "╮"
end

local function qf_bottom_bar(win)
  local width = api.nvim_win_get_width(win)
  return "%#OpencodeDiffQuickfixBorder#╰" .. string.rep("─", math.max(width - 2, 0)) .. "╯"
end

local function update_qf_style_bars(win)
  if not api.nvim_win_is_valid(win) then
    return
  end
  local title = qf_style_title[win] or "OpenCode changes"
  api.nvim_set_option_value("winbar", qf_top_bar(win, title), { win = win })
  api.nvim_set_option_value("statusline", qf_bottom_bar(win), { win = win })
end

local QF_STYLE_OPTS = { "winhighlight", "winbar", "statusline", "wrap" }

local function apply_qf_style(win, qf)
  if not api.nvim_win_is_valid(win) then
    return
  end
  if not qf_style_saved[win] then
    local saved = {}
    for _, opt in ipairs(QF_STYLE_OPTS) do
      saved[opt] = api.nvim_get_option_value(opt, { win = win })
    end
    qf_style_saved[win] = saved
  end
  local opts = qf_opts()
  if opts.border ~= false then
    qf_style_title[win] = (qf and qf.title) or qf_style_title[win] or "OpenCode changes"
    api.nvim_set_option_value(
      "winhighlight",
      "Normal:OpencodeDiffQuickfix,NormalNC:OpencodeDiffQuickfix,QuickFixLine:OpencodeDiffQuickfixSelected",
      { win = win }
    )
    update_qf_style_bars(win)
  end
  if opts.height == "fit" then
    api.nvim_set_option_value("wrap", false, { win = win })
  end
end

local function restore_qf_style(win)
  if not api.nvim_win_is_valid(win) then
    qf_style_saved[win] = nil
    qf_style_title[win] = nil
    return
  end
  local saved = qf_style_saved[win]
  if not saved then
    -- The quickfix window can be recreated with our local options already copied
    -- over; in that case fall back to the default local option values.
    local wb = api.nvim_get_option_value("winbar", { win = win })
    local wh = api.nvim_get_option_value("winhighlight", { win = win })
    if wb:find("OpencodeDiffQuickfixBorder", 1, true) or wh:find("OpencodeDiffQuickfix", 1, true) then
      saved = { winhighlight = "", winbar = "", statusline = "", wrap = true }
    else
      return
    end
  end
  for _, opt in ipairs(QF_STYLE_OPTS) do
    api.nvim_set_option_value(opt, saved[opt], { win = win })
  end
  qf_style_saved[win] = nil
  qf_style_title[win] = nil
end

local function refresh_qf_style()
  for win in pairs(qf_style_saved) do
    if api.nvim_win_is_valid(win) then
      local buf = api.nvim_win_get_buf(win)
      if vim.bo[buf].buftype == "quickfix" or vim.bo[buf].filetype == "qf" then
        if qf_opts().border ~= false then
          update_qf_style_bars(win)
        end
      else
        restore_qf_style(win)
      end
    else
      qf_style_saved[win] = nil
      qf_style_title[win] = nil
    end
  end
end

local function render_entry_layer(name, list_id, idx, buf, entry)
  local layer = layers[name]
  local lc = api.nvim_buf_line_count(buf)
  local row = math.min(math.max(entry_target_row(entry), 0), math.max(lc - 1, 0))
  layer.buf, layer.hunks, layer.list_id, layer.idx, layer.row = buf, entry.ops, list_id, idx, row
  render_hunks(buf, entry.ops, layer.ns)
  return row
end

local function show_preview(list_id, idx)
  if not highlight_enabled() then
    clear_layer("preview")
    return
  end
  local meta = qf_meta[list_id]
  local entry = meta and meta[idx]
  if not entry or entry.close or not entry.ops or #entry.ops == 0 then
    clear_layer("preview")
    return
  end
  local buf = find_loaded_buf(entry.path)
  if not buf then
    clear_layer("preview")
    return
  end
  local prev = layers.preview
  if prev.buf == buf and prev.list_id == list_id and prev.idx == idx then
    return
  end
  clear_layer("selected")
  clear_layer("preview")
  local row = render_entry_layer("preview", list_id, idx, buf, entry)
  reveal_entry(buf, row)
  safe_cmd("redraw")
end

update_preview_from_qf = function()
  local win = find_quickfix_window()
  if not win then
    clear_layer("preview")
    return
  end
  local qf = current_opencode_qf()
  if not qf then
    restore_qf_style(win)
    clear_layer("preview")
    return
  end
  apply_qf_style(win, qf)
  resize_qf_window(qf.id)
  local idx = api.nvim_win_get_cursor(win)[1]
  local meta = qf_meta[qf.id]
  if not meta or idx < 1 or idx > #meta then
    clear_layer("preview")
    return
  end
  show_preview(qf.id, idx)
end

local function select_qf_entry(list_id, idx)
  local meta = qf_meta[list_id]
  local entry = meta and meta[idx]
  if not entry or entry.close or not entry.ops or #entry.ops == 0 then
    return
  end
  local buf = api.nvim_get_current_buf()
  if vim.bo[buf].buftype ~= "" then
    local b = vim.fn.bufnr(entry.path)
    if b == -1 then
      return
    end
    buf = b
  end
  clear_layer("preview")
  clear_layer("selected")
  if not api.nvim_buf_is_valid(buf) or not api.nvim_buf_is_loaded(buf) then
    return
  end
  local row = render_entry_layer("selected", list_id, idx, buf, entry)
  safe_cmd("redraw")
end

-- <CR> in an opencode.nvim quickfix window: jump as usual, then highlight the hunk.
local function qf_enter()
  local idx = api.nvim_win_get_cursor(0)[1]
  local qf = current_opencode_qf()
  if not qf then
    safe_cmd("cc " .. idx)
    return
  end
  local entry = qf_meta[qf.id][idx]
  if entry and entry.close then
    clear_layer("preview")
    local win = find_quickfix_window()
    if win then
      vim.cmd("cclose")
    else
      vim.cmd("copen")
    end
    return
  end
  if not highlight_enabled() then
    safe_cmd("cc " .. idx)
    return
  end
  if safe_cmd("cc " .. idx) then
    select_qf_entry(qf.id, idx)
  end
end

local function setup_qf_buffer(buf)
  vim.keymap.set("n", "<CR>", qf_enter, {
    buffer = buf,
    nowait = true,
    silent = true,
    desc = "Jump to OpenCode change and highlight it",
  })
end

local function prepare_entry(entry)
  local ops = {}
  for _, block in ipairs(entry.blocks or {}) do
    local add_op, del_op
    if #block.new > 0 then
      add_op = { kind = "add", first = block.row, last = block.row + #block.new - 1 }
      table.insert(ops, add_op)
    end
    if #block.old > 0 then
      local p = block.row
      local anchor, above = 0, true
      if p > 0 then
        anchor, above = p - 1, false
      end
      del_op = { kind = "delete", anchor = anchor, above = above, pos = p, lines = block.old }
      table.insert(ops, del_op)
    end
    fill_inline(del_op, add_op, block.old or {}, block.new or {})
  end
  return { path = entry.path, ops = ops }
end

---Store hunk metadata for a newly populated quickfix list.
---@param list_id integer
---@param entries opencode.quickfix.Entry[]
function M.on_populate(list_id, entries)
  local meta = {}
  for _, entry in ipairs(entries) do
    if entry.close then
      meta[#meta + 1] = { close = true }
    else
      meta[#meta + 1] = prepare_entry(entry)
    end
  end
  qf_meta[list_id] = meta
end

---Refresh the quickfix window after a turn populates it.
function M.on_open()
  update_preview_from_qf()
end

---Register autocmds for quickfix previews, styling, and the close entry.
function M.setup()
  if setup_done then
    return
  end
  setup_done = true
  define_highlights()

  api.nvim_create_autocmd("FileType", {
    group = group,
    pattern = "qf",
    callback = function(ev)
      setup_qf_buffer(ev.buf)
      vim.schedule(update_preview_from_qf)
    end,
  })
  api.nvim_create_autocmd("BufWinEnter", {
    group = group,
    callback = function(ev)
      if vim.bo[ev.buf].buftype == "quickfix" or vim.bo[ev.buf].filetype == "qf" then
        setup_qf_buffer(ev.buf)
        vim.schedule(update_preview_from_qf)
      end
    end,
  })
  api.nvim_create_autocmd("ColorScheme", {
    group = group,
    callback = define_highlights,
  })
  api.nvim_create_autocmd({ "CursorMoved", "CursorMovedI" }, {
    group = group,
    callback = function(ev)
      if ev.buf ~= api.nvim_get_current_buf() then
        return
      end
      if vim.bo[ev.buf].buftype == "quickfix" or vim.bo[ev.buf].filetype == "qf" then
        update_preview_from_qf()
      end
    end,
  })
  api.nvim_create_autocmd("WinEnter", {
    group = group,
    callback = function()
      local buf = api.nvim_get_current_buf()
      if vim.bo[buf].buftype == "quickfix" or vim.bo[buf].filetype == "qf" then
        local qf = current_opencode_qf()
        if qf then
          resize_qf_window(qf.id)
        end
        update_preview_from_qf()
      end
    end,
  })
  api.nvim_create_autocmd("WinClosed", {
    group = group,
    callback = function(ev)
      local w = tonumber(ev.match)
      if w then
        sized_qf[w] = nil
        qf_style_saved[w] = nil
        qf_style_title[w] = nil
      end
      vim.schedule(update_preview_from_qf)
    end,
  })
  api.nvim_create_autocmd("WinResized", {
    group = group,
    callback = function()
      refresh_qf_style()
    end,
  })
  api.nvim_create_autocmd("VimResized", {
    group = group,
    callback = function()
      refresh_qf_style()
      for _, name in ipairs({ "selected", "preview" }) do
        local layer = layers[name]
        if layer.buf and api.nvim_buf_is_valid(layer.buf) then
          render_hunks(layer.buf, layer.hunks, layer.ns)
        end
      end
    end,
  })

  for _, b in ipairs(api.nvim_list_bufs()) do
    if api.nvim_buf_is_loaded(b) and (vim.bo[b].buftype == "quickfix" or vim.bo[b].filetype == "qf") then
      setup_qf_buffer(b)
    end
  end
end

return M
