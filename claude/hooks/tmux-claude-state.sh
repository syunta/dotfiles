#!/bin/sh
# Record what the Claude Code session in this tmux pane is doing in the pane
# option @claude, which the window lists in .tmux.conf display, and send a
# macOS notification when the session starts waiting for the user.
# Called from the hooks in ~/.claude/settings.json (see README.md).
#   usage: tmux-claude-state.sh busy|ask|idle|clear
#     busy   working on a prompt
#     ask    waiting for an answer (permission prompt, question); notifies
#     idle   stopped: waiting for the next prompt, or (state "wait") for work
#            that goes on in the background; notifies when the work is done
#     clear  the session ended
# Prints nothing and always exits 0, so it never affects the session.
#
# A click on the notification runs this script again, outside tmux:
#   usage: tmux-claude-state.sh jump TMUX SOCKET PANE
#     TMUX    path of the tmux command
#     SOCKET  socket of the tmux server
#     PANE    id of the pane to show
#
# tmux runs it when the user comes to a pane that has a notification (the hook
# in .tmux.conf), to remove the notification:
#   usage: tmux-claude-state.sh seen PANE
#     PANE    id of the pane
exec >/dev/null 2>&1

# Show the pane in the terminal that the click brought to the front: switch the
# tmux client that has the focus (wait a moment for the terminal to report it;
# needs "focus-events on") or else the client used last. The pane it showed is
# kept in the option @jump_back.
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
  [ -n "$client" ] || exit 0
  # the pane the client leaves, for prefix + C-t of .tmux.conf to go back to
  from=$(tmux display-message -p -c "$client" '#{pane_id}')
  [ -n "$from" ] && [ "$from" != "$pane" ] && tmux set-option -g @jump_back "$from"
  tmux switch-client -c "$client" -t "$pane"
  exit 0
fi

# The pane, and the hook input (JSON on stdin): tmux names the pane and gives
# no input
input=
case ${1:-} in
  seen) TMUX_PANE=${2:-} ;;
  *) [ -t 0 ] || input=$(cat) ;;
esac
[ -n "${TMUX_PANE:-}" ] || exit 0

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

# What still goes on in the background when the session stops, from the hook
# input (Stop lists the background tasks and the scheduled prompts):
#   self   something that brings the session back by itself: a subagent, a
#          workflow, a monitor, a scheduled prompt...
#   shell  only commands, which may never end (a dev server)
#   or nothing
# Not counted: the monitor Claude Code keeps for each artifact (page) that the
# session published, "live updates for artifact URL". It brings the session
# back when the user sends a comment on the page, and stays for the rest of
# the session: no work goes on there.
pending() {
  printf '%s' "$input" | jq -r '
    (.background_tasks // [] | map(select(
      (.type == "monitor" and ((.description // "") | startswith("live updates for artifact"))) | not))) as $tasks
    | if ($tasks | map(select(.type != "shell")) | length) + (.session_crons // [] | length) > 0 then "self"
      elif ($tasks | length) > 0 then "shell"
      else "" end'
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
# notification is removed when the user looks at the pane (the end of the
# script). Else sent with osascript, and a click does nothing useful.
# The pane option @claude_notified remembers the notification until the user
# looks at the pane: the window lists of .tmux.conf mark the pane with it.
notify() {
  if watched; then return 0; fi
  did="notify($1)"
  tmux set-option -p -t "$TMUX_PANE" @claude_notified 1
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

# The state: what was reported, but "wait" for a session that stopped while
# something still goes on in the background
old=$(get '#{@claude}')
state=${1:-} pending=
if [ "$state" = idle ] && [ -n "$input" ]; then
  pending=$(pending)
  [ -n "$pending" ] && state=wait
fi
case $state in
  busy|ask|idle|wait) tmux set-option -p -t "$TMUX_PANE" @claude "$state" ;;
  clear) tmux set-option -p -u -t "$TMUX_PANE" @claude ;;
esac
# A notification only when the state changes: several hooks report the same
# "ask", and "idle" is also reported when a session starts or is interrupted at
# the prompt.
# None when the session stopped to wait for what will bring it back: the work
# is not done, and nothing is asked of the user.
case $old:$state in
  ask:ask) ;;
  *:ask) kind=$(ask_kind); notify "${kind:-回答待ち}" ;;
  busy:idle) notify "完了" ;;
  busy:wait) [ "$pending" = shell ] && notify "完了" ;;
esac

# The notification about this pane (the pane option @claude_notified remembers
# it) is over when the session ends and when the user is looking at the pane:
# they came to it (seen), sent a prompt or answered. The mark in the window
# lists goes, and terminal-notifier removes what it sent. While they are away
# it stays in the notification centre for them to find, whatever the session
# goes on to do (a background task finished and the session went on, say).
if [ -n "$(get '#{@claude_notified}')" ] && { [ "$state" = clear ] || watched; }; then
  did="${did:+$did,}unnotify"
  tmux set-option -p -u -t "$TMUX_PANE" @claude_notified
  command -v terminal-notifier && terminal-notifier -remove "claude-code-$TMUX_PANE" </dev/null &
fi

# The log line: time, pane, session and window, what called (hook event, with
# the tool or the kind of notification, the permission mode, and for Stop what
# goes on in the background, each as kind[@MCP server[/tool]][:status] and, but
# for commands, (the start of its description), and the number of scheduled
# prompts; nothing for tmux), the change of the state, whether the user is
# looking at the pane, what was done
if [ -w "$logfile" ]; then
  by=$(printf '%s' "$input" | jq -r '
    [ .hook_event_name // empty, (.tool_name // .notification_type // .source // empty),
      .permission_mode // empty,
      (if .background_tasks then "bg=\(.background_tasks
        | map((.type // "?")
            + (if .server then "@" + .server + (if .tool then "/" + .tool else "" end) else "" end)
            + (if .status then ":" + .status else "" end)
            + (if .type != "shell" and .description then "(" + (.description[0:30] | gsub("[^[:alnum:]_.:@/-]"; "_")) + ")" else "" end))
        | join("+") | if . == "" then 0 else . end)" else empty end),
      (if (.session_crons // []) != [] then "cron=\(.session_crons | length)" else empty end),
      (if .stop_hook_active then "stop_hook_active" else empty end) ]
    | join("/")')
  printf '%s %s %s %s %s->%s %s %s\n' "$(date '+%m-%d %H:%M:%S')" "$TMUX_PANE" \
    "$(get '#{session_name}:#{window_index}')" "${by:--}" \
    "${old:--}" "${state:--}" "$(watched && echo watched || echo away)" "${did:--}" >> "$logfile"
fi
exit 0
