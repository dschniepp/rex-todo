#!/bin/bash
# Smoke-tests todo.lua on a throwaway Rex server, never the real one.
#
#   dev/test.sh            run the checks below
#   dev/test.sh --keep     leave the server running afterwards (prints how to reach it)
#
# The server starts with a bare environment, like the real server gives its
# plugins (PATH=/usr/bin:/bin:..., no REX_BIN_DIR). No check touches the
# clipboard.
set -u
HERE=$(cd "$(dirname "$0")/.." && pwd)
WORK=${TMPDIR:-/tmp}/rex-todo-test.$$
REXBIN=$(command -v rex) || { echo "rex is not on PATH"; exit 1; }
mkdir -p "$WORK/blocks" "$WORK/state"
cp "$HERE/todo.lua" "$WORK/blocks/todo.lua"
cat > "$WORK/init.lua" <<LUA
package.path = "$WORK/blocks/?.lua;" .. package.path
rex.plugin({ name = "todo", module = "todo" })
LUA

export REX_SERVER="unix://$WORK/s.sock"; unset REX_BLOCK REX_SESSION
env -i HOME="$HOME" PATH=/usr/bin:/bin:/usr/sbin:/sbin "$REXBIN" server run \
  --listen "$REX_SERVER" --config "$WORK/init.lua" --state-dir "$WORK/state" --restore=false \
  > "$WORK/server.log" 2>&1 &
SERVER=$!
cleanup() { kill $SERVER 2>/dev/null; wait $SERVER 2>/dev/null; rm -rf "$WORK"; }
[ "${1:-}" = "--keep" ] || trap cleanup EXIT
for _ in 1 2 3 4 5 6 7 8 9 10; do [ -S "$WORK/s.sock" ] && break; sleep 0.3; done

SID=$(rex new test); export REX_SESSION=$SID
# Always a file of its own, never ~/todo.txt.
TODO="$WORK/todo.txt"
B=$(rex block new com.dschniepp.todo "{\"file\":\"$TODO\"}" | tail -1)
call()  { rex api call block.method "{\"session_id\":\"$SID\",\"block_id\":\"$B\",\"method\":\"$1\",\"args\":$2}"; }
event() { rex api call block.event "{\"session_id\":\"$SID\",\"block_id\":\"$B\",\"event\":{\"type\":\"$1\",\"payload\":$2}}" >/dev/null; sleep 0.15; }
screen() { sleep 0.2; rex capture -b "$B" | sed 's/ *$//'; }
footer() { screen | tail -1 | sed "s/^ *//"; }
# keys K...: press each key, then give the block time to act.
keys()   { for k; do rex send-key -b "$B" "$k"; done; sleep 0.3; }
typ()    { rex send -b "$B" "$1"; }
blocks() { rex block list 2>/dev/null | grep -c com.dschniepp.todo; }
fail=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got [$2], want [$3]"; fail=1; fi; }

call resize '{"columns":90,"rows":16}' >/dev/null
for t in one two three; do call add "{\"text\":\"$t\"}" >/dev/null; done

D=$(date +%Y-%m-%d)
check "file has todo.txt lines" "$(cat "$TODO")" "$(printf '%s one\n%s two\n%s three' $D $D $D)"
# The block takes no mouse input, so Rex selects text natively.
check "no mouse reporting" "$(call modes '{}' | grep -o '"name":"mouse_event_[a-z0-9]*","number":[0-9]*,"set":true' | wc -l | tr -d ' ')" "0"
keys g j space
check "space toggles" "$(call items '{}' | grep -o '"done":true' | wc -l | tr -d ' ')" "1"
check "done line has dates" "$(sed -n 2p "$TODO")" "x $D $D two"
keys space
check "undone line" "$(sed -n 2p "$TODO")" "$D two"
event paste '{"text":"- [ ] four\n* [x] five"}'
check "paste adds lines" "$(footer)" "Added 2 items from the paste."
# Filter: items now are one two three four five; "o" matches one two four.
keys /; typ "O"; S=$(screen)
check "filter shows matches" "$(grep -cE '^ \[.\]  (one|two|four)$' <<<"$S")" "3"
check "filter hides the rest" "$(grep -cE 'three|five' <<<"$S")" "0"
check "heading is the file name" "$(head -1 <<<"$S" | grep -c '^ todo.txt ')" "1"
check "header shows filter" "$(head -1 <<<"$S" | grep -c '/O.*3 of 5 shown')" "1"
keys enter g j j space
check "j moves over shown items" "$(sed -n 4p "$TODO")" "x $D $D four"
keys space
keys /; typ "zzz"
check "no match hint" "$(screen | grep -c 'No items match')" "1"
keys escape
check "esc in field clears filter" "$(screen | grep -cE '^ \[.\]  ')" "5"
keys /; typ "five"; keys enter escape
check "esc in list clears filter" "$(screen | grep -cE '^ \[.\]  ')" "5"

