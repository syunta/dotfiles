# vim
alias vi='nvim'

# history
export HISTFILE=${HOME}/.zsh_history
export HISTSIZE=100000
export SAVEHIST=100000
setopt EXTENDED_HISTORY
setopt share_history
setopt hist_ignore_all_dups

# python
alias python="/usr/bin/python3"

# PROMPT style
# ${git_prompt}: the state of the git repository, such as (main|✔)
autoload -U colors && colors
setopt prompt_subst
[ -r ~/.config/zsh/git-prompt.zsh ] && source ~/.config/zsh/git-prompt.zsh
PROMPT='
[%{$fg[green]%}%n%{$reset_color%}] %{$fg[yellow]%}%~%{$reset_color%} ${git_prompt}
\$ '

# tmux: remember the command running in each pane (typed back by tmux-restore)
[ -r ~/.config/zsh/tmux-pane-command.zsh ] && source ~/.config/zsh/tmux-pane-command.zsh

# completions
if [ ! -e ~/.zsh/completion ]; then
  # https://docs.docker.com/compose/completion/
  mkdir -p ~/.zsh/completion
fi

## docker-compose completion
if [ ! -e ~/.zsh/completion/_docker-compose ]; then
  # https://docs.docker.com/compose/completion/
  curl -L https://raw.githubusercontent.com/docker/compose/$(docker-compose version --short)/contrib/completion/zsh/_docker-compose > ~/.zsh/completion/_docker-compose
fi
fpath=(~/.zsh/completion $fpath)

## tab completion
autoload -Uz compinit
compinit -i

# ls color
export LSCOLORS=gxfxcxdxbxegedabagacag
export LS_COLORS='di=36;40:ln=35;40:so=32;40:pi=33;40:ex=31;40:bd=34;46:cd=34;43:su=30;41:sg=30;46:tw=30;42:ow=30;46'
zstyle ':completion:*:default' list-colors ${(s.:.)LS_COLORS}
alias ls="ls -GF"

# grep color
alias grep='grep --color=auto'

# Enable <ctrl+s> reverse-i-search
stty stop undef
stty start undef

# mise (node, pnpm, etc.)
eval "$("$HOME/.local/bin/mise" activate zsh)"

#THIS MUST BE AT THE END OF THE FILE FOR SDKMAN TO WORK!!!
export SDKMAN_DIR="$HOME/.sdkman"
[[ -s "$HOME/.sdkman/bin/sdkman-init.sh" ]] && source "$HOME/.sdkman/bin/sdkman-init.sh"
# Keep the commands of SDKMAN behind all others on PATH, where they have been:
# the java of mise comes first, and else /usr/bin/java runs the JDK of
# $JAVA_HOME, which SDKMAN sets.
[[ -o interactive ]] && path=(${path:#$SDKMAN_DIR/candidates/*} ${(M)path:#$SDKMAN_DIR/candidates/*})
