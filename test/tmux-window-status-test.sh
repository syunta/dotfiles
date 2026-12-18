#!/bin/sh
# Tests for the window lists in .tmux.conf (the status line and the prefix + w
# tree) and the Claude Code hook that feeds them, sends the notifications and
# shows the pane when a notification is clicked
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
# the log of the hook, when the user keeps one, is not for these calls
export XDG_CACHE_HOME="$T/cache"
fail=0
# check NAME CONDITION [COMMAND printing what was got, for the failure message]
check() { if eval "$2"; then echo "PASS: $1"; else echo "FAIL: $1 (got [$(eval "${3:-label}")])"; fail=1; fi; }
wait_for() { n=0; until eval "$1"; do n=$((n+1)); [ $n -ge 50 ] && return 1; sleep 0.1; done; }

# What the status line shows for a window (default: window 0): the text, and
# the text with its colours
label() { styled "$@" | sed 's/#\[[^]]*\]//g'; }
styled() { tmux display-message -p -t "w:${1:-0}" "#{E:${2:-window-status-format}}" 2>/dev/null; }

# Only the window list lines and what removes a notification (with the hook of
# this repository): the rest of .tmux.conf needs the real environment. What
# the tree keeps folded has tests of its own (tmux-tree-test.sh); the commands
# its keys are bound to are loaded for the bindings of prefix + w.
grep -E '^(set -g @(pane|tree|claude)_|setw? -g window-status-(current-)?format |set -s command-alias\[9|bind (w|C-w|C-t) |set -g status-fg |set -g focus-events |set-hook -g pane-focus-in )' "$REPO/.tmux.conf" |
  sed "s|~/.claude/hooks/tmux-claude-state.sh|$HOOK|" > "$T/test.conf"
# and the right end of the status line, without the command that saves the
# sessions (it would save those of this server)
grep -E '^set -g status-right(-length)? ' "$REPO/.tmux.conf" |
  sed 's|#(~/.local/bin/tmux-snapshot)||' >> "$T/test.conf"
check ".tmux.conf sets the window list formats and the hook" '[ "$(wc -l < "$T/test.conf")" -eq 31 ]' 'cat "$T/test.conf"'

echo "== one pane"
tmux -f "$T/test.conf" new-session -d -s w -x 200 -y 50 "zsh -f"
P0=$(tmux display-message -p -t w:0.0 '#{pane_id}')
wait_for '[ "$(label)" = "0:\$*" ]'
check "pane at the prompt is shown as \$" '[ "$(label)" = "0:\$*" ]'
check "in the colour of the status line: no colour of its own" '[ "$(styled)" = "0:\$*" ]' styled

tmux set-option -p -t "$P0" @command "claude --resume abc"
check "running command is shown by its first word" '[ "$(label)" = "0:claude*" ]'

echo "== Claude Code state (@claude, set by claude/hooks/tmux-claude-state.sh)"
# The hook as Claude Code runs it in the pane: $TMUX_PANE set, hook input on stdin.
# The programs that send a notification are replaced by scripts that write it
# to a file, so the tests send no real notification:
#   $T/bin  osascript, writes "title|subtitle|body"; and the commands the hook
#           needs that are not in /usr/bin, so the PATH of the hook can leave
#           out a terminal-notifier that is installed
#   $T/tn   terminal-notifier, writes its arguments, one a line
mkdir "$T/bin" "$T/tn"
cat > "$T/bin/osascript" <<EOF
#!/bin/sh
shift 7
IFS='|'
echo "\$*" > "$T/notified"
EOF
cat > "$T/tn/terminal-notifier" <<EOF
#!/bin/sh
printf '%s\\n' "\$@" > "$T/notified"
EOF
chmod +x "$T/bin/osascript" "$T/tn/terminal-notifier"
for c in tmux jq; do ln -s "$(command -v $c)" "$T/bin/$c"; done
HOOK_PATH="$T/bin:/usr/bin:/bin"
# state STATE [HOOK-INPUT]
state() {
  printf '%s' "${2:-"{}"}" |
    PATH="$HOOK_PATH" __CFBundleIdentifier=com.example.term TMUX_PANE="$P0" sh "$HOOK" "$1"
}
# seen PANE: the hook as tmux runs it when the user comes to the pane
seen() { PATH="$HOOK_PATH" sh "$HOOK" seen "$1" < /dev/null; }
claude_option() { tmux show-options -p -v -t "$P0" @claude 2>/dev/null; }
# notified PANE: what remembers that the pane has a notification
notified() { tmux show-options -p -v -t "$1" @claude_notified 2>/dev/null; }
# The notification sent since the last call, or nothing (the hook sends it in
# the background, so wait up to a second for it)
notification() {
  n=0; until [ -s "$T/notified" ]; do n=$((n+1)); [ $n -ge 10 ] && return 0; sleep 0.1; done
  cat "$T/notified"; rm -f "$T/notified"
}

