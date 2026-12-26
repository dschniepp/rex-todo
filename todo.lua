-- todo.lua: a todo list block for Rex, stored as a todo.txt file
-- (https://github.com/todotxt/todo.txt). README.md explains installing and
-- using it; AGENTS.md covers the block API this file relies on.
--
--   rex block new com.dschniepp.todo                              -- ~/todo.txt
--   rex block new com.dschniepp.todo '{"file":"~/work/todo.txt"}'

local ui = rex.tui

local st = {
  title    = ui.style({ bold = true }),
  count    = ui.style({ dim = true }),
  open_box = ui.style({ fg = "bright_black" }),
  done_box = ui.style({ fg = "green" }),
  empty    = ui.style({ dim = true, italic = true }),
  prompt   = ui.style({ bold = true, fg = "cyan" }),
  flash    = ui.style({ fg = "yellow" }),
  filter   = ui.style({ fg = "cyan" }),
  border   = ui.style({ dim = true }),
}

-- "(A) rest" -> "A", "rest"; anything else -> nil, s.
local function split_priority(s)
  local p = s:match("^%(([A-Z])%) ")
  if p then return p, s:sub(5) end
  return nil, s
end

local function priority_label(p)
  return "(" .. p .. ")"
end

-- Links ---------------------------------------------------------------------

-- http and https URLs in an item are drawn as OSC 8 hyperlinks.

-- Styles for the pieces of an item, made on first use and kept.
local piece_styles = {}
local PRIORITY_COLORS = { A = "red", B = "yellow", C = "green" }

-- kind is "text", "link", "project", "context", "tag" or "priority"; extra is
-- the URL of a link or the letter of a priority. Returns nil for plain text.
local function piece_style(kind, done, extra)
  local key = table.concat({ kind, done and "1" or "0", extra or "" }, "\0")
  local cached = piece_styles[key]
  if cached ~= nil then return cached or nil end
  local spec, any = {}, false
  local function set(k, v) spec[k] = v; any = true end
  if kind == "link" then set("link", extra); set("underline", true); set("fg", "blue")
  elseif kind == "project" then set("fg", "magenta")
  elseif kind == "context" then set("fg", "cyan")
  elseif kind == "tag" then set("dim", true)
  elseif kind == "priority" then
    set("bold", true)
    if PRIORITY_COLORS[extra] then set("fg", PRIORITY_COLORS[extra]) end
  end
  if done then set("dim", true); set("strikethrough", true) end
  local style = any and ui.style(spec) or false
  piece_styles[key] = style
  return style or nil
end

-- Splits a URL off the punctuation that usually ends a sentence after it.
local function trim_url(url)
  local tail = ""
  while true do
    local last = url:sub(-1)
    local strip = last:match("[.,;:!?'\"]") ~= nil
    if last == ")" then
      local _, opens = url:gsub("%(", "")
      local _, closes = url:gsub("%)", "")
      strip = closes > opens
    end
    if not strip or #url <= 8 then break end
    tail = last .. tail
    url = url:sub(1, -2)
  end
  return url, tail
end

-- Splits an item into the pieces it is drawn from, in order: its priority,
-- then the words of its description as "link", "project" (+name), "context"
-- (@name), "tag" (key:value) or "text", with the spaces between them as
-- "text". Returns a list of { kind, text, extra }.
local function pieces(it)
  local out = {}
  local function add(kind, text, extra)
    if text ~= "" then out[#out + 1] = { kind, text, extra } end
  end
  if it.priority then
    add("priority", priority_label(it.priority), it.priority)
    add("text", " ")
  end
  -- todo.txt: a project or context follows a space, so a word that starts a
  -- bare line isn't one; after a priority or date it is.
  local prefixed = it.priority or it.created or it.done
  local first = true
  for space, word in it.text:gmatch("(%s*)(%S+)") do
    add("text", space)
    local at_word_start = space ~= "" or (first and prefixed)
    local i = word:find("https?://")
    if i then
      local url, tail = trim_url(word:sub(i))
      add("text", word:sub(1, i - 1))
      add("link", url, url)
      add("text", tail)
    elseif at_word_start and word:match("^%+%S") then
      add("project", word)
    elseif at_word_start and word:match("^@%S") then
      add("context", word)
    elseif word:match("^[^:%s]+:%S+$") then
      add("tag", word)
    else
      add("text", word)
    end
    first = false
  end
  return out
end

-- Returns the item as spans for a list cell.
local function text_spans(it)
  local spans = {}
  for _, piece in ipairs(pieces(it)) do
    local style = piece_style(piece[1], it.done, piece[3])
    spans[#spans + 1] = style and style(piece[2]) or piece[2]
  end
  return #spans > 0 and spans or ""
end

-- todo.txt ------------------------------------------------------------------

-- The list is kept in a todo.txt file (https://github.com/todotxt/todo.txt),
-- one task per line:
--
--   (A) 2026-12-26 Call Mom +Family @phone due:2026-12-31
--   x 2026-12-27 2026-12-26 Call Dad pri:B
--
-- An item is { done, priority, created, completed, text }, where text is the
-- description with its projects, contexts and key:value tags. A line that
-- hasn't changed since it was read is written back exactly as it was.

local DATE = "%d%d%d%d%-%d%d%-%d%d"

local function today()
  return os.date("%Y-%m-%d")
end

local function fields_key(it)
  return table.concat({ it.done and "x" or "", it.priority or "", it.completed or "",
                        it.created or "", it.text }, "\0")
end

local function parse_todo(line)
  local it, rest = { done = false }, line
  local function take_priority() it.priority, rest = split_priority(rest) end
  local function take_date()
    local d = rest:match("^(" .. DATE .. ") ")
    if d then rest = rest:sub(12) end
    return d
  end
  if rest:sub(1, 2) == "x " then
    it.done = true
    rest = rest:sub(3)
    it.completed = take_date()
    if it.completed then it.created = take_date() end
    take_priority() -- "x (A) pay water bill" keeps its priority
  else
    take_priority()
    it.created = take_date()
  end
  it.text = rest
  it.raw, it.orig = line, fields_key(it)
  return it
end

local function format_todo(it)
  if it.raw and fields_key(it) == it.orig then return it.raw end
  local parts = {}
  local function add(v) if v then parts[#parts + 1] = v end end
  if it.done then
    add("x"); add(it.completed)
    if it.completed then add(it.created) end -- a lone date would read as completion
    add(it.priority and priority_label(it.priority))
  else
    add(it.priority and priority_label(it.priority)); add(it.created)
  end
  add(it.text)
  return table.concat(parts, " ")
end

-- A new item from what was typed or pasted, such as "(B) Call Mom @phone".
-- Today is its creation date unless the text gives one.
local function new_item(text)
  local it = parse_todo(text)
  it.raw, it.orig = nil, nil
  if not it.created and not it.done then it.created = today() end
  return it
end

-- Checks an item off or back on. Done items get today as their completion
-- date, and their priority moves into a pri: tag, as todo.txt suggests.
local function set_done(it, done)
  if done == it.done then return end
  it.done = done
  if done then
    it.completed = today()
    if it.priority then
      it.text = it.text .. " pri:" .. it.priority
      it.priority = nil
    end
  else
    it.completed = nil
    local before, p = it.text:match("^(.-)%s*pri:([A-Z])$")
    if p then it.text, it.priority = before, p end
  end
end

-- What the edit field shows: the priority and the description.
local function editable(it)
  return (it.priority and (priority_label(it.priority) .. " ") or "") .. it.text
end

local function apply_edit(it, text)
  it.priority, it.text = split_priority(text)
end

-- Storage ---------------------------------------------------------------------

-- The file as the user wrote it, and with ~ expanded.
local function shown_path(b)
  return b.options.file or "~/todo.txt"
end

local function todo_path(b)
  local path = shown_path(b)
  if path:sub(1, 1) == "~" then path = (rex.fs.home_dir() or "") .. path:sub(2) end
  return path
end

-- Iterates over the non-empty lines of s, whatever its line endings.
local function lines(s)
  return ((s or ""):gsub("\r\n?", "\n")):gmatch("[^\n]+")
end

local function read_file(path)
  local f = io.open(path, "rb")
  if not f then return nil end
  local content = f:read("*a")
  f:close()
  return content
end

local function parse_file(content)
  local list = {}
  for line in lines(content) do
    if line:match("%S") then list[#list + 1] = parse_todo(line) end
  end
  return list
end

local function serialize(list)
  local lines = {}
  for i, it in ipairs(list) do lines[i] = format_todo(it) end
  return #lines > 0 and (table.concat(lines, "\n") .. "\n") or ""
end

local function flash(b, msg)
  b.cache.flash = msg
end

-- Writes the list if it changed: to a temporary file first, then renamed over
-- the old one, so a reader never sees half a file.
local function save(b)
  local content = serialize(b.cache.items)
  if content == b.cache.disk then return true end
  local path = todo_path(b)
  local tmp = path .. ".tmp"
  local f, err = io.open(tmp, "wb")
  if f then
    f:write(content)
    f:close()
    local ok, rerr = os.rename(tmp, path)
    if ok then b.cache.disk = content; return true end
    err = rerr
    os.remove(tmp)
  end
  flash(b, "Couldn't save " .. shown_path(b) .. ": " .. tostring(err))
  return false
end

-- Reads the file on first use, and again if someone else changed it.
local function sync(b)
  local content = read_file(todo_path(b)) or ""
  if content ~= b.cache.disk then
    b.cache.items, b.cache.disk, b.cache.undo = parse_file(content), content, nil
  end
end

-- Wraps a handler: read the file before it runs, save after. A message from
-- the last action lasts until the next one.
local function with_file(fn)
  return function(b, ...)
    b.cache.flash = nil
    sync(b)
    local r1, r2 = fn(b, ...)
    save(b)
    return r1, r2
  end
end

-- State helpers -------------------------------------------------------------

local function items(b)
  if not b.cache.items then sync(b) end
  return b.cache.items
end

-- Filtering --------------------------------------------------------------

-- The words of the filter in lower case, or nil when nothing filters.
local function filter_words(b)
  local words = {}
  for w in (b.cache.filter or ""):lower():gmatch("%S+") do words[#words + 1] = w end
  return #words > 0 and words or nil
end

local function matches(text, words)
  if not words then return true end
  local lower = text:lower()
  for _, w in ipairs(words) do
    if not lower:find(w, 1, true) then return false end
  end
  return true
end

-- The indexes of the items shown, in order: all of them without a filter.
local function visible(b)
  local words, out = filter_words(b), {}
  for i, it in ipairs(items(b)) do
    if matches(it.text, words) then out[#out + 1] = i end
  end
  return out
end

-- The position of item i among the shown items, or nil if it is hidden.
local function pos_of(vis, i)
  for p, j in ipairs(vis) do
    if j == i then return p end
  end
end

-- Keeps the selection on an item that exists and is shown, moving it to the
-- nearest shown item when the filter hides it.
local function clamp_sel(b)
  local s = math.max(1, math.min(b.state.sel or 1, #items(b)))
  local vis = visible(b)
  if #vis > 0 and not pos_of(vis, s) then
    local best = vis[1]
    for _, i in ipairs(vis) do
      if math.abs(i - s) <= math.abs(best - s) then best = i end -- ties go down
    end
    s = best
  end
  b.state.sel = s
  return s
end

local function counts(b)
  local open, done = 0, 0
  for _, it in ipairs(items(b)) do
    if it.done then done = done + 1 else open = open + 1 end
  end
  return open, done
end

local function trim(s)
  return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

-- Editing -------------------------------------------------------------------

-- Inserts a new item made from text at position at (the end by default).
local function insert_item(b, text, at)
  local list = items(b)
  at = at or #list + 1
  local it = new_item(text)
  table.insert(list, at, it)
  return it, at
end

local function begin_input(b, mode, text)
  b.cache.mode = mode
  b.cache.field = ui.field({ text = text or "" })
end

local function end_input(b)
  b.cache.mode = nil
  b.cache.field = nil
end

local function commit_input(b)
  local text = trim(b.cache.field.text or "")
  local mode = b.cache.mode
  end_input(b)
  if text == "" then return end
  local list = items(b)
  if mode == "add" then
    -- Insert below the selection so new items land where you're looking.
    local it, at = insert_item(b, text, (#list == 0) and 1 or (clamp_sel(b) + 1))
    b.state.sel = at
    if not matches(it.text, filter_words(b)) then
      flash(b, "Added, but the filter hides it. Press esc to clear the filter.")
    end
  elseif mode == "edit" then
    local it = list[clamp_sel(b)]
    if it then apply_edit(it, text) end
  end
end

local function swap(b, delta)
  local list, vis = items(b), visible(b)
  local p = pos_of(vis, clamp_sel(b))
  local i, j = p and vis[p], p and vis[p + delta]
  if not i or not j then return end
  list[i], list[j] = list[j], list[i]
  b.state.sel = j
end

local function delete_selected(b)
  local list = items(b)
  local i = clamp_sel(b)
  if not list[i] then return end
  b.cache.undo = { item = table.remove(list, i), at = i }
  clamp_sel(b)
  flash(b, "Deleted. Press u to undo.")
end

local function undo(b)
  local u = b.cache.undo
  if not u then return end
  local list = items(b)
  local at = math.min(u.at, #list + 1)
  table.insert(list, at, u.item)
  b.state.sel = at
  b.cache.undo = nil
end

local function clear_done(b)
  local kept, removed = {}, 0
  for _, it in ipairs(items(b)) do
    if it.done then removed = removed + 1 else kept[#kept + 1] = it end
  end
  b.cache.items = kept
  clamp_sel(b)
  return removed
end

-- Adding many lines at once (paste, the add method) -------------------------

-- Strips list markers such as "- ", "* ", "1. " and "[ ]"/"[x]".
local function parse_line(line)
  local text = trim(line)
  text = text:gsub("^[-*+]%s+", ""):gsub("^\226\128\162%s*", "") -- -, *, + and •
  text = text:gsub("^%d+[.)]%s+", "")
  local done = false
  local mark, rest = text:match("^%[([ xX])%]%s*(.*)$")
  if mark then done = mark ~= " "; text = rest end
  return trim(text), done
end

local function add_lines(b, blob)
  local list, added = items(b), 0
  for line in lines(blob) do
    local text, done = parse_line(line)
    if text ~= "" then
      local it = insert_item(b, text) -- understands todo.txt lines too
      if done then set_done(it, true) end
      added = added + 1
    end
  end
  if added > 0 then b.state.sel = #list end
  return added
end

local function added_msg(n, from)
  local suffix = from and (" from " .. from .. ".") or "."
  if n == 0 then return "Nothing to add" .. suffix end
  return "Added " .. n .. (n == 1 and " item" or " items") .. suffix
end

-- After the field changed: while filtering, the list follows what is typed.
local function field_changed(b)
  if b.cache.mode == "filter" then
    b.cache.filter = b.cache.field.text
    clamp_sel(b)
  end
end

local function on_paste(b, ev)
  local text = ev.text or ""
  if b.cache.mode then
    -- Typing in the field: paste the first line into it.
    local first = text:match("^[^\r\n]*") or ""
    b.cache.field = ui.field({ text = (b.cache.field.text or "") .. first })
    field_changed(b)
    return true
  end
  flash(b, added_msg(add_lines(b, text), "the paste"))
  return true
end

-- Help ------------------------------------------------------------------------

-- ? shows every key in a box over the list, styled like Rex's file browser.
local HELP = {
  { { "a" }, "Add Item" },
  { { "e" }, "Edit Item" },
  { { "space" }, "Check Off or On" },
  { { "d" }, "Delete Item" },
  { { "u" }, "Undo Delete" },
  { { "J" }, "Move Item Down" },
  { { "K" }, "Move Item Up" },
  { { "j", "down" }, "Select Next Item" },
  { { "k", "up" }, "Select Previous Item" },
  { { "g", "home" }, "Select First Item" },
  { { "G", "end" }, "Select Last Item" },
  { { "/" }, "Filter" },
  -- A block can't tell the app's platform, and both keys work everywhere.
  { { "cmd+c", "ctrl+c" }, "Copy Item or Selected Text" },
  { { "drag" }, "Select Text" },
  { { "c" }, "Clear Done Items" },
  { { "q" }, "Close Todo List" },
  { { "?" }, "Keyboard Shortcuts" },
}

-- b.cache.help_top is the first help row shown, or nil when help is closed.
local function open_help(b)
  b.cache.help_top = 0
end

-- Keys while the help is shown: close it, or scroll it when it doesn't fit.
local function help_key(b, key)
  if key == "escape" or key == "?" or key == "q" then
    b.cache.help_top = nil
  elseif key == "j" then
    b.cache.help_top = b.cache.help_top + 1
  elseif key == "k" then
    b.cache.help_top = math.max(0, b.cache.help_top - 1)
  end
  return true
end

local function draw_help(b, f)
  local W = rex.text.width
  local keys_w, title_w = 0, 0
  for _, row in ipairs(HELP) do
    keys_w = math.max(keys_w, W(table.concat(row[1], ", ")))
    title_w = math.max(title_w, W(row[2]))
  end
  -- │   keys   title │
  local inner = 3 + keys_w + 3 + title_w + 1
  if inner + 2 > f.width then
    title_w = math.max(1, title_w - (inner + 2 - f.width))
    inner = 3 + keys_w + 3 + title_w + 1
  end
  local w = inner + 2
  local shown = math.max(0, math.min(#HELP, f.height - 2))
  local top = math.max(0, math.min(b.cache.help_top, #HELP - shown))
  b.cache.help_top = top
  local h = shown + 2
  local x = math.max(1, math.floor((f.width - w) / 2) + 1)
  local y = math.max(1, math.floor((f.height - h) / 2) + 1)
  local bs, dash = st.border, "─"

  local title = "Todo Shortcuts"
  f:print(x, y, bs("╭" .. dash .. " "), st.title(title),
          bs(" " .. dash:rep(math.max(0, w - 5 - W(title))) .. "╮"))
  for r = 1, shown do
    local row = HELP[top + r]
    local spans = { bs("│"), "   " }
    for k, key in ipairs(row[1]) do
      if k > 1 then spans[#spans + 1] = bs(", ") end
      spans[#spans + 1] = st.title(key)
    end
    local used = W(table.concat(row[1], ", "))
    spans[#spans + 1] = string.rep(" ", keys_w - used + 3)
    spans[#spans + 1] = rex.text.pad(rex.text.truncate(row[2], title_w), title_w)
    spans[#spans + 1] = " "
    spans[#spans + 1] = bs("│")
    f:print(x, y + r, unpack(spans))
  end
  local tail = " esc close " .. dash
  local more = (top + shown < #HELP) and " j more " or ""
  f:print(x, y + h - 1, bs("╰" .. dash:rep(math.max(0, w - 2 - W(tail) - W(more))) .. more),
          st.title(" esc"), bs(" close " .. dash .. "╯"))
end

-- Keys ----------------------------------------------------------------------

local function move(b, n)
  local vis = visible(b)
  if #vis == 0 then return end
  local p = pos_of(vis, clamp_sel(b)) or 1
  b.state.sel = vis[math.max(1, math.min(#vis, p + n))]
end

local function begin_filter(b)
  begin_input(b, "filter", b.cache.filter)
end

local function clear_filter(b)
  b.cache.filter = nil
end

-- enter and esc in the field at the bottom.
local function input_enter(b)
  if b.cache.mode == "filter" then
    end_input(b)
    if not filter_words(b) then clear_filter(b) end
  else
    commit_input(b)
  end
end

local function input_escape(b)
  if b.cache.mode == "filter" then clear_filter(b) end
  end_input(b)
end

local normal = {
  j = function(b) move(b, 1) end,
  k = function(b) move(b, -1) end,
  g = function(b) b.state.sel = visible(b)[1] or 1 end,
  G = function(b) local vis = visible(b); b.state.sel = vis[#vis] or 1 end,
  J = function(b) swap(b, 1) end,
  K = function(b) swap(b, -1) end,
  a = function(b) begin_input(b, "add") end,
  e = function(b)
    local it = items(b)[clamp_sel(b)]
    if it then begin_input(b, "edit", editable(it)) end
  end,
  space = function(b)
    local it = items(b)[clamp_sel(b)]
    if it then set_done(it, not it.done) end
  end,
  d = delete_selected,
  u = undo,
  ["?"] = open_help,
  q = function(b) b:close() end,
  ["/"] = begin_filter,
  escape = clear_filter,
  c = function(b)
    local n = clear_done(b)
    flash(b, n == 0 and "Nothing done to clear." or ("Cleared " .. n .. " done."))
  end,
}

-- With no text selected, the app sends cmd+c (ctrl+c off the Mac) to the
-- block as a key, and the selected item goes to the app's clipboard. With
-- text selected, Rex copies the text and the block never sees the key.
local COPY_KEYS = { ["cmd+c"] = true, ["ctrl+c"] = true }

-- Other names for keys. SAME_KEY applies everywhere, also in the field;
-- LIST_ALIAS only to the list and the help.
local SAME_KEY = { esc = "escape", slash = "/" }
local LIST_ALIAS = { down = "j", up = "k", home = "g", ["end"] = "G" }
local function copy_item(b)
  local i = clamp_sel(b)
  local it = i and items(b)[i]
  if not it then return end
  local ok, err = pcall(function() return b:copy(it.text) end)
  flash(b, ok and "Copied the item." or ("Couldn't copy: " .. tostring(err)))
end

local function on_key(b, ev)
  local key = SAME_KEY[ev.key] or ev.key
  if b.cache.mode then
    if key == "enter" then input_enter(b); return true end
    if key == "escape" then input_escape(b); return true end
    local handled = b.cache.field:key(ev)
    field_changed(b)
    return handled
  end
  if COPY_KEYS[key] then copy_item(b); return true end
  key = LIST_ALIAS[key] or key
  if b.cache.help_top then return help_key(b, key) end
  local handler = normal[key]
  if not handler then return false end
  handler(b)
  return true
end

-- Drawing -------------------------------------------------------------------

-- Width of the " [ ]" checkbox column.
local BOX_WIDTH = 5

local function draw(b, f)
  local header, rest = f:cut_top(1)
  local body, footer = rest:cut_bottom(1)

  -- Header: the file's name on the left, counts on the right.
  local open, done = counts(b)
  local list, vis = items(b), visible(b)
  local title = " " .. (todo_path(b):match("[^/\\]+$") or "todo.txt")
  header:print(1, 1, st.title(title))
  local filtering = filter_words(b) ~= nil
  if filtering then
    header:print(rex.text.width(title) + 3, 1, st.filter("/" .. b.cache.filter))
  end
  local count = open .. " open · " .. done .. " done "
  if filtering then count = #vis .. " of " .. #list .. " shown · " .. count end
  header:print_right(1, st.count(count))

  -- Body: the list, or a hint when nothing is shown.
  if #list == 0 and b.cache.mode ~= "add" then
    body:print(2, 2, st.empty(shown_path(b) .. " is empty. Press a to add an item."))
  elseif #vis == 0 and #list > 0 then
    body:print(2, 2, st.empty("No items match the filter. Press esc to clear it."))
  elseif #vis > 0 then
    local rows = {}
    for p, i in ipairs(vis) do
      local it = list[i]
      rows[p] = { it.done and st.done_box(" [x]") or st.open_box(" [ ]"), text_spans(it) }
    end
    local selected = pos_of(vis, clamp_sel(b)) or 1
    body:list({ items = rows, columns = { BOX_WIDTH, body.width - BOX_WIDTH }, selected = selected })
  end

  -- Footer: the input field while adding or editing, otherwise key hints.
  if b.cache.mode then
    local labels = { add = " Add › ", edit = " Edit › ", filter = " Filter › " }
    local label = labels[b.cache.mode]
    local left, right = footer:cut_left(rex.text.width(label))
    left:print(1, 1, st.prompt(label))
    local filter = b.cache.mode == "filter"
    local hints = {
      { key = "enter", label = filter and "keep" or "save" },
      { key = "esc", label = filter and "clear" or "cancel" },
    }
    local hints_w = rex.text.width(hints[1].key .. " " .. hints[1].label .. " · "
                                   .. hints[2].key .. " " .. hints[2].label) + 2
    if right.width - hints_w >= 12 then
      local input, help = right:cut_right(hints_w)
      input:field(b.cache.field)
      help:hints(hints)
    else
      right:field(b.cache.field)
    end
  elseif b.cache.flash then
    footer:print(1, 1, st.flash(" " .. b.cache.flash))
  else
    footer:hints({
      { key = "a", label = "add" },
      { key = "space", label = "done" },
      { key = "e", label = "edit" },
      { key = "d", label = "del" },
      { key = "J/K", label = "move" },
      { key = "?", label = "help" },
      { key = "/", label = "filter" },
      -- c is in the ? help; close stays last, as in Rex's file browser.
      { key = "q", label = "close" },
    })
  end

  if b.cache.help_top then draw_help(b, f) end
end

-- Methods callable with `rex block call -b BLOCK METHOD ARGS` ----------------

local text_arg = {
  type = "object",
  properties = { text = { type = "string", description = "One item per line, in todo.txt syntax; list markers such as \"- [ ]\" are understood." } },
  required = { "text" },
  additionalProperties = false,
}

local index_arg = {
  type = "object",
  properties = { index = { type = "integer", minimum = 1, description = "The item's position, from 1." } },
  required = { "index" },
  additionalProperties = false,
}

local function check_index(b, i)
  if not items(b)[i] then error("no item at index " .. tostring(i), 0) end
end

local methods = {
  add = {
    title = "Add Todo",
    description = "Add each non-empty line of the text as an item at the end of the list.",
    args = text_arg,
    run = function(b, args)
      local n = add_lines(b, args.text)
      if n == 0 then error("text is empty", 0) end
      flash(b, added_msg(n))
      return { added = n, index = #items(b) }
    end,
  },
  items = {
    title = "List Todos",
    description = "List every item, in order, with whether it is done, its priority, dates and todo.txt line.",
    run = function(b)
      local out = {}
      for i, it in ipairs(items(b)) do
        out[i] = { index = i, text = it.text, done = it.done, priority = it.priority,
                   created = it.created, completed = it.completed, line = format_todo(it) }
      end
      return { items = rex.json.array(out) }
    end,
  },
  toggle = {
    title = "Toggle Todo",
    description = "Mark an item done, or not done if it already is.",
    args = index_arg,
    run = function(b, args)
      check_index(b, args.index)
      local it = items(b)[args.index]
      set_done(it, not it.done)
      return { done = it.done }
    end,
  },
  remove = {
    title = "Remove Todo",
    description = "Remove an item from the list.",
    args = index_arg,
    run = function(b, args)
      check_index(b, args.index)
      table.remove(items(b), args.index)
      clamp_sel(b)
      return {}
    end,
  },
  close = {
    title = "Close Todo",
    description = "Close this todo list.",
    run = function(b) b:close(); return {} end,
  },
  clear_done = {
    title = "Clear Done Todos",
    description = "Remove every item that is done.",
    run = function(b) return { removed = clear_done(b) } end,
  },
}

for _, m in pairs(methods) do m.run = with_file(m.run) end

rex.block_type({
  name = "com.dschniepp.todo",
  title = "Todo",
  description = "A checklist kept in a todo.txt file, ~/todo.txt unless the file option names another.",
  options = {
    type = "object",
    properties = {
      file = { type = "string", description = "The todo.txt file that holds the list. ~ means your home folder. Defaults to ~/todo.txt." },
    },
    additionalProperties = false,
  },
  key = with_file(on_key),
  on = {
    paste = with_file(on_paste),
    -- Pick up changes made elsewhere, such as in an editor, on focus.
    focus = function(b) sync(b); return true end,
  },
  methods = methods,
  draw = draw,
})
