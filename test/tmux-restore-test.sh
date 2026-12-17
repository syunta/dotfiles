#!/bin/sh
# Tests for bin/tmux-snapshot, bin/tmux-restore and zsh/tmux-pane-command.zsh.
# Runs against a throwaway tmux server (own socket) with fake `claude`; the
# real tmux sessions and ~/.claude are not touched.   usage: sh test/tmux-restore-test.sh
set -u
REPO=$(cd "$(dirname "$0")/.." && pwd)
BIN=$REPO/bin
HOOK=$REPO/zsh/tmux-pane-command.zsh
# /tmp, not $TMPDIR: the tmux socket path must stay under ~100 characters
T=$(mktemp -d /tmp/tmxt.XXXXXX)
mkdir -p "$T/state/tmux-snapshot" "$T/claude/projects/p" "$T/fakebin"
unset TMUX TMUX_PANE HISTFILE
export TMUX_TMPDIR="$T" XDG_STATE_HOME="$T/state" CLAUDE_CONFIG_DIR="$T/claude"
D="$T/state/tmux-snapshot"
fail=0
check() { if eval "$2"; then echo "PASS: $1"; else echo "FAIL: $1"; fail=1; fi; }
wait_for() { n=0; until eval "$1"; do n=$((n+1)); [ $n -ge 50 ] && return 1; sleep 0.1; done; }

for name in fakecmd claude; do
  printf '#!/bin/sh\necho "%s $*" >> "%s/calls.log"\n' "$name" "$T" > "$T/fakebin/$name"
  chmod +x "$T/fakebin/$name"
done
: > "$T/calls.log"
echo "set -g default-command \"PATH=$T/fakebin:\$PATH exec sh\"" > "$T/test.conf"

echo "== zsh hook records the running command in the pane option @command"
tmux -f "$T/test.conf" new-session -d -s hook -x 120 -y 30 "zsh -f"
P=$(tmux display-message -p -t hook:0.0 '#{pane_id}')
cmd() { tmux show-options -p -v -t "$P" @command 2>/dev/null; }
fg() { tmux display-message -p -t "$P" '#{pane_current_command}'; }
tmux send-keys -t "$P" "source $HOOK" Enter
tmux send-keys -t "$P" "sleep 300" Enter
wait_for '[ "$(cmd)" = "sleep 300" ]'
check "running command is recorded as typed" '[ "$(cmd)" = "sleep 300" ]'

"$BIN/tmux-snapshot"
check "snapshot stores the running command" 'grep -q "\"command\": \"sleep 300\"" "$(ls "$D"/snapshot-*.json 2>/dev/null | tail -1)"'

tmux send-keys -t "$P" C-c
wait_for '[ "$(fg)" = "zsh" ] && [ -z "$(cmd)" ]'
check "finished command is forgotten" '[ -z "$(cmd)" ]'
sleep 1; "$BIN/tmux-snapshot"
check "snapshot no longer has it" 'grep -q "\"command\": null" "$(ls "$D"/snapshot-*.json 2>/dev/null | tail -1)"'

tmux send-keys -t "$P" 'sleep 300\;' Enter
wait_for '[ "$(fg)" = "sleep" ]'
check "command ending with ; is recorded" '[ "$(cmd | sed "s/ *$//")" = "sleep 300;" ]'
tmux send-keys -t "$P" C-c; wait_for '[ "$(fg)" = "zsh" ]'

tmux send-keys -t "$P" "for i in 1; do" Enter "sleep 300" Enter "done" Enter
wait_for '[ "$(fg)" = "sleep" ]'
check "multi-line command is not recorded" '[ "$(fg)" = "sleep" ] && [ -z "$(cmd)" ]'
tmux send-keys -t "$P" C-c; wait_for '[ "$(fg)" = "zsh" ]'

