#!/bin/sh
# Tests for zsh/fzf-history.zsh: ctrl+r and ctrl+s pick a command from the
# history with fzf and run it at once.
# Runs zsh in a throwaway tmux server (own socket), with its own history
# file; the real sessions and ~/.zsh_history are not touched.
# usage: sh test/zsh-fzf-history-test.sh
set -u
REPO=$(cd "$(dirname "$0")/.." && pwd)
# /tmp, not $TMPDIR: the tmux socket path must stay under ~100 characters
T=$(mktemp -d /tmp/fzfh.XXXXXX)
unset TMUX TMUX_PANE
export TMUX_TMPDIR="$T" TMPDIR="$T"
fail=0
check() { if eval "$2"; then echo "PASS: $1"; else echo "FAIL: $1"; fail=1; fi; }
wait_for() { n=0; until eval "$1"; do n=$((n+1)); [ $n -ge 50 ] && return 1; sleep 0.1; done; }

cat > "$T/history" <<'HISTORY'
echo alpha-one
echo beta-two
HISTORY
cat > "$T/rc" <<RC
PS1='> '
# as .zshrc does: ctrl+s is a key, not the stop of the terminal output
stty stop undef; stty start undef
HISTFILE=$T/history; HISTSIZE=100; fc -R
source <(fzf --zsh)
source $REPO/zsh/fzf-history.zsh
RC

tmux -f /dev/null new-session -d -s t -x 100 -y 30 "zsh -f"
screen() { tmux capture-pane -p -t t; }
keys() { tmux send-keys -t t "$@"; }
# lines that are exactly TEXT: the output of a command, not the command line
ran() { screen | grep -c -x -- "$1"; }
# fzf is up and has narrowed the list to one command
one_left() { wait_for 'screen | grep -q "1/[0-9]"'; }
closed() { wait_for '! screen | grep -q "[0-9]/[0-9]"'; }
keys "source $T/rc" Enter
keys "clear" Enter
wait_for '[ "$(screen | grep -c .)" = 1 ]'

echo "== enter runs the command that is picked"
keys C-r; keys -l alpha; one_left; keys Enter
wait_for '[ "$(ran alpha-one)" = 1 ]'
check "ctrl+r, enter: the command has run" '[ "$(ran alpha-one)" = 1 ]'
keys C-s; keys -l beta; one_left; keys Enter
wait_for '[ "$(ran beta-two)" = 1 ]'
check "ctrl+s, enter: the same" '[ "$(ran beta-two)" = 1 ]'

echo "== ctrl+e puts it on the command line, to change it first"
keys "clear" Enter; wait_for '[ "$(screen | grep -c .)" = 1 ]'
keys C-r; keys -l alpha; one_left; keys C-e; closed
wait_for 'screen | grep -q -x "> echo alpha-one"'
check "command is on the command line" 'screen | grep -q -x "> echo alpha-one"'
sleep 0.3
check "and has not run" '[ "$(ran alpha-one)" = 0 ]'
keys -l -- "-changed"; keys Enter
wait_for '[ "$(ran alpha-one-changed)" = 1 ]'
check "it runs as changed on enter" '[ "$(ran alpha-one-changed)" = 1 ]'
check "nothing is left behind in the temporary directory" '[ -z "$(ls "$T" | grep fzf-history)" ]'

echo "== leaving the list runs nothing"
keys "clear" Enter; wait_for '[ "$(screen | grep -c .)" = 1 ]'
keys -l "echo typed-not-run"; keys C-r; wait_for 'screen | grep -q "[0-9]/[0-9]"'; keys Escape; closed
sleep 0.3
check "what was typed is not run" '[ "$(ran typed-not-run)" = 0 ]'
check "and is still on the command line" 'screen | grep -q -x "> echo typed-not-run"'
keys C-u
keys C-r; keys -l no-such-command; wait_for 'screen | grep -q "0/[0-9]"'; keys Enter; closed
sleep 0.3
check "enter with nothing found runs nothing" '! screen | grep -q "command not found"'

tmux kill-server; rm -rf "$T"
if [ $fail -eq 0 ]; then echo "ALL PASS"; else echo "SOME FAILED"; exit 1; fi
