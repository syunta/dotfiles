#!/bin/sh
# Tests for the status line of Claude Code (claude/statusline.sh): what it
# prints for the JSON that Claude Code gives it.
#   usage: sh test/claude-statusline-test.sh
set -u
REPO=$(cd "$(dirname "$0")/.." && pwd)
LINE=$REPO/claude/statusline.sh
export TZ=Asia/Tokyo
fail=0
# check NAME CONDITION [COMMAND printing what was got, for the failure message]
check() { if eval "$2"; then echo "PASS: $1"; else echo "FAIL: $1 (got [$(eval "${3:-echo \"\$OUT\"}")])"; fail=1; fi; }

ESC=$(printf '\033')
BASE="$ESC[38;5;146m" RED="$ESC[31m" YELLOW="$ESC[33m" GREEN="$ESC[32m" END="$ESC[0m"
# line INPUT [COLUMNS]: what the script prints, with its colours
line() { printf '%s' "$1" | COLUMNS=${2:-200} sh "$LINE"; }
# text INPUT [COLUMNS]: the same without the colours
text() { line "$@" | sed "s/$ESC\\[[0-9;]*m//g"; }

ID=7e60cb73-8199-4303-83a8-47e18a95e048
AT=$(jq -n '"2026-12-17T09:20:00Z" | fromdate')   # 18:20 in Tokyo

echo "== what is shown"
OUT=$(text "{\"session_id\":\"$ID\"}")
check "session id alone, when Claude Code gives nothing else" '[ "$OUT" = "session: $ID" ]'

FULL="{\"session_id\":\"$ID\",\"context_window\":{\"used_percentage\":42.7},\"rate_limits\":{\"five_hour\":{\"used_percentage\":31.2,\"resets_at\":$AT},\"seven_day\":{\"used_percentage\":12,\"resets_at\":$AT}},\"pr\":{\"number\":9420,\"review_state\":\"approved\"}}"
OUT=$(text "$FULL")
check "session id, context, the two limits with the time the short one comes back, and the pull request with a mark for its review" \
  '[ "$OUT" = "session: $ID · ctx 42% · 5h 31% (18:20) · 7d 12% · PR #9420 ✓" ]'
check "one line" '[ "$(line "$FULL" | wc -l | tr -d " ")" = 1 ]' 'line "$FULL" | wc -l'

OUT=$(text "{\"session_id\":\"$ID\",\"context_window\":{\"used_percentage\":null},\"rate_limits\":{\"five_hour\":{\"used_percentage\":5}}}")
check "context is left out before the first answer, the time when it is not given" \
  '[ "$OUT" = "session: $ID · 5h 5%" ]'

OUT=$(text "{\"session_id\":\"$ID\",\"rate_limits\":{\"seven_day\":{\"used_percentage\":50,\"resets_at\":$AT}}}")
check "weekly limit tells when it comes back once half of it is used" \
  '[ "$OUT" = "session: $ID · 7d 50% (12/17 18:20)" ]'

OUT=$(text "{\"session_id\":\"$ID\",\"rate_limits\":{\"spend_limit\":{\"used_percentage\":63.4}}}")
check "spend limit of a gateway" '[ "$OUT" = "session: $ID · spend 63%" ]'

for s in changes_requested:✗ pending:⋯ draft:✎; do
  OUT=$(text "{\"session_id\":\"$ID\",\"pr\":{\"number\":7,\"review_state\":\"${s%%:*}\"}}")
  check "pull request: ${s%%:*}" '[ "$OUT" = "session: $ID · PR #7 ${s#*:}" ]'
done
OUT=$(text "{\"session_id\":\"$ID\",\"pr\":{\"number\":7}}")
check "pull request without a review state" '[ "$OUT" = "session: $ID · PR #7" ]'

echo "== colours"
OUT=$(line "$FULL")
check "soft colour of the tmux status line, green for an approved pull request" \
  '[ "$OUT" = "${BASE}session: $ID · ctx 42% · 5h 31% (18:20) · 7d 12% · ${GREEN}PR #9420 ✓${BASE}${END}" ]'

OUT=$(line "{\"session_id\":\"$ID\",\"context_window\":{\"used_percentage\":60},\"rate_limits\":{\"five_hour\":{\"used_percentage\":59.9}}}")
check "yellow from 60%" '[ "$OUT" = "${BASE}session: $ID · ${YELLOW}ctx 60%${BASE} · 5h 59%${END}" ]'

OUT=$(line "{\"session_id\":\"$ID\",\"context_window\":{\"used_percentage\":84.9},\"rate_limits\":{\"seven_day\":{\"used_percentage\":85}}}")
check "red from 85%" '[ "$OUT" = "${BASE}session: $ID · ${YELLOW}ctx 84%${BASE} · ${RED}7d 85%${BASE}${END}" ]'

OUT=$(line "{\"session_id\":\"$ID\",\"pr\":{\"number\":7,\"review_state\":\"changes_requested\"}}")
check "red for a pull request with changes requested" \
  '[ "$OUT" = "${BASE}session: $ID · ${RED}PR #7 ✗${BASE}${END}" ]'

echo "== narrow terminals"
# 45 columns of session id + " · " + 46 columns of the rest = 94 columns;
# Claude Code needs 4 columns of the terminal for itself
OUT=$(text "$FULL" 98)
check "one line when it fits" '[ "$(printf "%s\n" "$OUT" | wc -l | tr -d " ")" = 1 ]'
OUT=$(text "$FULL" 97)
check "session id on a line of its own when it does not" \
  '[ "$OUT" = "session: $ID
ctx 42% · 5h 31% (18:20) · 7d 12% · PR #9420 ✓" ]'

[ $fail -eq 0 ] && echo "ALL PASSED" || echo "SOME FAILED"
exit $fail
