#!/bin/sh
# Tests for the window list format in .tmux.conf (window-status-format).
# Runs against a throwaway tmux server (own socket); the real tmux sessions
# are not touched.   usage: sh test/tmux-window-status-test.sh
set -u
REPO=$(cd "$(dirname "$0")/.." && pwd)
# /tmp, not $TMPDIR: the tmux socket path must stay under ~100 characters
T=$(mktemp -d /tmp/tmxw.XXXXXX)
unset TMUX TMUX_PANE
export TMUX_TMPDIR="$T"
fail=0
check() { if eval "$2"; then echo "PASS: $1"; else echo "FAIL: $1 (got [$(label)])"; fail=1; fi; }
wait_for() { n=0; until eval "$1"; do n=$((n+1)); [ $n -ge 50 ] && return 1; sleep 0.1; done; }

# What the status line shows for a window (default: window 0)
label() { tmux display-message -p -t "w:${1:-0}" "#{E:${2:-window-status-format}}" 2>/dev/null; }

# Only the window list lines: the rest of .tmux.conf needs the real environment
grep -E '^setw? -g window-status-(current-)?format ' "$REPO/.tmux.conf" > "$T/test.conf"
check ".tmux.conf sets both window list formats" '[ "$(wc -l < "$T/test.conf")" -eq 2 ]'

echo "== one pane"
tmux -f "$T/test.conf" new-session -d -s w -x 200 -y 50 "zsh -f"
P0=$(tmux display-message -p -t w:0.0 '#{pane_id}')
wait_for '[ "$(label)" = "0:\$*" ]'
check "pane at the prompt is shown as \$" '[ "$(label)" = "0:\$*" ]'

tmux set-option -p -t "$P0" @command "claude --resume abc"
check "running command is shown by its first word" '[ "$(label)" = "0:claude*" ]'

echo "== several panes: only the active one is shown"
P1=$(tmux split-window -t "$P0" -P -F '#{pane_id}' "zsh -f")
wait_for '[ "$(label)" = "0:\$*" ]'
check "new active pane at the prompt hides the other pane's command" '[ "$(label)" = "0:\$*" ]'

tmux set-option -p -t "$P1" @command "pnpm -C frontend/assets run dev"
check "command of the active pane is shown" '[ "$(label)" = "0:pnpm*" ]'

tmux select-pane -t "$P0"
check "selecting another pane switches to its command" '[ "$(label)" = "0:claude*" ]'

tmux set-option -p -u -t "$P0" @command
check "finished command goes back to \$" '[ "$(label)" = "0:\$*" ]'

tmux split-window -t "$P0" "sleep 300"
wait_for '[ "$(label)" = "0:sleep*" ]'
check "command without @command falls back to the process name" '[ "$(label)" = "0:sleep*" ]'

check "current window uses the same format" \
  '[ "$(label 0 window-status-current-format)" = "0:sleep*" ]'

echo "== window names"
tmux rename-window -t w:0 api
check "window renamed by hand keeps its name" '[ "$(label)" = "0:api:sleep*" ]'

tmux new-window -d -t w:1 "zsh -f"
wait_for '[ "$(label 1)" = "1:\$ " ]'
check "window without flags ends with a space" '[ "$(label 1)" = "1:\$ " ]'

tmux kill-server
rm -rf "$T"
[ $fail -eq 0 ] && echo "ALL PASSED" || echo "SOME FAILED"
exit $fail
