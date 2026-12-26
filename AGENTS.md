# AGENTS.md: Rex todo block

A todo-list block for the [Rex](https://www.superlogical.com/rex/docs) terminal,
written as a Lua block plugin. Most of the block API is undocumented; this file
lists where to look and what was already found.

## Files

| What | Where |
| --- | --- |
| Source (edit this) | `todo.lua` |
| Smoke test | `dev/test.sh`: starts a throwaway Rex server and runs the checks |
| Installed copy | `~/.config/rex/blocks/todo.lua` (a plain copy of `todo.lua`). The owner's `init.lua` adds `blocks/` to `package.path`; the README instead installs next to `init.lua`, which needs no path line. Rex has no plugin folder of its own in this version (the docs mention `--block-dir`, but this server doesn't have it). |
| The user's list | `~/todo.txt` in [todo.txt format](https://github.com/todotxt/todo.txt), or the file the block's `file` option names. This is real user data. |
| Plugin declaration | `~/.config/rex/init.lua`: `rex.plugin{ name = "todo", module = "todo" }`. |

The block type is `com.dschniepp.todo` (creator `com.dschniepp`, flavor
`todo`). The owner chose this name; don't change it. A type name needs a
creator of at least two labels plus a flavor.

## Workflow

1. Edit `todo.lua`.
2. Run `dev/test.sh`. Add a check there for each new behavior.
3. Install: `cp todo.lua ~/.config/rex/blocks/todo.lua && rex config reload`.
   Reloading restarts a plugin whose Lua files changed (the log says "restarting
   a block plugin, because its Lua files changed") and starts newly declared
   ones; open blocks survive and pick up the new code.
4. Check the live server: `rex server logs | grep plugin=todo`.

Never test against the user's real server, their open todo list, their
`~/todo.txt` or their clipboard without saying so first. `dev/test.sh` gives
its block a `file` inside its own temporary folder; keep it that way. To try a
change by hand, run `dev/test.sh --keep` and point `REX_SERVER` at the server
it prints. Stop that server afterwards.

If you rename the block type, open blocks of the old type break. Before
installing, save their items (`rex block call -b BLOCK items '{}'`). Afterwards,
recreate them next to the old block (`rex block new TYPE -b OLD --split right`),
then `rex swap` and close the old block.

## Where to find answers

Look in this order:

1. **Official docs.** These cover `init.lua`, actions, `rex do` scripts and
   events, but not `rex.block_type`. Append `.md` to a page's address to get
   Markdown:
   - Index: `curl -s https://www.superlogical.com/rex/docs/llms.txt`
   - Lua API, including which functions work where: `/rex/docs/reference/lua.md`
   - Events: `/rex/docs/reference/events.md` and `/rex/docs/automate/lua-events.md`
   - Actions: `/rex/docs/customize/actions.md`
2. **The server's own API descriptions.** `rex api list`, `rex api describe METHOD`
   (examples and validation notes), `rex actions`, `rex block types`, and
   `rex api call session.describe_block '{"session_id":…,"block_id":…}'` (a block's
   methods and events). For the app's own actions and keys, run
   `rex -C <client-id> api call client.keymap '{}'`.
3. **Warnings from the server log.** `rex.block_type`, `rex.tui.style`,
   `frame:hints` and the others name unknown fields and unsupported events in
   the log, so a probe that passes a guessed field tells you whether it exists.
4. **The binary's strings.** The built-in blocks (file browser, viewer,
   terminal) are compiled Go, so there is no Lua source to copy. The error texts
   do document the API, though:
   `strings -n 6 "$(command -v rex)" | grep -E 'luablock|luatui|self:'`.
   For example, `self:emit: block type %q declares no event %q` told us how emit works.
5. **A probe plugin.** Write a tiny block type (`dev.probe.box`) on a throwaway
   server that prints what you need (`pairs()` over tables, `type()` of
   userdata, a dump of each event) and read it back with `rex capture`. Copy the
   server setup from `dev/test.sh`.

