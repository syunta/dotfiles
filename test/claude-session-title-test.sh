#!/bin/sh
# Tests for claude/hooks/session-title.sh: the hook that names a Claude Code
# session again from the latest prompts, every few prompts.
# A fake `claude` stands in for the call to the model, and the state goes to
# a temporary directory: nothing is sent, ~/.local/state is not touched.
# usage: sh test/claude-session-title-test.sh
set -u
REPO=$(cd "$(dirname "$0")/.." && pwd)
HOOK=$REPO/claude/hooks/session-title.sh
T=$(mktemp -d "${TMPDIR:-/tmp}/cst.XXXXXX")
mkdir -p "$T/fakebin" "$T/calls"
export XDG_STATE_HOME="$T/state" PATH="$T/fakebin:$PATH" TMUX_PANE=%99 TMUX=/tmp/fake,1,0 FAKE="$T"
unset CLAUDE_SESSION_TITLE_HOOK
fail=0
check() { if eval "$2"; then echo "PASS: $1"; else echo "FAIL: $1"; fail=1; fi; }
wait_for() { n=0; until eval "$1"; do n=$((n+1)); [ $n -ge 50 ] && return 1; sleep 0.1; done; }

# The fake: keeps what it was given, waits if told to, and answers with
# $FAKE/reply (the JSON of `claude -p --output-format json`).
cat > "$T/fakebin/claude" <<'FAKEEND'
#!/bin/sh
n=$(( $(ls "$FAKE/calls" | grep -c '\.args$') + 1 ))
printf '%s\n' "$@" > "$FAKE/calls/$n.args"
cat > "$FAKE/calls/$n.stdin"
echo "pane=${TMUX_PANE:-} tmux=${TMUX:-} guard=${CLAUDE_SESSION_TITLE_HOOK:-}" > "$FAKE/calls/$n.env"
[ -f "$FAKE/sleep" ] && sleep "$(cat "$FAKE/sleep")"
[ -f "$FAKE/reply" ] && cat "$FAKE/reply"
code=$(cat "$FAKE/exit" 2>/dev/null || echo 0)
touch "$FAKE/calls/$n.done"
exit "$code"
FAKEEND
chmod +x "$T/fakebin/claude"
reply() { jq -n --arg r "$1" '{type:"result", is_error:false, result:$r, usage:{input_tokens:2, output_tokens:9}}' > "$T/reply"; }
calls() { ls "$T/calls" | grep -c '\.args$'; }
# send SESSION PROMPT [TITLE-THE-SESSION-HAS]: what the hook prints
send() {
  jq -n --arg id "$1" --arg p "$2" --arg t "${3:-}" \
    '{session_id: $id, prompt: $p, hook_event_name: "UserPromptSubmit"} + (if $t == "" then {} else {session_title: $t} end)' |
    sh "$HOOK"
}
# nine PROMPTs to SESSION, numbered
nine() { i=1; while [ $i -le 9 ]; do send "$1" "prompt $i of $1" "${2:-}" > /dev/null; i=$((i+1)); done; }

echo "== the first prompts: nothing is asked, nothing is said"
reply 'tmux の一覧の改善'
out=$(i=1; while [ $i -le 9 ]; do send s1 "prompt $i of s1"; i=$((i+1)); done)
check "hook prints nothing" '[ -z "$out" ]'
sleep 0.3
check "model is not called" '[ "$(calls)" = 0 ]'

