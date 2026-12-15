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
#
# A click on the notification runs this script again, outside tmux:
#   usage: tmux-claude-state.sh jump TMUX SOCKET PANE
#     TMUX    path of the tmux command
#     SOCKET  socket of the tmux server
#     PANE    id of the pane to show
#
# tmux runs it when what the user looks at may have changed (the hooks in
# .tmux.conf), to remove the notifications about the panes now looked at:
#   usage: tmux-claude-state.sh seen [WHY]
#     WHY     the name of the tmux hook, for the log
exec >/dev/null 2>&1

# Show the pane in the terminal that the click brought to the front: switch the
# tmux client that has the focus (wait a moment for the terminal to report it;
# needs "focus-events on") or else the client used last.
if [ "${1:-}" = jump ]; then
  [ $# -eq 4 ] || exit 0
  tmux() { command "$tmux_bin" -S "$socket" "$@"; }
  tmux_bin=$2 socket=$3 pane=$4 client= n=0
  while [ -z "$client" ] && [ $n -lt 10 ]; do
    client=$(tmux list-clients -F '#{client_flags} #{client_name}' |
      awk '$1 ~ /(^|,)focused(,|$)/ { print $2; exit }')
    [ -n "$client" ] || sleep 0.1
    n=$((n + 1))
  done
  [ -n "$client" ] || client=$(tmux list-clients -F '#{client_activity} #{client_name}' |
    sort -rn | awk 'NR == 1 { print $2 }')
  [ -n "$client" ] && tmux switch-client -c "$client" -t "$pane"
  exit 0
fi

[ "${1:-}" = seen ] || [ -n "${TMUX_PANE:-}" ] || exit 0

# The hook input (JSON on stdin)
input=
[ "${1:-}" = seen ] || [ -t 0 ] || input=$(cat)

# For debugging: while this file exists, every call adds a line to it (see the
# end of the script). Create it to start, remove it to stop.
logfile=${XDG_CACHE_HOME:-$HOME/.cache}/tmux-claude-state.log
did=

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

# quote TEXT: the text as one word of a sh command line
quote() { printf "'%s'" "$(printf '%s' "$1" | sed "s/'/'\\\\''/g")"; }

# notify WHAT-HAPPENED
#   title     "Claude Code" (macOS shows the notification as one of the program
#             that sends it), what happened, session and window
#   subtitle  the topic of the session
#   body      the detail, or else the directory
# Sent with terminal-notifier when it is installed: a click on the notification
# then brings the terminal to the front and shows this pane ("jump" above), a
# new notification replaces the one before it about the same pane, and the
# notification is removed when the user looks at the pane (unnotify). Else sent
# with osascript, and a click does nothing useful.
notify() {
  if watched; then did=watched; unnotify; return 0; fi
  did="notify($1)"
  title="Claude Code: $1 · $(get '#{session_name}:#{window_index}')"
  subtitle=$(topic)
  body=$(detail)
  body=${body:-$(get '#{b:pane_current_path}')}
  if command -v terminal-notifier; then
    # The command of the click runs outside tmux with a short PATH, so it gets
    # every path in full. The terminal is the application tmux was started in.
    # "\" in front of each value: terminal-notifier drops it, and without it
    # misreads a value that starts with a character such as "[", "'" or "-".
    case $0 in /*) self=$0 ;; *) self=$PWD/$0 ;; esac
    jump="sh $(quote "$self") jump $(quote "$(command -v tmux)") $(quote "$(get '#{socket_path}')") $(quote "$TMUX_PANE")"
    set -- -title "\\$title" -message "\\$body" -group "claude-code-$TMUX_PANE" -execute "\\$jump"
    [ -n "$subtitle" ] && set -- "$@" -subtitle "\\$subtitle"
    [ -n "${__CFBundleIdentifier:-}" ] && set -- "$@" -activate "$__CFBundleIdentifier"
    terminal-notifier "$@" </dev/null &
    tmux set-option -p -t "$TMUX_PANE" @claude_notified 1
  elif command -v osascript; then
    # The texts go to osascript as arguments, never into the script source ("-"
    # keeps a text that starts with a hyphen from being read as an option).
    osascript -e 'on run argv' \
      -e 'display notification (item 4 of argv) with title (item 2 of argv) subtitle (item 3 of argv)' \
      -e 'end run' \
      - "$title" "$subtitle" "$body" \
      </dev/null &
  fi
}

# Remove the notification about this pane, if terminal-notifier sent one (the
# pane option @claude_notified remembers it).
unnotify() {
  [ -n "$(get '#{@claude_notified}')" ] || return 0
  did="${did:+$did,}unnotify"
  tmux set-option -p -u -t "$TMUX_PANE" @claude_notified
  terminal-notifier -remove "claude-code-$TMUX_PANE" </dev/null &
}

# seen: the user has now seen the panes they are looking at, so the
# notifications about those are removed. The others stay in the notification
# centre, whatever their sessions go on to do, until the user comes to them.
if [ "${1:-}" = seen ]; then
  removed=
  for TMUX_PANE in $(tmux list-panes -a -F '#{?@claude_notified,#{pane_id},}'); do
    if watched; then unnotify; removed="$removed $TMUX_PANE"; fi
  done
  if [ -w "$logfile" ]; then
    printf '%s seen/%s removed:%s\n' "$(date '+%m-%d %H:%M:%S')" "${2:--}" "${removed:- -}" >> "$logfile"
  fi
  exit 0
fi

old=$(get '#{@claude}')
case ${1:-} in
  busy|ask|idle) tmux set-option -p -t "$TMUX_PANE" @claude "$1" ;;
  clear) tmux set-option -p -u -t "$TMUX_PANE" @claude ;;
esac
# A notification only when the state changes: several hooks report the same
# "ask", and "idle" is also reported when a session starts or is interrupted at
# the prompt.
# The notification is removed when the session ends, and when the state changes
# under the eyes of the user (they sent a prompt or answered). A change while
# they are away (a background task finished and the session went on, say)
# leaves it for them to find.
case $old:${1:-} in
  ask:ask|busy:busy|idle:idle) ;;
  *:ask) kind=$(ask_kind); notify "${kind:-回答待ち}" ;;
  busy:idle) notify "完了" ;;
  *:clear) unnotify ;;
  *) if watched; then unnotify; fi ;;
esac

# The log line: time, pane, session and window, what called (hook event, with
# the tool or the kind of notification, the permission mode, and for Stop the
# number of background tasks still running), the change of the state, whether
# the user is looking at the pane, what was done
if [ -w "$logfile" ]; then
  printf '%s %s %s %s %s->%s %s %s\n' "$(date '+%m-%d %H:%M:%S')" "$TMUX_PANE" \
    "$(get '#{session_name}:#{window_index}')" \
    "$(printf '%s' "$input" | jq -r '
      [ .hook_event_name, (.tool_name // .notification_type // .source // empty), .permission_mode,
        (if .background_tasks then "bg=\(.background_tasks | length)" else empty end),
        (if .stop_hook_active then "stop_hook_active" else empty end) ]
      | map(select(. != null)) | join("/")')" \
    "${old:--}" "${1:--}" "$(watched && echo watched || echo away)" "${did:--}" >> "$logfile"
fi
exit 0
