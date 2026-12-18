# ctrl+r, ctrl+s: pick a command from the whole history with fzf (words in any
# order) and run it at once. Sourced from .zshrc, after the fzf integration.
#
# In the list:
#   enter           run the command
#   ctrl+e          put it on the command line instead, to change it first
#   ctrl+r, ctrl+s  go on by a page, to the older and to the newer commands
#                   (by a line: ctrl+k and ctrl+j, as fzf sets them)
#   esc             leave: nothing is run, what was typed stays

# fzf tells its widget what was picked, not with which key. ctrl+e leaves this
# file behind, as the sign that the command is not to be run.
_fzf_history_edit=${TMPDIR:-/tmp}/fzf-history-edit.$$
FZF_CTRL_R_OPTS="--bind=ctrl-r:page-up,ctrl-s:page-down --bind='ctrl-e:execute-silent(: > ${(q)_fzf_history_edit})+accept'"

fzf-history-run() {
  fzf-history-widget
  local ret=$?
  if [[ -e $_fzf_history_edit ]]; then
    rm -f $_fzf_history_edit
  elif (( ret == 0 )) && [[ -n $BUFFER ]]; then
    zle accept-line
  fi
  return $ret
}
zle -N fzf-history-run
bindkey '^R' fzf-history-run
bindkey '^S' fzf-history-run