echo "== directory is kept while a program whose cwd tmux cannot read (setuid top) runs"
REAL=$(cd "$T" && pwd -P)
tmux send-keys -t "$P" "cd $REAL" Enter "top" Enter
wait_for '[ "$(fg)" = "top" ] && [ "$(cmd)" = "top" ]'
echo "pane_current_path reported by tmux: [$(tmux display-message -p -t "$P" '#{pane_current_path}')]"
sleep 1; "$BIN/tmux-snapshot"
latest=$(ls "$D"/snapshot-*.json | tail -1)
check "snapshot has the command" 'grep -q "\"command\": \"top\"" "$latest"'
check "snapshot has the shell directory" 'grep -q "\"cwd\": \"$REAL\"" "$latest"'
tmux send-keys -t "$P" q; wait_for '[ "$(fg)" = "zsh" ]'

echo "== tmux-restore types the command back"
GOOD=11111111-2222-3333-4444-555555555555
touch "$T/claude/projects/p/$GOOD.jsonl"
cat > "$D/snapshot-20260101-000000.json" <<EOF
{"saved_at": "before reboot", "sessions": [{"name": "cmds", "windows": [
 {"index": 0, "name": "sh", "auto_rename": true, "active": true, "layout": null,
  "panes": [{"index": 0, "cwd": "$T", "active": true, "claude": null, "command": "fakecmd arg1"}]},
 {"index": 1, "name": "sh", "auto_rename": true, "active": false, "layout": null,
  "panes": [{"index": 0, "cwd": "$T", "active": true, "claude": null, "command": "fakecmd line1\nfakecmd line2"}]},
 {"index": 2, "name": "sh", "auto_rename": true, "active": false, "layout": null,
  "panes": [{"index": 0, "cwd": "$T", "active": true, "claude": "$GOOD", "command": "fakecmd shadowed"}]}
]}]}
EOF
touch -t 202601010000 "$D/snapshot-20260101-000000.json"
screen() { tmux capture-pane -p -t "=cmds:$1"; }

"$BIN/tmux-restore" -t | grep -v '^snapshot:'
wait_for 'screen 0 | grep -q "fakecmd arg1"'; wait_for 'grep -q "claude --resume" "$T/calls.log"'; sleep 0.5
check "-t types the command at the prompt" 'screen 0 | grep -q "fakecmd arg1"'
check "-t does not execute it" '! grep -q "fakecmd arg1" "$T/calls.log"'
check "multi-line command is not typed" '! screen 1 | grep -q fakecmd'
check "claude pane resumes claude" 'grep -q "claude --resume $GOOD" "$T/calls.log"'
check "claude pane ignores its recorded command" '! screen 2 | grep -q "fakecmd shadowed"'

tmux kill-session -t '=cmds'
"$BIN/tmux-restore" | grep -v '^snapshot:'
wait_for 'grep -q "fakecmd arg1" "$T/calls.log"'
check "command is executed by default" 'grep -q "fakecmd arg1" "$T/calls.log"'
check "multi-line command is still skipped" '! grep -q "fakecmd line" "$T/calls.log"'

echo "== a tmux started by hand after the reboot must not hide or destroy the pre-reboot snapshot"
out=$("$BIN/tmux-restore" -n); echo "$out" | grep -v '^snapshot:'
check "default target is the snapshot from before this server" 'echo "$out" | grep -q "^cmds"'
check "snapshots of the running server are not the target" '! echo "$out" | grep -q "^hook"'
i=0; while [ $i -lt 35 ]; do
  cp "$D/snapshot-20260101-000000.json" "$D/snapshot-20991231-$(printf '%06d' $i).json"; i=$((i+1))
done
tmux new-window -d -t hook; "$BIN/tmux-snapshot"
check "old snapshots are pruned" '[ "$(ls "$D" | wc -l)" -le 32 ]'
check "pre-reboot snapshot survives pruning" '[ -f "$D/snapshot-20260101-000000.json" ]'