# todo.txt priority, pri: on completion, outside edits, untouched lines.
keys end a; typ "(A) call mom +family @phone"; keys enter
check "priority line" "$(tail -1 "$TODO")" "(A) $D call mom +family @phone"
keys space
check "done keeps pri:" "$(tail -1 "$TODO")" "x $D $D call mom +family @phone pri:A"
keys space
check "undone restores priority" "$(tail -1 "$TODO")" "(A) $D call mom +family @phone"
check "add takes several lines" "$(call add '{"text":"- [ ] tmp one\ntmp two"}' | grep -o '"added":[0-9]*')" '"added":2'
call remove '{"index":8}' >/dev/null; call remove '{"index":7}' >/dev/null
call add '{"text":"Learn how to add 2+2"}' >/dev/null
VT=$(rex capture -b "$B" --format vt | LC_ALL=C cat -v)
check "project coloured" "$(printf '%s' "$VT" | LC_ALL=C grep -c '38;5;5m+family')" "1"
check "2+2 is not a project" "$(printf '%s' "$VT" | LC_ALL=C grep -c '38;5;5m+2')" "0"
call remove '{"index":7}' >/dev/null
check "priority drawn" "$(screen | grep -c '(A) call mom +family @phone')" "1"
printf 'x  odd   spacing kept\n' >> "$TODO"
# Editing elsewhere moves focus away and back; an "in" alone is dropped.
event focus '{"action":"out"}'; event focus '{"action":"in"}'
check "outside edit shows" "$(screen | grep -c 'odd   spacing kept')" "1"
keys g space
check "untouched line kept as is" "$(tail -1 "$TODO")" "x  odd   spacing kept"

call add '{"text":"see https://example.com."}' >/dev/null
check "link drawn as OSC 8" "$(rex capture -b "$B" --format vt | LC_ALL=C grep -o '8;id=[^;]*;https://example.com' | head -1 | sed 's/id=[^;]*;//')" "8;https://example.com"
keys g e; typ " edited"; keys enter
check "edit saves" "$(sed -n 1p "$TODO")" "x $D $D one edited"
keys e; typ " nope"; keys escape
check "esc cancels the edit" "$(sed -n 1p "$TODO")" "x $D $D one edited"
# Another program adds a line above while the Edit prompt is open.
keys g e; { echo "inserted elsewhere"; cat "$TODO"; } > "$TODO.new" && mv "$TODO.new" "$TODO"
typ " again"; keys enter
check "edit finds its item after outside change" "$(sed -n 2p "$TODO")" "x $D $D one edited again"
keys a; typ "quiet q"; keys enter
check "q types in the field" "$(screen | grep -c 'quiet q')" "1"
keys escape g cmd+c
# With no app connected, the copy has nowhere to go; either message proves the key arrived.
check "cmd+c copies the item" "$(footer | grep -cE "^(Copied the item\.|Couldn't copy)")" "1"
keys ctrl+c
check "ctrl+c copies the item" "$(footer | grep -cE "^(Copied the item\.|Couldn't copy)")" "1"
keys escape
check "footer ends with q close" "$(footer)" "a add · space done · e edit · d del · J/K move · ? help · / filter · q close"
typ "?"; S=$(screen)
check "? opens shortcuts" "$(grep -c 'Todo Shortcuts' <<<"$S")" "1"
check "help rows drawn" "$(grep -c 'Keyboard Shortcuts\|Add Item' <<<"$S")" "1"
check "short pane scrolls help" "$(grep -c 'j more' <<<"$S")" "1"
typ "q"; sleep 0.3
check "q closes help, not the list" "$(screen | grep -c 'Todo Shortcuts') $(blocks)" "0 1"
typ "?"; keys escape
check "esc closes help" "$(screen | grep -c 'Todo Shortcuts')" "0"
keys q
check "q closes the block" "$(blocks)" "0"

if grep -qiE 'level=(WARN|ERROR)|callback failed' "$WORK/server.log"; then
  echo "FAIL server log has warnings:"; grep -iE 'level=(WARN|ERROR)|callback failed' "$WORK/server.log" | cut -c1-300; fail=1
fi
[ "${1:-}" = "--keep" ] && echo "server left running: REX_SERVER=$REX_SERVER REX_SESSION=$SID (kill $SERVER)"
exit $fail
