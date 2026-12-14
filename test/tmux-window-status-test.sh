#!/bin/sh
# Tests for the window lists in .tmux.conf (the status line and the prefix + w
# tree) and the Claude Code hook that feeds them and sends the notifications
# (claude/hooks/tmux-claude-state.sh).
# Runs against a throwaway tmux server (own socket); the real tmux sessions
# are not touched.   usage: sh test/tmux-window-status-test.sh
set -u
REPO=$(cd "$(dirname "$0")/.." && pwd)
HOOK=$REPO/claude/hooks/tmux-claude-state.sh
# /tmp, not $TMPDIR: the tmux socket path must stay under ~100 characters
T=$(mktemp -d /tmp/tmxw.XXXXXX)
unset TMUX TMUX_PANE
export TMUX_TMPDIR="$T"
fail=0
# check NAME CONDITION [COMMAND printing what was got, for the failure message]
check() { if eval "$2"; then echo "PASS: $1"; else echo "FAIL: $1 (got [$(eval "${3:-label}")])"; fail=1; fi; }
wait_for() { n=0; until eval "$1"; do n=$((n+1)); [ $n -ge 50 ] && return 1; sleep 0.1; done; }

# What the status line shows for a window (default: window 0)
label() { tmux display-message -p -t "w:${1:-0}" "#{E:${2:-window-status-format}}" 2>/dev/null; }

# Only the window list lines: the rest of .tmux.conf needs the real environment
grep -E '^(set -g @(pane|tree)_|setw? -g window-status-(current-)?format |bind w )' "$REPO/.tmux.conf" > "$T/test.conf"
check ".tmux.conf sets the window list formats" '[ "$(wc -l < "$T/test.conf")" -eq 7 ]' 'cat "$T/test.conf"'

echo "== one pane"
tmux -f "$T/test.conf" new-session -d -s w -x 200 -y 50 "zsh -f"
P0=$(tmux display-message -p -t w:0.0 '#{pane_id}')
wait_for '[ "$(label)" = "0:\$*" ]'
check "pane at the prompt is shown as \$" '[ "$(label)" = "0:\$*" ]'

tmux set-option -p -t "$P0" @command "claude --resume abc"
check "running command is shown by its first word" '[ "$(label)" = "0:claude*" ]'

echo "== Claude Code state (@claude, set by claude/hooks/tmux-claude-state.sh)"
# The hook as Claude Code runs it in the pane: $TMUX_PANE set, hook input on stdin.
# osascript is replaced by a script that writes the notification to a file as
# "title|subtitle|body", so the tests send no real notification.
mkdir "$T/bin"
cat > "$T/bin/osascript" <<EOF
#!/bin/sh
shift 7
IFS='|'
echo "\$*" > "$T/notified"
EOF
chmod +x "$T/bin/osascript"
# state STATE [HOOK-INPUT]
state() { printf '%s' "${2:-"{}"}" | PATH="$T/bin:$PATH" TMUX_PANE="$P0" sh "$HOOK" "$1"; }
claude_option() { tmux show-options -p -v -t "$P0" @claude 2>/dev/null; }
# The notification sent since the last call, or nothing (the hook sends it in
# the background, so wait up to a second for it)
notification() {
  n=0; until [ -s "$T/notified" ]; do n=$((n+1)); [ $n -ge 10 ] && return 0; sleep 0.1; done
  cat "$T/notified"; rm -f "$T/notified"
}

state busy
check "working claude is marked with ..." '[ "$(label)" = "0:claude...*" ]'

state ask
check "claude waiting for an answer is marked with ?" '[ "$(label)" = "0:claude?*" ]'

state idle
check "claude waiting for a prompt has no mark" '[ "$(label)" = "0:claude*" ]'

state busy
tmux set-option -p -t "$P0" @command "pnpm dev"
check "state left behind by a dead claude does not mark another command" '[ "$(label)" = "0:pnpm*" ]'

tmux set-option -p -u -t "$P0" @command
check "nor the prompt" '[ "$(label)" = "0:\$*" ]'