echo "== the tenth prompt: a title is asked for, behind the hook"
echo 2 > "$T/sleep"
long=$(printf 'x%.0s' $(seq 1 400))
start=$(date +%s)
out=$(send s1 "the tenth: $long
second line")
took=$(( $(date +%s) - start ))
check "hook prints nothing yet" '[ -z "$out" ]'
check "and does not wait for the answer" '[ "$took" -le 1 ]'
wait_for '[ -f "$T/calls/1.done" ]'; rm "$T/sleep"
check "model is called once" '[ "$(calls)" = 1 ]'
check "it is the small model, with no tools and nothing kept" \
  'grep -q -x haiku "$T/calls/1.args" && grep -q -x -e --no-session-persistence "$T/calls/1.args" && grep -q -x -e --tools "$T/calls/1.args" && grep -q -x -e -p "$T/calls/1.args"'
check "none of the settings of the user (their hooks would run again)" 'grep -q -x -e --setting-sources "$T/calls/1.args"'
check "it gets the ten latest prompts" \
  'grep -q "prompt 1 of s1" "$T/calls/1.stdin" && grep -q "prompt 9 of s1" "$T/calls/1.stdin" && grep -q "the tenth: xxx" "$T/calls/1.stdin"'
check "a long prompt is cut and is one line" \
  '[ "$(grep "the tenth" "$T/calls/1.stdin" | wc -c)" -lt 340 ] && grep "the tenth" "$T/calls/1.stdin" | grep -q -v "second line"'
check "it does not see the tmux pane, and the hook knows its own call" \
  '[ "$(cat "$T/calls/1.env")" = "pane= tmux= guard=1" ]'

echo "== the next prompt: the title is given to Claude Code, once"
out=$(send s1 'prompt 11')
check "hook prints the title for UserPromptSubmit" \
  '[ "$(echo "$out" | jq -c .)" = "{\"hookSpecificOutput\":{\"hookEventName\":\"UserPromptSubmit\",\"sessionTitle\":\"tmux の一覧の改善\"}}" ]'
out=$(send s1 'prompt 12' 'tmux の一覧の改善')
check "and nothing at the prompt after" '[ -z "$out" ]'

echo "== ten prompts later: asked again, with the title it has"
reply 'ツールの整理'
i=13; while [ $i -le 19 ]; do send s1 "prompt $i" 'tmux の一覧の改善' > /dev/null; i=$((i+1)); done
check "not before" '[ "$(calls)" = 1 ]'
send s1 'prompt 20' 'tmux の一覧の改善' > /dev/null
wait_for '[ -f "$T/calls/2.done" ]'
check "asked at the tenth" '[ "$(calls)" = 2 ]'
check "the title it has is passed on" 'grep -q "tmux の一覧の改善" "$T/calls/2.stdin"'
check "only the ten latest prompts are" '! grep -q "prompt 9 of s1" "$T/calls/2.stdin" && grep -q "prompt 11" "$T/calls/2.stdin"'
out=$(send s1 'prompt 21' 'tmux の一覧の改善')
check "new title is given" '[ "$(echo "$out" | jq -r .hookSpecificOutput.sessionTitle)" = "ツールの整理" ]'

echo "== the same title again: nothing to say"
i=22; while [ $i -le 30 ]; do send s1 "prompt $i" 'ツールの整理' > /dev/null; i=$((i+1)); done
wait_for '[ -f "$T/calls/3.done" ]'
out=$(send s1 'prompt 31' 'ツールの整理')
check "hook prints nothing" '[ "$(calls)" = 3 ] && [ -z "$out" ]'

echo "== a name the user gave is left alone"
nine s2 'my own name'; send s2 'prompt 10' 'my own name' > /dev/null
sleep 0.5
check "session named from the start: the model is not called" '[ "$(calls)" = 3 ]'
i=32; while [ $i -le 39 ]; do send s1 "prompt $i" 'renamed by hand' > /dev/null; i=$((i+1)); done
send s1 'prompt 40' 'renamed by hand' > /dev/null; send s1 'prompt 41' 'renamed by hand' > /dev/null
sleep 0.5
check "session renamed by hand later: the model is not called" '[ "$(calls)" = 3 ]'

echo "== what the model answers is tidied"
reply '
"A title: with quotes."
and a second line'
nine s3; send s3 'prompt 10' > /dev/null; wait_for '[ -f "$T/calls/4.done" ]'
out=$(send s3 'prompt 11')
check "first line, without quotes and the final period" '[ "$(echo "$out" | jq -r .hookSpecificOutput.sessionTitle)" = "A title: with quotes" ]'
reply "$(printf 'あ%.0s' $(seq 1 100))"
nine s4; send s4 'prompt 10' > /dev/null; wait_for '[ -f "$T/calls/5.done" ]'
out=$(send s4 'prompt 11')
check "cut at 60 characters, not in the middle of one" '[ "$(echo "$out" | jq -r ".hookSpecificOutput.sessionTitle | length")" = 60 ]'

echo "== a call that fails changes nothing, and is tried again ten prompts later"
echo 1 > "$T/exit"; : > "$T/reply"
nine s5; send s5 'prompt 10' > /dev/null; wait_for '[ -f "$T/calls/6.done" ]'
out=$(send s5 'prompt 11')
check "nothing is printed" '[ -z "$out" ]'
jq -n '{type:"result", is_error:true, result:"Credit balance is too low"}' > "$T/reply"; echo 0 > "$T/exit"
i=12; while [ $i -le 20 ]; do send s5 "prompt $i" > /dev/null; i=$((i+1)); done
wait_for '[ -f "$T/calls/7.done" ]'
out=$(send s5 'prompt 21')
check "an error the model reports is not a title" '[ "$(calls)" = 7 ] && [ -z "$out" ]'

echo "== the call the hook makes itself does not start the hook again"
before=$(calls)
out=$(i=1; while [ $i -le 12 ]; do CLAUDE_SESSION_TITLE_HOOK=1 send s6 "prompt $i"; i=$((i+1)); done)
sleep 0.3
check "nothing is printed, asked or kept" '[ -z "$out" ] && [ "$(calls)" = "$before" ] && [ ! -e "$XDG_STATE_HOME/claude-session-title/s6" ]'

echo "== the recap Claude Code wrote into the transcript is shown to the model too"
# send, with the path of the transcript as Claude Code gives it
sendt() {
  jq -n --arg id "$1" --arg p "$2" --arg f "$T/transcript.jsonl" \
    '{session_id: $id, prompt: $p, transcript_path: $f, hook_event_name: "UserPromptSubmit"}' | sh "$HOOK"
}
entry() { jq -c -n --arg type "$1" --arg subtype "$2" --arg content "$3" '{type: $type, subtype: $subtype, content: $content}'; }
{
  echo '{"type":"system","subtype":"away_summary","content":"cut in the middle of a line'
  entry system away_summary 'an older recap about the status line'
  entry user '' 'a prompt'
  entry system away_summary "the latest recap
about tidying the tools $(printf 'y%.0s' $(seq 1 500))"
  entry system turn_duration 'not a recap'
  jq -c -n '{type: "user", message: {content: "I quote {\"type\":\"system\",\"subtype\":\"away_summary\"} and \"subtype\":\"away_summary\" here"}}'
} > "$T/transcript.jsonl"
reply 'ツールの整理'
before=$(calls); next=$((before + 1))
i=1; while [ $i -le 10 ]; do sendt s7 "prompt $i of s7" > /dev/null; i=$((i+1)); done
wait_for '[ -f "$T/calls/$next.done" ]'
check "the latest recap is passed on, as one line" 'grep -q "the latest recap about tidying the tools yyy" "$T/calls/$next.stdin"'
check "cut at 400 characters" '[ "$(grep "the latest recap" "$T/calls/$next.stdin" | wc -c)" -lt 500 ]'
check "an older recap and other entries are not" \
  '! grep -q -e "an older recap" -e "not a recap" -e "I quote" -e "cut in the middle" "$T/calls/$next.stdin"'
check "the prompts still are" 'grep -q "prompt 10 of s7" "$T/calls/$next.stdin"'
out=$(sendt s7 'prompt 11')
check "title is given as before" '[ "$(echo "$out" | jq -r .hookSpecificOutput.sessionTitle)" = "ツールの整理" ]'
: > "$T/transcript.jsonl"
before=$(calls); next=$((before + 1))
i=1; while [ $i -le 10 ]; do sendt s8 "prompt $i of s8" > /dev/null; i=$((i+1)); done
wait_for '[ -f "$T/calls/$next.done" ]'
check "transcript without a recap: asked with the prompts alone" \
  '[ "$(calls)" = "$next" ] && grep -q "prompt 10 of s8" "$T/calls/$next.stdin" && ! grep -q -i "summary" "$T/calls/$next.stdin"'

echo "== input it cannot use"
out=$(echo 'not json' | sh "$HOOK"; echo "exit=$?")
check "not JSON: silent, exit 0" '[ "$out" = "exit=0" ]'
out=$(send '../../outside' 'a prompt'; echo "exit=$?")
check "session id that is not a plain name: silent, nothing written outside" '[ "$out" = "exit=0" ] && [ ! -e "$T/outside" ]'

sleep 0.5; rm -rf "$T"
if [ $fail -eq 0 ]; then echo "ALL PASS"; else echo "SOME FAILED"; exit 1; fi