echo "== a window that tmux names after its program: the name is not worth a snapshot"
rm "$D"/snapshot-2099*   # newer than any snapshot written now: it would be pruned at once
tmux new-session -d -s names -x 120 -y 30; tmux rename-window -t names:0 kept
tmux new-window -d -t names:1
sleep 1; "$BIN/tmux-snapshot"
window() { jq -c ".sessions[] | select(.name == \"names\").windows[$1] | $2" "$(ls "$D"/snapshot-2026* | tail -1)"; }
check "name given by hand is stored" '[ "$(window 0 "[.name, .auto_rename]")" = "[\"kept\",false]" ]'
check "name that tmux gives is not" '[ "$(window 1 "[.name, .auto_rename]")" = "[null,true]" ]'
before=$(ls "$D")
tmux send-keys -t names:1 'sleep 300' Enter
wait_for '[ "$(tmux display-message -p -t names:1 "#{window_name}")" = sleep ]'
sleep 1; "$BIN/tmux-snapshot"
check "program starting in it makes no new snapshot" '[ "$(ls "$D")" = "$before" ]'
out=$("$BIN/tmux-restore" -n "$(ls "$D"/snapshot-2026* | tail -1)")
check "tmux-restore reads such a snapshot" 'echo "$out" | grep -q "^names"'

echo "== beyond the newest snapshots, the last of each hour is kept"
old() { cp "$D/snapshot-20260101-000000.json" "$D/snapshot-$1.json"; }
for d in 01 02 03; do for h in 00 01 02 03 04 05 06 07 08 09 10 11 12 13 14 15 16 17 18 19; do old "202501$d-${h}0000"; done; done
for t in 100000 100500 105900 110000 115900 120000; do old "20260102-$t"; done
i=0; while [ $i -lt 30 ]; do old "20260103-$(printf '%06d' $i)"; i=$((i+1)); done
tmux new-window -d -t names; sleep 1; "$BIN/tmux-snapshot"
# the newest 30: the three written by this server and 27 of these
check "newest ones are all kept, the one before them is not" \
  '[ -f "$D/snapshot-20260103-000003.json" ] && [ ! -f "$D/snapshot-20260103-000002.json" ]'
check "of an hour before them, the last one" \
  '[ "$(cd "$D" && ls snapshot-20260102-* | tr "\n" " ")" = "snapshot-20260102-105900.json snapshot-20260102-115900.json snapshot-20260102-120000.json " ]'
# 48 hours: this one or two, 20260103-00, three of 20260102, 20260101-00
n=$(ls "$D" | grep -c snapshot-2025)
check "for the last 48 hours that have one" \
  '[ "$n" -ge 41 ] && [ "$n" -le 42 ] && [ -f "$D/snapshot-20250103-190000.json" ] && [ ! -f "$D/snapshot-20250101-000000.json" ]'
check "pre-reboot snapshot is still there" '[ -f "$D/snapshot-20260101-000000.json" ]'

echo "== what is folded in the tree of prefix + w (bin/tmux-tree) comes back"
tmux set-option -t names: @tree_shut 1
tmux set-option -w -t names:1 @tree_open 1
sleep 1; "$BIN/tmux-snapshot"
latest=$(ls "$D"/snapshot-2026* | tail -1)
folded() { jq -c '.sessions[] | [.name, .tree_shut, [.windows[].tree_open]]' "$latest" | tr '\n' ' '; }
check "snapshot has the folded session and the unfolded window" \
  '[ "$(folded)" = "[\"cmds\",false,[false,false,false]] [\"hook\",false,[false,false]] [\"names\",true,[false,true,false]] " ]'
tmux kill-session -t names
"$BIN/tmux-restore" "$latest" > /dev/null
state() { tmux list-windows -t names: -F '#{window_index}:#{@tree_shut}:#{@tree_open}' | tr '\n' ' '; }
check "tmux-restore folds the session and unfolds the window again" '[ "$(state)" = "0:1: 1:1:1 2:1: " ]'

tmux kill-server; rm -rf "$T"
if [ $fail -eq 0 ]; then echo "ALL PASS"; else echo "SOME FAILED"; exit 1; fi
