#!/bin/sh
# Name the Claude Code session again from time to time. Claude Code names a
# session once, from its first prompt, and the name stays when the work moves
# on to something else.
# Called from the UserPromptSubmit hook in ~/.claude/settings.json, with the
# JSON of the hook on stdin (see README.md).
#
# It keeps the latest prompts of the session. Every EVERY prompts it asks the
# small model for a title, behind the hook, so the prompt is not held up. The
# model is shown those prompts and the latest recap of the session, if Claude
# Code wrote one into the transcript (the line "recap: ..." it shows when the
# user comes back), and nothing else. The answer is given to Claude Code at the next
# prompt, as the session title (the same as /rename, the pane title follows).
# A name the user gave (/rename, --name) is left alone.
#
# Prints the title or nothing and always exits 0, so it never stops a prompt.
#
# The call it makes for the title runs this script again:
#   usage: session-title.sh generate DIR
#     DIR   the state directory of the session
EVERY=10   # prompts between two titles
KEEP=10    # prompts the model is shown
CUT=300    # characters of a prompt that are kept
RECAP=400  # characters of the recap that are shown
LONG=60    # characters of a title
ROOT=${XDG_STATE_HOME:-$HOME/.local/state}/claude-session-title

if [ "${1:-}" = generate ]; then
  exec > /dev/null 2>&1
  dir=$2
  [ -s "$dir/prompts" ] || exit 0
  mkdir "$dir/lock" || exit 0
  trap 'rmdir "$dir/lock"' EXIT
  # the sessions that were not used for a month
  find "$ROOT" -mindepth 1 -maxdepth 1 -type d -mtime +30 -exec rm -rf {} +
  current=$(cat "$dir/applied" 2>/dev/null)
  # The latest recap: a line {"type":"system","subtype":"away_summary",
  # "content":...} of the transcript. The format is Claude Code's own and may
  # change; without a recap the prompts are enough. Only the end of the file is
  # read (the first line of that may be cut, hence "fromjson?").
  recap=$(tail -c 3000000 "$(cat "$dir/transcript" 2>/dev/null)" 2>/dev/null |
    LC_ALL=C grep -a away_summary |
    jq -R -r --argjson cut "$RECAP" 'fromjson? | select(.type == "system" and .subtype == "away_summary")
      | .content // "" | gsub("\\s+"; " ") | .[0:$cut]' | tail -n 1)
  claude=$(command -v claude || echo "$HOME/.local/bin/claude")
  # No settings (the hooks of the user would run, this one too), no tools, no
  # MCP servers, its own short system prompt, nothing saved; outside tmux, so
  # it is not taken for the session of this pane. A minute at most (alarm).
  cd "$dir" || exit 0
  {
    echo "Below are the latest instructions a person gave in a work session, oldest first. Write a title of at most 30 characters for the main work the session is about now, in the language of the instructions. Name the work, not single steps: leave out go-aheads such as a push or a commit, and side questions."
    [ -n "$current" ] && printf 'If the current title still fits, reply with it unchanged.\n\nCurrent title: %s\n' "$current"
    [ -n "$recap" ] && printf '\nSummary of the session, written before some of the instructions below: %s\n' "$recap"
    echo
    awk '{print NR ". " $0}' "$dir/prompts"
  } | env -u TMUX -u TMUX_PANE CLAUDE_SESSION_TITLE_HOOK=1 \
    perl -e 'alarm 60; exec @ARGV' "$claude" -p --model haiku \
      --system-prompt 'You name work sessions. Reply with one short title only: no quotes, no explanation, no final period.' \
      --tools '' --strict-mcp-config --setting-sources '' --disable-slash-commands \
      --no-session-persistence --output-format json > "$dir/reply.json" || exit 0
  # first line that has text, without quotes around it and a final period
  title=$(jq -r --argjson long "$LONG" 'select(.is_error | not) | .result // ""
    | [split("\n")[] | select(test("\\S"))][0] // ""
    | gsub("^[\\s\"'\''「『]+|[\\s\"'\''」』。.]+$"; "") | .[0:$long]' "$dir/reply.json") || exit 0
  [ -n "$title" ] && [ "$title" != "$current" ] && printf '%s\n' "$title" > "$dir/title"
  exit 0
fi

# the call above is a prompt too
[ -n "${CLAUDE_SESSION_TITLE_HOOK:-}" ] && exit 0
exec 2> /dev/null
input=$(cat)
id=$(printf '%s' "$input" | jq -r '.session_id // empty') || exit 0
# it becomes the name of a directory
case $id in '' | *[!A-Za-z0-9_-]*) exit 0 ;; esac
dir=$ROOT/$id
named=$(printf '%s' "$input" | jq -r '.session_title // empty')
applied=$(cat "$dir/applied" 2>/dev/null)
# Claude Code tells the title only of a session that was named: by this hook,
# or else by the user
[ -n "$named" ] && [ "$named" != "$applied" ] && exit 0

mkdir -p "$dir" || exit 0
printf '%s' "$input" | jq -r '.transcript_path // empty' > "$dir/transcript"
prompt=$(printf '%s' "$input" | jq -r --argjson cut "$CUT" '.prompt // "" | gsub("\\s+"; " ") | .[0:$cut]')
if [ -n "$prompt" ]; then
  printf '%s\n' "$prompt" >> "$dir/prompts"
  tail -n "$KEEP" "$dir/prompts" > "$dir/prompts.new" && mv "$dir/prompts.new" "$dir/prompts"
fi

# the title that was asked for at an earlier prompt
if [ -s "$dir/title" ]; then
  title=$(cat "$dir/title")
  rm -f "$dir/title"
  printf '%s\n' "$title" > "$dir/applied"
  jq -c -n --arg title "$title" '{hookSpecificOutput: {hookEventName: "UserPromptSubmit", sessionTitle: $title}}'
fi

count=$(( $(cat "$dir/count" 2>/dev/null || echo 0) + 1 ))
if [ "$count" -ge "$EVERY" ]; then
  count=0
  # a call that was killed leaves its lock behind
  find "$dir/lock" -maxdepth 0 -mmin +10 -exec rmdir {} + 2> /dev/null
  ( sh "$0" generate "$dir" & ) > /dev/null 2>&1 < /dev/null
fi
echo "$count" > "$dir/count"
exit 0
