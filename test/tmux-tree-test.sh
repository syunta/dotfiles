#!/bin/sh
# Tests for the tree of prefix + w keeping what was folded in it (.tmux.conf,
# bin/tmux-tree): the tree is opened and used with keys, as a user does, in a
# tmux of its own that is shown by a second one, and read from the screen.
#   usage: sh test/tmux-tree-test.sh
set -u
REPO=$(cd "$(dirname "$0")/.." && pwd)
T=$(mktemp -d)
# the two servers of this test, away from the one of the user
export TMUX_TMPDIR="$T"
unset TMUX TMUX_PANE
I() { tmux -L in "$@"; }    # the tmux under test
O() { tmux -L out "$@"; }   # the one that shows it: its pane is the terminal
trap 'I kill-server 2>/dev/null; O kill-server 2>/dev/null; rm -rf "$T"' EXIT
fail=0
# check NAME CONDITION: the tree as it is on the screen is the failure message
check() { if eval "$2"; then echo "PASS: $1"; else echo "FAIL: $1 (got [$(eval "${3:-tree}")])"; fail=1; fi; }
wait_for() { n=0; until eval "$1"; do n=$((n+1)); [ $n -ge 50 ] && return 1; sleep 0.1; done; }

# The lines of the tree on the screen, without the key in front of each:
#   - a: 2 windows
#   ├─→ + 0: sh*
tree() { O capture-pane -p | sed -n 's/^([^)]*) *//p'; }
has() { tree | grep -q -e "$1"; }
mode() { I display-message -p -t "$PANE" '#{pane_mode}'; }
# open [KEY]: prefix + w (or prefix + KEY) in the pane the client shows
open() {
  PANE=$(I display-message -p -t "$CLIENT" '#{pane_id}')
  O send-keys C-b "${1:-w}"
  wait_for '[ "$(mode)" = tree-mode ] && has "^[-+] "'
}
# key KEY...: keys typed in the tree; then the screen is given time to follow
key() { O send-keys -- "$@"; sleep 0.3; }
# shut: close the tree; what was folded in it is then taken over
notes() { I show-options -gqv @tree_log; }
shut() { key q; wait_for '[ -z "$(mode)" ] && [ -z "$(notes)" ]'; }
# where the client is: session:window
at() { I display-message -p -t "$CLIENT" '#{session_name}:#{window_index}'; }

# The tree lines of .tmux.conf, with the script of this repository
mkdir "$T/bin"; cp "$REPO/bin/tmux-tree" "$T/bin/tmux-tree"
grep -E '^(set -g @(pane|tree|claude)_|set -s command-alias\[9|bind (w|C-w) |bind -T tree |set-hook -g pane-mode-changed)' "$REPO/.tmux.conf" |
  sed "s|~/.local/bin/tmux-tree|$T/bin/tmux-tree|g" > "$T/test.conf"
echo 'set -g default-shell /bin/sh' >> "$T/test.conf"

# a: 0, 1 (two panes)   b: 0, 1 (the client is here)   c: 0
I -f "$T/test.conf" new-session -d -s a -x 100 -y 40
I new-window -d -t a:; I split-window -d -t a:1
I new-session -d -s b -x 100 -y 40; I new-window -t b:
I new-session -d -s c -x 100 -y 40
O -f /dev/null new-session -d -x 100 -y 40 "tmux -L in attach -t b"
wait_for '[ -n "$(I list-clients -F "#{client_name}")" ]'
CLIENT=$(I list-clients -F '#{client_name}')

echo "== as tmux opens it"
open
check "sessions are unfolded, windows folded" \
  'has "^- a: 2 windows" && has "─→ + 1: " && has "^- b: " && has "^- c: "'
shut

echo "== a folded session"
open; key g; key -
check "- folds the session" 'has "^+ a: " && ! has "^- a: "'
shut
open
check "it is still folded when the tree is opened again" 'has "^+ a: " && has "^- b: " && has "^- c: "'
key Enter; wait_for '[ -z "$(mode)" ]'
check "and the line of the window the client is in is the selected one" '[ "$(at)" = b:1 ]' at

open; key g; key +
check "+ unfolds it" 'has "^- a: "'
shut
open
check "it is still unfolded when the tree is opened again" 'has "^- a: "'
shut

echo "== an unfolded window"
open; key g j j; key l
check "l unfolds the window: its panes" 'has "─→ - 1: " && has "─→ 1: "'
shut
open
check "it is still unfolded when the tree is opened again" 'has "─→ - 1: " && has "─→ 1: "'
key Enter; wait_for '[ -z "$(mode)" ]'
check "and the line of the window the client is in is the selected one" '[ "$(at)" = b:1 ]' at

