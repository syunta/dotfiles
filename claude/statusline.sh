#!/bin/sh
# The status line of Claude Code: the session id (for "claude --resume"), and
# what Claude Code tells about the session on stdin, each left out when it is
# not given:
#   session: ID · ctx 42% · 5h 31% (18:20) · 7d 12% · PR #9420 ✓
#   ctx     how full the context is; at 100% Claude Code compacts it
#   5h, 7d  how much of the limits of the plan is used, and when the limit
#           comes back (for 7d, once half of it is used)
#   spend   the same for the spend limit of a gateway
#   PR      the open pull request of the branch and a mark for its review:
#           ✓ approved, ✗ changes requested, ⋯ waiting for a review, ✎ draft
# In the soft colour of the tmux status line (.tmux.conf); yellow from 60% and
# red from 85%, green for an approved pull request, red for one with changes
# requested.
# When the line does not fit the terminal ($COLUMNS, less the 4 columns Claude
# Code needs), the session id gets a line of its own: it is never cut.
#   usage, in ~/.claude/settings.json:
#     "statusLine": { "type": "command", "command": "sh ~/.claude/statusline.sh" }
exec jq -r '
  def colour(c): "\u001b[" + c + "m";
  def base: colour("38;5;146");
  def level: if . >= 85 then "31" elif . >= 60 then "33" else null end;
  # columns a text takes: 2 for the characters of Chinese, Japanese and Korean
  def width: explode | map(if . >= 11904 then 2 else 1 end) | add // 0;
  # limit(NAME; TIME-FORMAT; FROM): "NAME 31% (18:20)", with the time the limit
  # comes back once FROM percent are used
  def limit(name; format; from):
    objects | (.used_percentage | numbers | floor) as $used
    | { text: ("\(name) \($used)%"
               + (if .resets_at and $used >= from then " (" + (.resets_at | strflocaltime(format)) + ")" else "" end)),
        colour: ($used | level) };

  [ (.context_window.used_percentage | numbers | floor | { text: "ctx \(.)%", colour: level }),
    (.rate_limits.five_hour | limit("5h"; "%H:%M"; 0)),
    (.rate_limits.seven_day | limit("7d"; "%m/%d %H:%M"; 50)),
    (.rate_limits.spend_limit | limit("spend"; ""; 101)),
    (.pr | objects | select(.number) | (.review_state // "") as $review
      | { text: ("PR #\(.number)"
                 + ({ approved: " ✓", changes_requested: " ✗", pending: " ⋯", draft: " ✎" }[$review] // "")),
          colour: { approved: "32", changes_requested: "31" }[$review] })
  ] as $parts
  | "session: \(.session_id // "?")" as $id
  | ($parts | map(if .colour then colour(.colour) + .text + base else .text end) | join(" · ")) as $rest
  | (($id + " · " + ($parts | map(.text) | join(" · "))) | width) as $width
  | (env.COLUMNS // "" | tonumber? // 0) as $columns
  | if ($parts | length) == 0 then base + $id + colour("0")
    elif $columns > 0 and $width > $columns - 4 then base + $id + colour("0") + "\n" + base + $rest + colour("0")
    else base + $id + " · " + $rest + colour("0") end'
