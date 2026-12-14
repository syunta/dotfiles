#!/bin/sh
# Record what the Claude Code session in this tmux pane is doing in the pane
# option @claude, which the window list in .tmux.conf displays.
# Called from the hooks in ~/.claude/settings.json (see README.md).
#   usage: tmux-claude-state.sh busy|ask|idle|clear
#     busy   working on a prompt
#     ask    waiting for an answer (permission prompt, question)
#     idle   waiting for the next prompt
#     clear  the session ended
# Prints nothing and always exits 0, so it never affects the session.
[ -n "${TMUX_PANE:-}" ] || exit 0
case ${1:-} in
  busy|ask|idle) tmux set-option -p -t "$TMUX_PANE" @claude "$1" ;;
  clear) tmux set-option -p -u -t "$TMUX_PANE" @claude ;;
esac >/dev/null 2>&1
exit 0