open; key g; key -; shut
open
check "a folded session keeps it" 'has "^+ a: " && ! has "─→ - 1: "'
key g; key +
check "unfolded as it was, with the session" 'has "─→ - 1: " && has "─→ 1: "'
key j j j; key h
check "h on a pane folds its window" 'has "─→ + 1: " && ! has "─→ 1: "'
key l; key j; key l; key g j j; key h   # l on a pane: nothing to unfold
shut
open
check "it is still folded when the tree is opened again" 'has "^- a: " && has "─→ + 1: " && ! has "─→ - 1: "'
shut

echo "== the session the client is in"
open; key -
check "- on its window folds the session" 'has "^+ b: "'
shut
open
check "it is still folded when the tree is opened again" 'has "^- a: " && has "^+ b: " && has "^- c: "'
key Enter; wait_for '[ -z "$(mode)" ]'
check "and its line is the selected one" '[ "$(at)" = b:1 ]' at
open; key Right
check "Right unfolds it" 'has "^- b: "'
shut

echo "== all the sessions at once"
open; key g j j; key l   # a window of a unfolded: the keys leave it so
key M--
check "M-- folds them" '[ "$(tree | grep -c "^+ ")" = 3 ] && [ "$(tree | wc -l | tr -d " ")" = 3 ]'
shut
open
check "they are still folded when the tree is opened again" '[ "$(tree | grep -c "^+ ")" = 3 ] && [ "$(tree | wc -l | tr -d " ")" = 3 ]'
key g j; key l
check "one of them unfolded" 'has "^+ a: " && has "^- b: " && has "^+ c: "'
shut
open
check "is the one unfolded when the tree is opened again" 'has "^+ a: " && has "^- b: " && has "^+ c: "'
key M-+
check "M-+ unfolds them" '[ "$(tree | grep -c "^- ")" = 3 ] && has "─→ - 1: " && has "─→ 1: "'
shut
open
check "they are still unfolded when the tree is opened again" '[ "$(tree | grep -c "^- ")" = 3 ] && has "─→ - 1: " && has "─→ 1: "'
key Enter; wait_for '[ -z "$(mode)" ]'
check "and the line of the window the client is in is the selected one" '[ "$(at)" = b:1 ]' at
open; key g j j; key h; shut   # the window of a folded again

echo "== what is folded belongs to the session, not to its name or place"
open; key g; key -; shut
I rename-session -t a z
I new-session -d -s 'd e' -x 100 -y 40
open
check "a renamed session is still folded, a new one unfolded" 'has "^+ z: " && has "^- d e: "'
key G; key -
check "a session with a space in its name is folded" 'has "^+ d e: "'
shut
open
check "and still folded when the tree is opened again" 'has "^+ z: " && has "^+ d e: "'
key Enter; wait_for '[ -z "$(mode)" ]'
check "and the line of the window the client is in is the selected one" '[ "$(at)" = b:1 ]' at
I rename-session -t z a; I kill-session -t 'd e'

echo "== prefix + C-w: the panes of Claude Code only"
I set-option -p -t a:1.0 @command claude
I set-option -p -t c:0.0 @command claude
open C-w
check "all is unfolded there, whatever is folded in the whole tree" 'has "^- a: " && has "^- c: " && ! has " b: "'
key G; key -
check "what is folded there" 'has "^+ c: "'
shut
open C-w
check "is unfolded when it is opened again" 'has "^- a: " && has "^- c: " && ! has " b: "'
shut
open
check "and was not folded in the whole tree" 'has "^+ a: " && has "^- b: " && has "^- c: "'
shut

echo "== without the script"
mv "$T/bin/tmux-tree" "$T/bin/tmux-tree.away"
open
check "the tree opens as tmux has it" 'has "^- a: " && has "^- b: " && has "^- c: "'
key q; wait_for '[ -z "$(mode)" ]'
mv "$T/bin/tmux-tree.away" "$T/bin/tmux-tree"
open
check "and with it again, as it was folded" 'has "^+ a: " && has "^- b: " && has "^- c: "'
shut

echo "== another pane leaves a mode while the tree is open"
open
I copy-mode -t c:0; I send-keys -t c:0 -X cancel
wait_for '[ -z "$(I display-message -p -t c:0 "#{pane_mode}")" ]'
key g; key +
shut
open
check "what is unfolded after that is still noted" 'has "^- a: "'
key g; key -
shut

echo "== outside the tree"
check "the history of the command prompt has one line of it" \
  '[ "$(I show-prompt-history -T command | grep -c "^[0-9]")" = 1 ]' 'I show-prompt-history -T command'
check "keys are looked up as before" '[ "$(I show-options -gv key-table)" = root ]' 'I show-options -gv key-table'
O send-keys -l 'echo h-l+h'; O send-keys Enter
check "the keys that fold reach the program in the pane" \
  'wait_for "O capture-pane -p | grep -qx h-l+h"' 'O capture-pane -p'

[ $fail -eq 0 ] && echo "ALL PASSED" || echo "SOME FAILED"
exit $fail