state busy
check "working claude is marked with ..." '[ "$(label)" = "0:claude...*" ]'
check "and is yellow, as in the tree" '[ "$(styled)" = "0:#[fg=yellow]claude...#[default]*" ]' styled

state ask
check "claude waiting for an answer is marked with ?" '[ "$(label)" = "0:claude?*" ]'
check "and is red" '[ "$(styled)" = "0:#[fg=red]claude?#[default]*" ]' styled

tmux set-option -p -u -t "$P0" @claude_notified   # the user came and answered
state idle
check "claude waiting for a prompt has no mark" '[ "$(label)" = "0:claude*" ]'

state busy
state idle '{"background_tasks":[{"type":"subagent","status":"running"}]}'
check "claude that stopped with work going on in the background is marked with &" \
  '[ "$(label)" = "0:claude&*" ]'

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

echo "== the session stops while work goes on in the background"
state busy
state idle '{"last_assistant_message":"Waiting.","background_tasks":[{"type":"subagent","status":"running"}]}'
N=$(notification)
check "stop that a subagent will end does not notify" \
  '[ -z "$N" ] && [ "$(claude_option)" = wait ]' 'echo "$N $(claude_option)"'

state busy
state idle '{"background_tasks":[],"session_crons":[{"id":"c1","recurring":false}]}'
N=$(notification)
check "nor one that a scheduled prompt will end" \
  '[ -z "$N" ] && [ "$(claude_option)" = wait ]' 'echo "$N $(claude_option)"'

state busy
state idle '{"last_assistant_message":"Done.","background_tasks":[{"type":"shell","command":"pnpm dev"}]}'
N=$(notification)
check "stop with only commands in the background notifies: they may never end" \
  '[ "$N" = "Claude Code: 完了 · w:0|fix the build|Done." ] && [ "$(claude_option)" = wait ]' \
  'echo "$N $(claude_option)"'

state busy
state idle '{"last_assistant_message":"Done.","background_tasks":[],"session_crons":[]}'
N=$(notification)
check "stop with nothing in the background notifies and has no mark" \
  '[ "$N" = "Claude Code: 完了 · w:0|fix the build|Done." ] && [ "$(claude_option)" = idle ]' \
  'echo "$N $(claude_option)"'

# Claude Code keeps a monitor for each artifact (page) the session published:
# it brings the session back when the user sends a comment on the page
WATCH='{"type":"monitor","status":"running","description":"live updates for artifact https://claude.ai/code/artifact/abc"}'
state busy
state idle '{"last_assistant_message":"Done.","background_tasks":['"$WATCH"','"$WATCH"']}'
N=$(notification)
check "stop with only the watches of published artifacts is the end of the work" \
  '[ "$N" = "Claude Code: 完了 · w:0|fix the build|Done." ] && [ "$(claude_option)" = idle ]' \
  'echo "$N $(claude_option)"'

state busy
state idle '{"last_assistant_message":"Done.","background_tasks":['"$WATCH"',{"type":"shell","command":"pnpm dev"}]}'
N=$(notification)
check "with a command in the background too, the command is what goes on" \
  '[ "$N" = "Claude Code: 完了 · w:0|fix the build|Done." ] && [ "$(claude_option)" = wait ]' \
  'echo "$N $(claude_option)"'

