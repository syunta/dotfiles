#!/bin/sh
# Record what the Claude Code session in this tmux pane is doing in the pane
# option @claude, which the window lists in .tmux.conf display, and send a
# macOS notification when the session starts waiting for the user.
# Called from the hooks in ~/.claude/settings.json (see README.md).
#   usage: tmux-claude-state.sh busy|ask|idle|clear
#     busy   working on a prompt
#     ask    waiting for an answer (permission prompt, question); notifies
#     idle   waiting for the next prompt; notifies when the work is done
#     clear  the session ended
# Prints nothing and always exits 0, so it never affects the session.
[ -n "${TMUX_PANE:-}" ] || exit 0
exec >/dev/null 2>&1

# The hook input (JSON on stdin), for the states that can notify
input=
case ${1:-} in ask|idle) [ -t 0 ] || input=$(cat) ;; esac

get() { tmux display-message -p -t "$TMUX_PANE" "$1"; }

# The user is looking at this pane: it is the active pane of the current window
# of its session, and the terminal of a client attached to that session has the
# focus (tmux follows the focus of the terminal with "focus-events on").
watched() {
  [ "$(get '#{pane_active}#{window_active}')" = 11 ] &&
    tmux list-clients -t "$(get '#{session_id}')" -F '#{client_flags}' | grep -q focused
}

# The topic of the session: the pane title when a program set one (Claude Code
# puts the topic there, after a symbol that shows its state), without the symbol
topic() {
  get '#{?#{&&:#{pane_title},#{&&:#{!=:#{pane_title},#{host_short}},#{!=:#{pane_title},#{host}}}},#{pane_title},}' |
    LC_ALL=C sed 's/^[^ -~]\{1,4\} //'
}

# What the session has done or waits for, from the hook input: the last message
# of Claude, the question, or the tool that needs a permission. One line.
detail() {
  printf '%s' "$input" | jq -r '
    ( .last_assistant_message
      // .tool_input.questions[0].question
      // (if .tool_name
          then .tool_name + " " + (.tool_input | (.command // .file_path // .url // .plan // "") | tostring)
          else null end)
      // .message // "" )
    | gsub("[*`#]"; "") | gsub("\\s+"; " ") | ltrimstr(" ") | .[0:200]'
}

# What kind of answer the session waits for, from the hook input
ask_kind() {
  printf '%s' "$input" | jq -r '
    if .tool_name == "AskUserQuestion" or ((.notification_type // "") | startswith("elicitation"))
    then "質問" else "許可待ち" end'
}

# notify WHAT-HAPPENED
#   title     "Claude Code" (macOS shows the notification as one of Script
#             Editor), what happened, session and window
#   subtitle  the topic of the session
#   body      the detail, or else the directory
# The texts go to osascript as arguments, never into the script source ("-"
# keeps a text that starts with a hyphen from being read as an option).
notify() {
  command -v osascript || return 0
  watched && return 0
  body=$(detail)
  osascript -e 'on run argv' \
    -e 'display notification (item 4 of argv) with title (item 2 of argv) subtitle (item 3 of argv)' \
    -e 'end run' \
    - \
    "Claude Code: $1 · $(get '#{session_name}:#{window_index}')" \
    "$(topic)" \
    "${body:-$(get '#{b:pane_current_path}')}" \
    </dev/null &
}

old=$(get '#{@claude}')
case ${1:-} in
  busy|ask|idle) tmux set-option -p -t "$TMUX_PANE" @claude "$1" ;;
  clear) tmux set-option -p -u -t "$TMUX_PANE" @claude ;;
esac
# Only when the state changes: several hooks report the same "ask", and "idle"
# is also reported when a session starts or is interrupted at the prompt.
case $old:${1:-} in
  ask:ask) ;;
  *:ask) kind=$(ask_kind); notify "${kind:-回答待ち}" ;;
  busy:idle) notify "完了" ;;
esac
exit 0