Read the Rex skill (`rex skill show`) for CLI basics.

## The block API, as found by probing (Rex 1.0.3-snapshot.2524)

The official examples (Mitchell Hashimoto's slides,
https://hachyderm.io/@mitchellh/117826810936218263, for Rex Server 1.1) use an
object style: `local Todo = rex.block_type{ name, title }`, then
`function Todo:draw(frame)` and so on, each handler where it is defined. Both
that and one table work. This block passes everything in one
`rex.block_type{...}` table (the owner's choice); assigning the handlers to the
type afterwards also works but only pays off if the whole file uses the
object style.

- `rex.block_type{ name, title, description, options (JSON schema), draw(b, f),
  create(b), key(b, ev), on = { mouse, paste, focus, resize }, methods = { name =
  { title, description, args, run(b, args), keys = {"q"} } }, events }`.
- Method `args` can be short types, `{ text = "string", index = "integer" }`;
  Rex validates them before `run`. A method with a `title` and no args shows in
  the command palette.
- `b:input{ title, text }` opens Rex's own one-line prompt at the bottom of the
  block and waits: enter returns the text, esc returns nil. Pastes go into it,
  and keys typed there never reach `key`. This block uses it for add and edit;
  the filter keeps its own `ui.field` because it updates as you type.
- `Todo.keys` (per-key handlers, `function Todo.keys:r()`) exists, but key
  handlers win over `key(b, ev)` and would eat letters typed into the filter
  field, so this block dispatches from `on_key`.
- `on["terminal.program_status_changed"]` and other `terminal.*` events can be
  declared on a block (accepted without warnings; delivery not verified).
- `rex.block("label"):add{ ... }` calls a block's method from `init.lua` or
  another block; `rex block inspect` lists methods.
- An open block keeps the method list (`session.describe_block`) it was created
  with, even after the plugin restarts. Check new method schemas on a new block.
  There is no `drop` field and no `wheel` event: the wheel arrives as a mouse
  event.
- `b.state` is saved across restarts. `b.cache` lives in memory only. Also
  `b.options` and `b.id`. Methods: `b:close()`, `b:copy(text)`, `b:redraw()`,
  `b:emit(name, fields)` (only for events the type declares, never from `draw`).
- Frames start at 1. `cut_top`, `cut_bottom`, `cut_left` and `cut_right(n)`
  return two frames. Also `print`, `print_right`, `fill`, `field`,
  `list{items, columns, selected}` (returns an object with `:at(x, y)` → item
  index and `:move(sel, n)`), and `hints{{key, label}}` (returns an object with
  `:at(x, y)` → the clicked hint's key).
- A list cell is a string, a styled span, or a table of those. Joining spans
  with `..` fails.
- `rex.tui.style{ fg, bg, bold, dim, italic, underline, strikethrough, link =
  url }` returns a function you call on text. `link` makes an OSC 8 hyperlink.
  Colors are names such as `"bright_black"`.
- **This block registers no mouse handler on purpose** (the owner's choice):
  with none, Rex turns no mouse reporting on, so a plain drag selects text
  natively and ⌘C copies. Any `on.mouse` handler turns mouse reporting
  (1002/1006) on and takes that away (then only shift+drag selects). Don't add
  click handling back. `dev/test.sh` checks "no mouse reporting".
- Also available: `rex.fs.home_dir`, `rex.text.width/pad/truncate`,
  `rex.json.array` and `rex.log`.

## Storage (todo.txt)

- Items live in `b.cache.items`, parsed from the file: `{ done, priority,
  created, completed, text, raw, orig }`. `text` is the description with its
  `+project`, `@context` and `key:value` words. `format_todo` writes `raw`
  back unchanged unless a field changed, so lines the user wrote by hand keep
  their exact spelling.
- Every handler is wrapped in `with_file` (`key`, `paste`, every
  method's `run`): `sync` re-reads the file if it changed on disk, the handler
  runs, and `save` writes only if the text differs (to `file.tmp`, then
  `os.rename`). The focus handler only syncs. Plain `io`/`os` work in plugins
  (`io.popen` and `os.execute` don't).
- Change items through `new_item`, `set_done` (completion date, `pri:X`
  round trip), `apply_edit` and `editable`, never by assigning `it.done` or
  `it.text` directly.

## Gotchas we already hit

- **Keys:** a method's `keys` (and the `keys` table) take precedence over
  `key(b, ev)`. A text field would then lose those letters, so this block
  dispatches every key from `on_key` itself.
- **Links:** URLs are drawn as OSC 8 hyperlinks; Rex opens them on ⌘-click.
  A block with a mouse handler gets the click itself and may not emit or
  declare `url_clicked`. Rex has no setting for plain-click links.
- **Plugin environment:** a bare `PATH` without `rex`. The block runs no
  external programs and must work on Linux and Windows too: never hard-code
  install paths, and use `rex.fs.home_dir()`, not `$HOME`. `dev/test.sh` starts
  its server with `env -i` to match.
- **Clipboard:** with no text selected, the app sends ⌘C to the block as the
  key `cmd+c`, and `copy_item` calls `b:copy`. That reaches the clipboard for
  keys from the app, not for keys sent with `rex send-key` (no app to copy
  to). With text selected, Rex copies the text itself. Pasting (⌘V, Paste into
  Pane) arrives as `on_paste`. The block never reads the clipboard itself.
  Only macOS has been tested.
- **Blocks can't drive the app.** `rex.client.perform` from a block fails:
  "a block cannot call client.perform. It can call the methods of its own
  session and those of the other blocks in it". So a key can't trigger the
  app's `pane.paste` ("Paste into Pane"), and a block can't learn the app's
  platform, which is why the help lists both `cmd+c` and `ctrl+c`.
- **No selection access.** Selections in other panes live in the app. A plugin
  can't listen for `terminal.selection_copied`: `rex.on` works only in
  `rex do` scripts. A ⌘⇧Y "add selection" shortcut was tried twice and
  removed: reading the clipboard needed per-OS programs on the server, and an
  `init.lua` action chaining `pane.copy`, `session.focus_block` and
  `pane.paste` pasted into the wrong pane (focus changes race the queued app
  actions). The owner chose to drop the feature; copy and paste instead.
- **Testing input:** `dev/test.sh` has `keys K...` (`rex send-key`, then a
  0.3 s wait, since `send-key` returns before the block has acted) and
  `typ TEXT` (`rex send`). A `block.event` key payload does nothing.
  `rex send-key -b B G` does not deliver a capital G; use `shift+g` (or `rex send`).
  Keep the test pane tall enough that the list doesn't scroll.
- **No help or overlay API.** Lua frames only have `fill`, `print`,
  `print_right`, `hints`, `list`, `field`, `text_view`, `width` and `height`,
  and Rex draws no key help for Lua blocks. The `?` box (`draw_help`) is drawn
  by hand to look like the file browser's. Keep `HELP` in step with `normal`
  and `LIST_ALIAS` (other key names, such as `down` for `j`; `SAME_KEY` maps
  `esc` to `escape`, which the real app sends).
  `f:print(x, y, ...)` takes several spans; pass a table with `unpack(spans)`,
  never `a and unpack(t) or b`, which keeps only the first span.
- **`?` in tests:** `rex send-key` rejects `?`; type it with `rex send -b B "?"`.
- **Focus in tests:** a focus `in` event alone, sent to a block that already
  has focus, is dropped. Send `out`, then `in`.
- **Filter:** with a filter active, list rows are positions among
  `visible(b)`, not item indexes. Map them with `visible`/`pos_of` (`move`,
  `selected`); `b.state.sel` and the methods always use real
  item indexes.
- `rex capture --format vt` shows styles and OSC 8 links. Run `grep` with
  `LC_ALL=C`.
