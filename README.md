# Todo for Rex

> [!IMPORTANT]
> This is an experiment to explore what Rex's block API makes possible. It was
> created by AI against the Rex snapshot channel (Rex 1.0.3-snapshot.2524).
> Everything in it is based only on publicly available information: the Rex
> documentation, the CLI's own help, and what the server reports. There was no
> access to Superlogical's MCP server or Discord. The repository may therefore
> contain bad practices, or workarounds for things Rex already handles
> properly. Don't treat it as a reference for how Rex plugins should be
> written.

A todo list block for the [Rex](https://www.superlogical.com/rex/docs)
terminal, written as a Lua block plugin. The list lives in a plain
[todo.txt](https://github.com/todotxt/todo.txt) file, so any editor or todo.txt
app can work on it too.

```
 todo.txt  /travel                              2 of 11 shown · 9 open · 2 done
 [ ]  (A) Renew passport before the trip +Travel @errands due:2027-01-15
 [ ]  (B) Book train tickets to Hamburg +Travel @computer
a add · space done · e edit · d del · J/K move · ? help · / filter · q close
```

## Install

1. Copy `todo.lua` next to your configuration file, as
   `~/.config/rex/todo.lua`. Rex finds Lua modules stored beside `init.lua`.
2. Declare the plugin in `~/.config/rex/init.lua`:

   ```lua
   rex.plugin({ name = "todo", module = "todo" })
   ```

3. Run `rex config reload`, which starts the declared plugins. After updating
   `todo.lua`, restart just this plugin:

   ```sh
   rex api call server.plugin_restart '{"name":"todo"}'
   ```

To keep plugins in a subfolder instead, such as `~/.config/rex/blocks/`, add
it to Lua's module path before the `rex.plugin` line:

```lua
package.path = os.getenv("HOME") .. "/.config/rex/blocks/?.lua;" .. package.path
```

## Open a list

```sh
rex block new com.dschniepp.todo                                  # ~/todo.txt
rex block new com.dschniepp.todo '{"file":"~/work/todo.txt"}'     # another file
```

| Option | Meaning |
| --- | --- |
| `file` | The todo.txt file that holds the list, also shown as its heading. `~` is your home folder. Defaults to `~/todo.txt`. The file is created when you add the first item. |

Blocks that show the same file show the same list. To try the block with sample
data, open a copy of [`examples/todo.txt`](examples/todo.txt):

```sh
cp examples/todo.txt ~/todo-sample.txt
rex block new com.dschniepp.todo '{"file":"~/todo-sample.txt"}'
```

## Keys

| Key | Action |
| --- | --- |
| <kbd>j</kbd> / <kbd>k</kbd>, <kbd>↓</kbd> / <kbd>↑</kbd> | Move the selection |
| <kbd>g</kbd> / <kbd>G</kbd>, <kbd>Home</kbd> / <kbd>End</kbd> | First / last item |
| <kbd>a</kbd> | Add an item below the selection |
| <kbd>e</kbd> | Edit the selected item |
| <kbd>Space</kbd> | Check off, or back on |
| <kbd>d</kbd> | Delete (then <kbd>u</kbd> to undo) |
| <kbd>J</kbd> / <kbd>K</kbd> | Move the item down / up |
| <kbd>⌘C</kbd> or <kbd>Ctrl+C</kbd> | Copy the selected item (when no text is selected) |
| <kbd>/</kbd> | Filter (see below) |
| <kbd>c</kbd> | Remove all checked-off items |
| <kbd>Esc</kbd> | Clear the filter |
| <kbd>q</kbd> | Close the block (the list stays in the file) |
| <kbd>?</kbd> | Show all keys (<kbd>Esc</kbd>, <kbd>?</kbd> or <kbd>q</kbd> closes) |

While adding or editing, <kbd>Enter</kbd> saves and <kbd>Esc</kbd> cancels.

## Mouse

The block takes no mouse input, so Rex handles the mouse as it does in a
terminal: drag to select text, then press <kbd>⌘C</kbd> (<kbd>Ctrl+C</kbd> on
Linux/Windows) to copy it. Everything else, including the bottom bar's
actions, is keyboard only.

## Filter

<kbd>/</kbd> opens a filter field, and the list narrows as you type to the
items that contain every word, in any case: `+travel @computer` finds items
with both. <kbd>Enter</kbd> keeps the filter and returns to the list, where
keys act on the items shown. <kbd>Esc</kbd> clears it.

## Pasting

Pasting into the block (<kbd>⌘V</kbd>, <kbd>Ctrl+V</kbd> or "Paste into Pane")
adds one item per line. Markdown checklists (`- [ ] …`, `- [x] …`), bullets,
numbered lists and todo.txt lines are understood.

## The file

The list is a [todo.txt](https://github.com/todotxt/todo.txt) file, one task per line:

```
(A) 2026-12-26 Renew passport before the trip +Travel @errands due:2027-01-15
2026-12-27 Buy milk, eggs and coffee +Groceries @store
x 2026-12-27 2026-12-20 Pay the electricity bill +Home pri:A
```

- **Priority:** type `(A)` at the start when adding or editing, as in
  `(B) call Mom @phone`. A is red, B yellow and C green.
- **Dates:** new items get today as their creation date. Checking an item off
  adds today as its completion date and turns its priority into a `pri:A` tag,
  as the todo.txt spec suggests. Checking it back on restores the priority.
- **Projects, contexts and tags:** `+projects` are magenta, `@contexts` cyan,
  and `key:value` tags such as `due:` are dimmed.
- **Hand-written lines:** lines you didn't change through the block are written
  back exactly as they were.
- **Saving:** the block re-reads the file before every action and on focus,
  and saves after every change through a temporary file, so the file is never
  half-written.

## Scripting

Scripts can call these methods, as can `rex block call -b BLOCK METHOD ARGS`:

| Method | Args | Does |
| --- | --- | --- |
| `add` | `{"text": "..."}` | Add one item per line at the end; todo.txt syntax and list markers work |
| `items` | | List items with their priority, dates and todo.txt line |
| `toggle` | `{"index": 1}` | Check an item off, or back on |
| `remove` | `{"index": 1}` | Remove an item |
| `clear_done` | | Remove all checked-off items |
| `close` | | Close the block |

Indexes count from 1, in file order.

## Limitations

Changes made to the file elsewhere appear on your next key press in the
block, or when it gets focus, not while it sits idle. If the block and another
program save at the same moment, the last save wins.

## Development

Run `dev/test.sh` to test `todo.lua` on a throwaway Rex server with a
temporary todo.txt. [`AGENTS.md`](AGENTS.md) covers the undocumented Rex block
API, where to look things up, and the problems already solved.

## License

[MIT](LICENSE)