state busy
state idle '{"background_tasks":[{"type":"monitor","status":"running","description":"CI run of the branch"}]}'
N=$(notification)
check "monitor that the session set up to wait for something still counts" \
  '[ -z "$N" ] && [ "$(claude_option)" = wait ]' 'echo "$N $(claude_option)"'

echo "== notifications with terminal-notifier"
HOOK_PATH="$T/tn:$HOOK_PATH"
tmux select-pane -t "$P0" -T "✳ [wip] fix the build"
state busy
state idle '{"last_assistant_message":"Done."}'
N=$(notification)
# The command a click runs. terminal-notifier runs it with /bin/sh -c and the
# short PATH an application gets from macOS.
JUMP="sh '$HOOK' jump '$T/bin/tmux' '$(tmux display-message -p -t "$P0" '#{socket_path}')' '$P0'"
check "terminal-notifier gets the texts, the command of the click and the terminal" \
  '[ "$N" = "$(printf "%s\n" -title "\\Claude Code: 完了 · w:0" -message "\\Done." \
    -group "claude-code-$P0" -execute "\\$JUMP" -subtitle "\\[wip] fix the build" \
    -activate com.example.term)" ]' 'echo "$N"'
check "command of the click succeeds when no client is attached" \
  'env -i PATH=/usr/bin:/bin /bin/sh -c "$JUMP"'

state busy
N=$(notification)
check "notification stays when the session goes on while nobody looks at the pane" \
  '[ -z "$N" ] && [ -n "$(notified "$P0")" ]' 'echo "$N"'
seen "$P0"
N=$(notification)
check "and when the user looks elsewhere" '[ -z "$N" ]' 'echo "$N"'
state clear
N=$(notification)
check "end of the session removes the notification" \
  '[ "$N" = "$(printf "%s\n" -remove "claude-code-$P0")" ]' 'echo "$N"'
