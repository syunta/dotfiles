# Record the command running in each tmux pane in the pane option @command,
# so that tmux-snapshot can save it and tmux-restore can type it back after a
# reboot. The option is set while a command runs and cleared when it ends.
[[ -n $TMUX_PANE ]] || return

autoload -Uz add-zsh-hook

_tmux_pane_command_start() {
  # $1 is the command line as typed. Multi-line commands are not recorded:
  # they cannot be typed back at a prompt without being executed.
  [[ -n $1 && $1 != *$'\n'* ]] || return
  local line=$1
  # tmux reads an argument ending in ";" as a command separator unless escaped
  [[ $line == *';' ]] && line="${line%;}\\;"
  tmux set-option -p -t "$TMUX_PANE" -- @command "$line" 2>/dev/null
  _tmux_pane_command_set=1
}

_tmux_pane_command_end() {
  [[ -n $_tmux_pane_command_set ]] || return
  tmux set-option -p -u -t "$TMUX_PANE" @command 2>/dev/null
  _tmux_pane_command_set=
}

add-zsh-hook preexec _tmux_pane_command_start
add-zsh-hook precmd _tmux_pane_command_end