state clear
check "end of the session removes the state" '[ -z "$(claude_option)" ]'

check "hook prints nothing and succeeds" '[ -z "$(state busy 2>&1)" ] && state idle'
check "hook does nothing outside tmux" \
  '[ -z "$(echo "{}" | env -u TMUX_PANE sh "$HOOK" busy 2>&1)" ] && [ "$(claude_option)" = idle ]'

echo "== notifications (no client is attached here, so nobody is looking at the pane)"
state clear
notification > /dev/null   # drop what the checks above sent

state idle
N=$(notification)
check "start of a session does not notify" '[ -z "$N" ]' 'echo "$N"'

state busy
state idle
N=$(notification)
check "end of the work notifies, with the session, the window and the directory" \
  '[ "$N" = "Claude Code: 完了 · w:0||$(basename "$(pwd -P)")" ]' 'echo "$N"'

# Claude Code puts the topic in the pane title, after a symbol for its state
tmux select-pane -t "$P0" -T "✳ fix the build"
state busy
state idle '{"last_assistant_message":"**Fixed.** The build\npasses now."}'
N=$(notification)
check "topic of the session is the subtitle, the last message of Claude the body" \
  '[ "$N" = "Claude Code: 完了 · w:0|fix the build|Fixed. The build passes now." ]' 'echo "$N"'

state busy
state ask '{"tool_name":"Bash","tool_input":{"command":"rm -rf build"}}'
N=$(notification)
check "permission prompt notifies, with the tool and the command" \
  '[ "$N" = "Claude Code: 許可待ち · w:0|fix the build|Bash rm -rf build" ]' 'echo "$N"'

state busy
state ask '{"tool_name":"AskUserQuestion","tool_input":{"questions":[{"question":"Which one?"}]}}'
N=$(notification)
check "question notifies, with the question" \
  '[ "$N" = "Claude Code: 質問 · w:0|fix the build|Which one?" ]' 'echo "$N"'

state ask
N=$(notification)
check "same question reported by another hook does not notify again" '[ -z "$N" ]' 'echo "$N"'

state idle
N=$(notification)
check "question interrupted at the prompt does not notify" '[ -z "$N" ]' 'echo "$N"'
tmux select-pane -t "$P0" -T ""

state clear
tmux set-option -p -t "$P0" @command "claude --resume abc"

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

echo "== prefix + w tree"
# One line of the tree as choose-tree formats it:   tree window|pane TARGET
tree() { tmux display-message -p -t "$2" "#{E:@tree_$1}" 2>/dev/null; }

check "prefix + w uses the tree formats" \
  'tmux list-keys -T prefix w | grep -q "@tree_window"' 'tmux list-keys -T prefix w'

check "window with several panes shows its name, the active pane and its flags" \
  '[ "$(tree window w:0)" = "api:sleep*" ]' 'tree window w:0'
check "active pane is marked with *" '[ "$(tree pane w:0)" = "sleep*" ]' 'tree pane w:0'
check "other pane shows its own command" '[ "$(tree pane "$P1")" = "pnpm" ]' 'tree pane "$P1"'

tmux select-pane -t "$P1" -T "dev server"
check "pane title set by a program is shown" \
  '[ "$(tree pane "$P1")" = "pnpm: \"dev server\"" ]' 'tree pane "$P1"'

check "host name left in the title of a new pane is not shown" \
  '[ "$(tree window w:1)" = "\$" ]' 'tree window w:1'

W1=$(tmux display-message -p -t w:1.0 '#{pane_id}')
tmux set-option -p -t "$W1" @command "claude"
tmux set-option -p -t "$W1" @claude busy
tmux select-pane -t "$W1" -T "fix the build"
check "window with one pane shows the claude mark and the pane title" \
  '[ "$(tree window w:1)" = "claude...: \"fix the build\"" ]' 'tree window w:1'

tmux kill-server
rm -rf "$T"
[ $fail -eq 0 ] && echo "ALL PASSED" || echo "SOME FAILED"
exit $fail