state clear
N=$(notification)
check "nothing is removed when there is no notification" '[ -z "$N" ]' 'echo "$N"'
HOOK_PATH=${HOOK_PATH#*:}
tmux select-pane -t "$P0" -T ""

tmux set-option -p -t "$P0" @command "claude --resume abc"

echo "== work that ended while nobody looked at the pane"
state idle
state busy
state idle
check "claude that ended its work is marked with ! until the user comes to the pane" \
  '[ "$(label)" = "0:claude!*" ]'

state busy
check "claude that works again has the mark of the work only" '[ "$(label)" = "0:claude...*" ]'

state idle '{"background_tasks":[{"type":"shell","command":"pnpm dev"}]}'
check "work that ended with commands left in the background has both marks" \
  '[ "$(label)" = "0:claude&!*" ]'

state busy
state ask
check "question keeps its own mark" '[ "$(label)" = "0:claude?*" ]'
state clear
notification > /dev/null

echo "== the log, kept while its file exists, tells why a state was set"
mkdir "$T/cache"
: > "$T/cache/tmux-claude-state.log"
printf '%s' '{"hook_event_name":"Stop","background_tasks":[{"type":"shell","status":"running","description":"dev server","command":"pnpm dev"},{"type":"monitor","status":"running","server":"docs","tool":"watch","description":"Comments on the page of the long title"}],"session_crons":[{"id":"c1"}]}' |
  PATH="$HOOK_PATH" XDG_CACHE_HOME="$T/cache" TMUX_PANE="$P0" sh "$HOOK" idle
check "line of a stop names what goes on in the background: kind, server, tool, status and what it is" \
  'grep -q " Stop/bg=shell:running+monitor@docs/watch:running(Comments_on_the_page_of_the_lo)/cron=1 -->wait " "$T/cache/tmux-claude-state.log"' \
  'cat "$T/cache/tmux-claude-state.log"'
state clear
notification > /dev/null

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
  'tmux list-keys -T prefix w | grep -q "@tree_line"' 'tmux list-keys -T prefix w'
check "prefix + C-w uses them too, for the panes of Claude Code only" \
  'tmux list-keys -T prefix C-w | grep "@tree_line" | grep -q "@tree_claude"' 'tmux list-keys -T prefix C-w'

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
check "window with one pane shows the claude mark, in the colour of the state, and the pane title" \
  '[ "$(tree window w:1)" = "#[fg=yellow]claude...#[default]: \"fix the build\"" ]' 'tree window w:1'

tmux set-option -p -t "$W1" @claude ask
check "claude waiting for an answer is red" \
  '[ "$(tree window w:1)" = "#[fg=red]claude?#[default]: \"fix the build\"" ]' 'tree window w:1'
# a line of the tree starts in the colour of the lists and makes it, with the
# reverse of a marked line, what "#[default]" after a colour goes back to
check "line of the tree is in the colour of the status line" \
  '[ "$(tree line "$W1")" = "#[fg=$(tmux show-options -gv status-fg)]#[push-default]#[fg=red]claude?#[default]*: \"fix the build\"" ]' \
  'tree line "$W1"'
tmux select-pane -m -t "$W1"
check "marked line stays reversed after the colour of the state" \
  '[ "$(tree line "$W1")" = "#[fg=$(tmux show-options -gv status-fg)]#[reverse]#[push-default]#[fg=red]claude?#[default]*M: \"fix the build\"" ]' \
  'tree line "$W1"'
tmux select-pane -M

tmux set-option -p -t "$W1" @claude wait
check "claude that stopped with work in the background is cyan" \
  '[ "$(tree window w:1)" = "#[fg=cyan]claude&#[default]: \"fix the build\"" ]' 'tree window w:1'

tmux set-option -p -t "$W1" @claude idle
check "claude waiting for a prompt has no colour" \
  '[ "$(tree window w:1)" = "claude: \"fix the build\"" ]' 'tree window w:1'
check "session without anything to report shows its windows only" \
  '[ "$(tree session w:)" = "2 windows" ]' 'tree session w:'

tmux set-option -p -t "$W1" @claude_notified 1
check "claude that ended its work while nobody looked is green" \
  '[ "$(tree window w:1)" = "#[fg=green]claude!#[default]: \"fix the build\"" ]' 'tree window w:1'
check "pane line has the colour too" \
  '[ "$(tree pane "$W1")" = "#[fg=green]claude!#[default]*: \"fix the build\"" ]' 'tree pane "$W1"'
check "session line counts the work that ended" \
  '[ "$(tree session w:)" = "2 windows  #[fg=green]!1#[default]" ]' 'tree session w:'

# w:0 has three panes: $P0 becomes a working claude, $P1 runs pnpm
tmux set-option -p -t "$W1" @claude ask
tmux set-option -p -t "$P0" @command "claude"
tmux set-option -p -t "$P0" @claude busy
tmux set-option -p -t "$P1" @claude busy   # left behind by a dead claude
check "session line counts the panes of all its windows, answers first" \
  '[ "$(tree session w:)" = "2 windows  #[fg=red]?1#[default]  #[fg=yellow]...1#[default]" ]' 'tree session w:'

check "prefix + C-w keeps the panes of Claude Code" \
  '[ "$(tree claude "$W1")" = 1 ] && [ "$(tree claude "$P0")" = 1 ]' 'tree claude "$W1"; tree claude "$P0"'
check "and leaves out the others" '[ "$(tree claude "$P1")" = 0 ]' 'tree claude "$P1"'
tmux set-option -p -u -t "$W1" @claude_notified
tmux set-option -p -u -t "$P0" @command
tmux set-option -p -u -t "$P1" @claude

echo "== click on the notification"
# A control mode client stands in for the terminal: attached to another
# session, as when the user works elsewhere
tmux new-session -d -s other "zsh -f"
(sleep 30 | tmux -C attach-session -t other > /dev/null 2>&1) &
wait_for '[ -n "$(tmux list-clients -F "#{client_name}")" ]'
tmux select-window -t w:1
check "client is in another session before the click" \
  '[ "$(tmux list-clients -F "#{client_session}")" = other ]' 'tmux list-clients -F "#{client_session}"'
env -i PATH=/usr/bin:/bin /bin/sh "$HOOK" jump "$T/bin/tmux" \
  "$(tmux display-message -p -t "$P1" '#{socket_path}')" "$P1"
check "click switches the client to the session of the pane" \
  '[ "$(tmux list-clients -F "#{client_session}")" = w ]' 'tmux list-clients -F "#{client_session}"'
check "and selects the window and the pane" \
  '[ "$(tmux display-message -p -t w: "#{window_index} #{pane_id}")" = "0 $P1" ]' \
  'tmux display-message -p -t w: "#{window_index} #{pane_id}"'

echo "== back to where the click came from (prefix + C-t)"
FROM=$(tmux display-message -p -t other: '#{pane_id}')
CLIENT=$(tmux list-clients -F '#{client_name}')
shown() { tmux display-message -p -c "$CLIENT" '#{session_name} #{pane_id}'; }
back() { tmux send-keys -K -c "$CLIENT" C-b; tmux send-keys -K -c "$CLIENT" C-t; }
check "click remembers the pane the client showed" \
  '[ "$(tmux show-options -gqv @jump_back)" = "$FROM" ]' 'tmux show-options -gqv @jump_back'
back; wait_for '[ "$(shown)" = "other $FROM" ]'
check "prefix + C-t shows that pane again" '[ "$(shown)" = "other $FROM" ]' 'shown'
check "and remembers the pane it left" '[ "$(tmux show-options -gqv @jump_back)" = "$P1" ]' 'tmux show-options -gqv @jump_back'
back; wait_for '[ "$(shown)" = "w $P1" ]'
check "prefix + C-t again goes there" '[ "$(shown)" = "w $P1" ]' 'shown'
env -i PATH=/usr/bin:/bin /bin/sh "$HOOK" jump "$T/bin/tmux" \
  "$(tmux display-message -p -t "$P1" '#{socket_path}')" "$P1"
check "click on the pane that is shown already keeps what is remembered" \
  '[ "$(shown)" = "w $P1" ] && [ "$(tmux show-options -gqv @jump_back)" = "$FROM" ]' 'tmux show-options -gqv @jump_back'
tmux set-option -gu @jump_back
back; sleep 0.3
check "prefix + C-t with nothing remembered stays" '[ "$(shown)" = "w $P1" ]' 'shown'

echo "== the user comes to a pane with a notification"
# The client has the focus (tmux takes that of a control mode client as given)
# and shows $P1. tmux runs the hook of .tmux.conf with its own environment.
HOOK_PATH="$T/tn:$HOOK_PATH"
tmux set-environment -g PATH "$HOOK_PATH"
tmux set-option -p -t "$P0" @claude_notified 1
tmux select-pane -t "$P0"
N=$(notification)
check "selecting the pane removes its notification" \
  '[ "$N" = "$(printf "%s\n" -remove "claude-code-$P0")" ] && [ -z "$(notified "$P0")" ]' 'echo "$N"'
tmux set-option -p -t "$W1" @claude_notified 1
seen "$W1"
N=$(notification)
check "notification of a pane that is not on screen stays" \
  '[ -z "$N" ] && [ -n "$(notified "$W1")" ]' 'echo "$N"'
tmux select-window -t w:1
N=$(notification)
check "until its window is selected" \
  '[ "$N" = "$(printf "%s\n" -remove "claude-code-$W1")" ]' 'echo "$N"'

echo "== the tree explains its marks and colours in the status line"
right() { tmux display-message -p -t w: '#{E:status-right}'; }
check "right end of the status line is the clock" 'right | grep -qx "\[20[0-9-]* [0-9:]*\]"' right
tmux choose-tree -t w:
wait_for '[ "$(tmux display-message -p -t w: "#{pane_mode}")" = tree-mode ]'
check "while the tree is open, it is what the marks mean, each in its colour" \
  '[ "$(right)" = "#[fg=red]? 回答待ち  #[fg=green]! 未読  #[fg=yellow]... 作業中  #[fg=cyan]& バックグラウンド待ち" ]' right
tmux send-keys -t w: q
wait_for '[ -z "$(tmux display-message -p -t w: "#{pane_mode}")" ]'
check "and the clock again when the tree is closed" 'right | grep -qx "\[20[0-9-]* [0-9:]*\]"' right

tmux kill-server
rm -rf "$T"
[ $fail -eq 0 ] && echo "ALL PASSED" || echo "SOME FAILED"
exit $fail
