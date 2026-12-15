# mise: the languages and tools of mise/config.toml and of the project in the
# current directory. First, so that the rest of this file finds them (fzf).
eval "$("$HOME/.local/bin/mise" activate zsh)"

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

# history search
## ctrl+r, ctrl+s: pick from the whole history with fzf, words in any order.
## In the list they go on by a page, to the older and to the newer commands
## (by a line: ctrl+k and ctrl+j, as fzf sets them)
## (fzf also sets ctrl+t to insert a path and alt+c to change directory)
FZF_CTRL_R_OPTS='--bind=ctrl-r:page-up,ctrl-s:page-down'
command -v fzf > /dev/null && source <(fzf --zsh) && bindkey '^S' fzf-history-widget
## up, down: only the commands that start with what is typed so far
## (both sequences: which one a terminal sends depends on its mode)
autoload -Uz up-line-or-beginning-search down-line-or-beginning-search
zle -N up-line-or-beginning-search
zle -N down-line-or-beginning-search
bindkey '^[[A' up-line-or-beginning-search
bindkey '^[OA' up-line-or-beginning-search
bindkey '^[[B' down-line-or-beginning-search
bindkey '^[OB' down-line-or-beginning-search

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
